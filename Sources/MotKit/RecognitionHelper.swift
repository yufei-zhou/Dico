import CoreGraphics
import Foundation
import os

/// Text recognition in a process of its own.
///
/// The system's recognizer now and then never comes back from a picture (see `OCRCapture.recognize`):
/// one of its own tasks waits for a signal that is not sent. Nothing ends that from outside —
/// cancelling does not — and every later recognition in the same process then waits behind it.
/// The one thing that always works is a fresh process. So the pictures are read by a helper (this
/// same executable, started with one argument) that can be ended at any moment: when an answer is
/// late the helper is killed, a new one started and the picture read again. The key press that hit
/// it takes a second or two longer; nothing else shows.
///
/// One thing must never be taken for a helper that hangs: the first recognition after a system
/// update. The system then prepares its models for the machine's neural engine (half a minute,
/// by a service of its own, kept from then on), and a helper that is ended while it waits for
/// that leaves the work queued there and the next helper to ask for it all over again. So a
/// helper is only ever replaced for being late once one has read a whole warm-up (`isReady`,
/// which the app keeps between launches); until then the warm-up waits as long as it takes,
/// and key presses get no answer from here.
public final class RecognitionHelper: @unchecked Sendable {
    /// The helper the app's captures use; nil reads in this process (tests, tools).
    nonisolated(unsafe) public static var shared: RecognitionHelper?

    public enum Outcome: Sendable, Equatable {
        case word(CapturedText)
        /// Read, and no word there — or no answer from two helpers in a row.
        case nothing
        /// No helper that answers can be started: the caller reads the picture itself.
        case unavailable
    }

    /// How long an answer may take before the helper is replaced: from a helper that has read a
    /// picture before, from one that is still loading its models, and for the pictures sent ahead
    /// of any key press (`warm`), when nobody is waiting. (A tenth or two of a second is the rule
    /// — and 1.4 s was seen for the strip around the pointer in half a minute when the machine
    /// was at work: a helper to wait for, not one to replace. One that hangs costs its key press
    /// this much and a new helper's start.)
    public var limit: TimeInterval = 2.5
    public var freshLimit: TimeInterval = 4
    public var patientLimit: TimeInterval = 6
    /// A picture of more pixels than this is given that many times `limit` on top (`allowed`): the
    /// lines around a word read again from side to side of a wide screen (`OCRCapture.fuller`) are
    /// up to twice as large, full of small print, and take as much longer.
    public var roomy = OCRCapture.roomy
    /// And while the system may be preparing its models (not `isReady`): what only a helper that hangs outlasts.
    public var firstLimit: TimeInterval = 600

    /// A helper has read a whole warm-up: the system's models are prepared, and an answer that is
    /// late from now on is a helper to replace.
    public var isReady: Bool { state.withLock { $0.ready } }
    /// Called, on any thread, when `isReady` changes — for whoever keeps it between launches.
    public var onReadyChange: (@Sendable (Bool) -> Void)?

    /// The record the system keeps of its models for the helper's program (`RecognizerModel`).
    /// When there is one it is looked at with every warm-up, and a broken one is removed: the
    /// helper then waits for the system to prepare the models again, as after a system update.
    public var model: RecognizerModel.Record?
    /// How many records may be removed from now on. Each costs the minute the system takes, in
    /// which key presses get no answer from here — and the next record may come out broken too.
    public var repairsAllowed = 0

    public struct ModelStatus: Sendable, Equatable {
        /// What the last look at the record came to; nil before the first.
        public var verdict: RecognizerModel.Verdict?
        public var detail = ""
        /// Records removed since this helper was made.
        public var repairs = 0
        /// A warm-up, with its look at the record, is through.
        public var checked = false
    }
    public var modelStatus: ModelStatus { state.withLock { $0.model } }
    /// Called, on any thread, when a record was removed and when a warm-up's look at it is through.
    public var onModelChange: (@Sendable (ModelStatus) -> Void)?
    /// Tests: what every look comes to, in place of the record and the pictures.
    public var forcedVerdict: RecognizerModel.Verdict?
    /// Tests: what the pictures come to, in place of reading them.
    var probeVerdict: (@Sendable () -> RecognizerModel.Verdict)?

