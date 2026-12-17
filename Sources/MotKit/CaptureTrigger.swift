import Foundation

/// The keys that start a lookup of the word under the pointer — and how they are told apart from
/// the same keys used for something else. No events here: the app feeds what it sees.
public struct CaptureTrigger: Equatable, Sendable {
    /// Modifier keys (AppKit's own type needs an event to make one).
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)

        /// In the order they are written: ⌃⌥⇧⌘.
        static let all: [(key: Modifiers, name: String, long: String, symbol: String)] = [
            (.control, "ctrl", "control", "⌃"), (.option, "opt", "option", "⌥"),
            (.shift, "shift", "shift", "⇧"), (.command, "cmd", "command", "⌘"),
        ]

        /// "⌃⌥"
        public var symbols: String { Self.all.filter { contains($0.key) }.map(\.symbol).joined() }
        /// "ctrl+opt"
        public var spec: String { Self.all.filter { contains($0.key) }.map(\.name).joined(separator: "+") }
        /// One key, not several.
        public var isSingle: Bool { rawValue != 0 && rawValue & (rawValue - 1) == 0 }

        /// "ctrl+opt", "option", "⌥": nil if anything in it is not a modifier.
        public init?(spec: String) {
            var m: Modifiers = []
            for part in spec.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                guard let one = Self.named(part) else { return nil }
                m.insert(one)
            }
            guard !m.isEmpty else { return nil }
            self = m
        }

        static func named(_ part: String) -> Modifiers? {
            switch part {
            case "ctrl", "control", "⌃": return .control
            case "opt", "option", "alt", "⌥": return .option
            case "shift", "⇧": return .shift
            case "cmd", "command", "⌘": return .command
            default: return nil
            }
        }
    }

    public enum Kind: Equatable, Sendable {
        /// Modifiers held down: the popup follows the pointer while they are.
        case hold(Modifiers)
        /// One modifier tapped twice; held after the second tap, it works like `hold`.
        case double(Modifiers)
        /// A key with its modifiers, or a function key ("ctrl+opt+d", "f8"): one lookup for each press.
        case key(String)
        case off
    }

    public var kind: Kind
    public init(_ kind: Kind) { self.kind = kind }

    /// ⌥ held: what a new installation starts with.
    public static let standard = CaptureTrigger(.hold(.option))

    /// What is kept in the preferences: "option" (one modifier held — as it has always been
    /// written), "hold:ctrl+opt", "double:opt", "key:ctrl+opt+d", "off". Anything else is the
    /// standard trigger.
    public init(spec: String) { self.init(spec: spec, otherwise: .standard) }

    /// - Parameter otherwise: what a spec that cannot be read stands for.
    public init(spec: String, otherwise: CaptureTrigger) {
        let s = spec.trimmingCharacters(in: .whitespaces).lowercased()
        if s == "off" || s == "none" { kind = .off }
        else if s.hasPrefix("double:"), let m = Modifiers(spec: String(s.dropFirst(7))), m.isSingle { kind = .double(m) }
        else if s.hasPrefix("key:"), let k = Self.keySpec(String(s.dropFirst(4))) { kind = .key(k) }
        else if let m = Modifiers(spec: s.hasPrefix("hold:") ? String(s.dropFirst(5)) : s) { kind = .hold(m) }
        else { kind = otherwise.kind }
    }

    // MARK: One key for each language

    /// The languages that have a key of their own, in the order of their rows in the settings.
    public static let languages = ["en", "fr"]

    /// Where a language's key is kept: English's where the one key always was.
    public static func preference(for language: String) -> String { language == "en" ? "trigger" : "trigger." + language }

    /// What a language's key is before any is set: ⌘ held for English, ⌥ held for French.
    public static func initial(for language: String) -> CaptureTrigger {
        CaptureTrigger(language == "en" ? .hold(.command) : language == "fr" ? .hold(.option) : .off)
    }

    /// A language's key. Two languages never have the same: the later one then has none.
    public static func stored(for language: String, in defaults: UserDefaults = .standard) -> CaptureTrigger {
        func own(_ l: String) -> CaptureTrigger {
            defaults.string(forKey: preference(for: l)).map { CaptureTrigger(spec: $0, otherwise: initial(for: l)) } ?? initial(for: l)
        }
        let key = own(language)
        guard key.usesKeys else { return key }
        for earlier in languages.prefix(while: { $0 != language }) where own(earlier) == key { return CaptureTrigger(.off) }
        return key
    }

    public static func store(_ key: CaptureTrigger, for language: String, in defaults: UserDefaults = .standard) {
        defaults.set(key.spec, forKey: preference(for: language))
    }

    /// The language the key pressed says — none while only one key is in use: that one looks at the text to
    /// tell, as the one key always did.
    /// - Parameter index: the key's place among `keys`, which are in the order of `languages`.
    public static func language(ofKey index: Int, among keys: [CaptureTrigger]) -> String? {
        guard keys.indices.contains(index), languages.indices.contains(index), keys.filter(\.usesKeys).count > 1 else { return nil }
        return languages[index]
    }

    public var spec: String {
        switch kind {
        case .hold(let m): return m.isSingle ? Modifiers.all.first { $0.key == m }!.long : "hold:" + m.spec
        case .double(let m): return "double:" + m.spec
        case .key(let k): return "key:" + k
        case .off: return "off"
        }
    }

    /// Whether keys start it (they do unless it is off).
    public var usesKeys: Bool {
        switch kind {
        case .hold, .double, .key: return true
        case .off: return false
        }
    }

    /// As shown: "⌥", "⌃⌥", "⌥ ⌥", "⌃⌥D", "F8". Nothing when it is off.
    public var display: String {
        switch kind {
        case .hold(let m): return m.symbols
        case .double(let m): return m.symbols + " " + m.symbols
        case .key(let k): return Self.display(key: k)
        case .off: return ""
        }
    }

    /// "opt+ctrl+D" → "ctrl+opt+d": modifiers in their order, then the one key. Nil if there is
    /// no key, or more than one.
    static func keySpec(_ raw: String) -> String? {
        var m: Modifiers = []
        var key: String?
        for part in raw.lowercased().split(separator: "+", omittingEmptySubsequences: false).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let one = Modifiers.named(part) { m.insert(one) }
            else if key == nil, !part.isEmpty { key = part }
            else { return nil }
        }
        guard let key else { return nil }
        return (m.isEmpty ? "" : m.spec + "+") + key
    }

    static func display(key spec: String) -> String {
        let parts = spec.split(separator: "+").map(String.init)
        guard let key = parts.last else { return "" }
        let m = Modifiers(spec: parts.dropLast().joined(separator: "+")) ?? []
        let names = ["space": "Space", "return": "↩", "tab": "⇥", "escape": "⎋"]
        return m.symbols + (names[key] ?? key.uppercased())
    }

    // MARK: Recording

    /// What the keys pressed into the settings field make. Modifiers held and let go are a trigger
    /// to hold; the same single modifier tapped again at once is a double tap; a key with
    /// modifiers (or a function key) is a shortcut. Esc cancels, ⌫ switches the trigger off.
    public struct Recorder: Sendable {
        public enum Outcome: Equatable, Sendable {
            /// Nothing yet.
            case pending
            case commit(CaptureTrigger)
            case cancel
            /// ⌫: no trigger.
            case clear
            /// A key that cannot be one (a letter alone is typing).
            case refuse
        }

        /// A second tap begins this soon after the first has ended, or it is not one.
        public static let doubleWindow: TimeInterval = 0.45

        /// What is held now (shown while recording).
        public private(set) var held: Modifiers = []
        private var peak: Modifiers = []
        private var keyed = false
        private var tap: (modifiers: Modifiers, at: TimeInterval)?

        public init() {}

        /// When `expire(at:)` is due: a single modifier has been let go and may be tapped again.
        public var deadline: TimeInterval? { tap.map { $0.at + Self.doubleWindow } }
        /// What to show meanwhile: the keys held, or the one just let go.
        public var shown: Modifiers { held.isEmpty ? (tap?.modifiers ?? []) : held }

        public mutating func flags(_ now: Modifiers, at time: TimeInterval) -> Outcome {
            let before = held
            held = now
            if !now.isEmpty {
                if before.isEmpty {
                    let first = tap
                    tap = nil
                    peak = now
                    keyed = false
                    if let first, first.modifiers == now, time - first.at <= Self.doubleWindow {
                        return .commit(CaptureTrigger(.double(now)))
                    }
                } else {
                    peak.formUnion(now)
                }
                return .pending
            }
            // All let go.
            let made = peak
            peak = []
            guard !before.isEmpty, !made.isEmpty, !keyed else { keyed = false; return .pending }
            if made.isSingle {
                tap = (made, time)      // it may be tapped again
                return .pending
            }
            return .commit(CaptureTrigger(.hold(made)))
        }

        /// The time for a second tap has passed: the one modifier, held, is the trigger.
        public mutating func expire(at time: TimeInterval) -> Outcome {
            guard let first = tap, held.isEmpty, time - first.at >= Self.doubleWindow else { return .pending }
            tap = nil
            return .commit(CaptureTrigger(.hold(first.modifiers)))
        }

        /// A key pressed.
        /// - Parameter name: its name in a shortcut ("d", "f5", "space"); nil for a key that has none.
        public mutating func key(_ name: String?, escape: Bool = false, delete: Bool = false, modifiers: Modifiers) -> Outcome {
            keyed = true
            tap = nil
            if modifiers.isEmpty {
                if escape { return .cancel }
                if delete { return .clear }
            }
            guard let name = name?.lowercased(), !name.isEmpty else { return .refuse }
            let function = name.hasPrefix("f") && Int(name.dropFirst()) != nil
            // A key alone, or with ⇧ only, is typing — a function key is not.
            guard function || !(modifiers.isEmpty || modifiers == .shift) else { return .refuse }
            return .commit(CaptureTrigger(.key((modifiers.isEmpty ? "" : modifiers.spec + "+") + name)))
        }
    }

    // MARK: Telling a double tap

    /// Tells the second of two quick taps of the trigger's modifier from one press of it, and
    /// from the same key in a shortcut.
    public struct DoubleTap: Sendable {
        /// From the end of the first tap to the start of the second.
        public static let window: TimeInterval = 0.45
        /// A tap is short: a key held longer is being held for something.
        public static let tapLength: TimeInterval = 0.4

        private var downAt: TimeInterval?
        private var clean = true
        private var lastUp: TimeInterval?
        private var chord = false

        public init() {}

        /// The modifier keys changed.
        /// - Parameters:
        ///   - isTrigger: exactly the trigger's modifier is down.
        ///   - isEmpty: none is.
        /// - Returns: true when this is the second tap going down.
        public mutating func flags(isTrigger: Bool, isEmpty: Bool, at time: TimeInterval) -> Bool {
            if isEmpty {
                if let down = downAt { lastUp = clean && time - down <= Self.tapLength ? time : nil }
                downAt = nil
                chord = false
                return false
            }
            guard isTrigger, !chord else {
                // Another modifier is down, or was (⌘⌥ → ⌥): a shortcut, until all are let go.
                chord = true
                downAt = nil
                lastUp = nil
                return false
            }
            guard downAt == nil else { return false }
            if let up = lastUp, time - up <= Self.window {
                lastUp = nil
                return true
            }
            downAt = time
            clean = true
            lastUp = nil
            return false
        }

        /// A key, a click or the wheel: a tap under way is part of something else.
        public mutating func disturbed() {
            clean = false
            lastUp = nil
        }
    }
}
