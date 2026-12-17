import AppKit
import MotCore
import MotKit
import os

/// Asks GPT or Claude (whose key is stored) and streams the answer into an article view's card.
@MainActor
final class Assistant {
    let cache: AICache
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var tickets: [ObjectIdentifier: UUID] = [:]
    /// The question on its way in each view: what is asked, of which model, on which page.
    private var flying: [ObjectIdentifier: (task: AI.Task, model: String, epoch: Int)] = [:]
    /// Tests: every request made (task name, text, sentence).
    var onRequest: (([String: Any]) -> Void)?

    init(root: URL) { cache = AICache(root: root) }

    /// A key is stored somewhere (it is not read until the first question).
    var isConfigured: Bool { APIKey.source != nil }

    /// The card before the first words arrive: it holds the place, so a popup opens at about its final height.
    func placeholder(for task: AI.Task, top: Bool = false) -> AICard {
        var c = AICard()
        let model = AI.model
        c.busy = true
        c.service = model.provider.name
        c.model = model.name
        c.top = top
        // (Asked from a page of one language: the card is that page's — the other language's page does not show it.)
        c.language = task.language ?? ""
        // Room for the answer, in lines: a translation takes about a line per 65 letters of the sentence; a label and the
        // line under it about two. GPT answers in English and does not put a sentence in English into English again: it
        // gets no room. Claude answers in Chinese (as in Mot): every sentence is put into Chinese, and its meanings are short.
        func lines(_ text: String, per: Double) -> Double { max(1, (Double(text.count) / per).rounded(.up)) }
        let chinese = model.provider == .anthropic
        func translated(_ sentence: String?) -> String? {
            chinese ? sentence : sentence.flatMap { Morphology.language(of: $0, allowed: ["en", "fr"]) == "en" ? nil : $0 }
        }
        switch task {
        case .word(_, let sentence, _):
            c.sentenceLabel = "Sentence"
            c.reserve = (chinese ? 2 : 2.5) + (translated(sentence).map { 1.1 + lines($0, per: 65) } ?? 0)
        case .context(_, let sentence):
            c.meaningLabel = "In this sentence"; c.sentenceLabel = "Sentence"
            c.reserve = 2.2 + (translated(sentence).map { 1.1 + lines($0, per: 65) } ?? 0)
        case .translate(let t):
            if WordAt.isCJK(t) {
                c.meaningLabel = "English"; c.sentenceLabel = "Français"
                c.reserve = 2.2 + 2 * lines(t, per: 18)
            } else {
                c.reserve = lines(t, per: 65)
            }
        }
        return c
    }

    func cancel(in view: ArticleView) {
        let id = ObjectIdentifier(view)
        tasks[id]?.cancel()
        tasks[id] = nil
        tickets[id] = nil
        flying[id] = nil
    }

    /// The answer to this is on its way to the page `view` shows.
    func isAsking(_ task: AI.Task, in view: ArticleView) -> Bool {
        let id = ObjectIdentifier(view)
        guard tasks[id] != nil, let f = flying[id] else { return false }
        return f.task == task && f.model == AI.model.id && f.epoch == view.aiEpoch
    }