    public struct Counts: Sendable, Equatable {
        /// Pictures a helper was asked to read.
        public var requests = 0
        /// Helpers replaced because an answer was late.
        public var restarts = 0
        /// Helpers that went away, or answered nonsense.
        public var failures = 0
        /// The longest a helper took over a picture it did answer, in seconds.
        public var slowest: TimeInterval = 0
    }
    public var counts: Counts { state.withLock { $0.counts } }

    /// How long the answer to a picture of that many pixels may take once the system's models are
    /// prepared (`limit`, `freshLimit`, and `roomy` for a large one).
    /// - Parameter fresh: from a helper that has not read a picture yet.
    public func allowed(width: Int, height: Int, fresh: Bool = false) -> TimeInterval {
        (fresh ? freshLimit : limit) + limit * max(0, Double(width * height) / Double(max(1, roomy)) - 1)
    }

    private struct Child {
        let pid: pid_t
        let input: Int32        // to the helper
        let output: Int32       // from it
        var answered = 0
    }
    private struct State {
        var counts = Counts()
        var child: Child?
        var closed = false
        var ready = false
        var warming = false
        /// No helper could be started for the warm-up.
        var broken = false
        /// Helpers in a row that were late before they had read anything.
        var lateAtOnce = 0
        /// What the last warm-up was for (the next one is for the same).
        var warmth: (languages: [String], scale: CGFloat)?
        var model = ModelStatus()
    }
    private let state: OSAllocatedUnfairLock<State>
    /// What happened to helpers, for later: `log show --predicate 'subsystem == "local.dico.Dico"'`.
    private static let log = Logger(subsystem: "local.dico.Dico", category: "recognizer")

    private let executable: URL
    private let arguments: [String]
    private let environment: [String: String]?
    /// One picture at a time: the recognizer takes them one at a time anyway.
    private let queue = DispatchQueue(label: "mot.recognition.helper", qos: .userInitiated)

