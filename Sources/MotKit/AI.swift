import Foundation
import CryptoKit
import Security
import MotCore

/// Whose API answers. The key says which: Anthropic's begin "sk-ant-", any other is taken for OpenAI's.
public enum AIProvider: String, Sendable, CaseIterable {
    case openAI, anthropic

    public static func of(key: String) -> AIProvider {
        key.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("sk-ant-") ? .anthropic : .openAI
    }
    /// The name on the card and in the settings.
    public var name: String { self == .anthropic ? "Claude" : "GPT" }
    /// The company, in a message about its service.
    var company: String { self == .anthropic ? "Anthropic" : "OpenAI" }
    /// Where the model chosen for this provider is kept (each keeps its own choice).
    var modelKey: String { self == .anthropic ? "aiModelClaude" : "aiModel" }
}

public struct AIModel: Hashable, Sendable {
    public let id: String
    public let name: String
    /// The least thinking the model accepts: a dictionary card should start filling at once. (Claude: "" leaves the model's own.)
    public let effort: String
    public let provider: AIProvider
    /// Claude: how thinking is switched off, where the model lets it be ("disabled", "between_tools"); nil where it cannot.
    public let thinking: String?

    init(id: String, name: String, effort: String, provider: AIProvider = .openAI, thinking: String? = nil) {
        self.id = id; self.name = name; self.effort = effort; self.provider = provider; self.thinking = thinking
    }
}

/// What Mot asks GPT (OpenAI's Responses API) or Claude (Anthropic's Messages API): a word no dictionary has,
/// a word in its sentence, or a translation.
public enum AI {
    public static let terra = AIModel(id: "gpt-6.1-terra", name: "Terra", effort: "none")
    public static let sol = AIModel(id: "gpt-6.2-sol", name: "Sol", effort: "low")
    public static let luna = AIModel(id: "gpt-6-luna", name: "Luna", effort: "none")
    public static let models = [terra, sol, luna]

    // Claude. Thinking is off where the model allows it (Haiku: "disabled"; Sonnet: "between_tools", its way of
    // saying the same for a request without tools); Opus always thinks, so it is asked for the least effort.
    // (Asked of the API itself, 2026-12-08: it takes these, turns "disabled" down for Sonnet and Opus with a 400,
    // and Opus at "low" writes no more tokens than Sonnet.)
    //
    // Sonnet is the default. Measured the same day on eleven sentences (first text / whole answer, medians):
    // Haiku 0.51 s / 1.1 s, Sonnet 0.56 s / 1.6 s, Opus 0.57 s / 1.65 s. Haiku starts no sooner to speak of and
    // got a point of grammar wrong twice and a translation loose; Opus was no better than Sonnet at twice the price.
    public static let haiku = AIModel(id: "claude-haiku-5-5", name: "Haiku", effort: "", provider: .anthropic, thinking: "disabled")
    public static let sonnet = AIModel(id: "claude-sonnet-5-5", name: "Sonnet", effort: "", provider: .anthropic, thinking: "between_tools")
    public static let opus = AIModel(id: "claude-opus-5-5", name: "Opus", effort: "low", provider: .anthropic, thinking: nil)
    public static let claudeModels = [haiku, sonnet, opus]

    public static func models(of provider: AIProvider) -> [AIModel] { provider == .anthropic ? claudeModels : models }
    public static func defaultModel(of provider: AIProvider) -> AIModel { provider == .anthropic ? sonnet : terra }
    /// The model chosen for a provider (each keeps its own choice), or its default.
    public static func model(of provider: AIProvider) -> AIModel {
        models(of: provider).first { $0.id == UserDefaults.standard.string(forKey: provider.modelKey) } ?? defaultModel(of: provider)
    }

    /// Tests: the provider, without asking the Keychain whose key is stored.
    nonisolated(unsafe) static var providerOverride: AIProvider?
    /// Whose key is stored (OpenAI's models when there is none).
    public static var provider: AIProvider { providerOverride ?? APIKey.provider }

    public static var model: AIModel {
        get { model(of: provider) }
        set { UserDefaults.standard.set(newValue.id, forKey: newValue.provider.modelKey) }
    }

    public enum Task: Hashable, Sendable {
        /// A word or expression the dictionaries don't have, with the sentence it was read in — or a word they have, asked
        /// about by hand: with the language of the page read ("pain" on a French page is bread, on an English one
        /// suffering; one answer would do for neither).
        case word(String, sentence: String?, language: String? = nil)
        /// A word the dictionaries have: what it means in this sentence.
        case context(String, sentence: String)
        /// A selection or a typed sentence.
        case translate(String)

