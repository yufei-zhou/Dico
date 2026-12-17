import AppKit
import NaturalLanguage
import os
import ScreenCaptureKit
import Vision
import MotCore

/// Fallback for text Accessibility can't read (PDF pages, images, remote desktops, games):
/// captures a strip of the screen around the point and runs Vision text recognition on it.
public final class OCRCapture: @unchecked Sendable {
    public init() {}

    public static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Vision language codes for the languages words are looked up in, in the order given ("fr" → "fr-FR").
    /// Alphabetic scripts only: with Chinese, Japanese or Korean in the list Vision reads Latin text with
    /// another model, which loses accents and letters ("peut-etre", "a travers", "renaez-vous").
    public static func recognitionLanguages(for languages: [String]) -> [String] {
        let map = ["fr": "fr-FR", "en": "en-US", "de": "de-DE", "es": "es-ES", "it": "it-IT", "pt": "pt-BR", "nl": "nl-NL", "ru": "ru-RU"]
        var out: [String] = []
        for language in languages { if let code = map[language], !out.contains(code) { out.append(code) } }
        for d in ["fr-FR", "en-US"] where !out.contains(d) { out.append(d) }
        return out
    }

    /// The languages of a list of dictionaries, each once, in the dictionaries' order (the first one leads the recognition).
    public static func languages(of dictionaries: [MotDictionary]) -> [String] {
        var out: [String] = []
        for language in dictionaries.flatMap(\.languages) where !out.contains(language) { out.append(language) }
        return out
    }

    /// The two looks a key press takes: a strip of a few lines around the pointer at full resolution,
    /// then a larger area at half resolution, for print too large for the strip.
    ///
    /// The strip is no wider than it has to be for the word and the words next to it: the wider
    /// the picture, the less surely small print is read in it. (Of 918 words on three pages, a
    /// strip of 900 pt gave 895 as the page has them, one of 1200 pt 892, one of 1600 pt 882 —
    /// "landue" for "langue", "francaise" for "française". How tall it is made no difference.)
    /// The lines of the paragraph start and end farther out and go on farther up and down: they
    /// are read apart from the word, from more of the same picture, when they are asked for
    /// (`fuller`).
    ///
    /// `tallest`: the lines a look is trusted with, by the height of their boxes. A line at most
    /// half as tall as the picture lies wholly in it wherever the pointer is on the line; a taller
    /// one may not, and what shows of it reads as other words ("Grana" for "Grande" with the d's
    /// stem cut). The strip leaves those to the larger picture. The larger picture has nothing
    /// to leave them to, and the box of a line comes out up to a sixth taller than the line
    /// (214 pt for print that is 186 pt tall): it is given that much more, so that print that
    /// does fit is not turned away for its box.
    public static let looks: [(size: CGSize, detail: CGFloat, tallest: CGFloat)] = [
        (CGSize(width: 900, height: 130), 1, 65), (CGSize(width: 1600, height: 420), 0.5, 252),
    ]

    /// What a key press takes a picture of, at full resolution: both looks come out of this one
    /// picture, and so do the lines around the word when they are asked for — all as the screen
    /// was at that moment (a film goes on, and its subtitle with it).
    public static let pictureSize = CGSize(width: 1600, height: 420)

    /// The picture is as wide as the screen, up to this many points: a film's subtitles in large
    /// print run nearly from side to side, and a line that a side of the picture cuts through
    /// loses its end, and the line after it. (Small print is not read from all of it: see `looks`.)
    public static let widestPicture: CGFloat = 2600

    /// The part of the screen a key press takes a picture of.
    public static func pictureRegion(around point: CGPoint, in bounds: CGRect) -> CGRect {
        captureRegion(around: point, size: CGSize(width: min(max(pictureSize.width, bounds.width), widestPicture), height: pictureSize.height), in: bounds)
    }

    /// The part of that picture a look reads: its own size around the pointer — the larger look, all the picture's width.
    public static func lookRegion(_ size: CGSize, around point: CGPoint, in bounds: CGRect) -> CGRect {
        guard size.width >= pictureSize.width else { return captureRegion(around: point, size: size, in: bounds) }
        return captureRegion(around: point, size: CGSize(width: pictureRegion(around: point, in: bounds).width, height: size.height), in: bounds)
    }

    /// How much of that picture the lines around a word are read from (`sentencePicture`): as
    /// wide as a column of text gets, and not so wide that it is read worse.
    public static let sentenceSize = CGSize(width: 1200, height: 420)

    /// Print whose lines are this many pixels tall is read surely. The lines around a word in
    /// larger print are read at less than full resolution — down to half — and from as much
    /// more of the picture's width: large print has long lines, and is as often centred as not
    /// (a film's subtitles), so that where one line starts says little about the next.
    static let sentencePrint: CGFloat = 36

    /// The shapes of picture the recognizer gets to read: the looks, and the lines around a word.
    static var shapes: [(size: CGSize, detail: CGFloat)] { looks.map { ($0.size, $0.detail) } + [(sentenceSize, 1)] }

    /// Whole lines are looked for in this many points around the pointer (`wholeLineRows`): what
    /// stands farther to the side is another column more often than not, with lines of its own.
    static let lineColumns: CGFloat = 900

    /// How many lines of a column are put together to either side of the word's line, at most.
    static let contextLines = 8

    /// The recognizer loads as it is used: its models at the first recognition, a language model
    /// the first time a picture's text is in that language, and more for a picture of another
    /// size — a few tenths of a second each, which the first key presses would otherwise pay.
    /// So at launch, in the background, what a key press does is done once on pictures of our own:
    /// each shape of picture, each language. (This one is for a process that reads by itself; the app's
    /// helper process is warmed by `RecognitionHelper.warm`.)
    /// - Parameter scale: pixels to the point on the screen.
    public static func prewarm(languages: [String], scale: CGFloat = 2) {
        let recognized = recognitionLanguages(for: languages)
        recognition.async {     // where a key press's recognitions run, and with their priority
            for look in shapes {
                for lines in samples {
                    guard !isWedged, let image = picture(of: lines, size: look.size, scale: scale * look.detail) else { return }
                    _ = recognize(image, languages: recognized, limit: 20)     // models may be loading for the first time
                }
            }
        }
    }

    /// As many lines as a strip holds, of French, of English — and two in Cyrillic: the recognizer
    /// was seen to fetch its Russian data at the first real picture, whatever was in it.
    static let samples = [
        ["Les enfants jouaient dans le jardin.", "Elle se souvient de son enfance au bord de la mer.", "Il faut tenir compte des circonstances.",
         "Nous avons rendez-vous aujourd'hui, vers midi.", "Les chevaux couraient à travers les champs.", "Qu'est-ce que vous en pensez ?"],
        ["The children were playing in the garden.", "She looked forward to meeting her old friends.", "They carried out the experiment yesterday.",
         "He could not figure out why the engine had stopped.", "The committee gave up the plan in spite of support.", "What do you think about it?"],
        ["Дети играют в саду.", "Она вспоминает своё детство."],
    ]

