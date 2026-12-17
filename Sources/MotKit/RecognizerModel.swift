import CoreGraphics
import CoreText
import Foundation

/// The record the system keeps of the recognizer's models for one program, and whether it is whole.
///
/// Before a program's first recognition the system prepares the recognizer's models for the
/// machine's neural engine (a minute, once for each system version) and writes down what it
/// prepared in a folder of the program's own: `~/Library/Caches/<program>/com.apple.e5rt.e5bundlecache`.
/// The text recognizer reads each line of text with one of twenty-two forms of its model, by how
/// long the line is for its height (`main_128` … `main_2816`), and the record names the prepared
/// form of each (`main_ane_128` …).
///
/// Now and then that record comes out wrong (macOS 27.2: in two of ten programs' records): one
/// name is a letter short — `main_ane_256` a second time where `main_ane_2560` belongs. From
/// then on every line of that length is left out of what the recognizer returns, with no error:
/// a line of 11 to 13 pt print that crosses the strip around the pointer, the long lines of a
/// column in the picture the sentence is read from. Shorter and longer lines are read as ever,
/// which is why it looks like chance. Nothing puts it right by itself: the record is kept until
/// the next system update. That this is the cause was tried both ways: the letter put back by
/// hand, the same program reads every line at once; taken away in a whole record, that program
/// loses the same lines.
///
/// What is done about it is what any program may do with its own cache: the record is removed,
/// and the system prepares the models again at the next recognition (`RecognitionHelper`).
public enum RecognizerModel {
    public enum Verdict: String, Sendable, Equatable {
        /// Every form the text recognizer has is named once.
        case whole
        /// A form's name is missing or there twice: lines of that length are not read.
        case broken
        /// No record, or none this code can read.
        case unknown
    }

    public struct Finding: Sendable, Equatable {
        public var verdict: Verdict
        /// For the log: "cr_tr_model_latincyrillic_v3_e5: main_ane_256 twice, main_ane_2560 missing".
        public var detail: String
        public init(verdict: Verdict, detail: String = "") {
            self.verdict = verdict
            self.detail = detail
        }
    }

    /// A program's record, and whether it may be removed (a test never removes the app's own).
    public struct Record: Sendable, Equatable {
        public var folder: URL
        public var removable: Bool
        public init(folder: URL, removable: Bool) {
            self.folder = folder
            self.removable = removable
        }
    }

    /// The folder's name, whichever program's it is.
    public static let folderName = "com.apple.e5rt.e5bundlecache"