    /// - Parameters:
    ///   - environment: the helper's; nil for this process's own.
    ///   - ready: what `isReady` was when a helper for this executable last ran on this system version.
    public init(executable: URL, arguments: [String], environment: [String: String]? = nil, ready: Bool = false) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        var initial = State()
        initial.ready = ready
        state = OSAllocatedUnfairLock(initialState: initial)
    }

    deinit { if let child = state.withLock({ $0.child }) { Self.end(child) } }

    /// Ends the helper for good (the app is quitting). A helper also ends by itself when this process is gone.
    public func shutdown() {
        state.withLock { s in
            s.closed = true
            if let child = s.child { kill(child.pid, SIGKILL) }
        }
        queue.async { self.retire() }
    }

    /// What `OCRCapture.word(in:…)` finds in the picture, read by the helper.
    public func word(in image: CGImage, covering region: CGRect, at point: CGPoint, languages: [String],
                     cut: (top: Bool, bottom: Bool) = (false, false), sides: (left: Bool, right: Bool) = (false, false),
                     alreadyRead: OCRCapture.Rows? = nil, tallest: CGFloat = .infinity) async -> Outcome {
        await reading(in: image, covering: region, at: point, languages: languages, cut: cut, sides: sides, alreadyRead: alreadyRead, tallest: tallest).outcome
    }

    /// What `OCRCapture.reading(in:…)` finds: the same, and — with no word there — the lines the
    /// helper read in the picture (nil when it gave no answer).
    /// - Parameter mixed: for a word of an alphabet in a line of Chinese (`OCRCapture.reading`).
    public func reading(in image: CGImage, covering region: CGRect, at point: CGPoint, languages: [String],
                        cut: (top: Bool, bottom: Bool) = (false, false), sides: (left: Bool, right: Bool) = (false, false),
                        alreadyRead: OCRCapture.Rows? = nil, tallest: CGFloat = .infinity, mixed: Bool = false) async -> (outcome: Outcome, lines: [CGRect]?) {
        let (ready, broken, closed) = state.withLock { ($0.ready, $0.broken, $0.closed) }
        if closed { return (.unavailable, nil) }
        guard ready else {
            if broken { return (.unavailable, nil) }
            startWarming(languages: languages, scale: nil)      // (it is, as a rule: the app starts one at launch)
            return (.nothing, nil)
        }
        guard let pixels = Self.pixels(of: image) else { return (.nothing, nil) }
        let header = Header(width: image.width, height: image.height,
                            region: [region.minX, region.minY, region.width, region.height], point: [point.x, point.y],
                            languages: languages, cutTop: cut.top, cutBottom: cut.bottom,
                            rows: alreadyRead.map { Header.Rows(lower: $0.range.lowerBound, upper: $0.range.upperBound, cutTop: $0.cutTop, cutBottom: $0.cutBottom,
                                                                margin: $0.margin, tallest: $0.tallest.isFinite ? $0.tallest : nil,
                                                                lines: $0.lines.map { $0.map { [$0.minX, $0.minY, $0.width, $0.height] } }) },
                            tallest: tallest.isFinite ? tallest : nil, correctsLanguage: OCRCapture.correctsLanguage,
                            cutLeft: sides.left, cutRight: sides.right, mixed: mixed ? true : nil)
        let (answer, unavailable) = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.ask(header, pixels, patient: false)) }
        }
        if unavailable { return (.unavailable, nil) }
        guard let answer else { return (.nothing, nil) }
        guard answer.found, let text = answer.text, let offset = answer.offset else {
            return (.nothing, answer.lines.map { $0.compactMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil } })
        }
        let rect = answer.rect.flatMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil }
        var captured = CapturedText(text: text, offset: offset, wordRect: rect, source: .ocr, bundleID: nil)
        if let l = answer.line, l.count >= 5 {
            captured.line = CapturedText.Line(minX: l[0], maxX: l[1], height: l[4], cutLeft: l[2] != 0, cutRight: l[3] != 0, column: l.count > 5 && l[5] != 0,
                                              cutAround: l.count > 6 && l[6] != 0)
        }
        return (.word(captured), nil)
    }

    /// Loads the recognizer in the helper before the first key press needs it: each shape of
    /// picture, each language, on pictures drawn here (see `OCRCapture.prewarm`). A key press that
    /// comes meanwhile waits for one of these pictures at most — or, as long as the helper is not
    /// `isReady`, gets no answer.
    public func warm(languages: [String], scale: CGFloat = 2) {
        startWarming(languages: OCRCapture.recognitionLanguages(for: languages), scale: scale)
    }

    /// - Parameters:
    ///   - languages: the recognizer's codes.
    ///   - scale: nil for the last warm-up's.
    private func startWarming(languages: [String], scale: CGFloat?) {
        let start = state.withLock { s -> (languages: [String], scale: CGFloat)? in
            let warmth = (languages, scale ?? s.warmth?.scale ?? 2)
            s.warmth = warmth
            if s.warming || s.closed { return nil }
            s.warming = true
            return warmth
        }
        guard let (languages, scale) = start else { return }
        DispatchQueue.global(qos: .utility).async {
            var read = false, broken = false
            let began = Date()
            // A record that is broken is not worth warming up with: it goes first, and what follows prepares a new one.
            if let found = self.look(reading: false), found.verdict == .broken { _ = self.renew(because: found) }
            var finding: RecognizerModel.Finding?
            while true {
                read = false
                broken = false
                // Once more when a helper had to be replaced on the way: it is the new one that has to have read them all.
                for _ in 0..<2 where !read && !broken {
                    read = true
                    pictures: for look in OCRCapture.shapes {
                        for lines in OCRCapture.samples {
                            guard let image = OCRCapture.picture(of: lines, size: look.size, scale: scale * look.detail), let pixels = Self.pixels(of: image) else { continue }
                            let header = Header(width: image.width, height: image.height, region: [0, 0, look.size.width, look.size.height],
                                                point: [look.size.width / 2, look.size.height / 2], languages: languages, cutTop: false, cutBottom: false,
                                                rows: nil, tallest: nil, correctsLanguage: OCRCapture.correctsLanguage)
                            let restarts = self.counts.restarts
                            let (answer, unavailable) = self.queue.sync { self.ask(header, pixels, patient: true) }
                            if answer == nil || self.counts.restarts != restarts { read = false }
                            if unavailable { broken = true; break pictures }
                        }
                    }
                }
                guard read, !broken else { break }
                // And once as a line of Chinese is read (`OCRCapture.reading`, mixed), whatever comes of it: the first
                // such line on the screen does not wait for what that loads.
                if let look = OCRCapture.shapes.first, let image = OCRCapture.picture(of: OCRCapture.mixedSample, size: look.size, scale: scale),
                   let pixels = Self.pixels(of: image) {
                    let header = Header(width: image.width, height: image.height, region: [0, 0, look.size.width, look.size.height],
                                        point: [look.size.width / 2, look.size.height / 2], languages: languages, cutTop: false, cutBottom: false,
                                        rows: nil, tallest: nil, correctsLanguage: OCRCapture.correctsLanguage, mixed: true)
                    _ = self.queue.sync { self.ask(header, pixels, patient: true) }
                }
                // The models are prepared: is the record of them whole? If not, and it may be removed, round again.
                finding = self.look(reading: true)
                guard let found = finding, found.verdict == .broken, self.renew(because: found) else { break }
            }
            let (wasRead, wasBroken, lastFinding) = (read, broken, finding)
            let changed = self.state.withLock { s -> Bool in
                s.warming = false
                s.broken = wasBroken
                guard wasRead, !s.ready, !s.closed else { return false }
                s.ready = true
                s.lateAtOnce = 0
                return true
            }
            if changed {
                Self.log.notice("a helper has read a whole warm-up in \(Date().timeIntervalSince(began), privacy: .public) s: the system's models are ready")
                self.onReadyChange?(true)
            }
            guard self.model != nil else { return }
            let status = self.state.withLock { s -> ModelStatus in
                if let lastFinding {
                    s.model.verdict = lastFinding.verdict
                    s.model.detail = lastFinding.detail
                }
                s.model.checked = true
                return s.model
            }
            if status.verdict == .broken {
                Self.log.error("the record of the recognizer's models is broken and stays: \(status.detail, privacy: .public) (removed \(status.repairs, privacy: .public) times)")
            }
            self.onModelChange?(status)
        }
    }

    // MARK: The record of the models

    /// What the record says — and, when it says nothing and `reading`, what the helper reads of the pictures made to tell.
    private func look(reading: Bool) -> RecognizerModel.Finding? {
        guard let record = model else { return nil }
        if let forced = forcedVerdict { return RecognizerModel.Finding(verdict: forced, detail: "as a test has it") }
        var found = RecognizerModel.inspect(record.folder)
        if found.verdict == .unknown, reading {
            let read = probeVerdict?() ?? RecognizerModel.verdict(of: readProbes())
            found = RecognizerModel.Finding(verdict: read, detail: found.detail + "; read: " + read.rawValue)
        }
        return found
    }

    /// What the helper reads of the pictures made to tell a broken record (`RecognizerModel.probes`):
    /// four pictures, read one after the other, waited for here.
    public func readProbes(languages: [String] = ["fr-FR", "en-US"]) -> [(form: Int, reading: RecognizerModel.Reading)] {
        RecognizerModel.probes().map { probe in
            guard let pixels = Self.pixels(of: probe.image) else { return (probe.form, .nothing) }
            let header = Header(width: probe.image.width, height: probe.image.height, region: [0, 0, probe.size.width, probe.size.height],
                                point: [probe.point.x, probe.point.y], languages: languages, cutTop: false, cutBottom: false,
                                rows: nil, tallest: nil, correctsLanguage: true)
            guard let answer = queue.sync(execute: { self.ask(header, pixels, patient: true) }).answer else { return (probe.form, .nothing) }
            return (probe.form, answer.found ? .word : (answer.lines?.isEmpty ?? true) ? .nothing : .othersOnly)
        }
    }

    /// Removes a broken record and ends the helper that has loaded it: the next helper's first
    /// picture has the system prepare the models again, and until a warm-up is through the helper
    /// is not `isReady`. False when the record may not be removed (any more), or could not be.
    private func renew(because found: RecognizerModel.Finding) -> Bool {
        guard let record = model, record.removable else { return false }
        guard state.withLock({ !$0.closed && $0.model.repairs < repairsAllowed }) else { return false }
        queue.sync { self.retire() }
        guard RecognizerModel.remove(record.folder) else {
            Self.log.error("the record of the recognizer's models is broken and could not be removed: \(found.detail, privacy: .public)")
            return false
        }
        let (wasReady, status) = state.withLock { s -> (Bool, ModelStatus) in
            let was = s.ready
            s.ready = false
            s.lateAtOnce = 0
            s.model.repairs += 1
            s.model.verdict = found.verdict
            s.model.detail = found.detail
            return (was, s.model)
        }
        Self.log.notice("the record of the recognizer's models is broken (\(found.detail, privacy: .public)): removed, the system prepares them again")
        if wasReady { onReadyChange?(false) }
        onModelChange?(status)
        return true
    }

    // MARK: The exchange

    /// On the queue: one picture, read by the helper there is — or by a new one, when that one is late or gone.
    /// - Parameter patient: a warm-up's picture: nobody is waiting, and it is what the system's models are prepared with.
    /// - Returns: no answer when two helpers in a row gave none (or, for a key press's picture, as long as
    ///   the helper is not `isReady`); `unavailable` when no helper that answers can be started.
    private func ask(_ header: Header, _ pixels: Data, patient: Bool) -> (answer: Answer?, unavailable: Bool) {
        state.withLock { $0.counts.requests += 1 }
        var gone = 0
        for _ in 0..<2 {
            let ready = isReady
            if !ready, !patient { return (nil, false) }
            guard let child = current() else { return (nil, true) }
            let started = DispatchTime.now()
            // (A line of Chinese is read twice: the line, then its word by itself.)
            let (answer, late) = exchange(with: child, header, pixels, limit: !ready ? firstLimit : patient ? patientLimit
                                                    : allowed(width: header.width, height: header.height, fresh: child.answered == 0) * (header.mixed == true ? 2 : 1))
            let took = TimeInterval(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1e9
            if late || answer == nil {
                retire()        // this helper is done with
                let lost = state.withLock { s -> Bool in
                    if late { s.counts.restarts += 1 } else { s.counts.failures += 1 }
                    // Two in a row that were late before they had read anything: the models are not
                    // prepared after all (the system has dropped them), and ending helpers that wait for
                    // that only makes it start over each time.
                    guard late, ready, child.answered == 0 else { return false }
                    s.lateAtOnce += 1
                    guard s.lateAtOnce >= 2, s.ready else { return false }
                    s.ready = false
                    s.lateAtOnce = 0
                    return true
                }
                let waited = String(format: "%.1f", took)
                if late {
                    Self.log.notice("a helper gave no answer for \(waited, privacy: .public) s (it had answered \(child.answered, privacy: .public) pictures) and was replaced")
                } else {
                    Self.log.notice("a helper went away after \(child.answered, privacy: .public) pictures")
                }
                if lost {
                    Self.log.notice("two helpers in a row were late at once: waiting for the system's models again")
                    onReadyChange?(false)
                    startWarming(languages: header.languages, scale: nil)
                }
                if !late { gone += 1 }
            } else {
                state.withLock { $0.child?.answered += 1; $0.lateAtOnce = 0; $0.counts.slowest = max($0.counts.slowest, took) }
            }
            if let answer { return (answer, false) }
        }
        // Two that went away by themselves: what is started is no helper.
        return (nil, gone == 2)
    }

    /// The helper there is, or a new one. Nil when none can be started, or after `shutdown`.
    private func current() -> Child? {
        let (child, closed) = state.withLock { ($0.child, $0.closed) }
        if closed { return nil }
        if let child { return child }
        guard let new = spawn() else { return nil }
        let kept = state.withLock { s -> Bool in
            if s.closed { return false }
            s.child = new
            return true
        }
        if !kept { Self.end(new) }
        return kept ? new : nil
    }

    private func retire() {
        guard let child = state.withLock({ s -> Child? in let c = s.child; s.child = nil; return c }) else { return }
        Self.end(child)
    }

    /// Kills the helper and waits for it to be gone. Until then its number is not given to another
    /// process, so nothing else is ever killed in its place.
    private static func end(_ child: Child) {
        kill(child.pid, SIGKILL)
        var status: Int32 = 0
        while waitpid(child.pid, &status, 0) == -1, errno == EINTR {}
        close(child.input)
        close(child.output)
    }

    private func spawn() -> Child? {
        var down: [Int32] = [-1, -1], up: [Int32] = [-1, -1]
        guard pipe(&down) == 0 else { return nil }
        guard pipe(&up) == 0 else { close(down[0]); close(down[1]); return nil }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_adddup2(&actions, down[0], 0)
        posix_spawn_file_actions_adddup2(&actions, up[1], 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        // Nothing else this process has open goes to the helper.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        let argv = ([executable.path] + arguments).map { strdup($0) } + [nil]
        let envp = (environment ?? ProcessInfo.processInfo.environment).map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, executable.path, &actions, &attributes, argv, envp)
        close(down[0])
        close(up[1])
        guard status == 0 else { close(down[1]); close(up[0]); return nil }
        _ = fcntl(down[1], F_SETNOSIGPIPE, 1)       // writing to a helper that is gone is an error to handle, not the end of this process
        _ = fcntl(down[1], F_SETFD, FD_CLOEXEC)
        _ = fcntl(up[0], F_SETFD, FD_CLOEXEC)
        return Child(pid: pid, input: down[1], output: up[0])
    }

    /// One question and its answer. When the limit runs out first the helper is killed there and
    /// then — which also ends a write or a read that is waiting on it — and `late` is true.
    private func exchange(with child: Child, _ header: Header, _ pixels: Data, limit: TimeInterval) -> (answer: Answer?, late: Bool) {
        let progress = OSAllocatedUnfairLock(initialState: 0)       // 0 under way, 1 ended, 2 killed
        let pid = child.pid
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + limit) {
            progress.withLock { if $0 == 0 { kill(pid, SIGKILL); $0 = 2 } }
        }
        var answer: Answer?
        if let head = try? JSONEncoder().encode(header),
           Self.write(Self.framed(head), to: child.input), Self.write(pixels, to: child.input),
           let size = Self.length(Self.read(4, from: child.output)), size < 1 << 20, let body = Self.read(size, from: child.output) {
            answer = try? JSONDecoder().decode(Answer.self, from: body)
        }
        let late = progress.withLock { p -> Bool in
            if p == 0 { p = 1 }
            return p == 2
        }
        return (answer, late)
    }

    // MARK: What goes through the pipes

    /// Each question: four bytes with the header's length, the header (JSON), then width × height × 4 bytes of picture.
    struct Header: Codable {
        struct Rows: Codable {
            var lower: CGFloat, upper: CGFloat, cutTop: Bool, cutBottom: Bool, margin: CGFloat, tallest: CGFloat?
            /// The lines read in those rows, each x, y, width, height (`OCRCapture.Rows.lines`).
            var lines: [[CGFloat]]? = nil
        }
        var width: Int, height: Int
        var region: [CGFloat], point: [CGFloat]
        var languages: [String]
        var cutTop: Bool, cutBottom: Bool
        var rows: Rows?
        var tallest: CGFloat?
        var correctsLanguage: Bool
        var cutLeft: Bool? = nil, cutRight: Bool? = nil
        /// For a word of an alphabet in a line of Chinese (`OCRCapture.reading`).
        var mixed: Bool? = nil
    }

    /// Each answer: four bytes with its length, then this (JSON).
    struct Answer: Codable, Sendable {
        var found: Bool
        var text: String?
        var offset: Int?
        var rect: [CGFloat]?
        /// The word's line: where it starts and ends (x), 1 for a cut left side, 1 for a cut right side, how tall its print is,
        /// 1 for lines of a column, 1 for lines around it that stop at a cut side.
        var line: [CGFloat]?
        /// With no word found: the lines that were read, each x, y, width, height (screen coordinates).
        var lines: [[CGFloat]]? = nil
    }

    private static func framed(_ body: Data) -> Data {
        var frame = Data()
        withUnsafeBytes(of: UInt32(body.count).littleEndian) { frame.append(contentsOf: $0) }
        frame.append(body)
        return frame
    }

    private static func length(_ bytes: Data?) -> Int? {
        bytes.map { $0.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) } }
    }

    private static func write(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { bytes -> Bool in
            guard let base = bytes.baseAddress else { return true }
            var sent = 0
            while sent < bytes.count {
                let n = Darwin.write(descriptor, base + sent, bytes.count - sent)
                if n > 0 { sent += n } else if n == -1, errno == EINTR { continue } else { return false }
            }
            return true
        }
    }

    private static func read(_ count: Int, from descriptor: Int32) -> Data? {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        let whole = data.withUnsafeMutableBytes { bytes -> Bool in
            guard let base = bytes.baseAddress else { return false }
            var got = 0
            while got < count {
                let n = Darwin.read(descriptor, base + got, count - got)
                if n > 0 { got += n } else if n == -1, errno == EINTR { continue } else { return false }
            }
            return true
        }
        return whole ? data : nil
    }

    /// The picture as plain bytes, four to the pixel, top row first.
    private static func pixels(of image: CGImage) -> Data? {
        let (w, h) = (image.width, image.height)
        guard w > 0, h > 0, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.data.map { Data(bytes: $0, count: w * h * 4) }
    }

    // MARK: The helper's side

    nonisolated(unsafe) private static var parentWatch: DispatchSourceProcess?

    /// The helper: reads questions from its standard input and answers on its standard output,
    /// until the input ends or the process that started it is gone. Never returns.
    public static func serve() -> Never {
        // The answers' way back is kept apart: whatever else this process prints is not taken for one.
        let output = dup(1)
        let null = open("/dev/null", O_WRONLY)
        if null >= 0 { dup2(null, 1); close(null) }
        // The process that started it may go while a recognition is out, and that one may be the one that never ends.
        let parent = getppid()
        let watch = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .global())
        watch.setEventHandler { _exit(0) }
        watch.resume()
        parentWatch = watch
        if getppid() != parent { _exit(0) }
        // Whoever asks decides how long is too long, and ends this process then: no limit of its own.
        OCRCapture.limit = 3600
        // Tests: "<n>" — a helper never answers its n-th picture; "<n>:<path>" — only the first helper to
        // get that far (the file at the path marks that it happened).
        let stall = ProcessInfo.processInfo.environment["MOT_RECOGNIZER_STALL"]?.split(separator: ":", maxSplits: 1).map(String.init) ?? []
        var count = 0
        do {
            while true {
                guard let size = length(read(4, from: 0)), size < 1 << 20, let head = read(size, from: 0),
                      let header = try? JSONDecoder().decode(Header.self, from: head),
                      header.width > 0, header.height > 0, header.width <= 1 << 14, header.height <= 1 << 14,
                      let pixels = read(header.width * header.height * 4, from: 0) else { _exit(0) }
                count += 1
                if let n = stall.first.flatMap({ Int($0) }), n == count, stall.count < 2 || !FileManager.default.fileExists(atPath: stall[1]) {
                    if stall.count == 2 { FileManager.default.createFile(atPath: stall[1], contents: nil) }
                    while true { sleep(1000) }
                }
                var answer = Answer(found: false)
                if header.region.count == 4, header.point.count == 2, let provider = CGDataProvider(data: pixels as CFData),
                   let image = CGImage(width: header.width, height: header.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: header.width * 4,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) {
                    OCRCapture.correctsLanguage = header.correctsLanguage
                    let rows = header.rows.map { r -> OCRCapture.Rows in
                        var rows = OCRCapture.Rows(of: CGRect(x: 0, y: r.lower, width: 1, height: r.upper - r.lower), cut: (r.cutTop, r.cutBottom), tallest: r.tallest ?? .infinity)
                        rows.margin = r.margin
                        rows.lines = r.lines.map { $0.compactMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil } }
                        return rows
                    }
                    let read = OCRCapture.reading(in: image, covering: CGRect(x: header.region[0], y: header.region[1], width: header.region[2], height: header.region[3]),
                                                  at: CGPoint(x: header.point[0], y: header.point[1]), languages: header.languages,
                                                  cut: (header.cutTop, header.cutBottom), sides: (header.cutLeft ?? false, header.cutRight ?? false),
                                                  alreadyRead: rows, tallest: header.tallest ?? .infinity, mixed: header.mixed ?? false)
                    if let c = read.word {
                        answer = Answer(found: true, text: c.text, offset: c.offset, rect: c.wordRect.map { [$0.minX, $0.minY, $0.width, $0.height] },
                                        line: c.line.map { [$0.minX, $0.maxX, $0.cutLeft ? 1 : 0, $0.cutRight ? 1 : 0, $0.height, $0.column ? 1 : 0, $0.cutAround ? 1 : 0] })
                    } else {
                        answer.lines = read.lines.map { $0.map { [$0.minX, $0.minY, $0.width, $0.height] } }
                    }
                }
                guard let body = try? JSONEncoder().encode(answer), write(framed(body), to: output) else { _exit(0) }
            }
        }
    }
}
