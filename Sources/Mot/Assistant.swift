import AppKit
import MotCore
import MotKit
import os

/// A page an answer is shown on: the dictionaries' page of the window, or of the popup.
@MainActor
protocol AIPage: AnyObject {
    /// Raised with each new page shown: an answer on its way to the page before is not this one's.
    var aiEpoch: Int { get }
    /// The page shows a card: an answer, one on its way, or why none came.
    var showsAI: Bool { get }
    func showAI(_ card: AICard?)
}
extension ArticleView: AIPage {}

/// Asks GPT or Claude (whose key is stored) and streams the answer into an article view's card.
@MainActor
final class Assistant {
    /// How the service is reached. (Tests put their own in its place: nothing leaves the machine.)
    struct Service: Sendable {
        /// Reading the key may put up the system's Keychain prompt: never called on the main thread.
        var key: @Sendable () -> String? = { APIKey.read() }
        var stream: @Sendable (_ key: String, _ body: Data, _ provider: AIProvider, _ onUpdate: @escaping @Sendable (String) -> Void) async throws -> OpenAIClient.Result = { key, body, provider, onUpdate in
            try await OpenAIClient.stream(key: key, body: body, provider: provider, onUpdate: onUpdate)
        }
    }

    /// A question on its way to the service. It is asked once, for however many pages wait for its answer: the window
    /// and the popup, asked the same thing within the same second or two, each sent it — two answers paid for, of one
    /// question (the review of 002d542, G12).
    @MainActor
    private final class Flight {
        /// What makes it the same question: what is asked — the kind, the text, its sentence, the page's language —
        /// and of which model (whose is the service).
        struct Key: Hashable {
            let task: AI.Task
            let model: String
        }
        /// A page that waits for the answer, as it stood when it asked.
        struct Listener {
            weak var page: (any AIPage)?
            let epoch: Int
            /// The page's own card: where it stands on that page, the room held for it.
            let card: AICard
        }
        /// What has come of the answer so far: the same for every page.
        struct News {
            var service: String
            var model: String
            var answer = AI.Answer()
            var busy = true
            var error = ""
        }
        let key: Key
        var listeners: [ObjectIdentifier: Listener] = [:]
        var news: News?
        /// Asked anew about an answer that is kept: that answer. Should nothing come of the question, it is still
        /// the one shown, and the one kept.
        var kept: AI.Answer?
        var work: Task<Void, Never>?
        /// Over: what still comes of its stream (an update handed to the main thread before the end) is not shown.
        var landed = false

        init(key: Key) { self.key = key }

        func card(for listener: Listener) -> AICard {
            var c = listener.card
            guard let n = news else { return c }
            c.service = n.service; c.model = n.model
            c.term = n.answer.term; c.ipa = n.answer.ipa; c.meaning = n.answer.meaning
            c.sentence = n.answer.sentence; c.note = n.answer.note
            c.busy = n.busy; c.error = n.error
            return c
        }

        /// Every page that still shows what it asked from is given what has come.
        func tell(_ news: News) {
            guard !landed else { return }
            self.news = news
            for l in listeners.values {
                if let page = l.page, page.aiEpoch == l.epoch { page.showAI(card(for: l)) }
            }
        }
    }

    let cache: AICache
    var service = Service()
    private var flights: [Flight.Key: Flight] = [:]
    /// The question each page waits for.
    private var waiting: [ObjectIdentifier: Flight.Key] = [:]
    /// The question each page was last given what came of — an answer kept, one come whole, one cut short, an error —,
    /// and the page it was given on.
    private var given: [ObjectIdentifier: (key: Flight.Key, epoch: Int)] = [:]
    /// Tests: every request made (task name, text, sentence) — "shared": answered by a request already on its way.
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

    /// The page waits for no answer any more. The question goes on while another page waits for it.
    func cancel(in page: any AIPage) {
        let id = ObjectIdentifier(page)
        guard let key = waiting.removeValue(forKey: id), let flight = flights[key] else { return }
        flight.listeners[id] = nil
        guard flight.listeners.isEmpty else { return }
        flight.work?.cancel()
        flights[key] = nil
    }

