import AVFoundation
import UIKit

/// Mozek appky: poslouchá, posílá větu Atlasovi na PC, přehraje odpověď a provede akci
/// (volat, navigace, SMS, kamera). Do Atlasovy řeči se dá kdykoli skočit.
@MainActor
final class AtlasEngine: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = AtlasEngine()

    enum Phase: String { case off, listening, hearing, thinking, speaking }

    @Published private(set) var phase: Phase = .off { didSet { onPhase?(phase) } }
    @Published private(set) var continuous = false
    @Published var level: Float = 0
    @Published var heard = ""
    @Published var reply = ""
    @Published var error: String?
    @Published var cameraQuestion: String?          // != nil -> otevřít kameru
    @Published private(set) var online: Bool?
    var onPhase: ((Phase) -> Void)?

    private let mic = MicCapture()
    private var player: AVAudioPlayer?
    private var pending: AtlasReply?
    private var pingTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?
    private var audioQueue: [Data] = []
    private var streamDone = true
    private var streamFailed = false
    private var ducked = false

    override init() {
        super.init()
        mic.onLevel = { [weak self] l in self?.level = l }
        mic.onSpeechStart = { [weak self] in
            guard let self, self.phase == .listening else { return }
            self.phase = .hearing
        }
        mic.onBargeIn = { [weak self] in self?.bargeIn() }
        mic.onUtterance = { [weak self] samples in
            Task { await self?.send(samples) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
        startPing()
    }

    // MARK: - ovládání

    func startContinuous() {
        continuous = true
        begin()
    }

    func stopContinuous() {
        continuous = false
        stop()
    }

    func toggleContinuous() { continuous ? stopContinuous() : startContinuous() }

    func talkOnce() {
        if phase == .speaking { bargeIn(); return }
        continuous = false
        begin()
    }

    func stop() {
        LocationService.shared.stop()
        streamTask?.cancel()
        streamTask = nil
        audioQueue = []
        streamDone = true
        mic.setMode(.off)
        mic.stop()
        player?.stop()
        player = nil
        pending = nil
        phase = .off
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func begin() {
        error = nil
        Task {
            let ok = await AVAudioApplication.requestRecordPermission()
            guard ok else {
                error = "Atlas nemá přístup k mikrofonu. Povol ho v Nastavení → Atlas."
                return
            }
            do {
                try activateSession()
                try mic.start()
                LocationService.shared.start()
                listen()
            } catch {
                self.error = "Mikrofon nejde spustit: \(error.localizedDescription)"
                phase = .off
            }
        }
    }

    private static let baseOptions: AVAudioSession.CategoryOptions =
        [.mixWithOthers, .defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]

    /// Hudba ze Spotify apod. hraje dál; Atlas ji ztlumí jen když sám mluví.
    private func activateSession(duck: Bool = false) throws {
        let s = AVAudioSession.sharedInstance()
        var opts = Self.baseOptions
        if duck { opts.insert(.duckOthers) }
        try s.setCategory(.playAndRecord, mode: .voiceChat, options: opts)
        try s.setActive(true)
    }

    private func listen() {
        mic.setMode(.listen)
        phase = .listening
    }

    /// Ondra skočil Atlasovi do řeči: utnout a poslouchat.
    private func bargeIn() {
        streamTask?.cancel()
        streamTask = nil
        audioQueue = []
        streamDone = true
        player?.stop()
        player = nil
        unduck()
        pending = nil
        if !mic.isRunning { try? mic.start() }
        mic.setMode(.listen)
        phase = .hearing
    }

    // MARK: - rozhovor

    private func send(_ samples: [Float]) async {
        phase = .thinking
        let wav = MicCapture.wav(samples)
        let mode = continuous ? "jizda" : "normal"
        if streamFailed {               // starší Atlas na PC bez streamu
            await sendWhole(wav, mode)
            return
        }
        audioQueue = []
        pending = nil
        streamDone = false
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }
            var spoken: [String] = []
            do {
                for try await (line, raw) in try await AtlasClient.streamVoice(wav: wav, mode: mode) {
                    if Task.isCancelled { return }
                    self.online = true
                    switch line.typ {
                    case "slysel":
                        if let t = line.text, !t.isEmpty { self.heard = t }
                    case "audio":
                        if let t = line.text, !t.isEmpty {
                            spoken.append(t)
                            self.reply = spoken.joined(separator: " ")
                        }
                        if let b = line.data, let d = Data(base64Encoded: b), !d.isEmpty { self.enqueue(d) }
                    case "konec":
                        self.pending = try? JSONDecoder().decode(AtlasReply.self, from: raw)
                        if spoken.isEmpty, let t = self.pending?.odpoved, !t.isEmpty { self.reply = t }
                    default:
                        break
                    }
                }
                if Task.isCancelled { return }
                self.streamDone = true
                if self.player == nil && self.audioQueue.isEmpty { self.finished() }
            } catch AtlasError.server(404) {
                self.streamFailed = true
                self.streamDone = true
                await self.sendWhole(wav, mode)
            } catch {
                if Task.isCancelled { return }
                self.streamDone = true
                self.fail(error)
            }
        }
    }

    private func sendWhole(_ wav: Data, _ mode: String) async {
        do {
            let r = try await AtlasClient.send(wav: wav, mode: mode)
            online = true
            if let h = r.slysel, !h.isEmpty { heard = h }
            respond(r)
        } catch {
            fail(error)
        }
    }

    /// Další namluvená věta: hned hrát, nebo zařadit za tu, co zrovna hraje.
    private func enqueue(_ data: Data) {
        if player == nil {
            play(data)
        } else {
            audioQueue.append(data)
        }
    }

    func sendPhoto(_ jpeg: Data) {
        let question = cameraQuestion ?? "Co to je?"
        cameraQuestion = nil
        phase = .thinking
        Task {
            do {
                let r = try await AtlasClient.photo(jpeg: jpeg, question: question)
                heard = "Fotka: " + question
                respond(r)
            } catch {
                fail(error)
            }
        }
    }

    func cameraCancelled() {
        cameraQuestion = nil
        if continuous { listen() } else { stop() }
    }

    private func respond(_ r: AtlasReply) {
        streamDone = true
        pending = r
        if let t = r.odpoved, !t.isEmpty { reply = t }
        if let a = r.audio, let data = Data(base64Encoded: a), !data.isEmpty {
            play(data)
        } else {
            finished()
        }
    }

    private func fail(_ error: Error) {
        self.error = error.localizedDescription
        if let e = error as? AtlasError, case .offline = e { online = false }
        pending = nil
        if continuous {
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if continuous { listen() }
            }
        } else {
            stop()
        }
    }

    private func play(_ data: Data) {
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            player = p
            if !ducked {
                try? activateSession(duck: true) // ztlumit hudbu, dokud mluví
                ducked = true
            }
            if phase != .speaking {
                phase = .speaking
                if !mic.isRunning { try? mic.start() }
                mic.setMode(.barge)             // dá se mu skočit do řeči
            }
            p.play()
        } catch {
            player = nil
            if !audioQueue.isEmpty {
                play(audioQueue.removeFirst())
            } else if streamDone {
                finished()
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            self.player = nil
            if !self.audioQueue.isEmpty {
                self.play(self.audioQueue.removeFirst())
            } else if self.streamDone {
                self.finished()
            }                                   // jinak se další věta ještě namlouvá – počkat

        }
    }

    private func unduck() {
        guard ducked else { return }
        ducked = false
        try? activateSession(duck: false)
    }

    private func finished() {
        player = nil
        unduck()
        Task { await Reminders.sync() }        // co si Ondra právě nadiktoval, ať hned zazvoní v čas
        let r = pending
        pending = nil
        if let r, r.akce == "kamera" {
            mic.setMode(.off)
            phase = .off
            let z = r.zprava ?? ""
            cameraQuestion = z.isEmpty ? heard : z
            return
        }
        if let r { perform(r) }
        let calling = r?.akce == "volat"
        let ended = (r?.konec ?? false) && r?.akce != "navigace"
        if continuous && !calling && !ended {
            listen()
        } else {
            if continuous { continuous = false }
            stop()
        }
    }

    // MARK: - akce v telefonu

    private func perform(_ r: AtlasReply) {
        guard let akce = r.akce, !akce.isEmpty else { return }
        var url: URL?
        switch akce {
        case "volat":
            if let n = number(r) { url = URL(string: "tel://\(n)") }
        case "zprava":
            if let n = number(r) {
                let body = (r.zprava ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                url = URL(string: "sms:\(n)&body=\(body)")
            }
        case "navigace":
            let q = (r.cil ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            // se souřadnicemi Waze rovnou jede, s textem jen ukáže výsledky hledání
            let wazeStr = (r.ll?.isEmpty == false) ? "waze://?ll=\(r.ll!)&navigate=yes" : "waze://?q=\(q)&navigate=yes"
            if let w = URL(string: wazeStr), UIApplication.shared.canOpenURL(w) {
                url = w
            } else if let ll = r.ll, !ll.isEmpty {
                url = URL(string: "maps://?daddr=\(ll)")
            } else {
                url = URL(string: "maps://?daddr=\(q)")
            }
        default:
            break
        }
        if let url {
            let state = UIApplication.shared.applicationState
            AtlasClient.diag("akce \(akce): carplay=\(CarPlaySceneDelegate.carScene != nil) stav=\(state.rawValue) url=\(url.absoluteString)")
            if akce == "navigace", let car = CarPlaySceneDelegate.carScene {
                car.open(url, options: nil) { ok in      // Waze v CarPlay
                    AtlasClient.diag("carplay open \(ok ? "OK" : "SELHALO")")
                    if !ok {
                        Task { @MainActor in
                            UIApplication.shared.open(url) { ok2 in
                                AtlasClient.diag("telefon open \(ok2 ? "OK" : "SELHALO")")
                                if !ok2 { Reminders.notifyAction(url: url, title: "Navigace",
                                                                 body: "Ťukni a Waze vyrazí: \(r.cil ?? "")") }
                            }
                        }
                    }
                }
            } else if UIApplication.shared.applicationState != .active {
                // z pozadí (zamčený telefon) iOS jinou appku otevřít nedovolí -> upozornění, ťukneš a jede
                UIApplication.shared.open(url) { ok in
                    AtlasClient.diag("telefon open z pozadí \(ok ? "OK" : "SELHALO")")
                    if !ok { Reminders.notifyAction(url: url, title: akce == "navigace" ? "Navigace" : "Atlas",
                                                    body: akce == "navigace" ? "Ťukni a Waze vyrazí: \(r.cil ?? "")"
                                                                             : "Ťukni a pokračuj: \(r.komu ?? "")") }
                }
            } else {
                UIApplication.shared.open(url)
            }
        } else if akce == "volat" || akce == "zprava" {
            error = "Číslo na \(r.komu ?? "toho člověka") jsem v kontaktech nenašel."
        }
    }

    private func number(_ r: AtlasReply) -> String? {
        if let c = r.cislo, !c.isEmpty { return c.filter { $0.isNumber || $0 == "+" } }
        let digits = (r.komu ?? "").filter { $0.isNumber || $0 == "+" }
        return digits.filter(\.isNumber).count >= 9 ? digits : nil
    }

    // MARK: - spojení s PC

    private func startPing() {
        pingTask = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                if Settings.shared.configured {
                    let ok = await AtlasClient.ping()
                    self?.online = ok
                    if ok && n % 6 == 0 { await Reminders.sync() }   // kalendář -> upozornění, cca každé 2 min
                    n += 1
                }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    // MARK: - přerušení (hovor, Siri)

    @objc nonisolated private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        Task { @MainActor in
            if type == .ended, self.continuous {
                try? self.activateSession()
                try? self.mic.start()
                self.listen()
            }
        }
    }
}
