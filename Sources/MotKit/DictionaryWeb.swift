import AppKit
import WebKit
import MotCore

/// Serves dictionary content to web views over a private scheme:
///   mot://app/shell.html              page hosting one iframe per article
///   mot://app/d/<dict>/?a=<token>     an article (registered in memory just before display)
///   mot://app/d/<dict>/<path>         a file of that dictionary (.mdd resources, its folder, its bundle)
/// Every article gets its own iframe, so a dictionary's CSS and scripts can't affect the others,
/// and relative URLs inside an article resolve to that dictionary's files.
public final class DictionarySchemeHandler: NSObject, WKURLSchemeHandler {
    public static let scheme = "mot"
    let library: Library
    private struct Registered {
        let article: MotDictionary.Article
        let showHeadword: Bool
    }
    private var articles: [String: Registered] = [:]
    private var order: [String] = []
    private var counter = 0

    public init(library: Library) { self.library = library }

    /// Registers an article and returns the iframe URL that shows it.
    /// - Parameters:
    ///   - showHeadword: the article's headword differs from the one in the header (or several articles are shown).
    ///   - find: expressions to highlight inside the article (the first one found is scrolled to).
    public func url(for article: MotDictionary.Article, in dictionary: MotDictionary,
                    showHeadword: Bool = false, find: [String] = []) -> String {
        counter += 1
        let token = "\(counter)"
        articles[token] = Registered(article: article, showHeadword: showHeadword)
        order.append(token)
        if order.count > 400 { articles[order.removeFirst()] = nil }
        var items = [URLQueryItem(name: "a", value: token)]
        // hl: the looked-up expression is there (marked); at: where to start reading (a link's place).
        if let anchor = article.anchor { items.append(URLQueryItem(name: article.marksAnchor ? "hl" : "at", value: anchor)) }
        if !find.isEmpty, let json = try? JSONSerialization.data(withJSONObject: find) {
            items.append(URLQueryItem(name: "find", value: String(data: json, encoding: .utf8)))
        }
        var c = URLComponents()
        c.scheme = Self.scheme
        c.host = "app"
        c.path = "/d/\(dictionary.id)/"
        c.queryItems = items
        return c.string ?? "mot://app/d/\(dictionary.id)/?a=\(token)"
    }