    /// Shows the card in `view` and fills it: from the cache when this was asked before, else from the API.
    func ask(_ task: AI.Task, in view: ArticleView, top: Bool = false) {
        // The same question, on its way to this very page (asked by itself a moment ago, and now by hand; a second
        // press): it goes on. Sent again, the service would have been asked — and paid — twice for one answer.
        if isAsking(task, in: view) { return }
        cancel(in: view)
        let model = AI.model
        var card = placeholder(for: task, top: top)
        func fill(_ a: AI.Answer) {
            card.term = a.term; card.ipa = a.ipa; card.meaning = a.meaning; card.sentence = a.sentence; card.note = a.note
        }
        // (An answer kept from before that does not answer it — no meaning — is not given again: it is asked anew.)
        if let cached = cache.answer(model: model, task: task), AI.answers(task, with: cached) {
            fill(cached)
            card.busy = false
            view.showAI(card)
            onRequest?(["task": task.name, "text": task.text, "sentence": task.sentence ?? "", "cached": true])
            return
        }
        view.showAI(card)
        onRequest?(["task": task.name, "text": task.text, "sentence": task.sentence ?? "", "cached": false, "model": model.id])
        let id = ObjectIdentifier(view)
        let ticket = UUID()
        tickets[id] = ticket
        let epoch = view.aiEpoch
        flying[id] = (task, model.id, epoch)
        let cache = self.cache
        let base = card
        tasks[id] = Task { [weak self, weak view] in
            var card = base
            var provider = model.provider
            /// What has come of the answer so far (written as it streams in, read should the stream fail).
            let streamed = OSAllocatedUnfairLock(initialState: "")
            @MainActor func current() -> ArticleView? {
                guard let self, let view, self.tickets[id] == ticket, view.aiEpoch == epoch else { return nil }
                return view
            }
            do {
                // Reading the key may put up the system's Keychain prompt: never on the main thread.
                guard let key = await Task.detached(operation: { APIKey.read() }).value else { throw AIError.noKey }
                // The key itself says whose it is. (Should its short form have said otherwise, or not been there
                // to say: that provider's model.)
                provider = AIProvider.of(key: key)
                let used = provider == model.provider ? model : AI.model(of: provider)
                card.service = provider.name
                card.model = used.name
                let shown = card
                let result = try await OpenAIClient.stream(key: key, body: AI.request(model: used, task: task), provider: provider) { text in
                    streamed.withLock { $0 = text }
                    let answer = AI.parse(text)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let view = current() else { return }
                            var c = shown
                            c.term = answer.term; c.ipa = answer.ipa; c.meaning = answer.meaning
                            c.sentence = answer.sentence; c.note = answer.note
                            view.showAI(c)
                        }
                    }
                }
                let answer = AI.parse(result.text)
                card.term = answer.term; card.ipa = answer.ipa; card.meaning = answer.meaning
                card.sentence = answer.sentence; card.note = answer.note
                card.busy = false
                // Should another model have answered than the one asked: say which.
                if !result.model.isEmpty, !result.model.hasPrefix(used.id) {
                    card.model = AI.models(of: provider).first { result.model.hasPrefix($0.id) }?.name ?? result.model
                }
                if result.refused { card.error = "\(provider.name) didn't answer this" }
                else if answer.isEmpty { card.error = "No answer came back" }
                // (Said to be complete, and whole: its object closed — and what was asked is in it. A service may say it
                // is done with the answer still inside a string, or with its fields left out.)
                else if result.completed, AI.isComplete(result.text) {
                    if AI.answers(task, with: answer) { cache.store(answer, model: used, task: task) }
                    else { card.error = "The answer was incomplete. ⌘↩ asks again." }
                }
                // (Stopped at the length limit, the connection ended, or what came is not whole: what came stays, and
                // says it is not all. It is not kept: asked again, it is asked anew.)
                else { card.error = "The answer was cut short. ⌘↩ asks again." }
                current()?.showAI(card)
            } catch is CancellationError {
            } catch let e as URLError where e.code == .cancelled {
            } catch {
                card.busy = false
                // (Failed halfway — the service overloaded, the connection lost —: what came stays, the error under it,
                // as for an answer cut short. It is not kept. The card was emptied to the error alone, and shrank.)
                let partial = AI.parse(streamed.withLock { $0 })
                if !partial.isEmpty {
                    card.term = partial.term; card.ipa = partial.ipa; card.meaning = partial.meaning
                    card.sentence = partial.sentence; card.note = partial.note
                }
                card.error = (error as? AIError)?.description(for: provider)
                    ?? (error is URLError ? "Couldn't connect to the internet" : error.localizedDescription)
                current()?.showAI(card)
            }
            if let self, self.tickets[id] == ticket { self.tasks[id] = nil; self.flying[id] = nil }
        }
    }
}
