import AVFoundation

/// Mikrofon + detekce řeči (VAD) s potlačením ozvěny. Během Atlasovy řeči hlídá, jestli mu Ondra neskočí
/// do řeči (barge-in) – potlačení ozvěny zajistí, že Atlas neslyší sám sebe.
final class MicCapture {
    enum Mode { case off, listen, barge }

    let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private let lock = NSLock()

    private var mode: Mode = .off
    private var noise: Float = 0.004
    private var speaking = false
    private var speech: [Float] = []
    private var pre: [Float] = []
    private var silentSamples = 0
    private var loudChunks = 0

    /// Kolik ticha znamená konec věty (vzorky při 16 kHz).
    var endSilence = 16_000      // 1 s – krátká pauza na nádech větu neutne

    var onLevel: (@MainActor (Float) -> Void)?
    var onSpeechStart: (@MainActor () -> Void)?
    var onBargeIn: (@MainActor () -> Void)?
    var onUtterance: (@MainActor ([Float]) -> Void)?

    var isRunning: Bool { engine.isRunning }

    func start() throws {
        if engine.isRunning { return }
        let input = engine.inputNode
        try? input.setVoiceProcessingEnabled(true)            // potlačení ozvěny a hluku (jako při hovoru)
        // Potlačení ozvěny by jinak skoro úplně ztlumilo hudbu z jiných appek – necháme ji hrát.
        input.voiceProcessingOtherAudioDuckingConfiguration =
            AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
            throw NSError(domain: "Atlas", code: 1, userInfo: [NSLocalizedDescriptionKey: "mikrofon není k dispozici"])
        }
        converter = AVAudioConverter(from: fmt, to: target)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: fmt) { [weak self] buf, _ in
            self?.handle(buf)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    func setMode(_ m: Mode) {
        lock.lock()
        mode = m
        speaking = false
        speech = []
        pre = []
        silentSamples = 0
        loudChunks = 0
        lock.unlock()
    }

    private func handle(_ buf: AVAudioPCMBuffer) {
        guard let conv = converter, buf.frameLength > 0 else { return }
        let ratio = target.sampleRate / buf.format.sampleRate
        let cap = AVAudioFrameCount(Double(buf.frameLength) * ratio + 64)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
        var fed = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buf
        }
        guard err == nil, let ch = out.floatChannelData?[0], out.frameLength > 0 else { return }
        feed(Array(UnsafeBufferPointer(start: ch, count: Int(out.frameLength))))
    }

    private func feed(_ s: [Float]) {
        var sum: Float = 0
        for v in s { sum += v * v }
        let rms = (sum / Float(max(1, s.count))).squareRoot()
        let lvl = min(1, rms * 14)
        Task { @MainActor [weak self] in self?.onLevel?(lvl) }

        lock.lock()
        defer { lock.unlock() }
        guard mode != .off else { return }
        let barge = mode == .barge
        let startAt = barge ? max(0.035, noise * 6) : max(0.012, noise * 3)
        if !speaking {
            pre.append(contentsOf: s)
            if pre.count > 8000 { pre.removeFirst(pre.count - 8000) }
            if rms > startAt {
                loudChunks += 1
            } else {
                loudChunks = 0
                if !barge { noise = noise * 0.95 + rms * 0.05 }
            }
            if loudChunks >= (barge ? 3 : 2) {
                speaking = true
                speech = pre
                silentSamples = 0
                if barge {
                    mode = .listen
                    Task { @MainActor [weak self] in self?.onBargeIn?() }
                } else {
                    Task { @MainActor [weak self] in self?.onSpeechStart?() }
                }
            }
        } else {
            speech.append(contentsOf: s)
            if rms < max(0.008, noise * 2.0) { silentSamples += s.count } else { silentSamples = 0 }
            if silentSamples >= endSilence || speech.count >= 16_000 * 60 {
                let utterance = speech
                mode = .off
                speaking = false
                speech = []
                pre = []
                silentSamples = 0
                loudChunks = 0
                if utterance.count > 16_000 / 3 {
                    Task { @MainActor [weak self] in self?.onUtterance?(utterance) }
                } else {
                    mode = .listen                      // jen ťuknutí / šum
                }
            }
        }
    }

    static func wav(_ samples: [Float], rate: Int = 16_000) -> Data {
        var d = Data()
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * 32767) }
        let dataLen = UInt32(pcm.count * 2)
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataLen); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataLen)
        pcm.withUnsafeBufferPointer { d.append(Data(buffer: $0)) }
        return d
    }
}
