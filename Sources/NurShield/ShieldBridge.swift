// Local HTTP JSON bridge for the Chrome extension: Network.framework, bound to 127.0.0.1 only.
import Foundation
import Network

// MARK: - Minimal HTTP

struct HTTPRequest: Sendable, Equatable {
    var method: String
    var path: String
    var headers: [String: String]   // lowercased names
    var body: Data

    enum Parse: Equatable { case incomplete, invalid(String), complete(HTTPRequest, consumed: Int) }

    static let maxBody = 1_000_000

    static func parse(_ data: Data) -> Parse {
        let sep = Data("\r\n\r\n".utf8)
        guard let headEnd = data.range(of: sep) else {
            return data.count > 16_384 ? .invalid("headers too large") : .incomplete
        }
        guard let head = String(data: data[data.startIndex..<headEnd.lowerBound], encoding: .utf8) else { return .invalid("bad headers") }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
        guard requestLine.count >= 2 else { return .invalid("bad request line") }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        guard length >= 0, length <= maxBody else { return .invalid("body too large") }
        let bodyStart = headEnd.upperBound
        guard data.count - (bodyStart - data.startIndex) >= length else { return .incomplete }
        let body = data[bodyStart..<(bodyStart + length)]
        var path = String(requestLine[1])
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        return .complete(HTTPRequest(method: String(requestLine[0]).uppercased(), path: path, headers: headers, body: Data(body)),
                         consumed: bodyStart - data.startIndex + length)
    }
}

struct HTTPResponse: Sendable {
    var status: Int
    var body: Data
    var contentType = "application/json; charset=utf-8"

    static func json<T: Encodable>(_ value: T, status: Int = 200) -> HTTPResponse {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return HTTPResponse(status: status, body: (try? enc.encode(value)) ?? Data("{}".utf8))
    }

    static func error(_ message: String, status: Int) -> HTTPResponse {
        json(["error": message], status: status)
    }

    func serialized(origin: String?) -> Data {
        let reason: String = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden",
                              404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large",
                              500: "Internal Server Error"][status] ?? "OK"
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        if let origin { head += "Access-Control-Allow-Origin: \(origin)\r\nVary: Origin\r\n" }
        head += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
        head += "Access-Control-Allow-Headers: Content-Type\r\n"
        head += "Access-Control-Allow-Private-Network: true\r\n"
        head += "Connection: close\r\n\r\n"
        return Data(head.utf8) + body
    }
}

// MARK: - Routes

struct BridgeHealth: Codable, Sendable { var ok: Bool; var app: String; var version: Int; var shieldEnabled: Bool }

struct ShieldRouter: Sendable {
    var health: @Sendable () async -> BridgeHealth
    var config: @Sendable () async -> BridgeConfig
    var classify: @Sendable ([ClassifyItem]) async -> [ClassifyResult]
    var event: @Sendable (BridgeEvent) async -> Void
    var seen: @Sendable () async -> Void = {}

    /// Only the browser extension (or a local tool with no Origin, like curl) may talk to Nur.
    /// Ordinary web pages could otherwise read the config or fake events.
    static func isAllowedOrigin(_ origin: String?) -> Bool {
        guard let origin, !origin.isEmpty, origin != "null" else { return true }
        return origin.hasPrefix("chrome-extension://") || origin.hasPrefix("moz-extension://")
            || origin.hasPrefix("safari-web-extension://")
    }

    func handle(_ req: HTTPRequest) async -> HTTPResponse {
        guard Self.isAllowedOrigin(req.headers["origin"]) else { return .error("origin not allowed", status: 403) }
        if req.method == "OPTIONS" { return HTTPResponse(status: 204, body: Data()) }
        await seen()
        switch (req.method, req.path) {
        case ("GET", "/health"), ("GET", "/"):
            return .json(await health())
        case ("GET", "/config"):
            return .json(await config())
        case ("POST", "/classify"):
            guard let body = try? JSONDecoder().decode(ClassifyRequest.self, from: req.body) else {
                return .error("expected {\"items\":[{\"id\",\"title\",\"channel\",\"description\"}]}", status: 400)
            }
            return .json(ClassifyResponse(results: await classify(body.items)))
        case ("POST", "/event"):
            guard let ev = try? JSONDecoder().decode(BridgeEvent.self, from: req.body),
                  ev.type == "blocked_video" || ev.type == "blocked_site" else {
                return .error("expected {\"type\":\"blocked_video\"|\"blocked_site\",\"url\",\"title\",\"reason\"}", status: 400)
            }
            await event(ev)
            return .json(["ok": true])
        case (_, "/health"), (_, "/config"), (_, "/classify"), (_, "/event"):
            return .error("method not allowed", status: 405)
        default:
            return .error("not found", status: 404)
        }
    }
}

// MARK: - Server

final class ShieldBridgeServer: @unchecked Sendable {
    enum State: Equatable, Sendable { case stopped, starting, listening, failed(String) }

    let port: UInt16
    private let router: ShieldRouter
    private let queue = DispatchQueue(label: "app.nur.shield.bridge")
    private var listener: NWListener?
    var onState: (@Sendable (State) -> Void)?

    init(port: UInt16 = 47800, router: ShieldRouter) {
        self.port = port
        self.router = router
    }

    func start() {
        queue.async { [self] in
            guard listener == nil else { return }
            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                params.acceptLocalOnly = true
                params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
                let l = try NWListener(using: params)
                l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
                l.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready: self.onState?(.listening)
                    case .failed(let err):
                        self.onState?(.failed("Port \(self.port): \(err.localizedDescription)"))
                        self.queue.async { self.listener?.cancel(); self.listener = nil }
                    case .cancelled: self.onState?(.stopped)
                    default: break
                    }
                }
                listener = l
                onState?(.starting)
                l.start(queue: queue)
            } catch {
                onState?(.failed(error.localizedDescription))
            }
        }
    }

    func stop() {
        queue.async { [self] in listener?.cancel(); listener = nil }
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        // Drop connections that never send a full request.
        queue.asyncAfter(deadline: .now() + 20) { if conn.state != .cancelled { conn.cancel() } }
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buf = buffer
            if let data { buf.append(data) }
            switch HTTPRequest.parse(buf) {
            case .complete(let req, _):
                let router = self.router
                Task {
                    let resp = await router.handle(req)
                    let origin = req.headers["origin"].flatMap { ShieldRouter.isAllowedOrigin($0) ? $0 : nil }
                    conn.send(content: resp.serialized(origin: origin), completion: .contentProcessed { _ in conn.cancel() })
                }
            case .invalid(let why):
                let resp = HTTPResponse.error(why, status: why.contains("large") ? 413 : 400)
                conn.send(content: resp.serialized(origin: nil), completion: .contentProcessed { _ in conn.cancel() })
            case .incomplete:
                if isComplete || error != nil { conn.cancel() } else { self.receive(conn, buffer: buf) }
            }
        }
    }
}