        public var name: String {
            switch self { case .word: return "word"; case .context: return "context"; case .translate: return "translate" }
        }
        public var text: String {
            switch self { case .word(let t, _, _), .context(let t, _), .translate(let t): return t }
        }
        public var sentence: String? {
            switch self { case .word(_, let s, _): return s; case .context(_, let s): return s; case .translate: return nil }
        }
        /// The language of the dictionaries' page the word was asked about from (see `word`).
        public var language: String? {
            if case .word(_, _, let l?) = self, !l.isEmpty { return l }
            return nil
        }
    }

    /// The longest text sent to the AI, in characters.
    public static let longestAsked = 600

    /// Text worth sending to the AI, wherever it was typed or read (the window, the quick lookup, a selection): a word or
    /// a passage of at most `longestAsked` characters, with letters in it — not a number, nor punctuation alone, nor a
    /// page. (One Chinese character is a word.)
    public static func isAskable(_ text: String) -> Bool {
        let q = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return q.count >= (WordAt.isCJK(q) ? 1 : 2) && q.count <= longestAsked && q.contains(where: \.isLetter)
    }

    /// The whole answer came: its JSON object is closed. (An answer in plain words, no object at all, is whole as it is.)
    /// A stream the service said was complete may still stop inside a string — `{"meaning":"Incomplete…` —: shown, it
    /// says it is not all, and it is not kept.
    public static func isComplete(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let open = t.firstIndex(of: "{") else { return !t.isEmpty && !t.hasPrefix("`") }
        guard let close = t.lastIndex(of: "}"), close > open, let data = String(t[open...close]).data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else { return false }
        return true
    }

    /// Whether an answer, whole, answers what was asked: a meaning with words in it — the word's, its sense in the
    /// sentence, the translation —; of Chinese translated, its French too (`sentence`). Nothing but the term, a note,
    /// a meaning of spaces, a Chinese sentence put into English only: shown for what it is, said to be incomplete,
    /// and not kept (asked again, it is asked anew); one kept from before is not given again.
    public static func answers(_ task: Task, with a: Answer) -> Bool {
        func said(_ s: String) -> Bool { s.contains(where: \.isLetter) }
        guard said(a.meaning) else { return false }
        if case .translate(let t) = task, WordAt.isCJK(t) { return said(a.sentence) }
        return true
    }

    /// The fields of the answer (see `instructions`); a field the model left out is empty here.
    public struct Answer: Equatable, Sendable, Codable {
        public var term = "", ipa = "", meaning = "", sentence = "", note = ""
        public init() {}
        public var isEmpty: Bool { term.isEmpty && ipa.isEmpty && meaning.isEmpty && sentence.isEmpty && note.isEmpty }
    }

    static let instructions = """
    You are the AI layer of a pop-up dictionary used by a native Chinese speaker who is learning English and French \
    and wants explanations in English. Write in clear, simple English, as a good learner's dictionary does, unless a task says otherwise. \
    Be brief and exact, like a dictionary entry: no greetings, no markdown.

    Reply with one JSON object and nothing else. Use only these string fields, in this order, leaving out any that do not apply:
    "term": the word or expression in its dictionary form (infinitive, singular …), in its own language
    "ipa": the IPA pronunciation of that form between slashes (single words and short expressions only)
    "meaning": see the task
    "sentence": see the task
    "note": at most one short remark that helps a learner (register, a false friend, an irregular form, a likely typo and what was probably meant). Usually leave it out.

    The user message is a JSON object with "task", "text" and sometimes "sentence".

    task "word": the user pointed at "text", which their dictionaries do not have. Give "term", "ipa", and in "meaning" its part of speech \
    (n. / v. / adj. / adv. / phr. …) followed by a short English definition; when it has several common meanings give at most three, separated by "; ", \
    the one that fits the sentence first. If "sentence" is given and is not in English, also translate that whole sentence into natural English in "sentence"; \
    if it is in English, leave "sentence" out. If "text" is not a real word (a name, an identifier from code, gibberish), say so briefly in "meaning" and leave out "ipa".

    task "context": the user has the dictionary entry for "text" and wants to know what it means in this particular "sentence". \
    In "meaning" give the sense it has here in English, in one short phrase; when it is inflected or part of a fixed expression, add the base form in parentheses, \
    for example "realized (se rendre compte)". If the sentence is not in English, translate the whole sentence into natural English in "sentence"; \
    if it is in English, leave "sentence" out. Leave out "term" and "ipa".

    task "translate": if "text" is French or another language other than English or Chinese, put a natural English translation in "meaning". \
    If it is English, say the same thing in plainer English in "meaning". If it is Chinese, put its English translation in "meaning" \
    and its French translation in "sentence". Leave out "term" and "ipa". Use "note" only for an idiom or a construction a learner would probably misread.
    """

