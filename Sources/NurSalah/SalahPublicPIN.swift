// Public parent-PIN check (contract request from the app-shell agent, applied by the orchestrator).
import Foundation

extension SalahController {
    /// True when a parent PIN has been set in Settings → Salah.
    public var hasParentPIN: Bool { parentPIN.isSet }

    /// Checks a PIN against the stored parent PIN (salted SHA-256 in the Keychain).
    public func verifyParentPIN(_ pin: String) -> Bool { parentPIN.verify(pin) }
}