    /// Lines of text in the middle of a white picture, as they look on a screen with `scale` pixels to the point.
    static func picture(of lines: [String], size: CGSize, scale: CGFloat) -> CGImage? {
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateUIFontForLanguage(.system, 13, nil) as Any,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        let pitch: CGFloat = 20
        let first = size.height / 2 + pitch * CGFloat(lines.count - 1) / 2 - 4      // baselines, from the bottom
        for (i, text) in lines.enumerated() {
            context.textPosition = CGPoint(x: size.width / 2 - 220, y: first - CGFloat(i) * pitch)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes)), context)
        }
        return context.makeImage()
    }

    /// `point` uses global screen coordinates with a top-left origin. Nil when no word is there —
    /// or when there is no answer after `patience` seconds: a ScreenCaptureKit call can wait as
    /// long as the system's own question about screen access stays unanswered, and a key press
    /// must not wait with it (the next one would never be looked at).
    /// - Parameter onlyWindow: tests read one window by itself (whatever covers it on screen is not captured).
    public func capture(at point: CGPoint, excludingWindows windowIDs: [CGWindowID] = [],
                        languages: [String] = [], onlyWindow: (pid: pid_t, title: String)? = nil,
                        patience: TimeInterval = 5) async -> CapturedText? {
        await Self.within(patience) {
            await self.read(at: point, excludingWindows: windowIDs, languages: languages, onlyWindow: onlyWindow)
        }
    }

    /// What `work` comes back with, or nil when it has not come back after `seconds` (it is then
    /// left to end by itself, and what it brings is dropped). The clock is not one of Swift's
    /// tasks: it must run out even when every thread they share is held by work that hangs.
    public static func within<T>(_ seconds: TimeInterval, _ work: @escaping () async -> T?) async -> T? {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let answer = FirstAnswer(continuation)
            Task { answer.give(await work()) }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + max(0, seconds)) { answer.give(nil) }
        }
    }

    /// Recognition holds its thread for a tenth of a second, and now and then for good (see
    /// `recognize`): in this process it runs on threads of its own, so that one that hangs does
    /// not take away a thread Swift's tasks share.
    private static let recognition = DispatchQueue(label: "mot.recognition", qos: .userInitiated, attributes: .concurrent)
    static func onItsOwnThread<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            recognition.async { continuation.resume(returning: work()) }
        }
    }

    /// Resumes its continuation with the first value given; later ones are ignored.
    private final class FirstAnswer<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T?, Never>?
        init(_ continuation: CheckedContinuation<T?, Never>) { self.continuation = continuation }
        func give(_ value: T?) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(returning: value)
        }
    }

    private func read(at point: CGPoint, excludingWindows windowIDs: [CGWindowID],
                      languages: [String], onlyWindow: (pid: pid_t, title: String)?) async -> CapturedText? {
        guard RecognitionHelper.shared != nil || !Self.isWedged else { return nil }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { CGDisplayBounds($0.displayID).contains(point) }) else { return nil }
        var displayBounds = CGDisplayBounds(display.displayID)
        var filter = SCContentFilter(display: display,
                                     excludingWindows: content.windows.filter { windowIDs.contains($0.windowID) })
        if let onlyWindow {
            guard let w = content.windows.first(where: { $0.owningApplication?.processID == onlyWindow.pid && ($0.title ?? "").contains(onlyWindow.title) }),
                  w.frame.contains(point) else { return nil }
            filter = SCContentFilter(desktopIndependentWindow: w)
            displayBounds = w.frame       // the capture's coordinate space is the window
        }
        let langs = Self.recognitionLanguages(for: languages)
        // One picture of the screen around the pointer, at full resolution: what is read now and
        // what may be read later (`fuller`) is all as it was at this moment.
        let whole = Self.pictureRegion(around: point, in: displayBounds)
        guard !whole.isEmpty else { return nil }
        let config = SCStreamConfiguration()
        config.sourceRect = whole.offsetBy(dx: -displayBounds.minX, dy: -displayBounds.minY)
        let scale = max(1, CGFloat(filter.pointPixelScale))
        config.width = Int((whole.width * scale).rounded())
        config.height = Int((whole.height * scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        guard var taken = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        if let swap = Self.debugPicture, let other = swap(taken) { taken = other }
        let picture = Picture(image: taken, region: whole)
        forget()
        // A strip of a few lines around the pointer; when nothing is under the pointer there, a
        // larger area at half resolution for print too large for the strip (slide titles, a
        // zoomed page). That second look only counts for lines the strip did not read: what it
        // read was already judged, and at half resolution it is read less surely (a line's box
        // can come out twice its height when something sits right under it).
        var read: Rows?
        for (k, (size, detail, tallest)) in Self.looks.enumerated() {
            var region = Self.lookRegion(size, around: point, in: displayBounds)
            let untrimmed = region
            guard !region.isEmpty, var image = picture.part(region, detail: detail) else { return nil }
            let cut = Self.trim(&image, of: &region, around: point, in: displayBounds)
            var (found, lines) = await Self.look(image, covering: region, at: point, languages: langs, cut: cut, alreadyRead: read, tallest: tallest)
            var mixed = false
            if found == nil, k == 0 {
                // No word under the pointer for the alphabet's recognizer: it may be one in a line of Chinese (`reading`, mixed).
                found = await Self.look(image, covering: region, at: point, languages: langs, cut: cut, alreadyRead: read, tallest: tallest, mixed: true).word
                mixed = found != nil
            }
            if let found {
                if Self.keepsPicture(look: k, found: found, trimmed: untrimmed, to: region) {
                    keep(picture, bounds: displayBounds, point: point, languages: langs, mixed: mixed, for: found)
                }
                return found
            }
            read = Rows(of: region, cut: cut.ends, tallest: tallest, lines: lines)
        }
        return nil
    }

    /// A picture's word at a point: read by the helper process, which can be replaced when the
    /// recognizer does not come back (`RecognitionHelper`); in this process only when there is none.
    private static func read(_ image: CGImage, covering region: CGRect, at point: CGPoint, languages: [String],
                             cut: (ends: (top: Bool, bottom: Bool), sides: (left: Bool, right: Bool)),
                             alreadyRead: Rows? = nil, tallest: CGFloat = .infinity, mixed: Bool = false) async -> CapturedText? {
        await look(image, covering: region, at: point, languages: languages, cut: cut, alreadyRead: alreadyRead, tallest: tallest, mixed: mixed).word
    }

    /// The same, with the lines that were read in the picture (`reading(in:…)`).
    private static func look(_ image: CGImage, covering region: CGRect, at point: CGPoint, languages: [String],
                             cut: (ends: (top: Bool, bottom: Bool), sides: (left: Bool, right: Bool)),
                             alreadyRead: Rows? = nil, tallest: CGFloat = .infinity, mixed: Bool = false) async -> (word: CapturedText?, lines: [CGRect]?) {
        if let helper = RecognitionHelper.shared {
            let answer = await helper.reading(in: image, covering: region, at: point, languages: languages, cut: cut.ends, sides: cut.sides,
                                              alreadyRead: alreadyRead, tallest: tallest, mixed: mixed)
            switch answer.outcome {
            case .word(let c): return (c, answer.lines)
            case .nothing: return (nil, answer.lines)
            case .unavailable: break
            }
        }
        return await onItsOwnThread {
            reading(in: image, covering: region, at: point, languages: languages, cut: cut.ends, sides: cut.sides, alreadyRead: alreadyRead, tallest: tallest,
                    mixed: mixed)
        }
    }

    /// A picture of a part of the screen.
    public struct Picture: @unchecked Sendable {
        public let image: CGImage
        /// The part of the screen it shows, in points.
        public let region: CGRect

        public init(image: CGImage, region: CGRect) { self.image = image; self.region = region }

        /// A part of it as a picture of its own, with `detail` of its resolution.
        public func part(_ part: CGRect, detail: CGFloat = 1) -> CGImage? {
            let perPoint = CGFloat(image.width) / region.width
            let pixels = CGRect(x: ((part.minX - region.minX) * perPoint).rounded(), y: ((part.minY - region.minY) * perPoint).rounded(),
                                width: (part.width * perPoint).rounded(), height: (part.height * perPoint).rounded())
            guard pixels.width >= 2, pixels.height >= 2, let crop = image.cropping(to: pixels) else { return nil }
            guard detail != 1 else { return crop }
            let w = Int((pixels.width * detail).rounded()), h = Int((pixels.height * detail).rounded())
            guard w >= 2, h >= 2,
                  let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            return context.makeImage()
        }
    }

    // MARK: The lines around the word

    /// The last key press's picture, and the word read in it.
    private struct Kept {
        var picture: Picture, bounds: CGRect, point: CGPoint, languages: [String]
        /// The word was read in a line of Chinese (`reading`, mixed): so are the lines around it.
        var mixed = false
        var captured: CapturedText
        var stamp: UInt64
        var reading: Task<(CapturedText?, FullerOutcome), Never>?
    }
    /// What became of a reading of the lines around a word (`fullerReading`): read; nothing kept for that word (not the
    /// last one read, or its picture let go of); no part of the picture to read them from; the system read nothing there,
    /// or another word at the pointer; what it read could not be put together with the word's line; or not back within
    /// the patience given — the reading goes on, and asking again waits for the same one. (Told apart for the review of
    /// 9dcfabb, F13: a wide column's reading missing now and then was the system, the layout or the time.)
    public enum FullerOutcome: Equatable, Sendable { case read, notKept, noPart, unread, notMerged, late }
    private let kept = OSAllocatedUnfairLock<Kept?>(uncheckedState: nil)
    private static let stamps = OSAllocatedUnfairLock(initialState: UInt64(0))
    /// How long a key press's picture is kept, in seconds (it is a piece of the screen: not for longer than it may be needed).
    static let keeps: TimeInterval = 120

    func keep(_ picture: Picture, bounds: CGRect, point: CGPoint, languages: [String], mixed: Bool = false, for captured: CapturedText) {
        let stamp = Self.stamps.withLock { s -> UInt64 in s += 1; return s }
        kept.withLockUnchecked { $0 = Kept(picture: picture, bounds: bounds, point: point, languages: languages, mixed: mixed, captured: captured, stamp: stamp) }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.keeps) { [weak self] in
            self?.kept.withLockUnchecked { if $0?.stamp == stamp { $0 = nil } }
        }
    }

    /// Lets go of the last key press's picture.
    public func forget() {
        kept.withLockUnchecked { $0 = nil }
    }

    /// A word that the last key press read off the screen, with the lines around it read again
    /// from more of the picture taken then: its line from end to end, and the lines over and
    /// under it — where the strip the word was read in shows a few lines' middle. The word
    /// itself stays as it was read.
    ///
    /// Where that part is not all of the picture's width and the word's line runs out of it —
    /// a column wider than the part: a page from side to side of a large window — the lines are
    /// read a third time, from all of the width at less detail (`wideLook`).
    ///
    /// Nil when it is not the last word read, its picture has been let go of, or the second
    /// reading has another word at the pointer: what was read with the word is then all there is.
    /// (The lines are read once, whoever asks and how often.)
    public func fuller(for captured: CapturedText, patience: TimeInterval = 2) async -> CapturedText? {
        await fullerReading(for: captured, patience: patience).text
    }

    /// `fuller`, and what became of it (`FullerOutcome`).
    public func fullerReading(for captured: CapturedText, patience: TimeInterval = 2) async -> (text: CapturedText?, outcome: FullerOutcome) {
        let reading = kept.withLockUnchecked { kept -> Task<(CapturedText?, FullerOutcome), Never>? in
            // (The same word in the same text: the pointer may have moved on it since.)
            guard var k = kept, k.captured.text == captured.text, k.captured.source == captured.source,
                  let word = k.captured.word, word.range == captured.word?.range else { return nil }
            if let reading = k.reading { return reading }
            let (picture, bounds, point, languages, first, mixed) = (k.picture, k.bounds, k.point, k.languages, k.captured, k.mixed)
            let reading = Task.detached(priority: .userInitiated) { () -> (CapturedText?, FullerOutcome) in
                guard let part = Self.sentencePicture(for: first, at: point, in: picture, bounds: bounds) else { return (nil, .noPart) }
                guard let wider = await Self.read(part.image, covering: part.region, at: point, languages: languages, cut: part.cut, mixed: mixed)
                else { return (nil, .unread) }
                guard let merged = Self.merged(first, with: wider) else { return (nil, .notMerged) }
                // (A column wider than that part: once more, from side to side.)
                guard let all = Self.widerPicture(after: merged, at: point, in: picture, bounds: bounds, part: part.region),
                      let widest = await Self.read(all.image, covering: all.region, at: point, languages: languages, cut: all.cut, mixed: mixed)
                else { return (merged, .read) }
                return (Self.whole(merged, or: Self.merged(first, with: widest)), .read)
            }
            k.reading = reading
            kept = k
            return reading
        }
        guard let reading else { return (nil, .notKept) }
        guard let answer = await Self.within(patience, { await reading.value }) else { return (nil, .late) }
        return answer
    }

    /// The part of a key press's picture the lines around a word are read from, and with how
    /// much of its resolution: `sentenceSize` of it for ordinary print, more of its width at
    /// less detail for larger print (`sentencePrint`), all of its width from print of about 26 pt
    /// on a screen with two pixels to the point.
    ///
    /// A part narrower than the picture is placed by the word's line as the strip showed it.
    /// Print starts from a margin on the left: where this line starts the lines around it start
    /// too, so the part begins a little to the left of that (a paragraph's first line may start
    /// farther in than the rest; and farther than a line may be from a side without counting as
    /// cut by it, which goes by the size of its print — see `around`). A line that comes in from
    /// beyond the strip's left side starts somewhere out there: the part then reaches as far
    /// left as it can from where the line ends — and when that is out of sight too, it lies
    /// evenly around the pointer.
    ///
    /// Larger print whose line the strip showed from end to end may be centred — the next line
    /// of a subtitle starts farther left when it is the longer one — so the part lies evenly
    /// around the line: but no farther left than leaves it the strip's width from where the
    /// line starts, for lines that start where this one does and are longer (a headline's).
    /// Not where the strip showed a line over or under it that begins where it begins
    /// (`CapturedText.Line.column`): those are lines of a column, and the part begins a little
    /// to the left of them as it does for ordinary print — laid around a paragraph's short
    /// last line it would cut the longer lines over it off on the right.
    /// - Parameter pixels: pixels to the point in the picture.
    public static func sentenceLook(for line: CapturedText.Line, at point: CGPoint, in whole: CGRect, pixels: CGFloat) -> (region: CGRect, detail: CGFloat) {
        let detail = line.height > 0 ? min(1, max(0.5, sentencePrint / (line.height * max(pixels, 0.5)))) : 1
        let width = min((sentenceSize.width / detail).rounded(), whole.width), margin = max(40, 1.3 * line.height)
        var left = point.x - width / 2
        if !line.cutLeft {
            var before = margin
            if !line.cutRight, detail < 1, !line.column { before = max(margin, min((width - (line.maxX - line.minX)) / 2, width - looks[0].size.width)) }
            left = line.minX - before
        } else if !line.cutRight {
            left = line.maxX + margin - width
        }
        left = min(max(left.rounded(.down), whole.minX), whole.maxX - width)
        // (Even sides: whole pixels at less than full resolution too.)
        let even = width - width.truncatingRemainder(dividingBy: 2)
        return (CGRect(x: left, y: whole.minY, width: even, height: min(sentenceSize.height, whole.height)), detail)
    }

    /// How much stays over and under the pointer when the lines around a word are read, in heights
    /// of its line: the pointer may be at the line's edge, and two more lines take about 2.3 of them.
    static let linesKept: CGFloat = 3

    /// Whether a key press's picture is kept for reading the lines around its word again (`fuller`).
    /// Of a word found in the strip, always: the strip shows a few lines' middle. Large print was
    /// read from the whole picture already — but where that look left out more at its top or its
    /// bottom than a line cut short, more than the word's own line is tall, a whole line may have
    /// gone with it (`wholeLineRows`: a film's subtitle).
    /// - Parameters:
    ///   - look: which of `looks` found the word.
    ///   - before, region: what the look read, before and after `trim`.
    public static func keepsPicture(look: Int, found: CapturedText, trimmed before: CGRect, to region: CGRect) -> Bool {
        guard let line = found.line else { return false }
        if look == 0 { return true }
        let most = 1.15 * line.height
        return line.height > 0 && (region.minY - before.minY > most || before.maxY - region.maxY > most)
    }

    /// The picture from side to side, for a column whose lines run out of the part `sentenceLook`
    /// gives: as tall as that part and at its detail. (Less detail would save no time — a reading
    /// takes as long as there is text to read — and neither would less height, which makes a
    /// picture so much wider than tall that it is read badly, or not at all.)
    public static func wideLook(for line: CapturedText.Line, at point: CGPoint, in whole: CGRect, pixels: CGFloat) -> (region: CGRect, detail: CGFloat) {
        let part = sentenceLook(for: line, at: point, in: whole, pixels: pixels)
        let even = whole.width - whole.width.truncatingRemainder(dividingBy: 2)
        return (CGRect(x: whole.minX, y: part.region.minY, width: even, height: part.region.height), part.detail)
    }

    /// The picture from side to side, where the lines around a word were read from a part of it
    /// and the word's line runs out of that part — or the lines over or under it do, where they
    /// stopped (`CapturedText.Line.cutAround`: a paragraph's longer lines, B09). Nil where the lines
    /// were read whole, or the part was all of the width already.
    public static func widerPicture(after read: CapturedText, at point: CGPoint, in picture: Picture, bounds: CGRect, part: CGRect)
        -> (image: CGImage, region: CGRect, cut: (ends: (top: Bool, bottom: Bool), sides: (left: Bool, right: Bool)))? {
        guard let line = read.line, line.cutLeft || line.cutRight || line.cutAround,
              let all = sentencePicture(for: read, at: point, in: picture, bounds: bounds, wide: true), all.region.width > part.width + 1 else { return nil }
        return all
    }

    /// Of two readings of the lines around a word, the one whose line is cut off at fewer sides — its lines stopping
    /// at a cut side counted as one (`CapturedText.Line.cutAround`) — (the first, where they are even).
    public static func whole(_ first: CapturedText, or second: CapturedText?) -> CapturedText {
        func cuts(_ c: CapturedText) -> Int { (c.line?.cutLeft == true ? 1 : 0) + (c.line?.cutRight == true ? 1 : 0) + (c.line?.cutAround == true ? 1 : 0) }
        guard let second, cuts(second) < cuts(first) else { return first }
        return second
    }

    /// That part of the picture at full resolution (ordinary print).
    public static func sentenceRegion(for line: CapturedText.Line, at point: CGPoint, in whole: CGRect) -> CGRect {
        var plain = line
        plain.height = min(line.height, 16)
        return sentenceLook(for: plain, at: point, in: whole, pixels: 2).region
    }

    /// That part as a picture, ready to be read (`trim`).
    /// - Parameter wide: the picture from side to side (`wideLook`).
    public static func sentencePicture(for captured: CapturedText, at point: CGPoint, in picture: Picture, bounds: CGRect, wide: Bool = false)
        -> (image: CGImage, region: CGRect, cut: (ends: (top: Bool, bottom: Bool), sides: (left: Bool, right: Bool)))? {
        guard let line = captured.line, picture.region.width > 0 else { return nil }
        let pixels = CGFloat(picture.image.width) / picture.region.width
        let look = wide ? wideLook(for: line, at: point, in: picture.region, pixels: pixels) : sentenceLook(for: line, at: point, in: picture.region, pixels: pixels)
        var region = look.region
        guard !region.isEmpty, var image = picture.part(region, detail: look.detail) else { return nil }
        // (Whole lines of the word's column: what stands beside it has lines of its own. And the
        // two lines over and under the word's stay, whatever the ends run through.)
        let cut = trim(&image, of: &region, around: point, in: bounds, columns: min(line.minX, point.x - 20)...max(line.maxX, point.x + 20),
                       keep: linesKept * line.height)
        return (image, region, cut)
    }

    /// A word as it was first read, with the lines around it as a second reading has them — when
    /// that reading has the same word at the pointer (but for an accent or a capital, where one of
    /// the two slipped: the word stays as it was first read, which is what was looked up).
    public static func merged(_ first: CapturedText, with wider: CapturedText) -> CapturedText? {
        guard let word = first.word, let again = wider.word else { return nil }
        var text = wider.text
        if again.text != word.text {
            func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
            guard plain(again.text) == plain(word.text) else { return nil }
            text = (text as NSString).replacingCharacters(in: again.range, with: word.text)
        }
        let within = min(max(0, first.offset - word.range.location), max(0, word.range.length - 1))
        var merged = CapturedText(text: text, offset: again.range.location + within, wordRect: first.wordRect, source: first.source, bundleID: first.bundleID)
        merged.line = wider.line
        return merged
    }

    /// The part of the screen to take a picture of: `size` around the point, inside `bounds`, on
    /// whole points and with even sides. A rectangle with fractions is widened to whole points by
    /// the system, and the picture then scaled to fit the size asked for: everything in it sits up
    /// to 0.8 % nearer its top-left corner than computed, 3 pt at the middle of a 900-pt strip —
    /// enough to take the next word for the one pointed at.
    ///
    /// Where it would reach past a side of `bounds` it is moved inside, so that as much of the
    /// lines as it can hold is in it; past the top or the bottom it is cut (the pointer stays in
    /// the middle: how tall a line may be is judged by that).
    public static func captureRegion(around point: CGPoint, size: CGSize, in bounds: CGRect) -> CGRect {
        let inside = CGRect(x: bounds.minX.rounded(.up), y: bounds.minY.rounded(.up), width: 0, height: 0)
            .union(CGRect(x: bounds.maxX.rounded(.down), y: bounds.maxY.rounded(.down), width: 0, height: 0))
        guard point.x >= bounds.minX - 1, point.x <= bounds.maxX + 1 else { return .null }
        let width = min(size.width.rounded(.up), inside.width)
        let left = min(max((point.x - size.width / 2).rounded(.down), inside.minX), inside.maxX - width)
        let whole = CGRect(x: left, y: (point.y - size.height / 2).rounded(.down), width: width, height: size.height.rounded(.up))
            .intersection(inside)
        guard !whole.isEmpty, whole.width >= 2, whole.height >= 2 else { return .null }
        // Even sides: whole pixels at half resolution too.
        return CGRect(x: whole.minX, y: whole.minY, width: whole.width - whole.width.truncatingRemainder(dividingBy: 2),
                      height: whole.height - whole.height.truncatingRemainder(dividingBy: 2))
    }

    /// Leaves out of a picture what its top or bottom runs through, and tells which of its edges
    /// may run through text. Where the top or bottom runs through a line, that line reads as
    /// nonsense, and can make Vision read the lines next to it upside down: everything up to the
    /// first empty row goes (not at the screen's own edge, where nothing was cut). The rows are
    /// judged by the columns around the pointer (`lineColumns`) — or by `columns` (x on screen),
    /// where it is known how far the lines in question go: beside them there may be other
    /// columns, whose lines lie between these, and then no row is empty all the way across.
    /// A side is cut wherever it is not the screen's own edge: a line that reaches it may go on beyond it.
    /// - Parameter keep: this many points over and under the pointer stay, whatever an end runs through (see `wholeLineRows`).
    public static func trim(_ image: inout CGImage, of region: inout CGRect, around point: CGPoint, in bounds: CGRect,
                            columns span: ClosedRange<CGFloat>? = nil, keep: CGFloat = 0)
        -> (ends: (top: Bool, bottom: Bool), sides: (left: Bool, right: Bool)) {
        let perPoint = CGFloat(image.height) / region.height
        let from = ((span?.lowerBound ?? point.x - lineColumns / 2) - region.minX) * perPoint
        let to = ((span?.upperBound ?? point.x + lineColumns / 2) - region.minX) * perPoint
        let columns = Int(max(0, from))..<max(Int(max(0, from)), Int(min(CGFloat(image.width), to)))
        let kept = wholeLineRows(in: image, around: Int((point.y - region.minY) * perPoint),
                                 top: region.minY > bounds.minY + 1, bottom: region.maxY < bounds.maxY - 1, columns: columns,
                                 keep: Int((max(0, keep) * perPoint).rounded()))
        if kept.rows.count < image.height, let part = image.cropping(to: CGRect(x: 0, y: kept.rows.lowerBound, width: image.width, height: kept.rows.count)) {
            image = part
            region = CGRect(x: region.minX, y: region.minY + CGFloat(kept.rows.lowerBound) / perPoint, width: region.width, height: CGFloat(kept.rows.count) / perPoint)
        }
        return ((kept.cutTop, kept.cutBottom), (region.minX > bounds.minX + 1, region.maxX < bounds.maxX - 1))
    }

    /// The rows of a picture that hold whole lines around `row`. An end that runs through something
    /// (the lower half of a line, a figure) loses everything up to the first empty row; when there
    /// is none before `row`, the end stays where it is and is reported as cut.
    ///
    /// A row is empty when next to nothing changes along it. What changes at the same place in most
    /// rows (a rule between columns, the edge of a sidebar, a scroll bar) is not text and does not count.
    ///
    /// On a page the first empty row from an end is the one under the line that end runs through.
    /// Over a picture it need not be: a film has something in every row, and the first empty one
    /// may be between the two lines of its subtitle (the dark box a player draws behind them, or a
    /// calm patch of the picture) — everything up to it is the film and the other line. So where it
    /// is known how tall the lines are, the rows next to `row` are kept (`keep`): an end has
    /// nothing to be trimmed to but an empty row farther out.
    /// - Parameters:
    ///   - top, bottom: false for an end nothing was cut at (the screen's own edge): it is left alone.
    ///   - columns: the part of each row that is looked at (all of it when nil).
    ///   - keep: this many rows over and under `row` stay in any case.
    public static func wholeLineRows(in image: CGImage, around row: Int, top: Bool = true, bottom: Bool = true, columns: Range<Int>? = nil,
                                     keep: Int = 0)
        -> (rows: Range<Int>, cutTop: Bool, cutBottom: Bool) {
        let w = image.width, h = image.height
        let span = (columns ?? 0..<w).clamped(to: 0..<w)
        guard w > 2, h > 2, span.count > 2, top || bottom,
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return (0..<h, top, bottom) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = context.data else { return (0..<h, top, bottom) }
        let pixels = data.bindMemory(to: UInt8.self, capacity: w * h * 4)      // the first row is the picture's top
        // Where a pixel differs from the one to its left.
        var changes = [Bool](repeating: false, count: w * h)
        var perColumn = [Int](repeating: 0, count: w)
        changes.withUnsafeMutableBufferPointer { changes in
            perColumn.withUnsafeMutableBufferPointer { perColumn in
                for y in 0..<h {
                    var p = pixels + (y * w + span.lowerBound) * 4
                    for x in (span.lowerBound + 1)..<span.upperBound {
                        let d = abs(Int(p[4]) - Int(p[0])) + abs(Int(p[5]) - Int(p[1])) + abs(Int(p[6]) - Int(p[2]))
                        if d > 60 { changes[y * w + x] = true; perColumn[x] += 1 }
                        p += 4
                    }
                }
            }
        }
        // A letter's stroke is crossed twice; one stroke alone (a caret, the stem of a lone "l") is not a line of text.
        var ink = [Bool](repeating: false, count: h)
        for y in 0..<h {
            var n = 0
            for x in (span.lowerBound + 1)..<span.upperBound where changes[y * w + x] && perColumn[x] * 5 < h * 3 {
                n += 1
                if n >= 3 { ink[y] = true; break }
            }
        }
        let at = min(max(row, 0), h - 1)
        var first = 0, end = h, cutTop = false, cutBottom = false
        if top, ink[0] {
            if let y = (0..<max(0, at - max(0, keep))).first(where: { !ink[$0] }) { first = y } else { cutTop = true }
        }
        if bottom, ink[h - 1] {
            if let y = (min(h, at + 1 + max(0, keep))..<h).last(where: { !ink[$0] }) { end = y + 1 } else { cutBottom = true }
        }
        return (first..<end, cutTop, cutBottom)
    }

    /// Rows of the screen (top-left-origin y) a picture showed, whether its ends ran through text
    /// there, and the lines that were read in it.
    public struct Rows: Equatable, Sendable {
        public var range: ClosedRange<CGFloat>
        public var cutTop: Bool, cutBottom: Bool
        /// How close to a cut end a line's box comes when the end runs through it.
        public var margin: CGFloat
        /// The tallest line the picture was trusted with (see `word(in:…tallest:)`).
        public var tallest: CGFloat
        /// The lines that were read in it (screen coordinates); nil when that is not known.
        public var lines: [CGRect]?

        public init(of region: CGRect, cut: (top: Bool, bottom: Bool), tallest: CGFloat = .infinity, lines: [CGRect]? = nil) {
            range = region.minY...region.maxY
            cutTop = cut.top; cutBottom = cut.bottom
            margin = OCRCapture.cutMargin * region.height
            self.tallest = tallest
            self.lines = lines
        }

        /// A line with this box was shown whole: it lies in the rows (a box that comes out too
        /// tall still has its middle there), is not too tall to have been judged, and no cut end
        /// runs through it. The same line's box differs by a tenth and more from one picture to
        /// the next: a line near the tallest that was judged may have been turned away there for
        /// its box, so it counts as not shown (it is then looked at once more, not passed over twice).
        public func showedWhole(top: CGFloat, bottom: CGFloat) -> Bool {
            guard range.contains((top + bottom) / 2), bottom - top <= tallest * 0.85 else { return false }
            if cutTop, top < range.lowerBound + margin { return false }
            if cutBottom, bottom > range.upperBound - margin { return false }
            return true
        }

        /// A line with this box was read in the picture: it was shown whole, and one of the lines
        /// read lies where it does (when the lines are not known, shown whole is all there is to
        /// go by). Print can be shown whole and still not be read — the first line of a film's
        /// large subtitle, when the strip's end runs through the second line and nothing can be
        /// trimmed away: what was not read there was not judged either, and is left to the next picture.
        public func read(_ box: CGRect) -> Bool {
            guard showedWhole(top: box.minY, bottom: box.maxY) else { return false }
            guard let lines else { return true }
            return lines.contains { line in
                let shared = min(line.maxY, box.maxY) - max(line.minY, box.minY)
                return shared > 0.3 * min(line.height, box.height) && line.minX < box.maxX && box.minX < line.maxX
            }
        }
    }

    /// Tests: a picture of one window by itself (PNG), or of one area of it (top-left-origin screen
    /// coordinates), to check what a scan read against what the window shows.
    public func snapshot(pid: pid_t, titleContaining title: String, area: CGRect? = nil) async -> (png: Data, frame: CGRect, scale: CGFloat)? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let w = content.windows.first(where: { $0.owningApplication?.processID == pid && ($0.title ?? "").contains(title) }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let region = (area ?? w.frame).intersection(w.frame)
        guard !region.isEmpty else { return nil }
        let scale = max(1, CGFloat(filter.pointPixelScale))
        let config = SCStreamConfiguration()
        config.sourceRect = region.offsetBy(dx: -w.frame.minX, dy: -w.frame.minY)
        config.width = Int(region.width * scale)
        config.height = Int(region.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return nil }
        return (png, region, scale)
    }

    /// How close to a cut edge a line's box has to come to count as cut, as a fraction of the picture's height.
    static let cutMargin: CGFloat = 0.015

    /// The word at `point` in an image of the screen `region` (both in the same top-left-origin
    /// coordinates), with its line and the lines of its column above and below as context (see
    /// `context`): the sentence the word stands in, and an expression broken across two lines.
    /// Separate from the capture so it can be tested on rendered images.
    /// - Parameters:
    ///   - cut: the picture's top or bottom edge runs through the text (lines touching it are left out).
    ///   - sides: the picture's left or right edge is not the screen's own (a line that reaches it may go on beyond).
    ///   - alreadyRead: rows an earlier, sharper picture showed (lines that were read in it are left out: `Rows.read`).
    ///   - tallest: lines whose box is taller than this many points are left out: too large for this picture to be sure of.
    public static func word(in image: CGImage, covering region: CGRect, at point: CGPoint, languages: [String],
                            cut: (top: Bool, bottom: Bool) = (false, false), sides: (left: Bool, right: Bool) = (false, false),
                            alreadyRead: Rows? = nil, tallest: CGFloat = .infinity) -> CapturedText? {
        reading(in: image, covering: region, at: point, languages: languages, cut: cut, sides: sides, alreadyRead: alreadyRead, tallest: tallest).word
    }

    /// Whether a line the recognizer made out counts as read. It marks a line 1, 0.5 or 0.3, and
    /// 0.3 is what it gives print it cannot read: asked for French and English, it makes
    /// "‡ТÆĚ1шìž1†¼•" or "RTEDEZ." of the Chinese line of a subtitle, at 0.3 (twenty of twenty-one
    /// such lines; a word of them was looked up, or GPT asked about it, at one point in eight on
    /// such a line). The mark alone does not tell: the lines of a paragraph read from a picture
    /// made smaller have it too, and read right. So a line of that mark counts only if what was
    /// read is taken for one of the languages asked for by the system's guess at languages — which
    /// takes those letters for Vietnamese, Czech or Romanian, and a line that reads right for
    /// what it is (1.0; a line of program code 0.95 and more). One word alone it cannot tell
    /// ("Oxford", "Menu"): at that mark those are let go — a word in clean print has 0.5 or 1,
    /// subtitles of one word included.
    /// - Parameter languages: as the recognizer was given them ("fr-FR").
    static func counts(_ line: String, sure confidence: Float, languages: [String]) -> Bool {
        guard confidence >= 0.3 else { return false }
        guard confidence < 0.4 else { return true }
        let guess = NLLanguageRecognizer()
        guess.processString(line)
        let asked = Set(languages.map { String($0.prefix(2)) })
        let share = guess.languageHypotheses(withMaximum: 6).reduce(0.0) { $0 + (asked.contains(String($1.key.rawValue.prefix(2))) ? $1.value : 0) }
        return share >= 0.7
    }

    // MARK: A word of an alphabet in a line of Chinese

    /// Two lines of Chinese with words of English in them: what the helper reads ahead of the first such line on the screen.
    static let mixedSample = ["他在信里提到 alma mater，说的就是他的母校。", "这个 dictionary 应用的 lookup 功能是有效的。"]

    static func holdsIdeographs(_ s: String) -> Bool { s.unicodeScalars.contains(where: WordAt.isIdeograph) }

    /// A word in Latin letters (accents, an apostrophe or a hyphen inside it): what is looked up from a line of Chinese.
    static func isLatinWord(_ s: String) -> Bool {
        var letters = 0
        for u in s.unicodeScalars {
            switch u.value {
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0xD6, 0xD8...0xF6, 0xF8...0x24F: letters += 1
            case 0x27, 0x2019, 0x2018, 0x02BC, 0x2D, 0x2010, 0x2011, 0x00AD: break
            default: return false
            }
        }
        return letters > 0
    }

    /// Whether `sharp`, a word as the alphabet's recognizer reads it by itself, is `plain` — the same word as it
    /// came out of a line read as Chinese, where accents are lost and a letter with one may come out as
    /// another ("elegant" for "élégant", "gargon" for "garçon"). Letter for letter: the same, or one with an
    /// accent where the plain reading has its bare letter — or, for one letter in five at most, any other.
    static func respells(_ sharp: String, _ plain: String) -> Bool {
        let a = Array(sharp.precomposedStringWithCanonicalMapping), b = Array(plain.precomposedStringWithCanonicalMapping)
        guard a.count == b.count, !a.isEmpty, a != b else { return false }
        var others = 0
        for (x, y) in zip(a, b) where x != y {
            let bare = String(x).folding(options: .diacriticInsensitive, locale: nil)
            guard bare != String(x), y.isASCII, y.isLetter else { return false }
            if bare != String(y) { others += 1 }
        }
        return others <= max(1, a.count / 5)
    }

    /// The line `text` (read as Chinese) with the words of the alphabet around `token` spelt as the alphabet's
    /// recognizer reads them by themselves: that piece of the picture is read once more, and what it gives is
    /// taken where it is the same words but for their accents (`respells`). As long as the line was, to the unit:
    /// every place in it stays where it is.
    static func respelt(_ text: VNRecognizedText, around token: TextSpan, in image: CGImage, languages: [String]) -> String {
        let string = text.string
        let tokens = WordAt.tokens(in: string)
        guard let k = tokens.firstIndex(where: { $0.range == token.range }) else { return string }
        // The words next to it with nothing but a space between: an expression's ("à travers", "alma mater").
        func joined(_ i: Int, _ j: Int) -> Bool {
            let gap = NSRange(location: NSMaxRange(tokens[i].range), length: tokens[j].range.location - NSMaxRange(tokens[i].range))
            return isLatinWord(tokens[j].text) && isLatinWord(tokens[i].text)
                && (string as NSString).substring(with: gap).allSatisfy { $0 == " " || $0 == "\u{A0}" }
        }
        var first = k, last = k
        while first > 0, k - first < 3, joined(first - 1, first) { first -= 1 }
        while last + 1 < tokens.count, last - k < 3, joined(last, last + 1) { last += 1 }
        let span = NSRange(location: tokens[first].range.location, length: NSMaxRange(tokens[last].range) - tokens[first].range.location)
        guard let range = Range(span, in: string), let box = (try? text.boundingBox(for: range))?.boundingBox else { return string }
        // (Vision: fractions of the picture from its bottom left. A little more than the words' box, which sits tight.)
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let height = box.height * h
        let piece = CGRect(x: box.minX * w, y: (1 - box.maxY) * h, width: box.width * w, height: height)
            .insetBy(dx: -0.2 * height, dy: -0.3 * height).intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        guard piece.width >= 8, piece.height >= 8, let crop = image.cropping(to: piece),
              let read = recognize(crop, languages: languages) else { return string }
        let sharp = read.sorted { $0.boundingBox.minX < $1.boundingBox.minX }.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        let words = WordAt.tokens(in: sharp).map(\.text)
        let plain = tokens[first...last].map { $0 }
        guard words.count >= plain.count else { return string }
        var units = Array(string.utf16)
        for start in 0...(words.count - plain.count) {
            // The same words, each as it was or with its accents: one that differs otherwise, and it is another piece of print.
            let pairs = zip(words[start...], plain)
            guard pairs.allSatisfy({ $0 == $1.text || respells($0, $1.text) }) else { continue }
            for (word, old) in pairs where word != old.text {
                let new = Array(word.precomposedStringWithCanonicalMapping.utf16)
                if new.count == old.range.length { units.replaceSubrange(old.range.location..<NSMaxRange(old.range), with: new) }
            }
            break
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// `word(in:…)`, and with it the lines that were read in the picture (their boxes on the
    /// screen; nil when the picture could not be read at all) — for the `Rows` a later, larger
    /// picture is read with.
    ///
    /// `mixed`: for a word of English or French in a line of Chinese. Asked for French and English the
    /// recognizer reads such a line with the alphabet's model: "ЛЛХ alma mater, MRALEMTERIE" at 0.3, which does
    /// not count (`counts`), or no line at all — and no word is found on it. Here the system tells each line's
    /// language by itself and reads the line as Chinese; of that reading only a word of the alphabet counts,
    /// and only on a line with Chinese in it (print of the alphabet alone is the other reading's, and read
    /// better there: this one has "Sne went back" for "She went back"). Accents are lost in a line read as
    /// Chinese: the word and the ones next to it are spelt as they read by themselves (`respelt`).
    public static func reading(in image: CGImage, covering region: CGRect, at point: CGPoint, languages: [String],
                               cut: (top: Bool, bottom: Bool) = (false, false), sides: (left: Bool, right: Bool) = (false, false),
                               alreadyRead: Rows? = nil, tallest: CGFloat = .infinity, mixed: Bool = false) -> (word: CapturedText?, lines: [CGRect]?) {
        // Vision uses normalized coordinates with a bottom-left origin.
        let p = CGPoint(x: (point.x - region.minX) / region.width, y: 1 - (point.y - region.minY) / region.height)
        func onScreen(_ box: CGRect) -> CGRect {
            CGRect(x: region.minX + box.minX * region.width, y: region.minY + (1 - box.maxY) * region.height,
                   width: box.width * region.width, height: box.height * region.height)
        }
        // A recognition that had to be cancelled is tried once more: the next one is as good as any.
        guard let observations = recognize(image, languages: languages, detects: mixed) ?? recognize(image, languages: languages, detects: mixed) else { return (nil, nil) }
        let asked = mixed ? languages + ["zh-Hans"] : languages
        let lines: [(box: CGRect, text: VNRecognizedText)] = observations.compactMap { o in
            guard let c = o.topCandidates(1).first, counts(c.string, sure: c.confidence, languages: asked) else { return nil }
            let box = o.boundingBox
            if cut.top, box.maxY > 1 - cutMargin { return nil }
            if cut.bottom, box.minY < cutMargin { return nil }
            if box.height * region.height > tallest { return nil }
            if let rows = alreadyRead, rows.read(onScreen(box)) { return nil }
            return (box, c)
        }
        let read = lines.map { onScreen($0.box) }
        // The word whose box the point is in, or failing that the nearest one within reach. How far
        // outside a box counts is a fraction of the line's own height, whatever the size of the picture
        // (a point halfway between two lines belongs to neither).
        var best: (index: Int, token: TextSpan, box: CGRect, distance: CGFloat)?
        for (index, line) in lines.enumerated() {
            let lineHeight = line.box.height * region.height
            let dx = max(1.5, 0.12 * lineHeight) / region.width, dy = max(2, 0.2 * lineHeight) / region.height
            guard line.box.insetBy(dx: -dx, dy: -dy).contains(p) else { continue }
            let string = line.text.string
            for token in WordAt.tokens(in: string) {
                guard let range = Range(token.range, in: string),
                      let box = (try? line.text.boundingBox(for: range))?.boundingBox,
                      box.insetBy(dx: -dx, dy: -dy).contains(p) else { continue }
                let distance = hypot(max(box.minX - p.x, 0, p.x - box.maxX) * region.width, max(box.minY - p.y, 0, p.y - box.maxY) * region.height)
                if best == nil || distance < best!.distance { best = (index, token, box, distance) }
            }
        }
        guard var found = best else { return (nil, read) }
        // In the space between two words, the word whose print is nearer: the middle of the space parts them. Vision's box
        // of a word begins well before its print, most of the space before it in it, and ends about where its print does:
        // a point just past a word's last letter was in the next word's box, or nearer it ("Elle habite Paris", 1 pt right
        // of habite: Paris — the review of 24f0deb, B09). (Only in the space where the two boxes meet: on print, or in the
        // white between two letters, the boxes tell.)
        do {
            let line = lines[found.index], string = line.text.string
            let words: [(token: TextSpan, box: CGRect)] = WordAt.tokens(in: string).compactMap { token in
                guard let range = Range(token.range, in: string), let box = (try? line.text.boundingBox(for: range))?.boundingBox else { return nil }
                return (token, box)
            }
            if let k = words.firstIndex(where: { $0.token.range == found.token.range }) {
                let other = p.x < found.box.midX ? k - 1 : k + 1
                if words.indices.contains(other) {
                    let (left, right) = (words[min(k, other)], words[max(k, other)])
                    // (Where the boxes meet: they are a few points out either way.)
                    let meet = (left.box.maxX + right.box.minX) / 2, reach = 0.25 * line.box.height * region.height / region.width
                    if NSMaxRange(left.token.range) <= right.token.range.location, left.box.midX < right.box.midX,
                       let space = space(between: left.box, and: right.box, band: line.box, in: image), space.contains(p.x),
                       space.lowerBound - reach <= meet, meet <= space.upperBound + reach {
                        let chosen = p.x < (space.lowerBound + space.upperBound) / 2 ? left : right
                        found = (found.index, chosen.token, chosen.box, found.distance)
                    }
                }
            }
        }
        let index = found.index, box = found.box
        var token = found.token
        let line = lines[index]
        // (The line as the recognizer gave it: what its boxes are asked by.)
        let given = line.text.string
        var string = given
        if mixed {
            guard holdsIdeographs(given), isLatinWord(token.text) else { return (nil, read) }
            string = respelt(line.text, around: token, in: image, languages: languages)
            token = TextSpan(text: (string as NSString).substring(with: token.range), range: token.range)
        }
        let rect = onScreen(box)
        var pieces = lines.map { ($0.box, $0.text.string) }
        pieces[index].1 = string
        debugPieces?(pieces, index, region)
        let around = around(index, in: pieces, size: region.size, sides: sides, word: token.range)
        // In a word joined with hyphens the place is the part the point is on: such a word may be
        // several words, looked up one by one ("lexemes-typically", a dash read as a hyphen).
        var place = token.range.location
        if let parts = WordAt.hyphenated(token) {
            let boxes = parts.map { part in Range(part.range, in: given).flatMap { (try? line.text.boundingBox(for: $0))?.boundingBox } }
            if let i = part(at: p.x, of: parts.map(\.range), in: token.range, boxes: boxes, whole: box) { place = parts[i].range.location }
        }
        var captured = CapturedText(text: around.text, offset: around.start + place, wordRect: rect, source: .ocr, bundleID: nil)
        captured.line = CapturedText.Line(minX: region.minX + around.span.lowerBound, maxX: region.minX + around.span.upperBound,
                                          height: around.height, cutLeft: around.cut.left, cutRight: around.cut.right, column: around.column,
                                          cutAround: around.cutAround)
        return (captured, read)
    }

    /// The space between two words side by side on a line of a picture (fractions of its width from the left, as Vision's
    /// boxes are): of the runs of columns with no print in them, in the rows of the line (`band`), between the middles of
    /// the two words' boxes, the widest — the white between two letters of a word is narrower. Print is what stands out
    /// from the commonest shade there, dark on light or light on dark; a row with print all along it is a rule (an
    /// underline), not letters. Nil where no column is empty, or nothing stands out (a picture behind the text).
    static func space(between left: CGRect, and right: CGRect, band: CGRect, in image: CGImage) -> ClosedRange<CGFloat>? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let x0 = max(0, Int((left.midX * w).rounded(.down))), x1 = min(image.width, Int((right.midX * w).rounded(.up)))
        // (Its rows but for a little at the top and the bottom, where the letters of the lines over and under it may reach.)
        let top = (1 - band.maxY) * h, bottom = (1 - band.minY) * h, inset = 0.12 * (bottom - top)
        let y0 = max(0, Int((top + inset).rounded())), y1 = min(image.height, Int((bottom - inset).rounded()))
        let width = x1 - x0, height = y1 - y0
        guard width >= 3, height >= 2, let crop = image.cropping(to: CGRect(x: x0, y: y0, width: width, height: height)),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let shades = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: width * height), count: width * height)
        var counts = [Int](repeating: 0, count: 256)
        for v in shades { counts[Int(v)] += 1 }
        guard let background = counts.indices.max(by: { counts[$0] < counts[$1] }) else { return nil }
        let far = shades.reduce(0) { max($0, abs(Int($1) - background)) }
        guard far >= 64 else { return nil }
        let threshold = max(40, 2 * far / 5)
        var empty = [Bool](repeating: true, count: width)
        for y in 0..<height {
            let row = (0..<width).filter { abs(Int(shades[y * width + $0]) - background) > threshold }
            guard row.count < 7 * width / 10 else { continue }
            for x in row { empty[x] = false }
        }
        // (A run with no print on one side of it, up to the middle of a word's box, is no space between two words.)
        var widest: Range<Int>?, x = 0
        while x < width {
            guard empty[x] else { x += 1; continue }
            var end = x
            while end < width, empty[end] { end += 1 }
            if x > 0, end < width, (widest?.count ?? 0) < end - x { widest = x..<end }
            x = end
        }
        guard let widest else { return nil }
        return CGFloat(x0 + widest.lowerBound) / w...CGFloat(x0 + widest.upperBound) / w
    }

    /// Which part of a hyphenated word a point is on (`x` and the boxes in the same coordinates):
    /// by the parts' own boxes where the recognizer tells them apart, else by how far along the
    /// word the point is, its letters taken as equally wide — near enough to tell "nineteenth"
    /// from "century".
    static func part(at x: CGFloat, of parts: [NSRange], in word: NSRange, boxes: [CGRect?], whole: CGRect) -> Int? {
        guard !parts.isEmpty else { return nil }
        let own = boxes.compactMap { $0 }
        if own.count == parts.count, parts.count > 1,
           zip(own, own.dropFirst()).allSatisfy({ $1.minX >= $0.minX + 0.2 * $0.width && $1.maxX > $0.maxX }) {
            return own.indices.min { max(own[$0].minX - x, 0, x - own[$0].maxX) < max(own[$1].minX - x, 0, x - own[$1].maxX) }
        }
        guard whole.width > 0, word.length > 0 else { return nil }
        let at = CGFloat(word.location) + (x - whole.minX) / whole.width * CGFloat(word.length)
        func away(_ r: NSRange) -> CGFloat { max(CGFloat(r.location) - at, 0, at - CGFloat(r.location + r.length)) }
        return parts.indices.min { away(parts[$0]) < away(parts[$1]) }
    }

    /// What `around` puts together.
    public struct Around {
        /// The lines of print around the word, one after another.
        public var text: String
        /// Where in it the piece `index` starts (UTF-16).
        public var start: Int
        /// The line of print the word is on, from its left end to its right end: points from the picture's left side.
        public var span: ClosedRange<CGFloat>
        /// How tall that line's print is, in points.
        public var height: CGFloat
        /// Whether a cut side of the picture runs through that line.
        public var cut: (left: Bool, right: Bool)
        /// A line right over or under it begins where it begins (`CapturedText.Line.column`).
        public var column = false
        /// The lines over or under it stop at one that a cut side runs through: the paragraph goes on beyond the
        /// picture (`CapturedText.Line.cutAround`).
        public var cutAround = false
    }

    /// The text around a piece of text that was read (`context`), and the line it is on.
    ///
    /// Vision gives a line of print in pieces wherever something sets them apart — a link, a
    /// footnote's number, a wider space. First the pieces that stand side by side are put back
    /// into their line: those level with one another and less than a line's height apart (the gap
    /// between two columns is wider). A small piece raised above the line is a footnote's mark
    /// or a note: it holds the line together, and is left out of the text.
    ///
    /// Then the lines of the column before and after it, as far as they follow one another — each
    /// the nearest one over or under the last, less than a line away (a wider gap parts
    /// paragraphs), overlapping it sideways (another column does not) and in print of about the
    /// same size (a title in larger print is something else). The size of print is told by how
    /// much room a letter takes on average: the height of a line's box says little — it comes out
    /// half as tall again where a footnote's number is raised above the line, and lower where no
    /// letter rises or descends. A word hyphenated at the end of a line is put together again.
    ///
    /// Where a cut side runs through a line, what follows it is not the start of the next line
    /// (nor what precedes it the end of the one before): the lines stop there, without the piece
    /// of a word the cut left.
    /// - Parameters:
    ///   - lines: each piece with its box as Vision gives it (fractions of the picture, origin at the bottom left).
    ///   - size: the picture's, in points.
    ///   - word: where in the piece `index` the word pointed at is: it stays, whatever a cut side does to it.
    public static func around(_ index: Int, in lines: [(box: CGRect, text: String)], size: CGSize,
                              sides: (left: Bool, right: Bool) = (false, false), word: NSRange? = nil) -> Around {
        // In points: widths and heights compare.
        let boxes = lines.map { CGRect(x: $0.box.minX * size.width, y: $0.box.minY * size.height,
                                       width: $0.box.width * size.width, height: $0.box.height * size.height) }
        var taken: Set<Int> = []

        struct Row {
            var pieces: [Int]       // from left to right
            var box: CGRect         // its print: the pieces of full height
            var extent: CGRect      // all of it
            var print: Set<Int>     // the pieces of full height
            var marks: Set<Int>
        }
        func line(of seed: Int) -> Row {
            var members = [seed]
            var band = boxes[seed], extent = boxes[seed]
            var grew = true
            while grew {
                grew = false
                for j in boxes.indices where !taken.contains(j) && !members.contains(j) {
                    let other = boxes[j]
                    let shared = min(other.maxY, band.maxY) - max(other.minY, band.minY)
                    guard shared > 0.5 * min(other.height, band.height) else { continue }
                    let gap = max(other.minX - extent.maxX, extent.minX - other.maxX)
                    guard gap < band.height, gap > -0.5 * band.height else { continue }
                    members.append(j)
                    extent = extent.union(other)
                    // (Print of the same size says where the line is; a mark or something outsize does not.)
                    if other.height > 0.75 * band.height, other.height < 1.3 * band.height {
                        let low = min(band.minY, other.minY), high = max(band.maxY, other.maxY)
                        band = CGRect(x: band.minX, y: low, width: band.width, height: high - low)
                    }
                    grew = true
                }
            }
            members.sort { boxes[$0].minX < boxes[$1].minX }
            // The line's print is as tall as its longest piece (one with a raised mark in it comes out taller).
            let print = members.max { lines[$0].text.count < lines[$1].text.count }.map { boxes[$0].height } ?? 0
            var box = CGRect.null
            var full: Set<Int> = []
            for j in members where boxes[j].height >= 0.75 * print { box = box.union(boxes[j]); full.insert(j) }
            // A small piece raised above the line: a footnote's number, a note ("[citation needed]"), the "er" of "1er".
            var marks: Set<Int> = []
            for j in members where j != seed && j != index && !full.contains(j)
                && boxes[j].minY > box.minY + 0.25 * print && lines[j].text.count <= 24 { marks.insert(j) }
            return Row(pieces: members, box: box, extent: extent, print: full, marks: marks)
        }
        func text(of row: Row) -> (text: String, starts: [Int: Int]) {
            var text = ""
            var starts: [Int: Int] = [:]
            for j in row.pieces where !row.marks.contains(j) {
                let piece = lines[j].text
                if let last = text.last, let first = piece.first, !",.)]".contains(first), !"([".contains(last) { text += " " }
                starts[j] = text.utf16.count
                text += piece
            }
            return (text, starts)
        }
        /// How much room a character takes in a line, in points — and how many there are to tell by.
        func pace(of row: Row) -> (width: CGFloat, letters: Int) {
            var width: CGFloat = 0, letters = 0
            for j in row.pieces where row.print.contains(j) { width += boxes[j].width; letters += lines[j].text.count }
            return (letters > 0 ? width / CGFloat(letters) : 0, letters)
        }
        // A line that ends this near a cut side is taken to go on beyond it: the cut may fall in the
        // space between two words, or through a letter that was then not read — the line's box ends
        // at its last whole letter. (A line that does end there is taken for cut once in a while:
        // it then gets less around it, where one wrongly taken for whole would get the wrong lines.)
        func reach(_ row: Row) -> CGFloat { max(6, row.box.height) }
        func cutLeft(_ row: Row) -> Bool { sides.left && row.extent.minX < reach(row) }
        func cutRight(_ row: Row) -> Bool { sides.right && row.extent.maxX > size.width - reach(row) }

        let own = line(of: index)
        taken.formUnion(own.pieces)
        func next(to row: Row, above: Bool) -> Row? {
            var nearest: (gap: CGFloat, row: Row)?
            for j in boxes.indices where !taken.contains(j) {
                let other = boxes[j]
                // (By the taller of the two boxes: that of a line without tall letters comes out low.)
                let gap = above ? other.minY - row.box.maxY : row.box.minY - other.maxY
                let height = max(row.box.height, other.height)
                guard gap > -0.3 * height, gap < 1.2 * height, nearest == nil || gap < nearest!.gap else { continue }
                let candidate = line(of: j)
                let overlap = min(candidate.extent.maxX, row.extent.maxX) - max(candidate.extent.minX, row.extent.minX)
                guard overlap > 0.3 * min(candidate.extent.width, row.extent.width) else { continue }
                nearest = (gap, candidate)
            }
            guard let found = nearest?.row else { return nil }
            // Print of another size is not the same paragraph (a few letters do not tell: they may all be narrow ones).
            let (a, b) = (pace(of: found), pace(of: own))
            guard a.letters >= 6, b.letters >= 6 else { return found }
            let ratio = a.width / b.width, most: CGFloat = min(a.letters, b.letters) >= 12 ? 1.35 : 1.6
            return ratio < most && ratio > 1 / most ? found : nil
        }
        // Lines of a column begin together. (The line next to it may run out of the picture on the
        // right, or belong to the paragraph before: where it begins is in sight all the same.)
        let column = [true, false].contains { above in
            guard let beside = next(to: own, above: above), !cutLeft(beside) else { return false }
            return abs(beside.extent.minX - own.extent.minX) <= 0.6 * own.box.height
        }
        var before: [String] = [], after: [String] = []
        // (Where the lines stop at a cut side, though there is a line beyond it: what they leave out is in the picture's
        // next reading, from side to side — `widerPicture`. The word's own line whole, it was not read again: the lines
        // over and under it that ran out of the part were left out, two lines of nine kept — the review of 24f0deb, B09.
        // Not where they stop at the word's own line, cut: that is told of it already.)
        var stopped = false
        var current = own
        while before.count < contextLines, let above = next(to: current, above: true) {
            guard !cutLeft(current), !cutRight(above) else { stopped = stopped || current.pieces != own.pieces || cutRight(above); break }
            var s = text(of: above).text
            if cutLeft(above), let space = s.firstIndex(where: \.isWhitespace) { s = String(s[s.index(after: space)...]) }
            before.append(s)
            taken.formUnion(above.pieces)
            current = above
        }
        current = own
        while after.count < contextLines, let below = next(to: current, above: false) {
            guard !cutRight(current), !cutLeft(below) else { stopped = stopped || current.pieces != own.pieces || cutLeft(below); break }
            var s = text(of: below).text
            if cutRight(below), let space = s.lastIndex(where: \.isWhitespace) { s = String(s[..<space]) }
            after.append(s)
            taken.formUnion(below.pieces)
            current = below
        }
        var (text, starts) = text(of: own)
        var start = starts[index] ?? 0
        // The word's own line, where a cut side runs through it: without the piece of a word the
        // cut left — unless that is the word pointed at.
        if let word {
            if cutLeft(own), let space = text.firstIndex(where: \.isWhitespace) {
                let dropped = text[...space].utf16.count
                if dropped <= start + word.location { text = String(text[text.index(after: space)...]); start -= dropped }
            }
            if cutRight(own), let space = text.lastIndex(where: \.isWhitespace), text[..<space].utf16.count >= start + word.location + word.length {
                text = String(text[..<space])
            }
        }
        for s in before {       // the nearest first
            // A word hyphenated at the line end continues on the next line.
            let joined = s.hasSuffix("-") && text.first?.isLowercase == true ? String(s.dropLast()) : s + " "
            text = joined + text
            start += joined.utf16.count
        }
        for s in after {
            text = text.hasSuffix("-") && s.first?.isLowercase == true ? String(text.dropLast()) + s : text + " " + s
        }
        return Around(text: text, start: start, span: own.extent.minX...max(own.extent.minX, own.extent.maxX), height: own.box.height,
                      cut: (cutLeft(own), cutRight(own)), column: column, cutAround: stopped)
    }

    /// The text around a line that was read, and where in it the line `index` starts (UTF-16): see `around`.
    public static func context(of index: Int, in lines: [(box: CGRect, text: String)], size: CGSize,
                               sides: (left: Bool, right: Bool) = (false, false)) -> (text: String, start: Int) {
        let a = around(index, in: lines, size: size, sides: sides)
        return (a.text, a.start)
    }

    /// Recognitions that did not end by themselves and were cancelled (tests report it).
    public static var stalled: Int { state.withLock { $0.stalled } }
    /// Of those, the ones that ended once cancelled.
    public static var recovered: Int { state.withLock { $0.recovered } }
    /// A recognition is staying out although it was cancelled. Every later one in this process
    /// would wait in line behind it inside Vision, so nothing is read here while that lasts —
    /// and as far as was seen it lasts for good: only a fresh process reads again
    /// (`wedgedNotification` tells the app).
    public static var isWedged: Bool { state.withLock { $0.stuck > 0 || $0.pretended } }
    public static let wedgedNotification = Notification.Name("OCRCapture.wedged")
    private static let state = OSAllocatedUnfairLock(initialState: (stalled: 0, recovered: 0, stuck: 0, pretended: false))

    /// Tests: as if a recognition were staying out (or, with false, no longer).
    public static func pretendWedged(_ wedged: Bool) {
        state.withLock { $0.pretended = wedged }
        if wedged { tellTheApp() }
    }

    private static func tellTheApp() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: wedgedNotification, object: nil) }
    }

    /// What `work` returns — it holds the calling thread, a tenth of a second as a rule. When it
    /// is still out after `limit` seconds it is cancelled, and what it then returns is not used
    /// (nil instead); when it is still out `grace` seconds after that, this process `isWedged`
    /// until it does return.
    static func watched<T>(limit: TimeInterval, grace: TimeInterval = 1, cancel: @escaping @Sendable () -> Void, _ work: () -> T) -> T? {
        let progress = OSAllocatedUnfairLock(initialState: (cancelled: false, stuck: false, ended: false))
        // The timer below stays set until `limit` is over (an hour and more in the recognizer's process): it must
        // not keep what `cancel` holds (the recognition and all it read) for that long. Let go when the work is done.
        let canceller = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(uncheckedState: cancel)
        let queue = DispatchQueue.global(qos: .userInitiated)
        queue.asyncAfter(deadline: .now() + limit) {
            guard progress.withLock({ p -> Bool in if p.ended { return false }; p.cancelled = true; return true }) else { return }
            state.withLock { $0.stalled += 1 }
            canceller.withLockUnchecked { $0 }?()
            queue.asyncAfter(deadline: .now() + grace) {
                guard progress.withLock({ p -> Bool in if p.ended { return false }; p.stuck = true; return true }) else { return }
                state.withLock { $0.stuck += 1 }
                tellTheApp()
            }
        }
        let result = work()
        let (cancelled, stuck) = progress.withLock { p -> (Bool, Bool) in p.ended = true; return (p.cancelled, p.stuck) }
        canceller.withLockUnchecked { $0 = nil }
        guard cancelled else { return result }
        state.withLock { if stuck { $0.stuck -= 1 }; $0.recovered += 1 }
        return nil
    }

    /// How long the first recognition in this process took, in seconds — the system makes its models ready in it: some
    /// seconds in a new build's first process, tenths after (the review of 9dcfabb, F13). Nil: none yet.
    public static let firstRecognition = OSAllocatedUnfairLock<TimeInterval?>(initialState: nil)

    /// Whether Vision checks what it reads against its language models (tests compare both ways).
    nonisolated(unsafe) public static var correctsLanguage = true
    /// Tests of the recognizer only: what is read in place of the picture just taken of the screen.
    nonisolated(unsafe) public static var debugPicture: ((CGImage) -> CGImage?)?
    /// Tests: told the pieces a picture was read in, which of them the word is in, and the part of the screen the picture shows.
    nonisolated(unsafe) public static var debugPieces: (([(box: CGRect, text: String)], Int, CGRect) -> Void)?
    /// Tests of the recognizer only: the recognition runs where a capture's runs (its own queue, from a task, with the capture's limit).
    public static func debugLinesAsync(in image: CGImage, size: CGSize, languages: [String]) async -> [(text: String, box: CGRect)]? {
        let picture = Unchecked(image)
        return await within(5) { await onItsOwnThread { debugLines(in: picture.value, size: size, languages: languages) } }
    }

    /// Tests: the lines a recognition reads in a picture `size` points large — with the settings, limits and
    /// counters of a key press's — each with its box in those points (top-left origin). Nil when it was
    /// cancelled, or not started because one is staying out.
    public static func debugLines(in image: CGImage, size: CGSize, languages: [String]) -> [(text: String, box: CGRect)]? {
        recognize(image, languages: recognitionLanguages(for: languages))?.compactMap { o in
            guard let text = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return (text, CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width, height: b.height * size.height))
        }
    }

    /// How long a recognition may take before it is cancelled (the helper process sets its own: there
    /// the process that asked decides, and ends the helper) — and a picture of more than `roomy`
    /// pixels that many times longer.
    nonisolated(unsafe) public static var limit: TimeInterval = 2
    /// What a key press is first read from has fewer pixels than this (the strip around the
    /// pointer, the whole picture at half its resolution), and the part the lines around a word
    /// are read from about as many; from side to side of a wide screen (`wideLook`) it is up to
    /// twice that.
    public static let roomy = 2_000_000

    /// Vision's text recognition. Now and then one never ends (macOS 27.2: seven times in some
    /// eighty fresh processes that each read a window's text point by point, never in a process
    /// that had been reading for more than half a minute). What was found: the system's recognizer
    /// (TextRecognition.framework) starts a task of its own for the picture and holds the calling
    /// thread on a semaphore until that task is through; all of the picture's passes through the
    /// neural engine had ended — the same number as for a picture that was read — and the task
    /// still did not signal. Cancelling the request does not release the semaphore, and Vision
    /// hands pictures to the recognizer one at a time, so every later recognition in the process
    /// waits behind it. It happens in a bare command-line process as well, so it is not this app's
    /// doing; which condition sets it off was not found. Hence `RecognitionHelper`: the app's
    /// recognitions run in a process that can be replaced. What follows here — the limit, and
    /// `isWedged` — is what is left when no helper can be started.
    /// - Returns: nil for a recognition that was cancelled, or not started because one is staying out.
    /// - Parameter detects: the system tells each line's language by itself, the ones not asked for too (Chinese).
    static func recognize(_ image: CGImage, languages: [String], limit: TimeInterval? = nil, detects: Bool = false) -> [VNRecognizedTextObservation]? {
        guard !isWedged else { return nil }
        let started = Date()
        defer {
            let seconds = Date().timeIntervalSince(started)
            firstRecognition.withLock { if $0 == nil { $0 = seconds } }
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = correctsLanguage
        request.recognitionLanguages = languages
        request.automaticallyDetectsLanguage = detects
        let cancel = Unchecked(request)
        let allowed = limit ?? Self.limit * max(1, Double(image.width * image.height) / Double(roomy))
        return watched(limit: allowed, cancel: { cancel.value.cancel() }) {
            (try? VNImageRequestHandler(cgImage: image).perform([request])) == nil ? [] : request.results ?? []
        }
    }

    /// `VNRequest.cancel()` is made to be called from another thread than the one performing it.
    private struct Unchecked<T>: @unchecked Sendable {
        let value: T
        init(_ value: T) { self.value = value }
    }
}