    /// Claude's: the answers in Chinese, as Mot asks them (its words exactly). GPT's (`instructions`) stay in English.
    static let claudeInstructions = """
    You are the AI layer of a pop-up dictionary used by a native Chinese speaker who is learning English and French. \
    Write in Simplified Chinese unless a task says otherwise. Be brief and exact, like a good dictionary entry: no greetings, no markdown.

    Reply with one JSON object and nothing else. Use only these string fields, in this order, leaving out any that do not apply:
    "term": the word or expression in its dictionary form (infinitive, singular …), in its own language
    "ipa": the IPA pronunciation of that form between slashes (single words and short expressions only)
    "meaning": see the task
    "sentence": see the task
    "note": at most one short remark that helps a learner (register, a false friend, an irregular form, a likely typo and what was probably meant). Usually leave it out.

    The user message is a JSON object with "task", "text" and sometimes "sentence".

    task "word": the user pointed at "text", which their dictionaries do not have. Give "term", "ipa", and in "meaning" its part of speech \
    (n. / v. / adj. / adv. / loc. …) followed by its meaning in Chinese; when it has several common meanings give at most three, separated by "；", \
    the one that fits the sentence first. If "sentence" is given, also translate that whole sentence into natural Chinese in "sentence". \
    If "text" is not a real word (a name, an identifier from code, gibberish), say so briefly in "meaning" and leave out "ipa".

    task "context": the user has the dictionary entry for "text" and wants to know what it means in this particular "sentence". \
    In "meaning" give the sense it has here in Chinese, in one phrase; when it is inflected or part of a fixed expression, add the base form in parentheses, \
    for example "意识到（se rendre compte）". In "sentence" translate the whole sentence into natural Chinese. Leave out "term" and "ipa".

    task "translate": translate "text". If it is English, French or another non-Chinese language, put a natural Chinese translation in "meaning". \
    If it is Chinese, put its English translation in "meaning" and its French translation in "sentence". Leave out "term" and "ipa". \
    Use "note" only for an idiom or a construction a learner would probably misread.
    """

    /// What the model is told: in English for GPT, in Chinese for Claude.
    static func instructions(for provider: AIProvider) -> String { provider == .anthropic ? claudeInstructions : instructions }

    /// The body of a streaming Responses request for a short, low-latency answer. Nothing but the
    /// word and its sentence goes out, and OpenAI is told not to keep the exchange (`store`).
    ///
    /// The answer's shape is asked for in the instructions only. The API's strict JSON schema was
    /// measured too (2026-12-06, Terra): the first words came 0.2 s later and the end 0.4 s later
    /// (every field has to be written, null or not), and without it all 42 answers were clean JSON.
    /// `parse` copes with the rest.
    public static func request(model: AIModel, task: Task) -> Data {
        var message: [String: Any] = ["task": task.name, "text": task.text]
        if let s = task.sentence, !s.isEmpty { message["sentence"] = s }
        // (The language by its name, which says what it is without a word more in the instructions — Claude's are Mot's
        // words exactly.)
        if let l = task.language { message["language"] = Locale(identifier: "en").localizedString(forLanguageCode: l) ?? l }
        let user = (try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys, .withoutEscapingSlashes]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? task.text
        if model.provider == .anthropic {
            var body: [String: Any] = [
                "model": model.id,
                "system": instructions(for: .anthropic),
                "messages": [["role": "user", "content": user]],
                // (As below. A model that cannot but think gets room for that too: thinking counts against the limit.)
                "max_tokens": (task.name == "translate" ? 2000 : 500) + (model.thinking == nil ? 1500 : 0),
                "stream": true,
            ]
            if let thinking = model.thinking { body["thinking"] = ["type": thinking] }
            if !model.effort.isEmpty { body["output_config"] = ["effort": model.effort] }
            return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
        }
        let body: [String: Any] = [
            "model": model.id,
            "instructions": instructions(for: .openAI),
            "input": [["role": "user", "content": user]],
            // Room for the longest text Mot sends (600 characters of Chinese, put into English and French).
            // Thinking counts against the limit, so a model that thinks gets room for that too.
            "max_output_tokens": (task.name == "translate" ? 2000 : 500) + (model.effort == "none" ? 0 : 700),
            "reasoning": ["effort": model.effort],
            "store": false,
            "stream": true,
        ]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    /// Reads the answer's fields from what the model has written so far: the JSON object may
    /// stop anywhere (mid-string, mid-escape), and may be wrapped in a code fence.
    public static func parse(_ text: String) -> Answer {
        var answer = Answer()
        let chars = Array(text)
        guard var i = chars.firstIndex(of: "{") else {
            // Not JSON at all: show what there is (an opening code fence is still on its way to the object).
            let plain = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.hasPrefix("`") { answer.meaning = plain }
            return answer
        }
        i += 1
        func skipSpace() { while i < chars.count, chars[i].isWhitespace || chars[i] == "," { i += 1 } }
        /// A JSON string starting at the opening quote; `done` is false when the text ends inside it.
        func string() -> (value: String, done: Bool) {
            var out = ""
            i += 1
            while i < chars.count {
                let c = chars[i]
                if c == "\"" { i += 1; return (out, true) }
                if c == "\\" {
                    guard i + 1 < chars.count else { return (out, false) }
                    let e = chars[i + 1]
                    switch e {
                    case "n": out.append("\n")
                    case "t": out.append("\t")
                    case "r": break
                    case "u":
                        guard i + 5 < chars.count, let v = UInt32(String(chars[(i + 2)...(i + 5)]), radix: 16) else { return (out, false) }
                        if let s = Unicode.Scalar(v) { out.unicodeScalars.append(s) }
                        i += 4
                    default: out.append(e)
                    }
                    i += 2
                    continue
                }
                out.append(c)
                i += 1
            }
            return (out, false)
        }
        while i < chars.count {
            skipSpace()
            guard i < chars.count, chars[i] == "\"" else { break }
            let key = string()
            guard key.done else { break }
            skipSpace()
            guard i < chars.count, chars[i] == ":" else { break }
            i += 1
            skipSpace()
            guard i < chars.count else { break }
            var value = ""
            if chars[i] == "\"" {
                value = string().value
            } else {
                // null, a number or a nested value: nothing to show; on to the next field.
                while i < chars.count, chars[i] != ",", chars[i] != "}" { i += 1 }
            }
            switch key.value {
            case "term": answer.term = value
            case "ipa": answer.ipa = value
            case "meaning": answer.meaning = value
            case "sentence": answer.sentence = value
            case "note": answer.note = value
            default: break
            }
        }
        return answer
    }
}

public enum AIError: LocalizedError, Equatable {
    /// The API turned the request down: HTTP status, OpenAI's error code, its message, and how long it asks to wait.
    case http(Int, code: String, message: String, retryAfter: TimeInterval? = nil)
    /// The answer broke off with an error inside the stream.
    case stream(code: String, message: String)
    case noKey

