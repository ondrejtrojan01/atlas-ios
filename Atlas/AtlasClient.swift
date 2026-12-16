import Foundation

struct AtlasReply: Decodable {
    let slysel: String?
    let odpoved: String?
    let audio: String?
    let akce: String?
    let komu: String?
    let cislo: String?
    let cil: String?
    let zprava: String?
    let konec: Bool?
}

enum AtlasError: LocalizedError {
    case badKey, server(Int), offline(String)
    var errorDescription: String? {
        switch self {
        case .badKey: return "Špatný klíč. Vlož znovu odkaz z panelu na PC."
        case .server(let c): return "Atlas na PC vrátil chybu \(c)."
        case .offline(let m): return "PC nejde zastihnout. Je zapnuté a máš zapnutý Tailscale? (\(m))"
        }
    }
}

enum AtlasClient {
    static func send(wav: Data, mode: String) async throws -> AtlasReply {
        let s = Settings.shared
        guard let url = URL(string: "\(s.baseURL)/api/hlas?rezim=\(mode)") else { throw AtlasError.offline("adresa") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue(s.token, forHTTPHeaderField: "X-Atlas-Token")
        req.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        do {
            let (data, resp) = try await URLSession.shared.upload(for: req, from: wav)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 403 { throw AtlasError.badKey }
            guard code == 200 else { throw AtlasError.server(code) }
            return try JSONDecoder().decode(AtlasReply.self, from: data)
        } catch let e as AtlasError {
            throw e
        } catch {
            throw AtlasError.offline(error.localizedDescription)
        }
    }

    static func ping() async -> Bool {
        guard let url = URL(string: "\(Settings.shared.baseURL)/ping") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        return ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode == 200
    }
}
