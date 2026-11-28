import Foundation
import NurCore

/// Raw-HTTP client for the Claude Messages API (Swift has no official SDK).
/// - Streams SSE and rebuilds every content block (text, tool_use, thinking + signature, and any
///   block type it does not know) so the assistant turn can be replayed unchanged.
/// - Never logs the API key.
struct ClaudeClient: Sendable {
    let apiKey: String
    let model: String
    let effort: String

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    struct APIError: LocalizedError {
        let status: Int
        let message: String
        var errorDescription: String? {
            switch status {
            case 401: return "The Claude API key was rejected (401). Check it in Settings → General."
            case 403: return "This API key can't use that model (403). Try another model in Settings."
            case 404: return "Model not found (404). Check the model id in Settings → General."
            case 429: return "Claude is rate-limited right now (429). Try again in a moment."
            case 529: return "Claude is overloaded right now (529). Try again in a moment."
            default: return "Claude API error \(status): \(message)"
            }
        }
    }

    struct Turn: Sendable {
        var blocks: [JSON] = []           // full content blocks, replayable as the assistant message
        var stopReason: String?
        var partialInputs: [Int: String] = [:]
        /// tool_use blocks: (id, name, raw JSON input). `inputValid` is false when the streamed input
        /// did not parse strictly as a JSON object.
        var toolUses: [(id: String, name: String, input: String, inputValid: Bool)] = []
    }

    enum Event: Sendable {
        case textDelta(String)
        case thinking            // the model is reasoning (thinking text is omitted by default)
        case toolCallStarted(String)
    }

    // MARK: Request shape

    /// Models on which `output_config.effort` exists.
    private var supportsEffort: Bool {
        !(model.contains("haiku-4") || model.contains("sonnet-4-5") || model.contains("3-"))
    }
    /// Models that take server-side refusal fallbacks (`fallbacks: "default"`).
    private var supportsFallbacks: Bool {
        ["claude-opus-5-5", "claude-fable-5-2", "claude-fable-5-1", "claude-opus-5", "claude-sonnet-5-5"].contains(model)
    }

    func body(system: String, messages: [JSON], tools: [JSON], maxTokens: Int, stream: Bool) -> JSON {
        var b: [String: JSON] = [
            "model": .string(model),
            "max_tokens": .int(maxTokens),
            "system": .string(system),
            "messages": .array(messages),
        ]
        if stream { b["stream"] = true }
        if !tools.isEmpty { b["tools"] = .array(tools) }
        if supportsEffort { b["output_config"] = ["effort": .string(effort)] }
        if supportsFallbacks { b["fallbacks"] = "default" }
        return .object(b)
    }

    private func request(_ body: JSON) -> URLRequest {
        var r = URLRequest(url: Self.endpoint)
        r.httpMethod = "POST"
        r.timeoutInterval = 300
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        r.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if supportsFallbacks { r.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta") }
        r.httpBody = body.encodedString().data(using: .utf8)
        return r
    }

    private static func errorMessage(_ data: Data) -> String {
        if let j = try? JSONDecoder().decode(JSON.self, from: data), let m = j["error"]?["message"]?.string { return m }
        return String(decoding: data.prefix(300), as: UTF8.self)
    }

    private static func retryable(_ status: Int) -> Bool { status == 408 || status == 429 || status >= 500 }

    // MARK: One-shot (non-streaming)

    func complete(system: String, prompt: String, maxTokens: Int) async throws -> String {
        let b = body(system: system, messages: [["role": "user", "content": .string(prompt)]], tools: [],
                     maxTokens: maxTokens, stream: false)
        var attempt = 0
        while true {
            let (data, resp) = try await URLSession.shared.data(for: request(b))
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 {
                let j = try JSONDecoder().decode(JSON.self, from: data)
                if j["stop_reason"]?.string == "refusal" { return "" }
                return (j["content"]?.array ?? []).compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }
                    .joined()
            }
            if Self.retryable(status), attempt < 2 {
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                continue
            }
            throw APIError(status: status, message: Self.errorMessage(data))
        }
    }

    /// One-shot vision call: a JPEG plus a text prompt, answered as JSON matching `schema`
    /// (structured outputs). Returns the raw JSON text, or "" on a refusal.
    func completeJSON(system: String, prompt: String, jpeg: Data, schema: JSON, maxTokens: Int) async throws -> String {
        let content: JSON = [
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": .string(jpeg.base64EncodedString())]],
            ["type": "text", "text": .string(prompt)],
        ]
        return try await completeJSON(system: system, content: content, schema: schema, maxTokens: maxTokens)
    }

    /// One-shot call answered as JSON matching `schema` (structured outputs).
    func completeJSON(system: String, content: JSON, schema: JSON, maxTokens: Int) async throws -> String {
        var b = body(system: system, messages: [["role": "user", "content": content]], tools: [], maxTokens: maxTokens, stream: false)
        let format: JSON = ["type": "json_schema", "schema": schema]
        if b["output_config"] != nil { b["output_config"]?["format"] = format } else { b["output_config"] = ["format": format] }
        var attempt = 0
        while true {
            let (data, resp) = try await URLSession.shared.data(for: request(b))
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 {
                let j = try JSONDecoder().decode(JSON.self, from: data)
                if j["stop_reason"]?.string == "refusal" { return "" }
                return (j["content"]?.array ?? []).compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined()
            }
            if Self.retryable(status), attempt < 1 {
                attempt += 1
                try await Task.sleep(nanoseconds: 1_500_000_000)
                continue
            }
            throw APIError(status: status, message: Self.errorMessage(data))
        }
    }