    /// What OpenAI calls the error: its `code`, or its `type` when there is no code or the type says more (out of quota).
    static func code(of error: [String: Any]?) -> String {
        // (Anthropic: `type`, and for some a more exact `details.error_code`.)
        let detail = (error?["details"] as? [String: Any])?["error_code"]
        let names = [detail, error?["code"], error?["type"]].compactMap { $0 as? String }.filter { !$0.isEmpty && $0 != "error" }
        return names.first(where: isBilling) ?? names.first ?? ""
    }

    private static func isSpendLimit(_ code: String) -> Bool {
        code.hasSuffix("spend_limit_exceeded") || code.hasSuffix("usage_limit_exceeded") || code == "enforced_spend_limit_reached"
    }

    /// Out of money, not out of patience: trying again in a moment will not help.
    static func isBilling(_ code: String) -> Bool {
        ["insufficient_quota", "credit_balance_exhausted", "billing_hard_limit_reached", "billing_not_active", "billing_error"].contains(code) || isSpendLimit(code)
    }

    /// A refusal that may be over in a moment (too many requests, a busy server).
    var mayPass: Bool {
        guard case .http(let status, let code, _, _) = self else { return false }
        return (status == 429 && !Self.isBilling(code)) || status >= 500
    }

    /// A short message for the card.
    public var errorDescription: String? { description(for: .openAI) }

    /// A short message for the card, about the service asked.
    public func description(for provider: AIProvider) -> String? {
        let status: Int, code: String, message: String
        switch self {
        case .noKey: return "No API key yet (add one in Settings)"
        case .http(let s, let c, let m, _): (status, code, message) = (s, c, m)
        case .stream(let c, let m): (status, code, message) = (0, c, m)
        }
        let company = provider.company
        if Self.isSpendLimit(code) { return "Reached the spending limit set in your \(company) account" }
        // (Anthropic says an empty balance in words, as an ordinary bad request.)
        if Self.isBilling(code) || (status == 400 && message.lowercased().contains("credit balance")) { return "Out of API credit" }
        if code == "model_not_found" || (status == 404 && code == "not_found_error") { return "This API key can't use the selected model" }
        if code == "unsupported_country_region_territory" { return "The \(company) API isn't available in your region" }
        if status == 401 || code == "invalid_api_key" || code == "authentication_error" { return "Invalid API key" }
        if status == 403 { return "Permission denied\(message.isEmpty ? "" : ": " + String(message.prefix(120)))" }
        if status == 429 || code == "rate_limit_exceeded" || code == "rate_limit_error" { return "Too many requests. Try again in a moment." }
        if status >= 500 || ["server_error", "server_is_overloaded", "overloaded_error", "api_error"].contains(code) { return "\(company) is busy. Try again in a moment." }
        let detail = message.isEmpty ? "" : ": " + String(message.prefix(120))
        return status == 0 ? "Something went wrong\(detail)" : "Request failed (\(status))\(detail)"
    }
}

public enum OpenAIClient {
    /// Tests point the client at a local mock (only when the debug channel is on).
    static var endpoint: URL {
        let env = ProcessInfo.processInfo.environment
        if env["MOT_DEBUG_DIR"] != nil, let s = env["MOT_OPENAI_URL"], let u = URL(string: s) { return u }
        return URL(string: "https://api.openai.com/v1/responses")!
    }

