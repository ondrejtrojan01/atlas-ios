import Foundation

/// Kam se appka připojuje (Atlas na PC přes Tailscale) a s jakým klíčem.
final class Settings: ObservableObject {
    static let shared = Settings()

    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: "baseURL") }
    }
    @Published var token: String {
        didSet { UserDefaults.standard.set(token, forKey: "token") }
    }

    @Published var autoListen: Bool {
        didSet { UserDefaults.standard.set(autoListen, forKey: "autoListen") }
    }

    private init() {
        autoListen = UserDefaults.standard.object(forKey: "autoListen") as? Bool ?? true
        baseURL = UserDefaults.standard.string(forKey: "baseURL") ?? "http://vesmirnastanice:8766"
        token = UserDefaults.standard.string(forKey: "token") ?? ""
    }

    var configured: Bool { !token.isEmpty }

    /// Vezme odkaz z panelu na PC (http://vesmirnastanice:8766/?k=KLIC) a nastaví adresu i klíč.
    @discardableResult
    func apply(link: String) -> Bool {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              let host = comps.host,
              let key = comps.queryItems?.first(where: { $0.name == "k" })?.value, !key.isEmpty
        else { return false }
        let scheme = comps.scheme ?? "http"
        let port = comps.port.map { ":\($0)" } ?? ""
        baseURL = "\(scheme)://\(host)\(port)"
        token = key
        return true
    }

    var panelURL: URL? {
        URL(string: "\(baseURL)/?k=\(token)")
    }
}