    /// One-shot call with Claude's server-side web search. Follows `pause_turn` (long searches) and returns the
    /// final text. Structured outputs don't mix with search citations, so the caller parses JSON from the text.
    func completeWithWebSearch(system: String, prompt: String, maxUses: Int, maxTokens: Int) async throws -> String {
        var messages: [JSON] = [["role": "user", "content": .string(prompt)]]
        let tools: [JSON] = [["type": "web_search_20260209", "name": "web_search", "max_uses": .int(maxUses)]]
        for _ in 0..<4 {
            let b = body(system: system, messages: messages, tools: tools, maxTokens: maxTokens, stream: false)
            let (data, resp) = try await URLSession.shared.data(for: request(b))
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw APIError(status: status, message: Self.errorMessage(data)) }
            let j = try JSONDecoder().decode(JSON.self, from: data)
            let content = j["content"]?.array ?? []
            switch j["stop_reason"]?.string {
            case "refusal": return ""
            case "pause_turn":
                messages.append(["role": "assistant", "content": .array(content)])
                continue
            default:
                return content.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined()
            }
        }
        return ""
    }

    // MARK: Streaming

    func stream(_ body: JSON, onEvent: @escaping @MainActor (Event) -> Void) async throws -> Turn {
        var attempt = 0
        let bytes: URLSession.AsyncBytes
        while true {
            let (b, resp) = try await URLSession.shared.bytes(for: request(body))
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { bytes = b; break }
            var data = Data()
            for try await byte in b { data.append(byte); if data.count > 8000 { break } }
            if Self.retryable(status), attempt < 2 {
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                continue
            }
            throw APIError(status: status, message: Self.errorMessage(data))
        }

        var turn = Turn()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let ev = JSON.parse(payload), let type = ev["type"]?.string else { continue }
            switch type {
            case "content_block_start":
                guard let idx = ev["index"]?.int, var block = ev["content_block"] else { continue }
                while turn.blocks.count <= idx { turn.blocks.append(.null) }
                if block["type"]?.string == "tool_use" {
                    block["input"] = .object([:])
                    turn.partialInputs[idx] = ""
                    if let name = block["name"]?.string { await onEvent(.toolCallStarted(name)) }
                }
                if block["type"]?.string == "thinking" { await onEvent(.thinking) }
                turn.blocks[idx] = block
            case "content_block_delta":
                guard let idx = ev["index"]?.int, idx < turn.blocks.count, let delta = ev["delta"] else { continue }
                switch delta["type"]?.string {
                case "text_delta":
                    let t = delta["text"]?.string ?? ""
                    turn.blocks[idx]["text"] = .string((turn.blocks[idx]["text"]?.string ?? "") + t)
                    await onEvent(.textDelta(t))
                case "input_json_delta":
                    turn.partialInputs[idx, default: ""] += delta["partial_json"]?.string ?? ""
                case "thinking_delta":
                    turn.blocks[idx]["thinking"] = .string((turn.blocks[idx]["thinking"]?.string ?? "") + (delta["thinking"]?.string ?? ""))
                case "signature_delta":
                    turn.blocks[idx]["signature"] = .string((turn.blocks[idx]["signature"]?.string ?? "") + (delta["signature"]?.string ?? ""))
                case "citations_delta":
                    if let c = delta["citation"] {
                        var arr = turn.blocks[idx]["citations"]?.array ?? []
                        arr.append(c)
                        turn.blocks[idx]["citations"] = .array(arr)
                    }
                default:
                    break
                }
            case "content_block_stop":
                guard let idx = ev["index"]?.int, idx < turn.blocks.count,
                      turn.blocks[idx]["type"]?.string == "tool_use" else { continue }
                let raw = turn.partialInputs[idx] ?? ""
                let parsed = JSON.parse(raw.isEmpty ? "{}" : raw)
                let valid = parsed?.isObject == true
                turn.blocks[idx]["input"] = valid ? parsed! : .object([:])
                turn.toolUses.append((turn.blocks[idx]["id"]?.string ?? "", turn.blocks[idx]["name"]?.string ?? "",
                                      raw.isEmpty ? "{}" : raw, valid))
            case "message_delta":
                if let sr = ev["delta"]?["stop_reason"]?.string { turn.stopReason = sr }
            case "error":
                throw APIError(status: 500, message: ev["error"]?["message"]?.string ?? "stream error")
            default:
                break
            }
        }
        turn.blocks.removeAll { $0 == .null }
        return turn
    }
}

/// NurLLM for other modules (NurShield/NurSalah one-shot calls).
struct ClaudeLLM: NurLLM {
    let client: ClaudeClient
    func complete(system: String, prompt: String, maxTokens: Int) async throws -> String {
        try await client.complete(system: system, prompt: prompt, maxTokens: max(maxTokens, 4096))
    }
}

/// Registers (or clears) the shared LLM. With no key, NurLLMRegistry.llm is nil so other modules
/// use their rule-based fallbacks; the chat itself runs the offline demo agent.
@MainActor
enum LLMWiring {
    static func refresh() {
        let s = AppSettings.shared
        if let key = s.apiKey {
            // Background one-shot calls (classification etc.) use low effort for speed.
            NurLLMRegistry.shared.llm = ClaudeLLM(client: ClaudeClient(apiKey: key, model: s.model, effort: "low"))
        } else {
            NurLLMRegistry.shared.llm = nil
        }
        HalalResearcher.refresh()
    }
}
