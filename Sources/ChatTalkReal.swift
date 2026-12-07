import AppKit
import AVFoundation
import Speech

// I7 (03 15.10, 12 18; 6, 7): the real listener and the real permissions. Made only at a press, never in a scenario
// (MainController.talkRealListener and talkPermissions say TALK real-device-in-scenario there and make nothing).
// Nothing is kept: the sound goes from the microphone's tap to the analyzer and is let go; no file, and no log of it.

/// the system's: AVCaptureDevice for the microphone; SFSpeechRecognizer's authorization for speech recognition (it is
/// never used to listen)
final class TalkRealPermissions: TalkPermissions {
    func microphone() -> String {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return "granted"
        case .notDetermined: return "undetermined"
        default: return "denied"
        }
    }
    func askMicrophone(_ done: @escaping () -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { done() } }
    }
    func speech() -> String {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return "granted"
        case .notDetermined: return "undetermined"
        default: return "denied"
        }
    }
    func askSpeech(_ done: @escaping () -> Void) {
        SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async { done() } }
    }
}

/// the real listener (macOS 26): the microphone's tap from the press, its sound kept (TalkPending) until the analyzer
/// is ready and then given from its start; SpeechTranscriber (else DictationTranscriber) in Japanese, when its data is
/// on this Mac (no download asked)
@available(macOS 26, *)
final class TalkRealListener: TalkListener, @unchecked Sendable {     // its state behind lock, the engine on queue
    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "talk.microphone")
    private let pending = TalkPending<AVAudioPCMBuffer>()
    private let lock = NSLock()
    private var cont: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: AVAudioConverter?
    private var target: AVAudioFormat?
    private var analyzer: SpeechAnalyzer?
    private var setup: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var done = ""                       // the parts made final
    private var volatile = ""
    private var stopped = false
    private(set) var isOpen = false
    private var changed: NSObjectProtocol?      // 改め 3-7: the input's configuration changed (unplugged, another default);
                                                // read and written on queue only

    /// 改め 3-10: the Japanese data found (SpeechTranscriber's: true, else DictationTranscriber's), kept while the app
    /// runs; not found is asked again at the next press (the data only, the microphone not opened)
    private static var found: (speech: Bool, locale: Locale)?
    private static func findData() async -> (speech: Bool, locale: Locale)? {
        if let f = found { return f }
        let ja = Locale(identifier: "ja_JP")
        if SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: ja),
           await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == l.identifier(.bcp47) }) {
            found = (true, l)
        } else if let l = await DictationTranscriber.supportedLocale(equivalentTo: ja),
                  await DictationTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == l.identifier(.bcp47) }) {
            found = (false, l)
        }
        return found
    }

    func tick(_ elapsed: TimeInterval) {}

    private var isStopped: Bool { lock.withLock { stopped } }

    func start(partial: @escaping (String) -> Void, level: @escaping (Double) -> Void, failed: @escaping (String) -> Void) {
        setup = Task { [weak self] in
            // 改め 3-10: the data first; none: refused with the microphone never opened
            guard let data = await TalkRealListener.findData() else { DispatchQueue.main.async { failed("no-data") }; return }
            // a cancel (not a release: its text is still made) goes no further: no analyzer that nothing would close
            guard let self, !self.isStopped, !Task.isCancelled else { return }
            let natural: AVAudioFormat? = await withCheckedContinuation { k in
                self.queue.async { k.resume(returning: self.openMicrophone(level: level, failed: failed)) }
            }
            guard let natural, !Task.isCancelled else { return }
            await self.prepare(natural, data, partial, failed)
        }
    }

    /// on the queue: the tap and the engine; nil when it did not open (failed said so)
    private func openMicrophone(level: @escaping (Double) -> Void, failed: @escaping (String) -> Void) -> AVAudioFormat? {
        guard !isStopped else { return nil }
        let input = engine.inputNode
        let natural = input.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, natural.channelCount > 0 else { DispatchQueue.main.async { failed("no-microphone") }; return nil }
        input.installTap(onBus: 0, bufferSize: 4096, format: natural) { [weak self] buf, _ in
            guard let self else { return }
            let v = TalkRealListener.level(buf)
            DispatchQueue.main.async { level(v) }
            if let copy = TalkRealListener.copy(buf) { self.pending.put(copy) }
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            DispatchQueue.main.async { failed("no-microphone") }
            return nil
        }
        // 改め 3-7: unplugged or another default input while speaking: (b), not waiting for the release
        changed = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) {
            [weak self] _ in
            guard let self, !self.isStopped else { return }
            failed("failed")
        }
        if isStopped, let o = changed { NotificationCenter.default.removeObserver(o); changed = nil }   // stopped meanwhile
        DispatchQueue.main.async { self.isOpen = true }
        return natural
    }

    private func prepare(_ natural: AVAudioFormat, _ data: (speech: Bool, locale: Locale), _ partial: @escaping (String) -> Void,
                         _ failed: @escaping (String) -> Void) async {
        let module: any SpeechModule
        // 改め 3-7: a read that fails while hearing (not stopped, not cancelled) is (b)
        let lost: @Sendable () -> Void = { [weak self] in
            guard let self, !self.isStopped else { return }
            DispatchQueue.main.async { failed("failed") }
        }
        if data.speech {
            let t = SpeechTranscriber(locale: data.locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
            module = t
            reading = Task { [weak self] in
                do { for try await r in t.results { self?.take(NSAttributedString(r.text).string, final: r.isFinal, partial) } } catch { lost() }
            }
        } else {
            let t = DictationTranscriber(locale: data.locale, preset: .progressiveShortDictation)
            module = t
            reading = Task { [weak self] in
                do { for try await r in t.results { self?.take(NSAttributedString(r.text).string, final: r.isFinal, partial) } } catch { lost() }
            }
        }
        do {
            let fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: natural)
            let a = SpeechAnalyzer(modules: [module])
            try await a.prepareToAnalyze(in: fmt)
            let (stream, c) = AsyncStream<AnalyzerInput>.makeStream()
            let off: Bool = lock.withLock {
                analyzer = a
                if let fmt, fmt != natural { target = fmt; converter = AVAudioConverter(from: natural, to: fmt) }
                if !stopped { cont = c }
                return stopped
            }
            // the sound kept from the press first, then what comes
            pending.ready { [weak self] b in
                guard let self, let x = self.convert(b) else { return }
                c.yield(AnalyzerInput(buffer: x))
            }
            if off { c.finish() }
            try await a.start(inputSequence: stream)
        } catch {
            lost()
        }
    }

    private func take(_ text: String, final: Bool, _ partial: @escaping (String) -> Void) {
        lock.lock()
        if final { done += text; volatile = "" } else { volatile = text }
        let now = done + volatile
        lock.unlock()
        DispatchQueue.main.async { partial(now) }
    }

    private func closeMicrophone() {
        lock.withLock { stopped = true }
        queue.sync {                            // after an open still going on the queue: its watch is taken away too
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            if let o = changed { NotificationCenter.default.removeObserver(o); changed = nil }
        }
    }

    func stop(_ cb: @escaping (String?) -> Void) {
        closeMicrophone()
        lock.lock(); stopped = true; let c = cont; cont = nil; lock.unlock()
        Task { [weak self] in
            guard let self else { return }
            await self.setup?.value
            c?.finish()
            do { try await self.analyzer?.finalizeAndFinishThroughEndOfInput() } catch {
                DispatchQueue.main.async { cb(nil) }; return
            }
            await self.reading?.value
            let text = self.lock.withLock { self.done + self.volatile }
            DispatchQueue.main.async { cb(text) }
        }
    }

    func cancel() {
        closeMicrophone()
        lock.lock(); stopped = true; cont?.finish(); cont = nil; lock.unlock()
        pending.drop()
        setup?.cancel(); reading?.cancel()
        let a = analyzer
        Task { await a?.cancelAndFinishNow() }
    }

    /// the buffer in the analyzer's format (as it is when the formats are the same)
    private func convert(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let conv = converter, let to = target else { return b }
        let cap = AVAudioFrameCount(Double(b.frameLength) * to.sampleRate / b.format.sampleRate) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: cap) else { return nil }
        var given = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData; return b
        }
        return err == nil ? out : nil
    }

    private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
        c.frameLength = b.frameLength
        let n = Int(b.format.channelCount)
        if let s = b.floatChannelData, let d = c.floatChannelData {
            for i in 0..<n { d[i].update(from: s[i], count: Int(b.frameLength)) }
        } else if let s = b.int16ChannelData, let d = c.int16ChannelData {
            for i in 0..<n { d[i].update(from: s[i], count: Int(b.frameLength)) }
        } else { return nil }
        return c
    }

    /// the sound's level, 0…1 (the root mean square of the first channel, on a log scale from -50 dB)
    private static func level(_ b: AVAudioPCMBuffer) -> Double {
        guard let s = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(b.frameLength) { sum += s[i] * s[i] }
        let rms = sqrt(sum / Float(b.frameLength))
        let db = 20 * log10(max(rms, 1e-6))
        return Double(min(1, max(0, (db + 50) / 50)))
    }
}
