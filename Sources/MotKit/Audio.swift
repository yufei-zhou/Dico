import AppKit
import AVFoundation
import CSpeex

/// Plays dictionary recordings (MP3, WAV, AAC, Ogg Opus…) and speaks words with a voice
/// matching their language.
@MainActor
public final class AudioPlayer: NSObject {
    private var player: AVAudioPlayer?
    private let synthesizer = AVSpeechSynthesizer()
    /// Debug hook: "play <name> ok|failed", "speak <lang> <voice>".
    public var onEvent: ((String) -> Void)?

    /// Tests play everything silently.
    public nonisolated(unsafe) static var muted = false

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

    /// False when the recording can't be decoded.
    @discardableResult
    public func play(_ data: Data, name: String) -> Bool {
        player?.stop()
        synthesizer.stopSpeaking(at: .immediate)
        if let wav = Self.wav(fromSpeex: data) {
            if let p = try? AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue), { p.volume = Self.muted ? 0 : 1; return p.play() }() {
                player = p
                onEvent?("play \(name) ok speex \(String(format: "%.2f", p.duration))s")
                return true
            }
            onEvent?("play \(name) failed speex")
            return false
        }
        let ext = (name as NSString).pathExtension.lowercased()
        if let wav = Self.wav(decoding: data, extension: ext) {
            if let p = try? AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue), { p.volume = Self.muted ? 0 : 1; return p.play() }() {
                player = p
                onEvent?("play \(name) ok decoded \(String(format: "%.2f", p.duration))s")
                return true
            }
            onEvent?("play \(name) failed decoded")
            return false
        }
        let hint: String?
        switch ext {
        case "mp3": hint = AVFileType.mp3.rawValue
        case "wav": hint = AVFileType.wav.rawValue
        case "m4a", "aac": hint = AVFileType.m4a.rawValue
        default: hint = nil
        }
        if let p = try? AVAudioPlayer(data: data, fileTypeHint: hint), { p.volume = Self.muted ? 0 : 1; return p.play() }() {
            player = p
            onEvent?("play \(name) ok \(String(format: "%.2f", p.duration))s")
            return true
        } else if let sound = NSSound(data: data), { sound.volume = Self.muted ? 0 : 1; return sound.play() }() {
            onEvent?("play \(name) nssound")
            return true
        }
        onEvent?("play \(name) failed")
        return false
    }

    public func speak(_ text: String, language: String?) {
        player?.stop()
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(for: language)
        if Self.muted { utterance.volume = 0 }
        synthesizer.speak(utterance)
        onEvent?("speak \(language ?? "-") \(utterance.voice?.language ?? "-") \(utterance.voice?.name ?? "-"): \(text)")
    }

    public func stop() {
        player?.stop()
        synthesizer.stopSpeaking(at: .immediate)
    }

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