    /// The question the card of the page `page` shows is about: the one whose answer is on its way to it, or the one it
    /// was last given what came of. What ⌘↩ asks once more on a page that has nothing else to ask about.
    func question(in page: any AIPage) -> AI.Task? {
        let id = ObjectIdentifier(page)
        if let key = waiting[id], let listener = flights[key]?.listeners[id] { return listener.epoch == page.aiEpoch ? key.task : nil }
        guard page.showsAI, let last = given[id], last.epoch == page.aiEpoch else { return nil }
        return last.key.task
    }

    /// The answer to this is on its way to the page `page` shows.
    func isAsking(_ task: AI.Task, in page: any AIPage) -> Bool {
        let id = ObjectIdentifier(page)
        guard let key = waiting[id], key == Flight.Key(task: task, model: AI.model.id),
              let listener = flights[key]?.listeners[id] else { return false }
        return listener.epoch == page.aiEpoch
    }

    /// Shows the card in `page` and fills it: from the cache when this was asked before, else from the API.
    /// - Parameter named: asked for by name — ⌘↩, the AI button —, not by itself. Asked so about the answer the page
    ///   shows already (the key pressed again on it), the question is sent anew, once, and what comes whole takes the
    ///   place of the answer kept. (The review of e2174df, H14: an answer beside the question — a card about
    ///   "motorcycle" where "basket" was asked — was whole, so it was kept, and every ⌘↩ gave it again: nothing
    ///   asked the service a second time. What an answer is about is not judged here: a word's dictionary form, a
    ///   misspelt word put right, a translation are other words than the one asked, rightly.)
    func ask(_ task: AI.Task, in page: any AIPage, top: Bool = false, named: Bool = false) {
        // The same question, on its way to this very page (asked by itself a moment ago, and now by hand; a second
        // press): it goes on. Sent again, the service would have been asked — and paid — twice for one answer.
        if isAsking(task, in: page) { return }
        let id = ObjectIdentifier(page)
        let model = AI.model
        let key = Flight.Key(task: task, model: model.id)
        // (Whatever else the page waited for is left. The same question, asked from the page it showed before: that
        // one goes on, for this page.)
        if waiting[id] != key { cancel(in: page) }
        var card = placeholder(for: task, top: top)
        // (An answer kept from before that does not answer it — no meaning — is not given again: it is asked anew.)
        let kept = cache.answer(model: model, task: task).flatMap { AI.answers(task, with: $0) ? $0 : nil }
        let anew = named && page.showsAI && given[id].map { $0.key == key && $0.epoch == page.aiEpoch } == true
        // (The card with a whole answer in it, asked anew, stays as tall as it is. Asked again after an error, or an
        // answer cut short, it has the room of an answer, as the first time.)
        card.again = anew && kept != nil
        if let cached = kept, !anew {
            cancel(in: page)
            card.term = cached.term; card.ipa = cached.ipa; card.meaning = cached.meaning; card.sentence = cached.sentence; card.note = cached.note
            card.busy = false
            page.showAI(card)
            given[id] = (key, page.aiEpoch)
            onRequest?(["task": task.name, "text": task.text, "sentence": task.sentence ?? "", "cached": true])
            return
        }
        given[id] = nil
        let listener = Flight.Listener(page: page, epoch: page.aiEpoch, card: card)
        // Asked already — from the other window —, and not answered yet: this page waits for that answer, and shows
        // what has come of it.
        if let flight = flights[key] {
            flight.listeners[id] = listener
            waiting[id] = key
            page.showAI(flight.card(for: listener))
            onRequest?(["task": task.name, "text": task.text, "sentence": task.sentence ?? "", "cached": false, "shared": true, "model": model.id])
            return
        }
        page.showAI(card)
        onRequest?(["task": task.name, "text": task.text, "sentence": task.sentence ?? "", "cached": false, "model": model.id]
                   .merging(kept == nil ? [:] : ["again": true]) { a, _ in a })
        let flight = Flight(key: key)
        flight.kept = kept
        flight.listeners[id] = listener
        flights[key] = flight
        waiting[id] = key
        let cache = self.cache
        let service = self.service
        flight.work = Task { [weak self] in
            var news = Flight.News(service: model.provider.name, model: model.name)
            var provider = model.provider
            /// What has come of the answer so far (written as it streams in, read should the stream fail).
            let streamed = OSAllocatedUnfairLock(initialState: "")
            /// The last of it: told to the pages that wait (nothing, for a question no page waits for any more), and
            /// the question is no longer on its way — asked again, it is asked anew.
            @MainActor func land(_ last: Flight.News?) {
                var last = last
                // (Asked anew, and nothing to show came of it — no connection, refused, cut short before its first
                // words —: the answer that was there is there again, the error under it.)
                if let kept = flight.kept, let n = last, n.answer.meaning.isEmpty, n.answer.sentence.isEmpty, n.answer.note.isEmpty { last?.answer = kept }
                if let last { flight.tell(last) }
                flight.landed = true
                guard let self, self.flights[key] === flight else { return }
                self.flights[key] = nil
                for (id, listener) in flight.listeners where self.waiting[id] == key {
                    self.waiting[id] = nil
                    self.given[id] = (key, listener.epoch)
                }
            }
            do {
                // Reading the key may put up the system's Keychain prompt: never on the main thread.
                guard let secret = await Task.detached(operation: { service.key() }).value else { throw AIError.noKey }
                // The key itself says whose it is. (Should its short form have said otherwise, or not been there
                // to say: that provider's model.)
                provider = AIProvider.of(key: secret)
                let used = provider == model.provider ? model : AI.model(of: provider)
                news.service = provider.name
                news.model = used.name
                let shown = news
                let result = try await service.stream(secret, AI.request(model: used, task: task), provider) { text in
                    streamed.withLock { $0 = text }
                    let answer = AI.parse(text)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            var n = shown
                            n.answer = answer
                            flight.tell(n)
                        }
                    }
                }
                let answer = AI.parse(result.text)
                news.answer = answer
                news.busy = false
                // Should another model have answered than the one asked: say which.
                if !result.model.isEmpty, !result.model.hasPrefix(used.id) {
                    news.model = AI.models(of: provider).first { result.model.hasPrefix($0.id) }?.name ?? result.model
                }
                if result.refused { news.error = "\(provider.name) didn't answer this" }
                else if answer.isEmpty { news.error = "No answer came back" }
                // (Said to be complete, and whole: its object closed — and what was asked is in it. A service may say it
                // is done with the answer still inside a string, or with its fields left out.)
                else if result.completed, AI.isComplete(result.text) {
                    if AI.answers(task, with: answer) { cache.store(answer, model: used, task: task) }
                    else { news.error = "The answer was incomplete. ⌘↩ asks again." }
                }
                // (Stopped at the length limit, the connection ended, or what came is not whole: what came stays, and
                // says it is not all. It is not kept: asked again, it is asked anew.)
                else { news.error = "The answer was cut short. ⌘↩ asks again." }
                land(news)
            } catch is CancellationError {
                land(nil)
            } catch let e as URLError where e.code == .cancelled {
                land(nil)
            } catch {
                news.busy = false
                // (Failed halfway — the service overloaded, the connection lost —: what came stays, the error under it,
                // as for an answer cut short. It is not kept. The card was emptied to the error alone, and shrank.)
                let partial = AI.parse(streamed.withLock { $0 })
                if !partial.isEmpty { news.answer = partial }
                news.error = (error as? AIError)?.description(for: provider)
                    ?? (error is URLError ? "Couldn't connect to the internet" : error.localizedDescription)
                land(news)
            }
        }
    }
}