    public struct Result: Equatable, Sendable {
        public var text = ""
        public var model = ""
        /// The answer came to its end: not cut off at the length limit, not broken off.
        public var completed = false
        /// The model declined to answer (a refusal, or the content filter).
        public var refused = false
    }

    /// Reads a response's server-sent events, one line of the stream at a time.
    struct Reader {
        var result = Result()
        /// The tokens the response says it took (read and written, thinking included): for measurements only.
        var input = 0, output = 0

        /// Takes a line; true when it added to the text.
        mutating func take(_ line: String) throws -> Bool {
            guard line.hasPrefix("data:"),
                  let object = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any],
                  let type = object["type"] as? String else { return false }
            let response = object["response"] as? [String: Any]
            if let model = response?["model"] as? String, !model.isEmpty { result.model = model }
            if let usage = response?["usage"] as? [String: Any] {
                input = usage["input_tokens"] as? Int ?? input; output = usage["output_tokens"] as? Int ?? output
            }
            switch type {
            case "response.output_text.delta":
                guard let delta = object["delta"] as? String, !delta.isEmpty else { return false }
                result.text += delta
                return true
            case "response.completed":
                result.completed = true
            case "response.incomplete":
                // Cut off: at the length limit the text so far is shown; the content filter is a refusal.
                if (response?["incomplete_details"] as? [String: Any])?["reason"] as? String == "content_filter" { result.refused = true }
            case "response.failed":
                let error = response?["error"] as? [String: Any]
                throw AIError.stream(code: AIError.code(of: error), message: error?["message"] as? String ?? "")
            case "error":
                let error = object["error"] as? [String: Any] ?? object
                throw AIError.stream(code: AIError.code(of: error), message: error["message"] as? String ?? "")
            default:
                if type.hasPrefix("response.refusal") { result.refused = true }
            }
            return false
        }
    }