    /// Where the system keeps the record of the program at `executable`: under the identifier of
    /// the application it is part of, and under its own name when it is part of none.
    public static func folder(for executable: URL) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let inside = executable.deletingLastPathComponent(), contents = inside.deletingLastPathComponent()
        var name = executable.lastPathComponent
        if inside.lastPathComponent == "MacOS", contents.lastPathComponent == "Contents",
           let identifier = Bundle(url: contents.deletingLastPathComponent())?.bundleIdentifier { name = identifier }
        guard !name.isEmpty else { return nil }
        return caches.appendingPathComponent(name).appendingPathComponent(folderName)
    }

    /// The running system's build ("26B131"). What was prepared under a build is kept in a folder
    /// of that name inside the record's, and an older build's stays there after an update.
    public static let systemBuild: String = {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 1 else { return "" }
        var name = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &name, &size, nil, 0) == 0 else { return "" }
        return String(cString: name)
    }()

    /// What the record in `folder` says of the text recognizer, as prepared under this system
    /// build. Other models' records are read too and only noted: the same fault in the record of
    /// the model that tells which way up a line is changed nothing in what was read (201
    /// pictures, letter for letter).
    public static func inspect(_ folder: URL, build: String = systemBuild) -> Finding {
        let current = folder.appendingPathComponent(build)
        guard !build.isEmpty, FileManager.default.fileExists(atPath: current.path),
              let walk = FileManager.default.enumerator(at: current, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else {
            return Finding(verdict: .unknown, detail: "no record of this system build")
        }
        var whole = 0, broken = false, notes: [String] = []
        for case let file as URL in walk where file.pathExtension == "e5" {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true,
                  let size = values.fileSize, size <= 8 << 20, let data = try? Data(contentsOf: file) else { continue }
            let named = names(in: data)
            guard !named.prepared.isEmpty else { continue }         // a model of one form (the one that finds the lines)
            let model = source(in: data), recognizes = model.contains("tr_model")
            let twice = named.prepared.filter { $0.value > 1 }.keys.sorted()
            let missing = named.plain.subtracting(named.prepared.keys).sorted()
            if twice.isEmpty, missing.isEmpty {
                if recognizes { whole += 1 }
                continue
            }
            let what = (twice.map { "main_ane_\($0) twice" } + missing.map { "main_ane_\($0) missing" }).joined(separator: ", ")
            notes.append((model.isEmpty ? "a model" : model) + ": " + what + (recognizes ? "" : " (not counted)"))
            if recognizes { broken = true }
        }
        let detail = notes.joined(separator: "; ")
        if broken { return Finding(verdict: .broken, detail: detail) }
        if whole > 0 { return Finding(verdict: .whole, detail: detail) }
        return Finding(verdict: .unknown, detail: detail.isEmpty ? "no record of the text recognizer" : detail)
    }

    /// Removes a record, so that the system prepares the models again. Only ever a folder of that name.
    /// - Returns: whether it is gone.
    @discardableResult
    public static func remove(_ folder: URL) -> Bool {
        guard folder.lastPathComponent == folderName else { return false }
        try? FileManager.default.removeItem(at: folder)
        return !FileManager.default.fileExists(atPath: folder.path)
    }

    /// The forms a record's file names: how often each prepared one ("main_ane_<width>"), and the
    /// widths named by themselves ("main_<width>"). The file holds its names each behind four
    /// bytes with its length, and a name is only taken with its length: what follows "main_ane_256"
    /// may be any byte.
    static func names(in data: Data) -> (prepared: [Int: Int], plain: Set<Int>) {
        var prepared: [Int: Int] = [:], plain = Set<Int>()
        let start = Array("main_".utf8), ane = Array("ane_".utf8)
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let count = bytes.count
            var i = 4
            while i + start.count <= count {
                defer { i += 1 }
                guard bytes[i] == start[0], (0..<start.count).allSatisfy({ bytes[i + $0] == start[$0] }) else { continue }
                let length = Int(bytes[i - 4]) | Int(bytes[i - 3]) << 8 | Int(bytes[i - 2]) << 16 | Int(bytes[i - 1]) << 24
                guard length > start.count, length <= 32, i + length <= count else { continue }
                var j = i + start.count
                let end = i + length
                let isPrepared = j + ane.count < end && (0..<ane.count).allSatisfy { bytes[j + $0] == ane[$0] }
                if isPrepared { j += ane.count }
                var width = 0
                var digits = true
                while j < end {
                    guard (48...57).contains(bytes[j]) else { digits = false; break }
                    width = width * 10 + Int(bytes[j] - 48)
                    j += 1
                }
                guard digits else { continue }
                if isPrepared { prepared[width, default: 0] += 1 } else { plain.insert(width) }
            }
        }
        return (prepared, plain)
    }

    /// The model a record's file is of, by the file it was prepared from ("cr_tr_model_latincyrillic_v3_e5"). Empty when it is not named.
    static func source(in data: Data) -> String {
        guard let mark = data.range(of: Data(".mlmodelc".utf8)) else { return "" }
        var from = mark.lowerBound
        while from > data.startIndex, data[from - 1] != UInt8(ascii: "/"), data[from - 1] >= 0x20, data[from - 1] < 0x7f, mark.lowerBound - from < 80 { from -= 1 }
        return String(decoding: data[from..<mark.lowerBound], as: UTF8.self)
    }

    // MARK: Reading for it

    /// A picture of print of our own with a line in it that one form of the model has to read, and
    /// where a word of that line is: a recognizer whose record lacks the form reads other lines of
    /// the picture and not that one.
    public struct Probe: @unchecked Sendable {
        public let image: CGImage
        /// The picture's size in points: `point` is in these, from the top left.
        public let size: CGSize
        public let point: CGPoint
        public let word: String
        /// The form the line is read with (2560, 1280).
        public let form: Int
    }

    /// What reading a probe came to.
    public enum Reading: String, Sendable, Equatable {
        /// The line was read.
        case word
        /// Not that line, and other lines of the picture were: what a broken record does.
        case othersOnly
        /// Nothing at all, or no answer: nothing is known.
        case nothing
    }

    /// Broken when both pictures of one form show it; whole when no picture does; unknown in
    /// between, and when a picture was not read at all.
    public static func verdict(of readings: [(form: Int, reading: Reading)]) -> Verdict {
        guard !readings.isEmpty, !readings.contains(where: { $0.reading == .nothing }) else { return .unknown }
        if readings.allSatisfy({ $0.reading == .word }) { return .whole }
        let forms = Set(readings.map(\.form))
        return forms.contains { form in readings.filter { $0.form == form }.allSatisfy { $0.reading == .othersOnly } } ? .broken : .unknown
    }

    /// Four pictures, two for each of the names the system was seen to write short. Each was read
    /// in full by programs with a whole record (seven programs, three times each, for the first
    /// two; two programs for the others) and lost its long lines — never its short ones — with a
    /// record in which that name was short, and only with that one.
    ///   2560: a column of 13 pt print at full resolution (what the sentence is read from), and 17 pt print at half (the larger look);
    ///   1280: narrower columns of 15 pt print.
    public static func probes() -> [Probe] {
        let long = [
            "The committee could not agree on a budget, so the vote was put off until the following week. By then the two sides were growing further apart, and neither was willing to",
            "give up what it had asked for at the start of the year. Nobody in the room expected the chairman to change his mind, yet that is exactly what happened on the morning of the",
            "second meeting.",
        ]
        let longFrench = [
            "Quand elle est arrivée à la gare, le train était déjà parti ; il ne lui restait plus qu'à attendre le suivant, c'est-à-dire celui de dix-huit heures. Elle s'est assise près",
            "de la fenêtre, a ouvert son carnet et s'est mise à écrire ce qu'elle avait vu pendant la journée : les rues encore mouillées, les enfants qui couraient vers l'école, le",
            "vieux libraire qui rangeait ses livres devant sa boutique, et cette lumière grise qui annonçait la pluie.",
        ]
        let wide = [
            "The committee could not agree on a budget, so the vote was put off until the following week. By then the two sides were growing further apart, and neither was willing to give up what it had",
            "asked for at the start of the year. Nobody in the room expected the chairman to change his mind, yet that is exactly what happened on the morning of the second meeting.",
        ]
        let wideFrench = [
            "Quand elle est arrivée à la gare, le train était déjà parti ; il ne lui restait plus qu'à attendre le suivant, c'est-à-dire celui de dix-huit heures. Elle s'est assise près de la fenêtre, a",
            "ouvert son carnet et s'est mise à écrire ce qu'elle avait vu pendant la journée : les rues encore mouillées, les enfants qui couraient vers l'école, le vieux libraire qui rangeait ses livres",
            "devant sa boutique, et cette lumière grise qui annonçait la pluie.",
        ]
        let column = [
            "The committee could not agree on a budget, so the vote was put off until the following week.",
            "By then the two sides were growing further apart, and neither was willing to give up what it",
            "had asked for at the start of the year. Nobody in the room expected the chairman to change",
            "his mind, yet that is exactly what happened on the morning of the second meeting.",
        ]
        let columnFrench = [
            "Quand elle est arrivée à la gare, le train était déjà parti ; il ne lui restait plus qu'à",
            "attendre le suivant, c'est-à-dire celui de dix-huit heures. Elle s'est assise près de la",
            "fenêtre, a ouvert son carnet et s'est mise à écrire ce qu'elle avait vu pendant la journée :",
            "les rues encore mouillées, les enfants qui couraient vers l'école, le vieux libraire qui",
            "rangeait ses livres devant sa boutique, et cette lumière grise qui annonçait la pluie.",
        ]
        let narrow = [
            "The committee could not agree on a budget, so the vote was put off until the",
            "following week. By then the two sides were growing further apart, and neither",
            "was willing to give up what it had asked for at the start of the year. Nobody in",
            "the room expected the chairman to change his mind, yet that is exactly what",
            "happened on the morning of the second meeting.",
        ]
        let narrowFrench = [
            "Quand elle est arrivée à la gare, le train était déjà parti ; il ne lui restait",
            "plus qu'à attendre le suivant, c'est-à-dire celui de dix-huit heures. Elle s'est",
            "assise près de la fenêtre, a ouvert son carnet et s'est mise à écrire ce qu'elle",
            "avait vu pendant la journée : les rues encore mouillées, les enfants qui",
            "couraient vers l'école, le vieux libraire qui rangeait ses livres devant sa",
            "boutique, et cette lumière grise qui annonçait la pluie.",
        ]
        return [
            probe(form: 2560, font: "Helvetica Neue", size: 13, paper: CGSize(width: 1200, height: 420), detail: 1, paragraphs: [long, longFrench], line: 1, word: "chairman"),
            probe(form: 2560, font: "Georgia", size: 17, paper: CGSize(width: 1728, height: 420), detail: 0.5, paragraphs: [wide, wideFrench], line: 1, word: "chairman"),
            probe(form: 1280, font: "Georgia", size: 15, paper: CGSize(width: 780, height: 312), detail: 1, paragraphs: [column, columnFrench], line: 1, word: "neither"),
            probe(form: 1280, font: "Helvetica Neue", size: 15, paper: CGSize(width: 680, height: 312), detail: 1, paragraphs: [narrow, narrowFrench], line: 2, word: "asked"),
        ].compactMap { $0 }
    }

    /// Paragraphs drawn as on a screen of two pixels to the point, the picture then made smaller by `detail`
    /// (as the app makes a part of the screen's picture smaller), and where `word` of that line of the first paragraph is.
    static func probe(form: Int, font name: String, size: CGFloat, paper: CGSize, detail: CGFloat, paragraphs: [[String]], line asked: Int, word: String) -> Probe? {
        let scale: CGFloat = 2, left: CGFloat = 40, pitch = (size * 1.6).rounded()
        guard let full = CGContext(data: nil, width: Int(paper.width * scale), height: Int(paper.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        full.scaleBy(x: scale, y: scale)
        full.setFillColor(CGColor(gray: 1, alpha: 1))
        full.fill(CGRect(origin: .zero, size: paper))
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(name as CFString, size, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.1, alpha: 1),
        ]
        func line(_ text: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes)) }
        var baseline = pitch + 8        // from the top
        var point: CGPoint?
        for (p, paragraph) in paragraphs.enumerated() {
            for (l, text) in paragraph.enumerated() {
                full.textPosition = CGPoint(x: left, y: paper.height - baseline)
                CTLineDraw(line(text), full)
                if p == 0, l == asked, let found = text.range(of: word) {
                    let before = CTLineGetTypographicBounds(line(String(text[..<found.lowerBound])), nil, nil, nil)
                    let width = CTLineGetTypographicBounds(line(word), nil, nil, nil)
                    point = CGPoint(x: left + CGFloat(before) + CGFloat(width) / 2, y: baseline - size * 0.3)
                }
                baseline += pitch
            }
            baseline += pitch * 0.5
        }
        guard let point, let drawn = full.makeImage() else { return nil }
        guard detail != 1 else { return Probe(image: drawn, size: paper, point: point, word: word, form: form) }
        let (w, h) = (Int((paper.width * scale * detail).rounded()), Int((paper.height * scale * detail).rounded()))
        guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        small.interpolationQuality = .high
        small.draw(drawn, in: CGRect(x: 0, y: 0, width: w, height: h))
        return small.makeImage().map { Probe(image: $0, size: paper, point: point, word: word, form: form) }
    }

    /// A probe read in this process (tools; the app's are read by its helper: `RecognitionHelper.readProbes`).
    public static func read(_ probe: Probe, languages: [String] = ["fr-FR", "en-US"]) -> Reading {
        let read = OCRCapture.reading(in: probe.image, covering: CGRect(origin: .zero, size: probe.size), at: probe.point, languages: languages)
        if read.word != nil { return .word }        // whatever was made of it: the line was read
        return (read.lines?.isEmpty ?? true) ? .nothing : .othersOnly
    }
}
