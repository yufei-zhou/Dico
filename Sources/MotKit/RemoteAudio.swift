import Foundation
import CryptoKit

/// Recordings hosted on Wikimedia Commons (the pronunciations Wiktionary links to): downloaded
/// the first time they are played, then kept on disk.
@MainActor
public final class RemoteAudio {
    public static let shared = RemoteAudio()
    /// Set by the app to a folder inside the library.
    public var cacheDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("MotAudio", isDirectory: true)
    /// Debug hook: "hit <path>", "fetched <path> <bytes>", "failed <path>".
    public var onEvent: ((String) -> Void)?
    private let session: URLSession
    private var inFlight: [String: [(Data?) -> Void]] = [:]
    static let maxBytes = 3_000_000

    private init() {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.timeoutIntervalForResource = 15
        c.httpAdditionalHeaders = ["User-Agent": "Dico/0.1 (macOS dictionary app)"]
        session = URLSession(configuration: c)
    }

    /// "commons/transcoded/8/8b/Fr-manger.ogg/Fr-manger.ogg.mp3" → https://upload.wikimedia.org/wikipedia/commons/…
    static func url(for path: String) -> URL? {
        let decoded = path.removingPercentEncoding ?? path
        guard decoded.hasPrefix("commons/"), !decoded.contains(".."), !decoded.contains("//"), decoded.count < 400 else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#%")
        guard let encoded = decoded.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://upload.wikimedia.org/wikipedia/" + encoded)
    }

    private func cacheFile(for path: String) -> URL {
        let digest = SHA256.hash(data: Data(path.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let ext = (path as NSString).pathExtension.lowercased()
        return cacheDirectory.appendingPathComponent(digest + "." + (ext.isEmpty ? "bin" : ext))
    }

    public func fetch(_ path: String, completion: @escaping @MainActor (Data?) -> Void) {
        let file = cacheFile(for: path)
        if let data = try? Data(contentsOf: file), !data.isEmpty {
            onEvent?("hit \(path)")
            completion(data)
            return
        }
        guard let url = Self.url(for: path) else { onEvent?("failed \(path) bad path"); completion(nil); return }
        if inFlight[path] != nil { inFlight[path]?.append(completion); return }
        inFlight[path] = [completion]
        let most = Self.maxBytes
        session.dataTask(with: url) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let good = ok && (data?.count ?? 0) > 0 && (data?.count ?? 0) <= most ? data : nil
            Task { @MainActor in
                if let good {
                    try? FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
                    try? good.write(to: file, options: .atomic)
                    self.onEvent?("fetched \(path) \(good.count)")
                } else {
                    self.onEvent?("failed \(path) \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                }
                let waiting = self.inFlight.removeValue(forKey: path) ?? []
                waiting.forEach { $0(good) }
            }
        }.resume()
    }
}