    /// Streams a request (OpenAI's Responses API, or Anthropic's Messages API for a key of theirs), calling
    /// `onUpdate` with the accumulated text after every delta.
    public static func stream(key: String, body: Data, provider: AIProvider = .openAI,
                              onUsage: (@Sendable (_ input: Int, _ output: Int) -> Void)? = nil,
                              onUpdate: @escaping @Sendable (String) -> Void) async throws -> Result {
        var attempt = 0
        while true {
            do {
                return try await streamOnce(key: key, body: body, provider: provider, onUsage: onUsage, onUpdate: onUpdate)
            } catch let error as AIError where attempt < 1 && error.mayPass {
                // One quiet retry for rate limits and a busy server — unless OpenAI asks for a longer wait than a popup is worth.
                guard case .http(let status, _, _, let retryAfter) = error, (retryAfter ?? 0) <= 4 else { throw error }
                attempt += 1
                let wait = max(0.3, retryAfter ?? (status == 429 ? 2 : 0.8))
                try await _Concurrency.Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }

    private static func streamOnce(key: String, body: Data, provider: AIProvider,
                                   onUsage: (@Sendable (_ input: Int, _ output: Int) -> Void)?,
                                   onUpdate: @escaping @Sendable (String) -> Void) async throws -> Result {
        var request = URLRequest(url: provider == .anthropic ? AnthropicClient.endpoint : endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if provider == .anthropic {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(AnthropicClient.version, forHTTPHeaderField: "anthropic-version")
        } else {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard status == 200 else {
            var data = Data()
            for try await byte in bytes { data.append(byte); if data.count > 20_000 { break } }
            let error = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? [String: Any]
            let message = error?["message"] as? String ?? String(data: data, encoding: .utf8) ?? ""
            let wait = http?.value(forHTTPHeaderField: "retry-after-ms").flatMap { Double($0) }.map { $0 / 1000 }
                ?? http?.value(forHTTPHeaderField: "retry-after").flatMap { Double($0) }
            throw AIError.http(status, code: AIError.code(of: error), message: message, retryAfter: wait)
        }

        var reader = Reader()
        var claude = AnthropicClient.Reader()
        for try await line in bytes.lines {
            try _Concurrency.Task.checkCancellation()
            if provider == .anthropic {
                if try claude.take(line) { onUpdate(claude.result.text) }
            } else if try reader.take(line) {
                onUpdate(reader.result.text)
            }
        }
        if provider == .anthropic { onUsage?(claude.input, claude.output) } else { onUsage?(reader.input, reader.output) }
        return provider == .anthropic ? claude.result : reader.result
    }
}

/// Anthropic's Messages API, as far as it differs: where it is, and how its stream reads.
public enum AnthropicClient {
    static let version = "2026-10-21"

    /// Tests point the client at a local mock (only when the debug channel is on).
    static var endpoint: URL {
        let env = ProcessInfo.processInfo.environment
        if env["MOT_DEBUG_DIR"] != nil, let s = env["MOT_ANTHROPIC_URL"], let u = URL(string: s) { return u }
        return URL(string: "https://api.anthropic.com/v1/messages")!
    }

    /// Reads a message's server-sent events, one line of the stream at a time.
    struct Reader {
        var result = OpenAIClient.Result()
        /// The tokens the message says it took (read and written, thinking included): for measurements only.
        var input = 0, output = 0

        /// Takes a line; true when it added to the text.
        mutating func take(_ line: String) throws -> Bool {
            guard line.hasPrefix("data:"),
                  let object = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any],
                  let type = object["type"] as? String else { return false }
            let usage = object["usage"] as? [String: Any] ?? (object["message"] as? [String: Any])?["usage"] as? [String: Any]
            if let usage {
                if let n = usage["input_tokens"] as? Int {
                    input = n + (usage["cache_read_input_tokens"] as? Int ?? 0) + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                }
                output = usage["output_tokens"] as? Int ?? output
            }
            switch type {
            case "message_start":
                if let model = (object["message"] as? [String: Any])?["model"] as? String, !model.isEmpty { result.model = model }
            case "content_block_delta":
                // (Thinking, where a model cannot do without, comes in deltas of its own kind: not part of the answer.)
                guard let delta = object["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                      let text = delta["text"] as? String, !text.isEmpty else { return false }
                result.text += text
                return true
            case "message_delta":
                switch (object["delta"] as? [String: Any])?["stop_reason"] as? String {
                case "end_turn", "stop_sequence": result.completed = true
                case "refusal": result.refused = true
                default: break      // "max_tokens": cut off at the length limit; the text so far is shown
                }
            case "error":
                let error = object["error"] as? [String: Any]
                throw AIError.stream(code: AIError.code(of: error), message: error?["message"] as? String ?? "")
            default:
                break
            }
            return false
        }
    }
}

/// The API key (OpenAI's or Anthropic's): one Keychain item of Mot's own, written from Settings. Never written to disk.
public enum APIKey {
    public enum Source: Sendable { case own, test }
    static let service = "local.dico.Dico"
    static let account = "openai-api-key"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var cached: String?

    /// Under the debug channel the real Keychain is never consulted: tests bring their own key (or none).
    private static var testKey: String?? {
        let env = ProcessInfo.processInfo.environment
        guard env["MOT_DEBUG_DIR"] != nil else { return nil }
        return .some(env["MOT_OPENAI_KEY"])
    }

    private static var item: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Under the debug channel: nothing is ever stored or read in the Keychain.
    public static var isTesting: Bool { testKey != nil }
    /// Tests: the short form of the key a test "stored" (kept here only).
    private nonisolated(unsafe) static var testHint: String?
    private nonisolated(unsafe) static var hintChecked = false

    /// A key as it may be shown: "sk-…a1B2" — what it starts with, if that is the usual "sk-", and its last four.
    public static func mask(_ key: String) -> String {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.count >= 12 else { return "••••" }
        return (k.hasPrefix("sk-ant-") ? "sk-ant-" : k.hasPrefix("sk-") ? "sk-" : "") + "…" + String(k.suffix(4))
    }

    /// Whose key is stored, without reading it: its short form says ("sk-ant-…"). OpenAI's when there is none.
    public static var provider: AIProvider {
        lock.lock()
        let (testing, test, known, kept) = (testKey, testHint, cached, knownProvider)
        lock.unlock()
        if let testing { return AIProvider.of(key: test ?? testing ?? "") }
        if let known { return AIProvider.of(key: known) }
        if let kept { return kept }
        let found = AIProvider.of(key: hint ?? "")
        lock.lock(); knownProvider = found; lock.unlock()
        return found
    }
    /// What `provider` found in the Keychain (asked once; a key stored or removed since is asked about again).
    private nonisolated(unsafe) static var knownProvider: AIProvider?

    /// Text that can be a key: OpenAI's and Anthropic's begin with "sk-" (another service's key, pasted here by
    /// mistake, would be sent to OpenAI with every question); twenty characters or more, nothing but letters, digits
    /// and the marks keys are made of.
    public static func looksLikeKey(_ text: String) -> Bool {
        text.hasPrefix("sk-") && text.count >= 20 && text.count <= 400 && text.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || "-_.".unicodeScalars.contains($0)) }
    }

    /// The stored key in its short form, without reading the key (macOS never asks here): it is kept with the item
    /// as its comment. Nil when no key is stored, or one stored before that form was kept and not read since.
    public static var hint: String? {
        lock.lock()
        let (testing, test, known) = (testKey != nil, testHint, cached)
        lock.unlock()
        if testing { return test }
        if let known { return mask(known) }
        let (status, found) = copy([kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne], with: KeyStore())
        guard status == errSecSuccess, let attributes = found as? [String: Any],
              let comment = attributes[kSecAttrComment as String] as? String, comment.contains("…"), comment.count <= 12 else { return nil }
        return comment
    }

    /// The item gets its short form if it has none (a key stored by an earlier version): once per run, after the key was read.
    private static func keepHint(of key: String) {
        var query = item
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let attributes = found as? [String: Any],
              (attributes[kSecAttrComment as String] as? String) != mask(key) else { return }
        SecItemUpdate(item as CFDictionary, [kSecAttrComment as String: mask(key)] as CFDictionary)
    }

    /// Where a key is stored, without reading it (so macOS never asks for permission here).
    public static var source: Source? {
        if let test = testKey { return test == nil ? nil : .test }
        return copy([kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne], with: KeyStore()).status == errSecSuccess ? .own : nil
    }

    /// Reads the key; macOS may ask the user to allow it. Call off the main thread.
    public static func read() -> String? {
        if let test = testKey { return test }
        lock.lock()
        let (known, stored) = (cached, saves)
        lock.unlock()
        if let known { return known }
        // Not under the lock: macOS may hold this call for as long as its question to the user is up, and the
        // settings (the key's short form, a key being stored) take the lock on the main thread.
        guard let key = Self.stored(with: KeyStore()) else { return nil }
        lock.lock()
        // (A key stored or removed meanwhile is the one that counts.)
        let current = saves == stored
        if current { cached = key }
        let check = current && !hintChecked
        if check { hintChecked = true }
        lock.unlock()
        if check { keepHint(of: key) }
        return key
    }
    /// Counts the keys stored or removed in this run.
    private nonisolated(unsafe) static var saves = 0

    /// Stores the key (nil or empty removes it).
    @discardableResult
    public static func save(_ key: String?) -> Bool {
        let key = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock(); defer { lock.unlock() }
        // (Tests store nothing: only the short form is kept, for the settings to show.)
        if testKey != nil { testHint = (key ?? "").isEmpty ? nil : mask(key!); return true }
        saves += 1
        knownProvider = nil
        guard put(key, with: KeyStore()) else {
            // (Not stored, or not removed: what the Keychain holds is asked again.)
            cached = nil
            return false
        }
        cached = (key ?? "").isEmpty ? nil : key
        if cached != nil { hintChecked = true }
        return true
    }

    /// The Keychain's calls that `put` and `stored` make (tests bring their own: the real Keychain is not theirs).
    struct KeyStore {
        var update: ([String: Any], [String: Any]) -> OSStatus = { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) }
        var add: ([String: Any]) -> OSStatus = { SecItemAdd($0 as CFDictionary, nil) }
        var delete: ([String: Any]) -> OSStatus = { SecItemDelete($0 as CFDictionary) }
        var copy: ([String: Any]) -> (status: OSStatus, found: CFTypeRef?) = { query in
            var found: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &found)
            return (status, found)
        }
    }
    /// Where a new key waits while the one before is taken away (see `put`).
    static let pendingAccount = account + ".pending"
    private static var pendingItem: [String: Any] {
        var pending = item
        pending[kSecAttrAccount as String] = pendingAccount
        return pending
    }

