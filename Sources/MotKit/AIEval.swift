import Foundation

/// Measures models on fixture sentences (`Mot --ai-eval spec.json out.json`), for choosing the default model and
/// checking what each model accepts. The key is the one stored from Settings, read here inside Mot's own program
/// (or `MOT_EVAL_KEY`): it is neither printed nor written, and should a server's message repeat it, it is struck out.
/// Nothing but the spec's own sentences goes out. Not under the debug channel (whose key and servers are stand-ins).
public enum AIEval {
    private final class Marks: @unchecked Sendable {
        let lock = NSLock()
        var first: Double?, meaning: Double?, updates = 0, input = 0, output = 0
    }

    public static func run(spec: URL, out: URL) async -> Int32 {
        var report: [String: Any] = [:]
        func finish(_ code: Int32) -> Int32 {
            let data = (try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
            try? data.write(to: out)
            return code
        }
        let env = ProcessInfo.processInfo.environment
        guard env["MOT_DEBUG_DIR"] == nil else { report["error"] = "not under the debug channel"; return finish(2) }
        guard let data = try? Data(contentsOf: spec), let s = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runs = s["runs"] as? [[String: Any]] else { report["error"] = "the spec cannot be read"; return finish(2) }
        let given = env["MOT_EVAL_KEY"].flatMap { $0.isEmpty ? nil : $0 }
        guard let key = given ?? APIKey.read() else { report["error"] = "no key stored"; return finish(3) }
        let provider = AIProvider.of(key: key)
        report["provider"] = provider.name
        if let want = s["provider"] as? String, want != provider.name {
            report["error"] = "the key is \(provider.name)'s, the spec asks for \(want)"; return finish(4)
        }
        func clean(_ text: String) -> String { text.replacingOccurrences(of: key, with: "«key»") }
        var results: [[String: Any]] = []
        for run in runs {
            guard let id = run["model"] as? String, let name = run["task"] as? String, let text = run["text"] as? String else { continue }
            let sentence = run["sentence"] as? String
            let task: AI.Task = name == "translate" ? .translate(text) : name == "context" ? .context(text, sentence: sentence ?? "") : .word(text, sentence: sentence)
            let model = AIModel(id: id, name: id, effort: run["effort"] as? String ?? (provider == .anthropic ? "" : "none"),
                                provider: provider, thinking: run["thinking"] as? String)
            var body = AI.request(model: model, task: task)
            // What a run changes in the request itself (null takes a field out).
            if let extra = run["extra"] as? [String: Any], var object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                for (k, v) in extra { if v is NSNull { object[k] = nil } else { object[k] = v } }
                body = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? body
            }
            var row: [String: Any] = ["label": run["label"] as? String ?? "", "model": id, "task": name, "text": text]
            let marks = Marks()
            let start = Date()
            do {
                let result = try await OpenAIClient.stream(key: key, body: body, provider: provider, onUsage: { i, o in
                    marks.lock.lock(); marks.input = i; marks.output = o; marks.lock.unlock()
                }) { text in
                    let t = Date().timeIntervalSince(start)
                    let has = !AI.parse(text).meaning.isEmpty
                    marks.lock.lock()
                    marks.updates += 1
                    if marks.first == nil { marks.first = t }
                    if has, marks.meaning == nil { marks.meaning = t }
                    marks.lock.unlock()
                }
                let answer = AI.parse(result.text)
                row["total"] = Date().timeIntervalSince(start)
                row["raw"] = clean(result.text)
                row["answer"] = ["term": answer.term, "ipa": answer.ipa, "meaning": answer.meaning, "sentence": answer.sentence, "note": answer.note]
                row["answered"] = result.model
                row["completed"] = result.completed
                row["refused"] = result.refused
            } catch let error as AIError {
                row["total"] = Date().timeIntervalSince(start)
                row["shown"] = error.description(for: provider) ?? ""
                if case .http(let status, let code, let message, _) = error { row["status"] = status; row["code"] = code; row["message"] = clean(String(message.prefix(400))) }
                if case .stream(let code, let message) = error { row["code"] = code; row["message"] = clean(String(message.prefix(400))) }
                row["error"] = true
            } catch {
                row["total"] = Date().timeIntervalSince(start)
                row["shown"] = clean(error.localizedDescription)
                row["error"] = true
            }
            marks.lock.withLock {
                if let t = marks.first { row["first"] = t }
                if let t = marks.meaning { row["firstMeaning"] = t }
                row["updates"] = marks.updates; row["input"] = marks.input; row["output"] = marks.output
            }
            results.append(row)
            report["results"] = results
            _ = finish(0)       // (what there is so far, should the run be broken off)
            try? await _Concurrency.Task.sleep(nanoseconds: 300_000_000)
        }
        report["done"] = true
        return finish(0)
    }
}
