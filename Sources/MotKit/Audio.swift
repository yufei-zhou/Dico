import AppKit
import AVFoundation
import CSpeex

/// Plays dictionary recordings (MP3, WAV, AAC, Ogg Opus…) and speaks words with a voice
/// matching their language.
@MainActor
public final class AudioPlayer: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    /// Debug hook: "play <name> ok|failed|late", "speak <lang> <voice>".
    public var onEvent: ((String) -> Void)?

    /// Tests play everything silently.
    public nonisolated(unsafe) static var muted = false

    /// A recording that plays, and what stops it.
    public struct Sound: @unchecked Sendable {
        public let duration: TimeInterval
        public let stop: () -> Void
        public init(duration: TimeInterval, stop: @escaping () -> Void) { self.duration = duration; self.stop = stop }
    }
    /// What became of a recording given to the system's player: it plays; the player cannot be made of it (not a
    /// format it reads); or the player was made and did not start — the sound device, not the recording.
    public enum Start: @unchecked Sendable { case playing(Sound), unreadable, refused }
    /// The system's player. It answers when the sound device does: at once as a rule — after 15 s, and with no, when
    /// the device cannot start (the screen locked, an output that is gone). Called on the players' own queue, never
    /// on the main thread. (A test's stand-in takes as long as the test likes.)
    public nonisolated(unsafe) static var start: @Sendable (_ data: Data, _ hint: String?) -> Start = AudioPlayer.systemStart
    public nonisolated static let systemStart: @Sendable (Data, String?) -> Start = { data, hint in
        guard let p = try? AVAudioPlayer(data: data, fileTypeHint: hint) else { return .unreadable }
        p.volume = muted ? 0 : 1
        return p.play() ? .playing(Sound(duration: p.duration) { p.stop() }) : .refused
    }

    /// The players' queue: one thing at a time, in the order asked — a recording decoded, its player made, started,
    /// stopped.
    private let queue = DispatchQueue(label: "dico.audio", qos: .userInitiated)
    /// What is asked last, of all that is asked of this player: a recording, a word to say, silence. What was asked
    /// before it is late — it does not start, or stops as soon as it has, and its answer is nobody's.
    private final class Turn: @unchecked Sendable {
        private let lock = NSLock()
        private var last = 0
        func next() -> Int { lock.lock(); defer { lock.unlock() }; last += 1; return last }
        func isLast(_ n: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return n == last }
    }
    private let turn = Turn()
    /// The recording that plays (the queue's alone).
    private final class Stage: @unchecked Sendable { var sound: Sound? }
    private let stage = Stage()
    /// A recording only the older player reads (see `play`).
    private var other: NSSound?

    public override init() { super.init() }

    /// An Ogg/Speex recording (Larousse and other MDict dictionaries) as a WAV file macOS can play.
    public nonisolated static func wav(fromSpeex data: Data) -> Data? {
        // "OggS" … "Speex   " in the first page.
        guard data.count > 36, data.prefix(4) == Data("OggS".utf8), data.prefix(64).range(of: Data("Speex   ".utf8)) != nil else { return nil }
        var pcm: UnsafeMutablePointer<Int16>?
        var rate: Int32 = 0, channels: Int32 = 0
        let frames = data.withUnsafeBytes { raw -> Int in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return -1 }
            return mot_speex_decode(base, data.count, &pcm, &rate, &channels)
        }
        guard frames > 0, let pcm else { return nil }
        defer { free(pcm) }
        return wav(samples: pcm, frames: frames, channels: Int(channels), rate: Int(rate))
    }

    /// 16-bit samples (those of all channels of a frame together) as a WAV file.
    nonisolated static func wav(samples: UnsafePointer<Int16>, frames: Int, channels: Int, rate: Int) -> Data {
        let byteCount = frames * channels * 2
        var wav = Data(capacity: 44 + byteCount)
        func le32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        func le16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        wav.append(Data("RIFF".utf8)); le32(UInt32(36 + byteCount)); wav.append(Data("WAVEfmt ".utf8))
        le32(16); le16(1); le16(UInt16(channels)); le32(UInt32(rate)); le32(UInt32(rate) * UInt32(channels) * 2)
        le16(UInt16(channels) * 2); le16(16)
        wav.append(Data("data".utf8)); le32(UInt32(byteCount))
        wav.append(UnsafeBufferPointer(start: samples, count: frames * channels))
        return wav
    }

    /// A recording the system can read but its player does not play as it is — Ogg Opus, which
    /// the Oxford dictionaries use — as a WAV file. (The system reads recordings from files only.)
    public nonisolated static func wav(decoding data: Data, extension ext: String) -> Data? {
        guard data.count > 36, data.prefix(4) == Data("OggS".utf8) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mot-\(UUID().uuidString).\(ext.isEmpty ? "ogg" : ext)")
        guard (try? data.write(to: url)) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: url) }
        // (Ten minutes at most: a dictionary's recording is a word or a sentence.)
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true),
              file.length > 0, Double(file.length) < file.processingFormat.sampleRate * 600,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, buffer.frameLength > 0,
              let samples = buffer.int16ChannelData else { return nil }
        return wav(samples: samples[0], frames: Int(buffer.frameLength), channels: Int(buffer.format.channelCount),
                   rate: Int(buffer.format.sampleRate))
    }

    /// A recording as the system's player takes it, with what it is called in the events: Ogg Speex and Ogg Opus as
    /// WAV; the others as they are.
    nonisolated static func readable(_ data: Data, name: String) -> (data: Data, hint: String?, kind: String) {
        if let wav = wav(fromSpeex: data) { return (wav, AVFileType.wav.rawValue, " speex") }
        let ext = (name as NSString).pathExtension.lowercased()
        if let wav = wav(decoding: data, extension: ext) { return (wav, AVFileType.wav.rawValue, " decoded") }
        switch ext {
        case "mp3": return (data, AVFileType.mp3.rawValue, "")
        case "wav": return (data, AVFileType.wav.rawValue, "")
        case "m4a", "aac": return (data, AVFileType.m4a.rawValue, "")
        default: return (data, nil, "")
        }
    }

    /// Plays a recording. Nothing of it runs on the main thread: decoding it, making the system's player and starting
    /// it are the queue's — the player may wait 15 s and more for a sound device that does not start, and the window
    /// waited with it: no other word, no key, no closing it meanwhile (the review of 002d542, G13). `done` tells on the
    /// main thread whether it plays (false: say the word instead) — unless something else was asked of this player
    /// meanwhile: an answer that comes late is nobody's, and a recording that starts late stops at once.
    public func play(_ data: Data, name: String, done: (@MainActor (Bool) -> Void)? = nil) {
        let mine = turn.next()
        synthesizer.stopSpeaking(at: .immediate)
        other?.stop(); other = nil
        let start = Self.start, turn = turn, stage = stage
        queue.async { [weak self] in
            stage.sound?.stop(); stage.sound = nil
            // (Asked while another was starting, and no longer the last by the time that one answered: not started.)
            var outcome: Start?, kind = ""
            if turn.isLast(mine) {
                let recording = Self.readable(data, name: name)
                kind = recording.kind
                outcome = start(recording.data, recording.hint)
                if case .playing(let sound) = outcome {
                    if turn.isLast(mine) { stage.sound = sound } else { sound.stop() }
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard let outcome, turn.isLast(mine) else { self.onEvent?("play \(name) late"); return }
                    switch outcome {
                    case .playing(let sound):
                        self.onEvent?("play \(name) ok\(kind) \(String(format: "%.2f", sound.duration))s")
                        done?(true)
                    case .unreadable where kind.isEmpty:
                        // A format the player does not read: the older one may. (Only then — after a player that did not
                        // start, it would wait for the same device, here on the main thread.)
                        if let sound = NSSound(data: data), { sound.volume = Self.muted ? 0 : 1; return sound.play() }() {
                            self.other = sound
                            self.onEvent?("play \(name) nssound")
                            done?(true)
                        } else {
                            self.onEvent?("play \(name) failed")
                            done?(false)
                        }
                    case .unreadable, .refused:
                        self.onEvent?("play \(name) failed\(kind)")
                        done?(false)
                    }
                }
            }
        }
    }

    /// Whatever plays or is about to stops.
    private func silence() {
        _ = turn.next()
        let stage = stage
        queue.async { stage.sound?.stop(); stage.sound = nil }
        other?.stop(); other = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    public func speak(_ text: String, language: String?) {
        silence()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(for: language)
        if Self.muted { utterance.volume = 0 }
        synthesizer.speak(utterance)
        onEvent?("speak \(language ?? "-") \(utterance.voice?.language ?? "-") \(utterance.voice?.name ?? "-"): \(text)")
    }

    public func stop() { silence() }

    /// The best installed voice for a language ("fr" → a fr-FR voice, premium/enhanced first).
    public static func voice(for language: String?) -> AVSpeechSynthesisVoice? {
        let regions = ["fr": "fr-FR", "en": "en-US", "de": "de-DE", "es": "es-ES", "it": "it-IT", "pt": "pt-BR",
                       "nl": "nl-NL", "ru": "ru-RU", "zh-Hans": "zh-CN", "zh-Hant": "zh-TW", "ja": "ja-JP", "ko": "ko-KR"]
        let code = regions[language ?? "en"] ?? language ?? "en-US"
        let base = String(code.prefix(2))
        let voices = AVSpeechSynthesisVoice.speechVoices()
        let exact = voices.filter { $0.language == code }
        let same = exact.isEmpty ? voices.filter { $0.language.hasPrefix(base) } : exact
        return same.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: code)
    }
}