    /// The key's item asked for: the one under its name; where there is none, the one beside it — a change that could
    /// not be finished leaves the key there (see `put`). (One under the name that cannot be read is not passed over.)
    static func copy(_ asked: [String: Any], with store: KeyStore) -> (status: OSStatus, found: CFTypeRef?) {
        var result: (status: OSStatus, found: CFTypeRef?) = (errSecItemNotFound, nil)
        for query in [item, pendingItem] {
            result = store.copy(query.merging(asked) { $1 })
            if result.status != errSecItemNotFound { break }
        }
        return result
    }

    /// The key stored (macOS may ask the user to allow it to be read).
    static func stored(with store: KeyStore) -> String? {
        let (status, found) = copy([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne], with: store)
        guard status == errSecSuccess, let data = found as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    /// Stores the key, or removes it (nil or empty). False where the Keychain refused: the key that was there is
    /// then still there — it is never taken away before the new one is safely stored. True: the key read is the new one.
    static func put(_ key: String?, with store: KeyStore) -> Bool {
        let pending = pendingItem
        guard let key, !key.isEmpty else {
            // Removed: beside its name first (a change that could not be finished may have left a key there), then
            // under it. (None was there: done.) Refused beside it: nothing is taken away, and that is said — taken from
            // under its name first, the one beside it was left the only key, and read: a key the user had been told
            // was not stored (the review of d647276, R16).
            let beside = store.delete(pending)
            guard beside == errSecSuccess || beside == errSecItemNotFound else { return false }
            let named = store.delete(item)
            return named == errSecSuccess || named == errSecItemNotFound
        }
        let new: [String: Any] = [kSecValueData as String: Data(key.utf8), kSecAttrLabel as String: "Dico API Key",
                                  kSecAttrComment as String: mask(key)]
        // In the place of the one before, where there is one: a key that cannot be stored leaves that one as it was.
        // (Stored: a key a change before it left beside it goes.)
        let status = store.update(item, new)
        if status == errSecSuccess { _ = store.delete(pending); return true }
        if status == errSecItemNotFound {
            guard store.add(item.merging(new) { $1 }) == errSecSuccess else { return false }
            _ = store.delete(pending)
            return true
        }
        // It cannot be changed in its place (an item another build of the app made). The new key is stored beside it
        // first; only once it is there is the old one taken away, and the new one given its name. Whatever is refused
        // on the way, the old key is left as it was. (Taken away first, a refusal after it left no key at all.)
        _ = store.delete(pending)
        guard store.add(pending.merging(new) { $1 }) == errSecSuccess else { return false }
        let gone = store.delete(item)
        guard gone == errSecSuccess || gone == errSecItemNotFound else {
            // (The new one not taken away either: emptied, so that it is never read as a key.)
            if store.delete(pending) != errSecSuccess { _ = store.update(pending, [kSecValueData as String: Data()]) }
            return false
        }
        if store.update(pending, [kSecAttrAccount as String: account]) == errSecSuccess { return true }
        // (Not renamed: stored under its name, and the one beside it taken away. Neither: it stays beside it, the only
        // key there, and is read from there — `copy`. The one before is gone either way, as asked.)
        if store.add(item.merging(new) { $1 }) == errSecSuccess { _ = store.delete(pending) }
        return true
    }
}

/// Answers already paid for: the same question about the same text is answered from here.
public final class AICache: @unchecked Sendable {
    private struct Entry: Codable { var answer: AI.Answer; var model: String; var time: Date }
    public static let limit = 3000
    private let url: URL
    private let lock = NSLock()
    private var entries: [String: Entry]

