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

struct CalendarEvent: Decodable, Identifiable, Hashable {
    let id: String
    let datum: String
    let cas: String?
    let konec: String?
    let co: String
    let s_kym: String?
    let kde: String?
    let poznamka: String?
}

private struct CalendarResponse: Decodable { let udalosti: [CalendarEvent] }

enum AtlasError: LocalizedError {
    case badKey, server(Int), offline(String)
    var errorDescription: String? {
        switch self {
        case .badKey: return "Špatný klíč. Vlož znovu odkaz z panelu na PC."
        case .server(let c): return "Atlas na PC vrátil chybu \(c)."
        case .offline: return "PC nejde zastihnout. Je zapnuté a máš zapnutý Tailscale?"
        }
    }
}

enum AtlasClient {
    private static func request(_ path: String, method: String = "GET", contentType: String? = nil,
                                timeout: TimeInterval = 120) throws -> URLRequest {
        let s = Settings.shared
        guard let url = URL(string: "\(s.baseURL)\(path)") else { throw AtlasError.offline("adresa") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue(s.token, forHTTPHeaderField: "X-Atlas-Token")
        if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        return req
    }

    private static func run<T: Decodable>(_ req: URLRequest, body: Data? = nil, as type: T.Type) async throws -> T {
        do {
            let (data, resp) = try await (body != nil ? URLSession.shared.upload(for: req, from: body!)
                                                      : URLSession.shared.data(for: req))
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 403 { throw AtlasError.badKey }
            guard code == 200 else { throw AtlasError.server(code) }
            return try JSONDecoder().decode(T.self, from: data)
        } catch let e as AtlasError {
            throw e
        } catch {
            throw AtlasError.offline(error.localizedDescription)
        }
    }

    static func send(wav: Data, mode: String) async throws -> AtlasReply {
        let req = try request("/api/hlas?rezim=\(mode)", method: "POST", contentType: "audio/wav")
        return try await run(req, body: wav, as: AtlasReply.self)
    }

    static func photo(jpeg: Data, question: String) async throws -> AtlasReply {
        let q = question.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let req = try request("/api/foto?otazka=\(q)", method: "POST", contentType: "image/jpeg")
        return try await run(req, body: jpeg, as: AtlasReply.self)
    }

    static func calendar() async throws -> [CalendarEvent] {
        let req = try request("/api/kalendar", timeout: 15)
        return try await run(req, as: CalendarResponse.self).udalosti
    }

    static func ping() async -> Bool {
        guard let url = URL(string: "\(Settings.shared.baseURL)/ping") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        return ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode == 200
    }
}
