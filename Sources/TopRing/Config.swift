import Foundation

/// Where Home Assistant lives and how to authenticate.
///
/// The token is a Keychain generic password read through /usr/bin/security.
/// An item created with `security add-generic-password` already trusts that
/// tool, so there is no Keychain prompt. `HA_TOKEN` in the environment wins.
enum Config {
    static let defaultURL = "http://homeassistant.local:8123"
    static let defaultKeychainService = "ha_token"

    static var baseURL: URL? {
        let raw = UserDefaults.standard.string(forKey: "haURL") ?? defaultURL
        return URL(string: raw.trimmingCharacters(in: .whitespaces))
    }

    static var keychainService: String {
        UserDefaults.standard.string(forKey: "keychainService") ?? defaultKeychainService
    }

    enum TokenError: LocalizedError {
        case missing(String)
        var errorDescription: String? {
            switch self {
            case .missing(let service):
                return "No Home Assistant token in Keychain item “\(service)”. Run `ha token` or set HA_TOKEN."
            }
        }
    }

    static func token() throws -> String {
        if let env = ProcessInfo.processInfo.environment["HA_TOKEN"], !env.isEmpty {
            return env
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", keychainService, "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        p.waitUntilExit()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.terminationStatus == 0, !token.isEmpty else { throw TokenError.missing(keychainService) }
        return token
    }
}