    public init(root: URL) {
        url = root.appendingPathComponent("ai-cache.json")
        Self.writer.sync {}   // (what was stored a moment ago, on its way to the disk, is read too)
        entries = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: url))) ?? [:]
    }

    static func key(model: AIModel, task: AI.Task) -> String {
        // (The language of the answers: GPT's are in English — none kept from when they were in Chinese is given again —
        // and Claude's in Chinese.)
        // (A word asked about from a page of one language is not the word of the other: "pain". Without a language, the key
        // is what it was.)
        let raw = ([model.id, Self.language(of: model), task.name, task.text, task.sentence ?? ""] + (task.language.map { ["lang=" + $0] } ?? []))
            .joined(separator: "\u{1}")
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The language a model is asked to answer in.
    static func language(of model: AIModel) -> String { model.provider == .anthropic ? "zh" : "en" }

    public func answer(model: AIModel, task: AI.Task) -> AI.Answer? {
        lock.lock(); defer { lock.unlock() }
        return entries[Self.key(model: model, task: task)]?.answer
    }

    public func store(_ answer: AI.Answer, model: AIModel, task: AI.Task) {
        lock.lock()
        entries[Self.key(model: model, task: task)] = Entry(answer: answer, model: model.id, time: Date())
        if entries.count > Self.limit {
            for (k, _) in entries.sorted(by: { $0.value.time < $1.value.time }).prefix(entries.count - Self.limit) { entries[k] = nil }
        }
        let snapshot = entries
        lock.unlock()
        // (Written away from the caller — the main thread —: up to 3000 answers, a hitch after each one written there.
        // One write after another, the last one last.)
        let url = self.url
        Self.writer.async { if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) } }
    }

    private static let writer = DispatchQueue(label: "mot.ai-cache", qos: .utility)
    /// The answers stored so far are on the disk (the app quitting).
    public static func flush() { writer.sync {} }
}
