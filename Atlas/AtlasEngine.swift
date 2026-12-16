import AVFoundation
import UIKit

/// Mozek appky: poslouchá, posílá větu Atlasovi na PC, přehraje odpověď a provede akci (volat, navigace, SMS).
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
    var onPhase: ((Phase) -> Void)?

    private let mic = MicCapture()
    private var player: AVAudioPlayer?
    private var pending: AtlasReply?

    override init() {
        super.init()
        mic.onLevel = { [weak self] l in self?.level = l }
        mic.onSpeechStart = { [weak self] in
            guard let self, self.phase == .listening else { return }
            self.phase = .hearing
        }
        mic.onUtterance = { [weak self] samples in
            Task { await self?.send(samples) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }

    // MARK: - ovládání

    /// Režim "poslouchej pořád": reaguje na "Atlasi", vydrží i se zamčeným telefonem a v CarPlay.
    func startContinuous() {
        continuous = true
        begin()
    }

    func stopContinuous() {
        continuous = false
        stop()
    }

    func toggleContinuous() { continuous ? stopContinuous() : startContinuous() }

    /// Jedna otázka (ťuknutí na kouli).
    func talkOnce() {
        continuous = false
        begin()
    }

    func stop() {
        mic.setListening(false)
        mic.stop()
        player?.stop()
        player = nil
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
                let s = AVAudioSession.sharedInstance()
                try s.setCategory(.playAndRecord, mode: .default,
                                  options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP])
                try s.setActive(true)
                try mic.start()
                listen()
            } catch {
                self.error = "Mikrofon nejde spustit: \(error.localizedDescription)"
                phase = .off
            }
        }
    }

    private func listen() {
        mic.setListening(true)
        phase = .listening
    }

    // MARK: - rozhovor

    private func send(_ samples: [Float]) async {
        phase = .thinking
        do {
            let r = try await AtlasClient.send(wav: MicCapture.wav(samples), mode: continuous ? "jizda" : "normal")
            if let h = r.slysel, !h.isEmpty { heard = h }
            pending = r
            if let t = r.odpoved, !t.isEmpty { reply = t }
            if let a = r.audio, let data = Data(base64Encoded: a), !data.isEmpty {
                play(data)
            } else {
                finished()
            }
        } catch {
            self.error = error.localizedDescription
            pending = nil
            if continuous {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if continuous { listen() }
            } else {
                stop()
            }
        }
    }

    private func play(_ data: Data) {
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            player = p
            phase = .speaking
            p.play()
        } catch {
            finished()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finished() }
    }

    private func finished() {
        player = nil
        let r = pending
        pending = nil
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
            if let w = URL(string: "waze://?q=\(q)&navigate=yes"), UIApplication.shared.canOpenURL(w) {
                url = w
            } else {
                url = URL(string: "maps://?daddr=\(q)")
            }
        default:
            break
        }
        if let url {
            UIApplication.shared.open(url)
        } else if akce == "volat" || akce == "zprava" {
            error = "Číslo na \(r.komu ?? "toho člověka") jsem v kontaktech nenašel."
        }
    }

    private func number(_ r: AtlasReply) -> String? {
        if let c = r.cislo, !c.isEmpty { return c.filter { $0.isNumber || $0 == "+" } }
        let digits = (r.komu ?? "").filter { $0.isNumber || $0 == "+" }
        return digits.filter(\.isNumber).count >= 9 ? digits : nil
    }

    // MARK: - přerušení (hovor, Siri)

    @objc nonisolated private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        Task { @MainActor in
            if type == .ended, self.continuous {
                try? AVAudioSession.sharedInstance().setActive(true)
                try? self.mic.start()
                self.listen()
            }
        }
    }
}
