import AppKit

/// Apps whose text Mot reads off the screen without asking them for it.
///
/// - PDF pages and slides: Accessibility describes them by page or shape, not by the word under the
///   pointer.
/// - Chromium-based apps (Chrome, Edge, Electron apps such as VS Code or Notion): a page says where
///   its words are only while an accessibility switch of the app is on — for a browser the one a
///   screen reader sets, after which the browser works as if one were running. Mot changes nothing in
///   other apps, so it reads the screen there. (The established dictionary apps do the same.)
public enum ScreenFirst {
    static let bundles: Set<String> = ["com.apple.Preview", "com.microsoft.Powerpoint", "com.apple.iWork.Keynote"]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [pid_t: (launched: Date?, chromium: Bool)] = [:]

    public static func contains(_ app: NSRunningApplication) -> Bool {
        if let id = app.bundleIdentifier, bundles.contains(id) { return true }
        return isChromium(app)
    }

    /// Whether an app is built on Chromium (looked up once per running app).
    static func isChromium(_ app: NSRunningApplication) -> Bool {
        let pid = app.processIdentifier, launched = app.launchDate
        lock.lock()
        if let seen = known[pid], seen.launched == launched { lock.unlock(); return seen.chromium }
        lock.unlock()
        let frameworks = app.bundleURL.flatMap {
            try? FileManager.default.contentsOfDirectory(atPath: $0.appendingPathComponent("Contents/Frameworks").path)
        } ?? []
        let chromium = isChromium(frameworks: frameworks)
        lock.lock()
        if known.count > 200 { known.removeAll() }      // (process numbers of apps long gone)
        known[pid] = (launched, chromium)
        lock.unlock()
        return chromium
    }

    /// From what an app has in its Frameworks folder: Electron ships "Electron Framework.framework",
    /// a Chromium browser "<Product> Framework.framework". An app that only shows some web views
    /// through the Chromium Embedded Framework (Acrobat, Spotify) is not one: the rest of it is its own.
    static func isChromium(frameworks: [String]) -> Bool {
        frameworks.contains { $0.hasSuffix(" Framework.framework") && $0 != "Chromium Embedded Framework.framework" }
    }
}