    public func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.first == "shell.html" {
            respond(task, url, Data(Shell.html.utf8), "text/html")
            return
        }
        guard parts.count >= 2, parts[0] == "d", let dict = library.dictionary(parts[1]) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        if parts.count == 2, let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "a" })?.value, let r = articles[token] {
            let (data, mime) = Self.document(for: r.article, in: dict, showHeadword: r.showHeadword)
            respond(task, url, data, mime)
            return
        }
        let path = parts.dropFirst(2).joined(separator: "/")
        if Self.idleScripts.contains((path as NSString).lastPathComponent.lowercased()) {
            respond(task, url, Data(), "application/javascript")
            return
        }
        guard !path.isEmpty, let data = dict.resource(path) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        var bytes = data
        let mime = Self.mimeType(path)
        if mime == "text/css", let css = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
            bytes = Data(Self.rewriteFileURLs(css).utf8)
        }
        if let slow = Self.debugSlow, path.lowercased().hasSuffix(slow.suffix) {
            let id = ObjectIdentifier(task)
            late.insert(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + slow.seconds) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.late.remove(id) != nil else { return }
                    self.respond(task, url, bytes, mime)
                }
            }
            return
        }
        respond(task, url, bytes, mime)
    }

    /// Tests: files whose path ends so are answered this much later.
    public static var debugSlow: (suffix: String, seconds: TimeInterval)?
    private var late: Set<ObjectIdentifier> = []

    public func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { late.remove(ObjectIdentifier(task)) }

    private func respond(_ task: WKURLSchemeTask, _ url: URL, _ data: Data, _ mime: String) {
        var headers = ["Content-Type": mime, "Content-Length": "\(data.count)", "Cache-Control": "max-age=600",
                       "Access-Control-Allow-Origin": "*"]
        if mime.hasPrefix("text/") || mime.hasSuffix("javascript") || mime.hasSuffix("xml") { headers["Content-Type"] = mime + "; charset=utf-8" }
        if mime == "text/html" { headers["Content-Security-Policy"] = Self.contentPolicy }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    /// What a page may load: the dictionaries' own files, and nothing from the network. A
    /// dictionary's scripts come with it from whoever made the file, and run next to what the
    /// user is reading (one of the three in use offers to send an entry to translation services).
    // (A link to a recording or to another entry is a request to the app, which a frame makes by
    // going there: those may be asked for, and the app answers them itself.)
    static let contentPolicy = "default-src mot: data: blob: 'unsafe-inline' 'unsafe-eval'; "
        + "frame-src mot: data: blob: sound: entry: bword: x-dictionary:; form-action 'none'; base-uri mot:"
    static let policyTag = "<meta http-equiv=\"Content-Security-Policy\" content=\"\(contentPolicy)\">"

    /// Scripts of dictionaries that have nothing to do in Mot's pages, answered with an empty file:
    /// the switch between an entry's two Chinese scripts (one is shown, see `OxfordPages`), a
    /// search bar of the dictionary's own on top of every entry, and a translator that needs the
    /// network.
    static let idleScripts: Set<String> = ["hkoup-script-control.js", "hkoup-search.js", "fdig_translation.js"]

    static func mimeType(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "css": return "text/css"
        case "js": return "application/javascript"
        case "html", "htm": return "text/html"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "bmp": return "image/bmp"
        case "ico": return "image/x-icon"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "ogg", "oga", "opus", "spx": return "audio/ogg"
        case "m4a", "aac": return "audio/mp4"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default: return "application/octet-stream"
        }
    }

    /// Some dictionaries point at their own files with file:// URLs ("file://sound.png").
    static func rewriteFileURLs(_ s: String) -> String {
        guard s.contains("file://") else { return s }
        return s.replacingOccurrences(of: "file:///", with: "").replacingOccurrences(of: "file://", with: "")
    }

    // MARK: Article documents

    /// Body text 15 px with 20 px side margins everywhere; the web view's page zoom scales it.
    /// A dictionary's own animations end at once, in their final state: a page that loads out of view (below another
    /// dictionary) has its animations stopped by WebKit at their first frame — Webster's 0.2 s fade-in stayed at an
    /// opacity of 0.014, its text all but invisible, even once scrolled to.
    ///
    /// The band of an expression found (`hit`) lies under the letters beside it too: over them, as wide as it is, it covered
    /// part of the "t" in "<b>at</b> all" and of the apostrophe in "qu'au moins". (On a ground as light as it is: `level` in
    /// `Shell.frameScript`, which also gives an entry room for the band of its first line — at once, though a dictionary have
    /// everything glide: measured on its way, it would be given anew.)
    ///
    /// The `fdig` rules set right what stands off centre, or cut, in Webster's own style (measured on its pages):
    /// the signs in its buttons and pronunciation pills; the senses' numbers, 2 px above their line, and those of two
    /// digits cut off by the edge of the body, which now reaches 8 px further out; a section's name at the right
    /// ("Verb"), off the baseline of the heading beside it by an amount of its own for each kind of heading; a word's
    /// heading, all but touching the bar over it; the gap over the first paragraph of a usage or synonym note, and over
    /// the heading and round the paragraphs of a box opened from the strip at the end, where the box has its own room
    /// already. The `t-fold` rules do the same for the Oxford Advanced's folding headings ("▸ VERB FORMS"): their
    /// triangle, a letter of the font's, hung below the capitals, and the open one, a wider letter, pushed them aside.
    static let baseCSS = """
    html,body{margin:0;padding:0;background:transparent}
    body{font:15px/1.6 -apple-system,"PingFang SC",sans-serif;color:#1d1d1f;overflow:hidden;overflow-wrap:anywhere;-webkit-text-size-adjust:none}
    img{max-width:100%}
    .mot-pad{padding:0 20px 10px;display:flow-root;transition:none!important}
    .mot-hit{background:#ffe98f;color:inherit;\(hit)}
    ::selection{background:rgba(74,111,165,.22)}
    .hkoup-script-controls,.ai-btn-wrapper,.ai-translate-btn{display:none!important}
    .fdig-header>.fdig-prev{order:-1}
    .fdig-header>.fdig-start-btn{padding-bottom:2.4px!important}
    .fdig-header>.fdig-prev,.fdig-header>.fdig-next{padding-top:1px!important}
    .fdig-root a.play-pron-v2.play-pron-v2.play-pron-v2{padding:.6px 4px 1.4px!important}
    .fdig-root a.play-pron-v2.play-pron-v2.play-pron-v2 img{vertical-align:-2.4px!important}
    .fdig-root .fdig-body{margin-left:-8px!important;padding-left:8px!important;width:calc(100% + 8px)!important}
    .fdig-root div.vg-sseq-entry-item-label{top:2.2px!important}
    .fdig-root .fdig-cnt:has(>.entry-word-section-container){padding-top:5px!important}
    .fdig-root .fdig-cnt::before{position:relative}
    .fdig-root .fdig-cnt:has(.content-section-header>h2)::before{top:-1.7px}
    .fdig-root .fdig-cnt:has(p.hword)::before{top:1.4px}
    .fdig-root .fdig-cnt:has(h3.hword)::before{top:4.6px}
    .fdig-root.fdig-root .usage-discussion-entries-container.usage-discussion-entries-container>p:first-child+.pb-2.mt-5.mt-5::before,.fdig-root.fdig-root .synonym-discussion-entries-container.synonym-discussion-entries-container>.pb-6:first-child>.syn:first-child+.pb-2.mt-5.mt-5::before{display:none!important}
    .fdig-root .fdig-inplace-cnt .content-section-header:first-child>h2{margin-top:1px!important}
    .fdig-root .fdig-inplace-cnt .content-section-body>p:last-child{margin-bottom:0!important}
    .fdig-root .fdig-inplace-cnt .content-section-body>p:first-child{margin-top:9px!important}
    details.t-fold.t-fold.t-fold>summary::before{content:"";display:inline-block;width:.58em;height:.58em;margin-right:.228em;vertical-align:.07em;background:currentColor;clip-path:polygon(22% 0,77% 50%,22% 100%)}
    details.t-fold.t-fold.t-fold[open]>summary::before{clip-path:polygon(0 22%,100% 22%,50% 77%)}
    *,::before,::after{animation-duration:0s!important;animation-delay:0s!important}
    """

    /// Mot's own entry markup (open dictionaries): see scripts/convert.
    static let nativeCSS = """
    a{color:#4a6fa5;text-decoration:none}a:hover{text-decoration:underline}
    .m-entry{margin:0 0 4px}
    .m-hw{display:none;font:600 18px/1.3 ui-serif,"New York","Songti SC",serif;margin:6px 0 2px}
    body.show-hw .m-hw{display:block}
    .m-block{margin:0 0 10px}
    .m-pos{font-size:12.5px;font-weight:600;color:#4a6fa5;margin:6px 0 2px;letter-spacing:.02em}
    .m-gram{font-weight:400;color:#8e8e93;margin-left:2px}
    .m-ipa{font-weight:400;color:#6e6e73;margin-left:6px;font-family:"Lucida Grande",-apple-system,sans-serif;letter-spacing:0}
    .m-audio{display:inline-block;width:15px;height:15px;vertical-align:-3px;margin-left:5px;opacity:.45;cursor:pointer;background:center/contain no-repeat url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Cpath d='M3 9v6h4l5 5V4L7 9H3zm13.5 3A4.5 4.5 0 0 0 14 8v8a4.47 4.47 0 0 0 2.5-4zM14 3.23v2.06a7 7 0 0 1 0 13.42v2.06A9 9 0 0 0 14 3.23z'/%3E%3C/svg%3E")}
    .m-audio:hover{opacity:.85}
    .m-audio~.m-audio{display:none}
    .m-note{color:#8e8e93;font-size:13px}
    .m-forms{font-size:13px;color:#6e6e73;margin:1px 0 4px}
    .m-forms b{font-weight:500;color:#3a3a3c}
    ol.m-senses{margin:2px 0 4px;padding-left:1.45em}
    ol.m-senses>li{margin:3px 0;padding-left:1px}
    ol.m-senses>li::marker{color:#aeaeb2;font-size:12.5px}
    ol.m-senses ol.m-senses{list-style:lower-alpha;margin:1px 0 2px}
    .m-lbl{color:#8e8e93;font-size:13px}
    ul.m-ex{list-style:none;margin:3px 0 5px;padding:0 0 0 10px;border-left:2px solid rgba(0,0,0,.07)}
    ul.m-ex>li{margin:2px 0;font-size:14px;line-height:1.5}
    .m-q{color:#3a3a3c}
    .m-tr{color:#8e8e93;display:block}
    li.m-formof{color:#515154}
    .m-rel{font-size:13px;color:#6e6e73;margin:3px 0}
    .m-rel-t{color:#8e8e93;margin-right:6px}
    .m-etym{font-size:13px;line-height:1.5;color:#8e8e93;margin:6px 0 2px}
    .m-src{font-size:11.5px;color:#aeaeb2;margin-top:4px}
    .m-tags{display:flex;gap:5px;flex-wrap:wrap;align-items:center;margin:2px 0 6px}
    .m-star{color:#d6a419;font-size:11px;letter-spacing:1px}
    .m-tag{font-size:11px;color:#6e6e73;background:rgba(0,0,0,.05);border-radius:4px;padding:1px 5px}
    .m-freq{font-size:11px;color:#aeaeb2}
    ul.m-trl,ul.m-en{list-style:none;margin:0;padding:0}
    ul.m-trl>li{margin:2px 0}
    ul.m-trl .m-pos{display:inline;margin:0 6px 0 0}
    ul.m-en{margin-top:6px;font-size:13px;line-height:1.5;color:#6e6e73}
    """

    /// (The darker of the band and what is there already is drawn: the letters. The second shadow, not to be seen, makes the
    /// element's layer larger than the band: WebKit cut the band's last line off, and its lower corners, one time in three.)
    private static let hit = "border-radius:3px;box-shadow:0 var(--mot-low,0px) 0 2px #ffe98f,0 0 0 6px transparent;mix-blend-mode:darken"

    /// Added to Apple's own stylesheet (which stays in charge of the entry's typography).
    static func systemCSS(hideHeadword: Bool) -> String {
        """
        html,body{background:transparent!important}
        body{margin:0!important;padding:0 20px 10px!important;font-size:15px!important;line-height:1.5!important;color:#1d1d1f!important;overflow:hidden;overflow-wrap:anywhere;-webkit-text-size-adjust:none}
        .mot-hit{background:#ffe98f!important;\(hit)}
        ::selection{background:rgba(74,111,165,.22)}
        .feature-title>.gp{position:relative;top:-.12em}
        \(hideHeadword ? ".entry>.hg>.hw,.entry>.hwg>.hw,.entry>.hg>.gp.ty_hom,.entry>.hwg>.gp.ty_hom{display:none!important}" : "")
        """
    }

    static func document(for article: MotDictionary.Article, in dictionary: MotDictionary, showHeadword: Bool) -> (Data, String) {
        switch article.style {
        case .system:
            // A complete document with Apple's stylesheet embedded. Its <base> points into the
            // dictionary bundle; re-point it at this scheme so images load through `resource(_:)`.
            var x = article.html
            if let a = x.range(of: "<base href=\""), let b = x.range(of: "/>", range: a.upperBound..<x.endIndex) {
                x.replaceSubrange(a.lowerBound..<b.upperBound, with: "<base href=\"mot://app/d/\(dictionary.id)/\" />")
            }
            let style = "<style type=\"text/css\">/*<![CDATA[*/ \(systemCSS(hideHeadword: !showHeadword)) /*]]>*/</style>"
            if let head = x.range(of: "</head>") { x.insert(contentsOf: style, at: head.lowerBound) }
            if let head = x.range(of: "<head>") { x.insert(contentsOf: policyTag, at: head.upperBound) }
            // Apple's markup has no XHTML namespace on <html>: it only renders when parsed as HTML.
            return (Data(x.utf8), "text/html")
        case .native:
            let html = """
            <!doctype html><html><head><meta charset="utf-8">\(policyTag)<meta name="color-scheme" content="light">
            <style>\(baseCSS)\(nativeCSS)</style></head><body class="native\(showHeadword ? " show-hw" : "")"><div class="mot-pad">\(article.html)</div></body></html>
            """
            return (Data(html.utf8), "text/html")
        case .mdict:
            // The stylesheet named as the dictionary, where its entries don't ask for it (Le Robert's ask for one its
            // files haven't got: its page was its website's bare links, "définitionsdéf.synonymessyn.").
            var own = ""
            if let sheet = (dictionary as? MDictDictionary)?.folderStyleSheet, article.html.range(of: sheet, options: .caseInsensitive) == nil,
               let href = sheet.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
                own = "<link rel=\"stylesheet\" href=\"\(href)\">"
            }
            let html = """
            <!doctype html><html><head><meta charset="utf-8">\(policyTag)<meta name="color-scheme" content="light">
            <style>\(baseCSS)\(dictionary.extraCSS)</style></head><body class="mdict"><div class="mot-pad">\(own)\(rewriteFileURLs(article.html))</div></body></html>
            """
            return (Data(html.utf8), "text/html")
        }
    }
}
