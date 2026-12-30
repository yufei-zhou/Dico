import Foundation
import MotCore

/// The page both the popup and the dictionary window show: a header (headword, pronunciation, speaker,
/// phrase/word switch), one tab per dictionary that stays at the top, the dictionaries one after another and
/// the AI card. With nothing looked up yet, the window shows a cover instead.
enum Shell {
    static let html = """
    <!doctype html><html><head><meta charset="utf-8"><meta name="color-scheme" content="light">
    <style>
    :root{--pad:20px;--room:18px;--ink:#1d1d1f;--ink2:#6e6e73;--ink3:#8e8e93;--line:rgba(0,0,0,.075);--accent:#4a6fa5}
    html,body{margin:0;background:#fbfbfa;-webkit-user-select:none;cursor:default}
    /* The page stays within its edges; the view bounces it, by less than the system would (see ZoomableWebView). */
    html{overscroll-behavior:none}
    body{font:13px/1.4 -apple-system,"PingFang SC",sans-serif;color:var(--ink);-webkit-text-size-adjust:none}
    body.window{--pad:30px;--room:20px}
    [hidden]{display:none!important}
    /* The dictionaries follow one another down the page; the word, its buttons and the tabs stay at the top. */
    header{position:sticky;top:0;z-index:5;padding:9px var(--pad) 0;background:#fbfbfa}
    body.window header{padding-top:24px}
    /* Taller than half of what shows (the smallest window, the largest text): it goes up with the page, or the entry
       has a line or two under it. */
    header.loose{position:relative}
    /* (What goes under it fades away, over the room between it and an entry's first letters — not over the letters: 3 px
       of them were washed out in the popup before anything was scrolled. The 11 px are the header's own, under the tabs.) */
    header::after{content:"";position:absolute;left:0;right:0;top:100%;height:calc(var(--room) - 11px);background:linear-gradient(#fbfbfa,rgba(251,251,250,0));pointer-events:none}
    #tabs{padding:9px 0 11px}
    body.window #tabs{padding-top:12px}
    #row1{display:flex;flex-wrap:wrap;align-items:center;gap:2px 9px;min-height:28px}
    /* (Lines of whole pixels, here and in the row under it: at the usual text size what is under them stands on the screen's
       grid, the tabs' names in the middle of their tabs. A row with words in pills is .7 px taller than one without, and at
       another text size nothing is whole: `placeWhite`.) */
    #word{font:600 22px/28px ui-serif,"New York","Songti SC",serif;-webkit-user-select:text;overflow-wrap:anywhere;letter-spacing:.005em}
    /* A word too long for its line (large text, a narrow popup) breaks where its language hyphenates it, not anywhere;
       an expression wraps at its spaces. */
    #word.one{-webkit-hyphens:auto;hyphens:auto;-webkit-hyphenate-limit-before:3;-webkit-hyphenate-limit-after:3}
    body.popup #word{cursor:pointer}
    body.window #word{font-size:30px;line-height:38px}
    /* What stands beside the word stands in its middle, as the eye takes it: its lowercase letters' for "moon", its
       capitals' for "NASA", its characters' for "苹果", between for "Paris" (`placeRow`). They were put by the lowercase
       letters whatever the word was: the speaker 2.8 px low beside a word in capitals. */
    #ipa,#speak,#star,#chip,#acts{position:relative}
    #speak{flex:none;width:17px;height:17px;color:var(--ink3);cursor:pointer}
    #speak:hover{color:var(--ink)}
    #word:empty~#speak{display:none}
    body:not(.asks) header:has(#word:empty){display:none}
    #star{flex:none;color:#d6a419;font-size:14px;line-height:20px}
    /* (A word or a phrase: its own middle in the pill's: `placeRow`.) */
    #chip{margin-left:auto;flex:none;max-width:45%;overflow:hidden;text-overflow:ellipsis;font-size:12px;line-height:16px;color:var(--ink2);background:rgba(0,0,0,.055);border-radius:10px;padding:var(--drop,.5px) 9px calc(4px - var(--drop,.5px));cursor:pointer;white-space:nowrap}
    #chip:hover{background:rgba(0,0,0,.1);color:var(--ink)}
    #chip:empty{display:none}
    /* (As much room above the row — under the word, or its dotted line — as under it, to the tabs: 11 px.) */
    #row2{display:flex;flex-wrap:wrap;gap:2px 10px;margin:3.5px 0 2px;font-size:13px;line-height:18px;color:var(--ink2)}
    body.window #row2{margin:1.5px 0 -1px}
    #ipa{flex:none;font:14px/18px "Lucida Grande",-apple-system,sans-serif;color:var(--ink2);white-space:nowrap}
    #ipa:empty,#from:empty,#back:empty{display:none}
    /* A dictionary's own page (a conjugation table): the way back to the entry it was opened from. */
    #back{color:#2b63c6;cursor:pointer;-webkit-user-select:none}
    #back:hover{text-decoration:underline}
    #forms{display:inline-flex;flex-wrap:wrap;align-items:baseline;gap:2px 6px}
    #forms:empty{display:none}
    /* The word read, in the title's ink, before what it is to the title ("chosen · past participle of choose"). */
    #from b{font-weight:inherit;color:var(--ink)}
    /* Other entries: "Also chosen 精选的；选中的", "Also comparative of good well" — the line of an entry one line at most. */
    #also{display:inline-flex;flex-wrap:wrap;align-items:baseline;gap:2px 10px;min-width:0}
    #also:empty{display:none}
    #also>span{display:inline-flex;flex-wrap:wrap;align-items:baseline;gap:2px 6px;min-width:0}
    #also em{font-style:normal;color:var(--ink3);font-size:12.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:190px}
    /* The window's buttons at the end of the word's line, as the popup has them above its page: the AI's and the website's. */
    #acts{display:none;margin-left:auto;flex:none;gap:6px;align-items:center}
    body.window #acts{display:inline-flex}
    #chip:not(:empty)~#acts{margin-left:0}
    /* (On a line of their own — a narrow window, a long word —: as much over them, from the letters there, as under them,
       to the tabs. The phonetics' letters stand nearer the edge of their line than the word's do.) */
    #acts.low{margin-top:1.5px}
    #acts.under{margin-top:5px}
    #word.misspelt~#acts.low{margin-top:6px}
    body.window #row1:has(#acts.low)+#row2{margin-top:7.5px}
    /* A label that begins with a capital — a button's, a tab's, a dictionary's on the cover — has its capitals in the
       middle of its box, as the system's own buttons have theirs, and so its sign (✦, ↗) on the same baseline. (With
       its lowercase letters there, as a word looked up has them, it stood 1–1.3 px high: its capital and its sign are
       what is seen against the box's edges. text-box leaves its line the height of its capitals, whatever the zoom;
       before macOS 15.2, which has none, the line itself is in the middle, the capitals within half a pixel of it.) */
    .pill,#chips span,#cover nav span{align-content:center;text-box:trim-both cap alphabetic}
    .pill{display:block;box-sizing:border-box;height:22px;padding:0 11px;border-radius:11px;background:rgba(0,0,0,.055);color:#4d4d4d;text-align:center;
      font:500 12px/1 -apple-system,sans-serif;text-decoration:none;white-space:nowrap;cursor:pointer;-webkit-user-select:none;transition:background .12s,color .12s}
    .pill:hover{background:rgba(0,0,0,.1);color:#1a1a1a}
    .pill:active{background:rgba(0,0,0,.16)}
    #askai.off,#askai.off:hover,#askai.off:active{background:rgba(0,0,0,.035);color:#b4b4b4;cursor:default}
    /* (The star as the popup's own button draws it: macOS takes it from Zapf Dingbats.) */
    .pill .star{font-family:"Zapf Dingbats"}
    #web{display:none}
    #web.on{display:block}
    #empty a:hover{text-decoration:underline}
    #empty a{display:inline-block;margin-top:8px;font-size:14px;color:#2b63c6;text-decoration:none;overflow-wrap:anywhere}
    #forms::before{content:attr(data-label);color:var(--ink2);font-size:13px}
    /* A misspelt word, as the Mac's spelling marks one (its dots close under the letters, the line under it a little
       lower to leave them room); the guess whose entries are shown, lit. */
    #word.misspelt{text-decoration:underline dotted #ff3b30;text-decoration-thickness:2px;text-underline-offset:.14em}
    #row1:has(#word.misspelt)+#row2{margin-top:8px}
    body.window #row1:has(#word.misspelt)+#row2{margin-top:7px}
    body.window #row1:has(#word.misspelt):has(#acts.low)+#row2{margin-top:10.5px}
    #forms span.on,#forms span.on:hover{background:#2b63c6;color:#fff;cursor:default}
    /* (The words of a row on one baseline, their pills at one height: the middle of all its words, taken together, in the
       pills' — `placeRow`. What a pill is moved by is taken from its margins: the row is as tall whatever its words are, and
       the tabs and the entry under it stand where they do under any other.) */
    #forms span,#also i{font-style:normal;font-size:12.5px;line-height:15px;color:#2b63c6;cursor:pointer;border-radius:8px;padding:var(--drop,.5px) 6px calc(2.5px - var(--drop,.5px));margin:calc(.5px - var(--drop,.5px)) 0 calc(var(--drop,.5px) - .5px);background:rgba(43,99,198,.08)}
    #forms span:hover,#also i:hover{background:rgba(43,99,198,.16)}
    #chips{position:relative;display:inline-flex;flex-wrap:wrap;align-items:stretch;gap:8px 18px;max-width:100%;box-sizing:border-box}
    /* The dictionaries of one language: a word of two languages has two runs, each after its language (EN, FR) —
       outside the run, so that it is not taken for a dictionary's tab; its letters stand on the line the tabs'
       names stand on (of a run in two lines, the first). */
    #chips .lang{display:inline-flex;align-items:baseline;gap:7px;min-width:0;max-width:100%}
    /* (In a narrow page — large text in a small window — a long name is cut with "…" inside it, not run off its edge.) */
    #chips .run{display:inline-flex;flex-wrap:wrap;align-items:stretch;padding:2px;border-radius:8px;background:rgba(0,0,0,.055);min-width:0}
    #chips span{position:relative;height:20px;font-size:12px;line-height:16px;color:var(--ink2);padding:0 10px;border-radius:6px;cursor:pointer;white-space:nowrap;transition:color .2s;max-width:16em;overflow:hidden;text-overflow:ellipsis}
    body.window #chips span{height:22px;font-size:12.5px;padding:0 11px}
    #chips span:hover,#chips span.on{color:var(--ink)}
    /* (Letters of one width: of two languages one above the other, each letter stands over the other's.) */
    #chips em{font:600 9.5px/18px ui-monospace,"SF Mono",Menlo,monospace;font-style:normal;letter-spacing:.08em;color:var(--ink3);min-width:1.75em;-webkit-user-select:none;cursor:default}
    body.window #chips em{font-size:10px}
    /* The lit tab's white: it slides to the tab of the dictionary being read. */
    #lit{position:absolute;left:0;top:0;width:0;height:0;border-radius:6px;background:#fff;box-shadow:0 .5px 1.5px rgba(0,0,0,.18);pointer-events:none;
      transition:transform .32s cubic-bezier(.25,.8,.25,1),width .32s cubic-bezier(.25,.8,.25,1),height .32s cubic-bezier(.25,.8,.25,1)}
    #lit.still{transition:none}
    /* The dictionaries of one language are one page, down which they follow one another; the pages of a word of two
       languages are side by side. The one being read is in the flow of the document; the others are laid out where
       it is, out of sight and taking no room, so that each is ready when one of its tabs is clicked. */
    main{position:relative}
    main .page.off{position:absolute;left:0;top:0;width:100%;height:0;overflow:hidden;visibility:hidden;pointer-events:none}
    /* (For the time of a slide: the page that comes in, beside the one that leaves.) */
    main .page.in{position:absolute;left:0;top:0;width:100%}
    main.turning{overflow:hidden}
    main.turning .page{will-change:transform}
    main section{padding-top:4px;overflow:hidden}
    /* One dictionary after another, a thin line between them. */
    main section+section{border-top:.5px solid var(--line);padding-top:15px}
    main h2{display:none}
    h2{display:flex;align-items:baseline;gap:10px;margin:0;padding:9px var(--pad) 8px;font-size:12px;font-weight:600;color:var(--ink3);cursor:pointer;white-space:nowrap}
    h2 .t{flex:none}
    h2 .g{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;font-weight:400;font-size:13px;color:#515154}
    h2:hover .t{color:#515154}
    iframe{display:block;border:0;width:100%;height:0}
    body.calm section[data-style=mdict] iframe{filter:saturate(.6)}
    body.window iframe{width:calc(100% - 20px);max-width:740px;margin:0 10px}
    body.window h2,body.window #ai-body,body.window #empty{max-width:760px;box-sizing:border-box}
    /* (The header's rows end where the text under them does, 30 px in from those: in a wide window the buttons stay over the entry.) */
    body.window #row1,body.window #row2,body.window #chips{max-width:min(700px,100%);box-sizing:border-box}
    #empty{padding:4px var(--pad) 15px;color:var(--ink2);font-size:14px}
    #ai{border-top:.5px solid var(--line)}
    /* No dictionary has the word: no tabs, so no room for them under the word. */
    header:has(#tabs[hidden])~#empty{padding-top:15px}
    main:empty+#ai{border-top:0}
    /* (Under the dictionaries, or alone: as much room under its line, or the popup's field, and under its last line as
       they have.) */
    #ai h2{padding-top:calc(var(--room) - 4px)}
    main:empty+#ai h2{padding-top:9px}
    /* Over the entries, on a ground of its own: its text in the middle of it. (The light under the header is over the
       ground's upper edge: a little more room there than under the last line.) */
    #ai.top{background:rgba(74,111,165,.045)}
    #ai.top h2{padding-top:12px}
    #ai.top #ai-body{padding-bottom:8px}
    #ai.top #ai-body:empty{padding-bottom:2px}
    header:has(#word:empty)~#ai{border-top:0}
    header:has(#word:empty)~#ai h2{padding-top:12px}
    body.window header:has(#word:empty)~#ai h2{padding-top:26px}
    #ai-body .meaning{font-size:16px}
    #ai h2{cursor:default}
    #ai-body{padding:0 var(--pad) calc(var(--room) - 6px);font-size:15px;line-height:1.6;-webkit-user-select:text;overflow-wrap:anywhere}
    #ai-body .k{display:block;font-size:12px;color:var(--ink3);margin:8px 0 1px}
    #ai-body .k:first-child{margin-top:0}
    #ai-body .ipa{color:var(--ink2);font-family:"Lucida Grande",-apple-system,sans-serif;font-size:13px;margin-left:6px}
    #ai-body .term{font-weight:600}
    #ai-body .ipa-line{color:var(--ink2);font-family:"Lucida Grande",-apple-system,sans-serif;font-size:13px}
    #ai-body .note{color:var(--ink2);font-size:14px}
    #ai-body .err{color:#b3261e;font-size:13px}
    #ai-body .wait{color:var(--ink3);font-size:13px}
    @keyframes pulse{0%,100%{opacity:.35}50%{opacity:1}}
    /* Who answers, as one name ("Claude Sonnet", "GPT Terra"): the model as small and as grey as its maker, a space
       apart. (The header is no link: it does not darken under the pointer.) */
    #ai h2 .g{flex:0 1 auto;font-size:12px;color:var(--ink3);margin-left:-6px}
    #ai h2:hover .t{color:var(--ink3)}
    #ai h2 .g:empty{display:none}
    #ai.busy h2::after{content:"···";flex:none;margin-left:-4px;animation:pulse 1.2s infinite}
    #cover{position:fixed;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:18px;padding-bottom:5vh}
    #cover img{width:76px;height:76px}
    #cover p{margin:0;font-size:13px;color:var(--ink2)}
    #cover nav{display:flex;flex-wrap:wrap;justify-content:center;gap:8px;max-width:420px}
    #cover nav span{height:24px;font-size:12.5px;line-height:16px;color:var(--ink2);background:rgba(0,0,0,.045);border-radius:12px;padding:0 12px}
    </style></head><body class="popup">
    <header id="head">
      <div id="row1"><span id="word"></span><span id="ipa"></span>
        <svg id="speak" viewBox="0 0 24 24" fill="currentColor"><path d="M3 9v6h4l5 5V4L7 9H3zm13.5 3A4.5 4.5 0 0 0 14 8v8a4.47 4.47 0 0 0 2.5-4zM14 3.23v2.06a7 7 0 0 1 0 13.42v2.06A9 9 0 0 0 14 3.23z"/></svg>
        <span id="star" hidden>★</span><span id="chip"></span>
        <span id="acts"><a id="askai" class="pill" title="Ask GPT (⌘↩)"><span class="star">✦</span> Ask AI</a><a id="web" class="pill" title="Look up online (⌘E)"></a></span></div>
      <div id="row2" hidden><span id="back"></span><span id="from"></span><span id="forms"></span><span id="also"></span></div>
      <div id="tabs" hidden><nav id="chips"></nav></div>
    </header>
    <div id="empty" hidden></div>
    <main id="main"></main>
    <section id="ai" hidden><h2><span class="t" id="ai-name">GPT</span><span class="g" id="ai-model"></span></h2><div id="ai-body"></div></section>
    <div id="cover" hidden><img id="cover-icon" alt=""><nav id="cover-dicts"></nav><p id="cover-hint" hidden></p></div>
    <script>
    const post = m => { try { window.webkit.messageHandlers.mot.postMessage(m); } catch (_) {} };
    const $ = id => document.getElementById(id);
    let gen = 0, pending = new Set(), readyTimer = null, anchors = {}, leads = {}, userScrolled = false, heightTimer = null, focus = null;
    // The dictionaries follow one another down the page. `start`: the one the page opens at (the first, or the one a
    // link inside it leads to); `lit`: the one being read, whose tab is lit.
    let sections = [], start = 0, lit = -1, reported = new Set();
    // The dictionaries of each language are a page (see the styles): `secList` — every dictionary's section, in the
    // order of the tabs; `pageOf` — the page each is on; `active` — the page being read; `kept` — where each page
    // was left (the dictionary read there, and how far down the document was); `turning` — a slide on its way.
    let pages = [], pageOf = [], secList = [], active = 0, kept = {}, turning = null, order = [];
    function members(p) { const out = []; pageOf.forEach((q, i) => { if (q === p) out.push(i); }); return out; }
    function firstOfPage(i) { return i <= 0 || pageOf[i] !== pageOf[i - 1]; }
    // The lit tab follows what is read; a tab clicked stays lit while the page glides to its dictionary (one near the
    // end may not reach the top), until the page is scrolled by hand.
    let following = true;
    // A page shown again after its process was started anew: the dictionary that was read, and how far into it.
    let place = null;
    window.motPlace = function() {
      settle();
      const i = lit >= 0 ? lit : start, s = sections[i];
      if (!s) return null;
      return JSON.stringify({dict: s.dict, y: Math.round(window.scrollY - sectionY(i)), held: !following});
    };
    // The header's pronunciation for each language: the one of the dictionary being read is shown.
    let ipas = {};
    \(letters)
    const px = v => Math.round(v * 1000) / 1000 + 'px';
    // What stands beside the word, in its middle (a phrase in two lines: between them): the phonetics and the star by
    // their ink, the speaker. The buttons at the end of the row, and the pill of the phrase, are where most words have
    // their middle — between a lowercase word's and a capital's —, whatever the word: they do not move from one word to the
    // next. And the words in pills in theirs (`boxMiddle`).
    function placeRow() {
      const word = $('word'), text = word.textContent, w = word.getBoundingClientRect();
      if (text && w.height) {
        const more = Math.max(0, w.height - parseFloat(getComputedStyle(word).lineHeight)) / 2;
        setPen(getComputedStyle(word));
        const [low, high] = letterMiddles(getComputedStyle(word)), line = grid(baselineOf(word)) + more;
        const mine = line - wordMiddle(text, getComputedStyle(word)), most = line - (low + high) / 2;
        // (The buttons on a line of their own, and whether the phonetics are on one between the word and them: settled first,
        // the room it gives them moves what is placed below.)
        const spot = id => { const e = $(id), q = e.getBoundingClientRect(), by = parseFloat(e.style.top) || 0; return q.height ? {top: q.top - by, bottom: q.bottom - by} : null; };
        const acts = spot('acts'), alone = !!acts && acts.top >= w.bottom;
        $('acts').classList.toggle('low', alone);
        $('acts').classList.toggle('under', alone && ['ipa', 'speak', 'star'].map(spot).some(q => q && q.top >= w.bottom && q.bottom <= acts.top));
        const put = (id, middle, inked) => {
          const el = $(id), r = el.getBoundingClientRect(), was = parseFloat(el.style.top) || 0;
          if (!r.height) return;
          // (On a line of its own, under a long phrase: in the middle of that line.)
          const beside = r.top - was < w.bottom && r.bottom - was > w.top;
          const at = beside ? middle : (r.top + r.bottom) / 2 - was;
          let move;
          if (inked) {
            setPen(getComputedStyle(el));
            const m = pen.measureText(el.textContent), over = (m.actualBoundingBoxAscent - m.actualBoundingBoxDescent) / 2;
            move = grid(at + over) - (baselineOf(el) - was);
          } else move = grid(at - r.height / 2 - .01) - (r.top - was);   // (between two pixels as near: the upper)
          if (el.style.top !== px(move)) el.style.top = px(move);
        };
        put('ipa', mine, true); put('star', mine, true); put('speak', mine, false);
        put('chip', most, false); put('acts', most, false);
      }
      const drop = (box, words) => {
        words = words.filter(e => e.textContent);
        if (!words.length || !words[0].getClientRects().length) return;
        // (Measured where it is before it is moved: the line's own height is rounded with what it was moved by, and the word
        // went up a pixel and down again each time the window was resized.)
        box.style.removeProperty('--drop');
        const r = words[0].getBoundingClientRect(), cs = getComputedStyle(words[0]), now = parseFloat(cs.paddingTop) || 0;
        // (Of a pill of one line, however many the first one has.)
        const room = now + (parseFloat(cs.paddingBottom) || 0), under = baselineOf(words[0]) - r.top - now - (parseFloat(cs.lineHeight) + room) / 2;
        const m = words.reduce((a, e) => a + boxMiddle(e.textContent, getComputedStyle(e)), 0) / words.length;
        box.style.setProperty('--drop', px(Math.min(Math.max(grid(m - under), 0), room)));
      };
      drop($('chip'), [$('chip')]);
      drop($('forms'), [...$('forms').querySelectorAll('span')]);
      drop($('also'), [...$('also').querySelectorAll('i')]);
    }
    // The website of each language of the word's dictionaries (a word in two): the button follows the tab lit.
    let webs = {}, webFirst = null;
    // A word of two languages: each page's header (its headword, its note), and the language of the page the AI's card
    // was asked from (shown on that page only).
    let heads = {}, headLang = null, aiLang = '', aiOn = false;
    // The word read, and what it is to the title ("chosen · past participle of choose"); a learner's form, what it stands
    // for ("catched → caught · past tense of catch").
    function fromLine(el, f) {
      const b = document.createElement('b'); b.textContent = f.word; el.append(b);
      if (f.instead) { el.append(' → '); const i = document.createElement('b'); i.textContent = f.instead; el.append(i); }
      if (f.note) el.append(' · ' + f.note);
    }
    function showHead(lang) {
      if (lang === headLang) return;
      headLang = lang;
      const h = heads[lang];
      if (!h) return;
      const w = $('word');
      w.textContent = h.headword;
      w.lang = lang;
      w.classList.toggle('one', !/\\s/.test(h.headword));
      placeRow();
      const from = $('from');
      from.textContent = '';
      if (h.from && h.from.word) fromLine(from, h.from);
      $('also').hidden = !h.own;
      // (The guesses for a word misspelt, and the way back, are the word's whatever its page: they stay.)
      $('row2').hidden = !(from.textContent || $('forms').childElementCount || $('back').textContent || (h.own && $('also').childElementCount));
    }
    function showCard(lang) {
      if (!aiOn) return;
      const off = !!aiLang && lang !== aiLang;
      if ($('ai').hidden !== off) { $('ai').hidden = off; reportHeightSoon(); }
    }
    // The page is ready once what is seen first is laid out: the dictionaries down to the one it opens at, and — the
    // popup, whose room is `fill` (CSS pixels) — enough below them to fill it. The dictionaries are laid out in turn
    // until then (several long entries laid out at once would each take longer); the others follow once it is shown.
    let fill = 0, loaded = 0;
    function filled() {
      // (Of the page that opens: the other languages' pages are not seen yet.)
      for (const i of members(active)) {
        if (i > start) break;
        for (const f of secList[i].querySelectorAll('iframe')) if (pending.has(f.name)) return false;
      }
      if (!(fill > 0)) return true;
      const sec = secList[start];
      let top = sec ? anchorY(sec) : null;
      if (top === null) top = sectionY(start);
      return contentHeight() - Math.max(0, top) >= fill;
    }
    // (`order`: the dictionaries of the page that opens, then the others. What is waited for is on that page.)
    function loadNext(waited) {
      if (loaded >= order.length) return false;
      const i = order[loaded];
      if (waited && pageOf[i] !== active) return false;
      load(secList[i], i, waited);
      loaded += 1;
      return true;
    }
    function loadRest() { while (loadNext(false)) {} }

    function contentHeight() { return Math.ceil(document.body.getBoundingClientRect().height); }
    // What stays at the top while the page scrolls: the word, its buttons and the tabs.
    function headHeight() { const h = $('head'); return h.offsetParent === null || h.classList.contains('loose') ? 0 : h.getBoundingClientRect().height; }
    // (The popup's too: as tall as what it shows, but no taller than the screen lets it be — a word of 600 letters
    // made a header taller than the popup, and nothing under it showed, at any scroll: the review of d647276, R15.)
    function fitHead() {
      const h = $('head');
      const loose = h.offsetParent !== null && h.getBoundingClientRect().height > window.innerHeight / 2;
      if (h.classList.contains('loose') === loose) return;
      h.classList.toggle('loose', loose);
      applyAnchor();
    }
    // Where the page goes for a dictionary: the line above it just under the header; the first of its language, the
    // top of the page. (A page out of sight is laid out where the one in sight is: its places are measured as they
    // will be.)
    function sectionY(i) {
      const sec = secList[i];
      if (!sec || firstOfPage(i)) return 0;
      return sec.getBoundingClientRect().top + window.scrollY - headHeight();
    }
    // Where the looked-up expression sits inside a section (an idiom inside its head word's entry).
    function anchorY(sec) {
      for (const f of sec.querySelectorAll('iframe')) {
        if (anchors[f.name] !== undefined) {
          // (A place at the very top of the first article: the section from its top.)
          if (anchors[f.name] < 48 && f === sec.querySelector('iframe')) return sectionY(secList.indexOf(sec));
          return f.getBoundingClientRect().top + window.scrollY + anchors[f.name] - headHeight() - (leads[f.name] || 34);
        }
      }
      return null;
    }
    // The page goes to the expression by itself (or to the dictionary a link leads to), until the user scrolls.
    function applyAnchor() {
      if (userScrolled) return;
      if (place) { window.scrollTo(0, Math.max(0, sectionY(start) + place.y)); follow(); return; }
      const sec = secList[start];
      if (!sec) return;
      let y = anchorY(sec);
      if (y === null && start > 0) y = sectionY(start);
      if (y !== null) window.scrollTo(0, Math.max(0, y));
      follow();
    }
    function ready(g) {
      if (g !== gen) return;
      clearTimeout(readyTimer); readyTimer = null;
      post({type: 'ready', height: contentHeight(), generation: g});
      applyAnchor();
      // The other dictionaries, once it is on screen.
      setTimeout(() => { if (g === gen) loadRest(); }, 60);
    }
    // Every dictionary's entries stand the same way under the tabs and between the lines that part the dictionaries:
    // as much room (--room) above what is seen first — the ink of the first line's letters, or a band or a button drawn
    // above it — and under what is seen last, whatever room each dictionary's style leaves (none above one, a band
    // above another, too much under a third; see `lines` in the articles). The first entry is moved up or down, the end
    // of the last one lengthened or shortened: by empty room only.
    const insets = {};
    function even(sec) {
      if (!sec) return;
      const fs = [...sec.querySelectorAll('iframe')];
      if (!fs.length) return;
      const end = fs[fs.length - 1], b = insets[end.name];
      const want = parseFloat(getComputedStyle(document.body).getPropertyValue('--room')) || 18;
      for (const f of fs) if (f !== end && f.style.marginBottom) f.style.marginBottom = '';
      // (The first dictionary stands under the tabs, unless GPT's answer stands above it: then under that.)
      // (The first of each language's page.)
      // (Whether the card stands over it is a matter of its page, not of the page lit: a page evened while the other was
      // lit had the room for a card it does not show.)
      const card = $('ai'), at = secList.indexOf(sec);
      const cardOver = at >= 0 && aiOn && card.classList.contains('top') && (!aiLang || (sections[at].lang || '') === aiLang);
      const underTabs = at >= 0 && firstOfPage(at) && !cardOver;
      const cut = fs.map(() => [0, 0]);
      // (Between two entries of one dictionary — a noun's and a verb's — as much room again, without a line.)
      fs.forEach((f, j) => {
        const here = insets[f.name], before = j > 0 ? insets[fs[j - 1].name] : null;
        let t = 0;
        if (here && here.first != null && j === 0) {
          // (Above the first dictionary: the room under the tabs too; above the others, the room under their line.)
          t = want - (parseFloat(getComputedStyle(sec).paddingTop) + here.first
            + (underTabs ? parseFloat(getComputedStyle($('tabs')).paddingBottom) : 0));
        } else if (here && here.first != null && before && before.last != null) {
          const h = parseFloat(fs[j - 1].style.height) || 0, ink = Math.max(before.last, before.guard || 0);
          t = grid(want - (h - ink) - here.first);
          // (Where the second entry is drawn up over the end of the first, each is cut halfway between their inks: neither
          // covers the other's letters, and what is clicked or read there is the entry seen there.)
          if (t < 0) {
            // (Rounded once, so that the two cuts add up to the overlap: no strip between them shows neither entry.)
            const y = grid(Math.min(h, Math.max(h + t, ink + want / 2)));
            cut[j - 1][1] = h - y;
            cut[j][0] = y - (h + t);
          }
        }
        t = grid(t);
        f.style.marginTop = t ? px(t) : '';
      });
      fs.forEach((f, j) => {
        const [a, z] = cut[j].map(v => Math.max(0, v));
        const clip = a || z ? 'inset(' + px(a) + ' 0 ' + px(z) + ' 0)' : '';
        if (f.style.clipPath !== clip) f.style.clipPath = clip;
      });
      let d = 0;
      if (b && b.last != null) d = grid(want - ((parseFloat(end.style.height) || 0) - Math.max(b.last, b.guard || 0)));
      end.style.marginBottom = d ? px(d) : '';
    }
    // Several frames usually report within a few milliseconds: one resize for all of them.
    function reportHeightSoon() {
      if (readyTimer || heightTimer) return;
      // (Not in the middle of a slide, when the page is held as tall as what shows: said once it is over.)
      heightTimer = setTimeout(() => { heightTimer = null; if (turning) return; post({type: 'height', height: contentHeight()}); applyAnchor(); }, 24);
    }
    // `waited`: the page is not ready until these articles have laid out.
    function load(sec, i, waited) {
      if (sec.dataset.loaded) return;
      sec.dataset.loaded = '1';
      sections[i].urls.forEach((u, j) => {
        const f = document.createElement('iframe');
        f.name = 'f' + gen + '_' + i + '_' + j;
        f.src = u;
        if (waited) pending.add(f.name);
        sec.appendChild(f);
      });
    }
    // The tab of the dictionary being read: its white slides there (for a new word, it is there at once).
    function light(i, glide) {
      if (i === lit) return;
      lit = i;
      [...$('chips').querySelectorAll('span')].forEach((t, j) => t.classList.toggle('on', j === i));
      // (No glide in a page that is not on show, where none runs — the white stayed on the tab it left until the
      // window was seen or resized —, nor in one asked to move less: there it is on its tab at once.)
      placeWhite(glide && !document.hidden && !matchMedia('(prefers-reduced-motion: reduce)').matches);
      const s = sections[i];
      if (!s) return;
      const said = ipas[s.lang || ''] || '', other = $('ipa').textContent !== said;
      if (other) $('ipa').textContent = said;
      setWeb(webs[s.lang || ''] || webFirst);
      showHead(s.lang || '');
      if (other) placeRow();
      showCard(s.lang || '');
      post({type: 'lit', lang: s.lang || '', generation: gen});
    }
    function setWeb(w) {
      const web = $('web');
      if (web.dataset.url === (w ? w.url : '') && web.textContent) return;
      web.dataset.url = w ? w.url : '';
      web.className = 'pill' + (w ? ' on' : '');
      web.textContent = w ? (w.short || w.name) + ' ↗' : '';
      if (w) web.href = w.url; else web.removeAttribute('href');
    }
    // (Edge by edge on the tab, on the screen's pixels: by whole points of the page, as `offsetTop` has them, it was a
    // point low at a small text size. It is moved from where the line of tabs is drawn, on whole pixels, not from where it is:
    // under a row with words in pills, 18.7 px tall, its edges were soft and the name half a pixel low in it.)
    function placeWhite(glide) {
      const b = $('lit'), t = $('chips').querySelectorAll('span')[lit];
      if (!b || !t) return;
      const from = $('chips').getBoundingClientRect(), r = t.getBoundingClientRect();
      const left = grid(r.left) - grid(from.left), top = grid(r.top) - grid(from.top);
      if (!glide) b.classList.add('still');
      b.style.transform = 'translate(' + left + 'px,' + top + 'px)';
      b.style.width = grid(r.right) - grid(r.left) + 'px';
      b.style.height = grid(r.bottom) - grid(r.top) + 'px';
      if (!glide) { void b.offsetWidth; b.classList.remove('still'); }
    }
    // (The tabs laid out anew — a wider window, a larger text: the white is put where its tab now is.)
    new ResizeObserver(() => placeWhite(false)).observe($('chips'));
    new ResizeObserver(() => { fitHead(); placeRow(); }).observe($('head'));
    window.addEventListener('resize', () => { fitHead(); placeRow(); placeWhite(false); });
    // (A wider window, a larger text: the looked-up place aimed at again, as the page is laid out anew — A11.)
    window.addEventListener('resize', () => requestAnimationFrame(() => { if (!readyTimer && aim < 0 && !turning) applyAnchor(); }));
    // The dictionary being read: the last whose top has come up under the tabs; at the very bottom, the last one.
    // (Of the page being read.)
    function reading() {
      const mine = members(active);
      if (!mine.length) return -1;
      const max = document.documentElement.scrollHeight - innerHeight;
      if (max > 4 && window.scrollY >= max - 2) return mine[mine.length - 1];
      const line = headHeight() + 28;
      let k = mine[0];
      for (const i of mine.slice(1)) if (secList[i].getBoundingClientRect().top <= line) k = i;
      return k;
    }
    let followAsked = false;
    function follow() {
      if (!following || followAsked) return;
      followAsked = true;
      requestAnimationFrame(() => { followAsked = false; if (!following) return; const k = reading(); if (k >= 0) light(k, true); });
    }
    window.addEventListener('scroll', follow, {passive: true});
    // A tab clicked: the page glides to its dictionary (to the looked-up expression in it, where it has one).
    // (Clicked while the dictionaries above it still lay out — they come in a moment later, and push it down: it is
    // aimed at again as their heights come in, for a moment, or until the page is scrolled by hand.)
    let aim = -1, aimUntil = 0;
    function select(i) {
      const sec = secList[i];
      if (!sec) return;
      settle();
      aim = i; aimUntil = performance.now() + 1500;
      following = false; userScrolled = true; place = null;
      // (A dictionary of another language: its page.)
      if (pageOf[i] !== active) { turn(i); return; }
      light(i, true);
      const y = anchorY(sec);
      const max = Math.max(0, document.documentElement.scrollHeight - innerHeight);
      window.scrollTo({top: Math.min(max, Math.max(0, y !== null ? y : sectionY(i))), behavior: 'smooth'});
    }
    // A tab of another language: its page comes in from the side its tabs are on, as the one that was read leaves by
    // the other — the dictionaries of a language follow one another down their page, the languages are side by side.
    // A page keeps its place: gone back to by the tab of the dictionary that was read there, it is where it was left;
    // by another of its tabs, at that dictionary.
    // For the time of the slide the two are side by side, the one that leaves where it is and the one that comes in
    // as far down as it will be; then that one takes the other's place in the document, which goes to where it was
    // shown: nothing moves at that moment.
    function turn(i) {
      const main = $('main'), old = active, p = pageOf[i], from = pages[old], to = pages[p];
      // (A glide still on its way stops where it is.)
      window.scrollTo(0, window.scrollY);
      const a = window.scrollY, was = kept[p];
      kept[old] = {lit: lit, y: a};
      // (Lit first: GPT's card over the entries is one page's, shown or hidden with it — measured before, the page came
      // in a card's height off, and glided again.)
      active = p;
      light(i, true);
      let b;
      if (was && was.lit === i) { b = was.y; aim = -1; }
      else { const y = anchorY(secList[i]); b = y !== null ? y : sectionY(i); }
      // (No further than the document will go with that page in it.)
      b = Math.max(0, Math.min(b, contentHeight() - from.offsetHeight + to.scrollHeight - innerHeight));
      if (document.hidden || matchMedia('(prefers-reduced-motion: reduce)').matches) {
        from.classList.add('off'); to.classList.remove('off');
        window.scrollTo(0, b);
        turned();
        return;
      }
      const side = p > old ? 1 : -1, down = a - b;
      // (The popup is as tall as what it shows: for a taller page it grows as the slide begins, for a shorter one it
      // is shortened once the slide is over — what still shows is never cut.)
      const now = contentHeight(), after = now - from.offsetHeight + to.scrollHeight;
      if (after > now + 1) post({type: 'height', height: after});
      // (As tall as what shows, so that the page that comes in is not cut off under a shorter one.)
      main.style.minHeight = Math.max(from.offsetHeight, to.scrollHeight + down, innerHeight - main.getBoundingClientRect().top) + 'px';
      main.classList.add('turning');
      to.classList.remove('off'); to.classList.add('in');
      to.style.transform = 'translate(' + (side * 100) + '%,' + down + 'px)';
      void to.offsetWidth;
      from.style.transition = to.style.transition = 'transform .32s cubic-bezier(.25,.8,.25,1)';
      from.style.transform = 'translate(' + (-side * 100) + '%,0)';
      to.style.transform = 'translate(0,' + down + 'px)';
      const done = e => { if (e.target === to) settle(); };
      to.addEventListener('transitionend', done);
      turning = {from: from, to: to, a: a, b: b, done: done, timer: setTimeout(settle, 440)};
    }
    // The slide is over (or cut short: another tab, another word, the place asked for).
    function settle() {
      if (!turning) return;
      const t = turning, main = $('main');
      turning = null;
      clearTimeout(t.timer);
      t.to.removeEventListener('transitionend', t.done);
      // (Scrolled meanwhile: by as much from where it was to be.)
      const moved = window.scrollY - t.a;
      for (const e of [t.from, t.to]) { e.style.transition = ''; e.style.transform = ''; }
      t.from.classList.add('off'); t.to.classList.remove('in');
      main.classList.remove('turning'); main.style.minHeight = '';
      window.scrollTo(0, Math.max(0, Math.min(Math.max(0, contentHeight() - innerHeight), t.b + moved)));
      turned();
    }
    function turned() {
      reportHeightSoon(); reportEdges();
      // (Its entries' heights may have come in meanwhile: the dictionary asked for is aimed at again.)
      if (aim >= 0 && performance.now() < aimUntil && secList[aim]) {
        const y = anchorY(secList[aim]), top = Math.max(0, y !== null ? y : sectionY(aim));
        if (Math.abs(top - window.scrollY) > 1) window.scrollTo({top: top, behavior: 'smooth'});
      }
    }
    // Scrolled by hand: the tab of what is read is lit again.
    function byHand() { aim = -1; userScrolled = true; following = true; follow(); }
    window.addEventListener('wheel', byHand, {passive: true});
    window.addEventListener('keydown', e => { if (['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End', ' '].includes(e.key)) byHand(); });
    window.render = function(d) {
      gen = d.generation; anchors = {}; leads = {}; userScrolled = false; focus = d.focus || null; following = true; lit = -1; fill = +d.fill || 0; aim = -1;
      reported = new Set();
      document.body.className = d.mode + (d.calm ? ' calm' : '') + (d.asks ? ' asks' : '');
      $('cover').hidden = true;
      $('word').textContent = d.title || d.headword;
      $('word').classList.toggle('misspelt', !!d.misspelt);
      $('word').lang = d.language || '';
      $('word').classList.toggle('one', !/\\s/.test(d.headword));
      ipas = d.ipas || {};
      heads = d.heads || {}; headLang = null;
      $('also').hidden = false;
      $('ipa').textContent = d.ipa || '';
      const from = $('from'), fromWord = d.from && d.from.word;
      from.textContent = '';
      if (fromWord) fromLine(from, d.from);
      const also = $('also');
      also.textContent = '';
      (d.also || []).forEach(g => {
        const group = document.createElement('span');
        group.append(g.label);
        g.words.forEach(w => {
          const pill = document.createElement('i');
          pill.textContent = w;
          pill.onclick = () => post({type: 'form', word: w});
          group.appendChild(pill);
        });
        if (g.gloss) { const e = document.createElement('em'); e.textContent = g.gloss; e.title = g.gloss; group.appendChild(e); }
        also.appendChild(group);
      });
      const forms = $('forms');
      forms.textContent = '';
      forms.dataset.label = 'Did you mean';
      (d.forms || []).forEach(w => {
        const s = document.createElement('span');
        s.textContent = w;
        if (d.picked && w === d.picked) s.className = 'on';
        s.onclick = () => { if (w !== d.picked) post({type: 'form', word: w}); };
        forms.appendChild(s);
      });
      // The word on the website (the window has a button for it at the end of the word's line; the popup, above its
      // page) — a word no dictionary has too.
      webs = d.webs || {}; webFirst = d.web || null;
      $('askai').title = 'Ask ' + (d.aiService || 'GPT') + ' (⌘↩)';
      $('askai').classList.toggle('off', d.askable === false);
      // (As wide as the widest of the page's websites: "✦ Ask AI" stays where it is when the tab lit changes language.)
      const web = $('web');
      web.style.minWidth = '';
      if (d.mode === 'window') {
        let widest = 0;
        web.className = 'pill on';
        for (const w of Object.values(webs).concat(webFirst ? [webFirst] : [])) {
          web.textContent = (w.short || w.name) + ' ↗';
          widest = Math.max(widest, web.getBoundingClientRect().width);
        }
        web.textContent = '';
        if (widest) web.style.minWidth = Math.ceil(widest) + 'px';
      }
      setWeb(webFirst);
      $('back').textContent = d.back ? '← ' + d.back : '';
      $('row2').hidden = !(d.back || fromWord || (d.forms || []).length || (d.also || []).length);
      $('chip').textContent = d.chip || '';
      $('star').hidden = true;
      $('speak').style.display = d.headword && !d.misspelt ? '' : 'none';
      const main = $('main'), chips = $('chips');
      // (A slide on its way belongs to the word before.)
      if (turning) { clearTimeout(turning.timer); turning = null; }
      main.classList.remove('turning'); main.style.minHeight = '';
      main.textContent = ''; chips.textContent = '';
      pages = []; pageOf = []; secList = []; kept = {}; active = 0;
      const white = document.createElement('b'); white.id = 'lit'; chips.appendChild(white);
      pending = new Set();
      sections = d.sections;
      // (The dictionaries of each language together, each run after its language — always, in the window and in the
      // popup: the tabs start where they always do, and the page says which language it reads the word in. The popup
      // named it for a word of two languages only: its key says the language, but the box typed into has no key.)
      let run = null, page = null;
      sections.forEach((s, i) => {
        const sec = document.createElement('section');
        sec.dataset.style = s.style; sec.dataset.dict = s.dict;
        // (Not shown: the tab names the dictionary.)
        const h = document.createElement('h2');
        const t = document.createElement('span'); t.className = 't'; t.textContent = s.title;
        h.appendChild(t);
        sec.appendChild(h);
        if (!run || (s.lang || '') !== (sections[i - 1].lang || '')) {
          // (A language's dictionaries: a run of tabs, and a page.)
          page = document.createElement('div'); page.className = 'page off'; page.dataset.lang = s.lang || '';
          main.appendChild(page); pages.push(page);
          const group = document.createElement('div'); group.className = 'lang'; chips.appendChild(group);
          if (s.lang) { const l = document.createElement('em'); l.textContent = s.lang.split('-')[0].toUpperCase(); group.appendChild(l); }
          run = document.createElement('div'); run.className = 'run'; group.appendChild(run);
        }
        page.appendChild(sec); secList.push(sec); pageOf.push(pages.length - 1);
        const c = document.createElement('span');
        c.textContent = s.title;
        c.onclick = () => select(i);
        run.appendChild(c);
      });
      $('tabs').hidden = sections.length === 0;
      // (A name too long for its tab: whole when the pointer rests on it.)
      for (const c of chips.querySelectorAll('span')) if (c.scrollWidth > c.clientWidth + 1) c.title = c.textContent;
      // The page opens at the first dictionary, or at the one a link inside it leads to.
      start = Math.max(0, sections.findIndex(s => s.dict === (focus || d.start)));
      // (Shown again after its process was started anew: at the dictionary that was read, as far into it.)
      place = window.motRestore || null; window.motRestore = null;
      if (place) { const k = sections.findIndex(s => s.dict === place.dict); if (k >= 0) start = k; else place = null; }
      // (The page of the dictionary it opens at is the one in sight.)
      active = pageOf[start] || 0;
      pages.forEach((p, k) => p.classList.toggle('off', k !== active));
      light(start, false);
      placeRow();
      if (place && place.held) following = false;
      // What is seen first (or what is laid out within 0.35 s), then the rest: that page's dictionaries down to the
      // one it opens at; the other pages after it is shown.
      order = members(active).concat(secList.map((_, i) => i).filter(i => pageOf[i] !== active));
      loaded = 0;
      while (loaded <= order.indexOf(start) && loadNext(true)) {}
      $('empty').textContent = d.empty || '';
      $('empty').hidden = !d.empty;
      // Nothing in the dictionaries: the website may have it.
      if (d.empty && d.web) {
        const a = document.createElement('a');
        a.href = d.web.url;
        a.textContent = 'Look up “' + d.web.word + '” on ' + d.web.name + ' ↗';
        $('empty').appendChild(document.createElement('br'));
        $('empty').appendChild(a);
      }
      // (A card that comes with a page is the page's: new, as the page is — the last page's card does not make it one
      // that was there already, left where the page was read.)
      if (d.ai) { aiOn = false; setAI(d.ai); } else if (!d.keepAI) setAI(null);
      window.scrollTo(0, 0);
      const g = gen;
      if (pending.size === 0 && !loadNext(true)) ready(g); else readyTimer = setTimeout(() => ready(g), 350);
    };
    // Nothing looked up yet (the window): the app's icon and the dictionaries in use.
    window.cover = function(c) {
      gen = c.generation; anchors = {}; leads = {}; focus = null; sections = []; pending = new Set(); lit = -1;
      if (turning) { clearTimeout(turning.timer); turning = null; }
      $('main').classList.remove('turning'); $('main').style.minHeight = '';
      pages = []; pageOf = []; secList = []; kept = {}; active = 0; order = [];
      clearTimeout(readyTimer); readyTimer = null;
      document.body.className = c.mode;
      $('word').textContent = ''; $('main').textContent = ''; $('chips').textContent = ''; $('forms').textContent = '';
      $('tabs').hidden = true;
      $('empty').hidden = true; setAI(null);
      $('cover-icon').src = c.icon || '';
      $('cover-icon').hidden = !c.icon;
      const list = $('cover-dicts'); list.textContent = '';
      (c.dicts || []).forEach(x => { const s = document.createElement('span'); s.textContent = x.label; s.title = x.title || ''; list.appendChild(s); });
      list.hidden = !list.firstChild;
      $('cover-hint').textContent = c.hint || ''; $('cover-hint').hidden = !c.hint;
      $('cover').hidden = false;
      window.scrollTo(0, 0);
    };
    window.addEventListener('message', e => {
      const m = e.data;
      if (!m || !m.motFrame) return;
      const f = document.getElementsByName(m.motFrame)[0];
      if (!f) return;
      if (m.type === 'anchor') {
        // (Measured again once the dictionary's stylesheet and fonts are in: the later place is the true one.)
        anchors[m.motFrame] = m.top; leads[m.motFrame] = m.lead; if (!readyTimer) applyAnchor();
        return;
      }
      // A link to another place of the same article.
      if (m.type === 'goto') {
        userScrolled = true;
        window.scrollTo({top: Math.max(0, f.getBoundingClientRect().top + window.scrollY + m.top - headHeight() - 14), behavior: 'smooth'});
        return;
      }
      if (m.type !== 'height') return;
      f.style.height = m.height + 'px';
      insets[m.motFrame] = {first: m.first, last: m.last, guard: m.guard};
      even(f.closest('section'));
      reported.add(m.motFrame);
      // (A dictionary above it laid out anew: the looked-up place is aimed at again, until the user scrolls — A11.)
      if (!readyTimer && aim < 0 && !turning) applyAnchor();
      // (Not in the middle of a slide: aimed at again when it is over.)
      if (aim >= 0 && !turning && performance.now() < aimUntil) {
        const sec = secList[aim];
        if (sec) { const y = anchorY(sec); window.scrollTo({top: Math.max(0, y !== null ? y : sectionY(aim)), behavior: 'smooth'}); }
      }
      if (pending.delete(m.motFrame) && readyTimer) {
        if (filled()) { ready(gen); return; }
        // (Not enough yet: the next dictionary; none left, it is all there is.)
        if (pending.size === 0 && !loadNext(true)) { ready(gen); return; }
      }
      reportHeightSoon();
      follow();
    });
    // How far the page is from its top and its bottom: the view bounces it there.
    let edgesAsked = false;
    function reportEdges() {
      if (edgesAsked) return;
      edgesAsked = true;
      requestAnimationFrame(() => { edgesAsked = false; post({type: 'edges', top: Math.max(0, scrollY), bottom: Math.max(0, document.documentElement.scrollHeight - innerHeight - scrollY)}); });
    }
    window.addEventListener('scroll', reportEdges, {passive: true});
    window.addEventListener('resize', reportEdges);
    new ResizeObserver(reportEdges).observe(document.body);
    // The speaker: the lit dictionary's own recording of the word, where its entry has one (the first in it); else
    // another dictionary's of the same language (a plain English-Chinese one has none: Webster's is read — but not
    // under Larousse, where "pain" and "chat" were read in English); else the voice of the Mac, in that language.
    // (An expression is read by the voice: a recording in its entry is of a word.)
    // The window's AI button: GPT on the word shown (⌘↩ does the same).
    // (Clicked twice, once asked: the second click of the two is no press on the answer shown.)
    $('askai').onclick = e => { if (e.detail < 2) post({type: 'ask'}); };
    // (⌘R and the menu's Pronounce run it too: they clicked the speaker, an SVG, which has no click() — nothing was
    // said, and nothing told. The review of 24f0deb, B03.)
    window.motSpeak = () => {
      const secs = secList;
      const first = lit >= 0 ? lit : start;
      const lang = sections[first] ? (sections[first].lang || '') : '';
      const order = [first, ...secs.map((_, i) => i).filter(i => i !== first && sections[i] && (sections[i].lang || '') === lang)];
      let a = null;
      if ($('word').textContent.trim().indexOf(' ') < 0) for (const i of order) {
        for (const f of (secs[i] ? secs[i].querySelectorAll('iframe') : [])) {
          try { a = f.contentDocument && f.contentDocument.querySelector('a[href^="sound://"]'); } catch (_) {}
          if (a) break;
        }
        if (a) break;
      }
      if (a) a.click(); else post({type: 'speak'});
    };
    $('speak').onclick = () => motSpeak();
    $('chip').onclick = () => post({type: 'chip'});
    $('back').onclick = () => post({type: 'back'});
    $('word').onclick = () => { if (document.body.classList.contains('popup') && !String(getSelection())) post({type: 'open'}); };

    // The AI card. a = null | {busy, again, model, term, ipa, meaning, sentence, note, error, wait}
    let aiHeld = 0;
    function setAI(a) {
      const card = $('ai'), body = $('ai-body');
      const was = aiOn, wasTop = was && card.classList.contains('top');
      // (The answer shown asked anew: the card keeps the height it has until the new answer is whole. Emptied to the
      // room of a first answer and grown back, it moved the dictionaries under it up and down. Any other question has
      // the room of its own answer: what is in the card is the answer to another, the page before's among them.)
      if (!a || !a.busy || !a.again) aiHeld = 0;
      else if (body.firstChild) aiHeld = body.getBoundingClientRect().height;
      aiOn = !!a; aiLang = a && a.lang || '';
      card.hidden = !a || (!!aiLang && !!sections[lit] && (sections[lit].lang || '') !== aiLang);
      // (The first dictionary of each page stands under the tabs, or under the card.)
      const firsts = () => secList.filter((_, i) => firstOfPage(i)).forEach(even);
      if (!a) { body.textContent = ''; if (wasTop) firsts(); return; }
      // An answer the user asked for about a word that has entries goes above them.
      // (It was asked for: it must be in view, so the page no longer scrolls to the expression by itself.)
      // (A slide between two languages' pages on its way is over at once: where it ends would undo this.)
      if (a.top) { if (card.nextElementSibling !== $('empty')) $('empty').before(card); if (!was) { settle(); userScrolled = true; window.scrollTo(0, 0); } }
      else if (card.previousElementSibling !== $('main')) $('main').after(card);
      card.classList.toggle('top', !!a.top);
      if (wasTop !== !!a.top) firsts();
      card.classList.toggle('busy', !!a.busy);
      $('ai-name').textContent = a.service || 'GPT';
      $('ai-model').textContent = a.model || '';
      // While the answer streams in the card keeps the room it will probably need.
      body.style.minHeight = a.busy && a.reserve ? (a.reserve * 1.6) + 'em' : '';
      body.textContent = '';
      const add = (cls, text, label) => {
        if (!text) return;
        if (label) { const k = document.createElement('span'); k.className = 'k'; k.textContent = label; body.appendChild(k); }
        const e = document.createElement('div'); e.className = cls; e.textContent = text; body.appendChild(e);
        return e;
      };
      // The header already names the word: its dictionary form is repeated only when it differs.
      const head = $('word').textContent.trim().toLowerCase(), term = (a.term || '').trim().toLowerCase();
      if (term && term !== head && !(a.busy && head.indexOf(term) === 0)) {
        const line = add('term', a.term);
        if (a.ipa) { const i = document.createElement('span'); i.className = 'ipa'; i.textContent = a.ipa; line.appendChild(i); }
      } else add('ipa-line', a.ipa);
      add('meaning', a.meaning, a.meaningLabel);
      add('sentence', a.sentence, a.sentenceLabel);
      add('note', a.note);
      add('err', a.error);
      if (!body.firstChild) add('wait', a.wait || '');
      // (The height the answer had, not a first answer's room: a short answer's card did not grow to wait. And the
      // height of the whole: the room under the text is not the same emptied and filled.)
      if (a.busy && aiHeld) {
        const cs = getComputedStyle(body);
        const inside = cs.boxSizing === 'border-box' ? 0 : parseFloat(cs.paddingTop) + parseFloat(cs.paddingBottom);
        body.style.minHeight = Math.max(0, aiHeld - inside) + 'px';
      }
    }
    window.ai = function(a) { setAI(a); reportHeightSoon(); };
    window.setStar = function(on) { $('star').hidden = !on; if (on) placeRow(); };
    window.motScrollBy = function(dy) { window.scrollBy(0, dy); byHand(); };
    // ⌥↑ / ⌥↓ in the window: the dictionary before or after the one being read.
    window.motTab = function(dir) {
      const n = secList.length, i = Math.min(n - 1, Math.max(0, lit + dir));
      if (n > 1 && i !== lit) select(i);
    };

    // Mot reads its own articles through the page (exact, and no Accessibility round trip).
    function frameAt(x, y) {
      const el = document.elementFromPoint(x, y);
      if (!el) return null;
      if (el.tagName === 'IFRAME') {
        const r = el.getBoundingClientRect();
        return el.contentDocument ? {doc: el.contentDocument, ox: r.left, oy: r.top} : null;
      }
      return el.closest('#ai-body') ? {doc: document, ox: 0, oy: 0} : null;
    }
    const wordChar = c => /[\\p{L}\\p{M}\\p{N}'\\u2019-]/u.test(c);
    // The word under a viewport point (CSS px) with the text of its block: {text, offset, x, y, w, h}.
    window.motWordAt = function(x, y) {
      const f = frameAt(x, y);
      if (!f) return null;
      const px = x - f.ox, py = y - f.oy, doc = f.doc;
      const caret = doc.caretRangeFromPoint(px, py);
      if (!caret || caret.startContainer.nodeType !== 3) return null;
      const node = caret.startContainer, s = node.nodeValue, at = caret.startOffset;
      // The caret may sit on either side of the character under the point.
      const under = i => {
        if (i < 0 || i >= s.length || !wordChar(s[i])) return false;
        const r = doc.createRange(); r.setStart(node, i); r.setEnd(node, i + 1);
        for (const b of r.getClientRects()) if (px >= b.left - 1 && px <= b.right + 1 && py >= b.top - 2 && py <= b.bottom + 2) return true;
        return false;
      };
      const i = under(at) ? at : under(at - 1) ? at - 1 : -1;
      if (i < 0) return null;
      let a = i, b = i + 1;
      while (a > 0 && wordChar(s[a - 1])) a--;
      while (b < s.length && wordChar(s[b])) b++;
      const wr = doc.createRange(); wr.setStart(node, a); wr.setEnd(node, b);
      const box = wr.getBoundingClientRect();
      const view = doc.defaultView || window;
      let block = node.parentNode;
      while (block && block !== doc.body && view.getComputedStyle(block).display.indexOf('inline') === 0) block = block.parentNode;
      block = block || doc.body;
      let text = '', offset = -1;
      const walker = doc.createTreeWalker(block, NodeFilter.SHOW_TEXT);
      for (let n = walker.nextNode(); n; n = walker.nextNode()) {
        if (n === node) offset = text.length + i;
        text += n.nodeValue;
        if (offset >= 0 && text.length > offset + 400) break;
      }
      if (offset < 0) return null;
      const start = Math.max(0, offset - 300);
      return {text: text.slice(start, offset + 300), offset: offset - start, x: box.left + f.ox, y: box.top + f.oy, w: box.width, h: box.height};
    };
    // Text selected in an article or in the AI card, and where it is: {text, x, y, w, h}.
    window.motSelection = function() {
      const docs = [[document, 0, 0]];
      // (Not what was selected on a page now out of sight.)
      for (const f of document.querySelectorAll('iframe')) {
        if (f.contentDocument && !f.closest('.page.off')) { const r = f.getBoundingClientRect(); docs.push([f.contentDocument, r.left, r.top]); }
      }
      for (const [doc, ox, oy] of docs) {
        const sel = doc.getSelection && doc.getSelection();
        if (!sel || sel.isCollapsed || !sel.rangeCount) continue;
        const text = sel.toString().trim();
        if (!text) continue;
        const b = sel.getRangeAt(0).getBoundingClientRect();
        return {text: text.slice(0, 600), x: b.left + ox, y: b.top + oy, w: b.width, h: b.height};
      }
      return null;
    };
    </script></body></html>
    """

    /// How a word stands: in the page's own script and in every entry's.
    private static let letters = """
    // Where the middle of a word's letters is, over its baseline: halfway from their foot to the mean of their tops, each
    // letter's body counting by its width — a tail, an accent and an i's dot left out —, never under the middle of the lowercase
    // letters nor over the capitals'; a Chinese character by its square. By it goes what stands beside the word: its
    // phonetics, the speaker, the star.
    const pen = document.createElement('canvas').getContext('2d');
    // To the screen's pixel. (`devicePixelRatio`: with the page's zoom in it.)
    const grid = v => Math.round(v * devicePixelRatio) / devicePixelRatio;
    const isHan = c => /[\\u2e80-\\u9fff\\uac00-\\ud7af\\uf900-\\ufaff\\uff00-\\uffef\\u{20000}-\\u{3ffff}]/u.test(c);
    // (In the font of a style: its size, or 0 where the pen cannot take it.)
    function setPen(cs, size) {
      pen.font = '1px serif';
      pen.font = cs.fontStyle + (/small-caps/.test(cs.fontVariantCaps) ? ' small-caps ' : ' ') + cs.fontWeight + ' ' + (size || cs.fontSize) + ' ' + cs.fontFamily;
      return pen.font === '1px serif' ? 0 : parseFloat(cs.fontSize);
    }
    const rise = c => pen.measureText(c).actualBoundingBoxAscent;
    // (A Chinese character's square by 中's: the system font's stands .35 of the size over the baseline, Songti's — a
    // headword's — .31.)
    function square() {
      const m = pen.measureText('中');
      return (m.actualBoundingBoxAscent - m.actualBoundingBoxDescent) / 2;
    }
    // (What is measured of a font while one is on its way is not kept: it may be another's, standing in for it.)
    const fontsAreIn = () => !document.fonts || document.fonts.status !== 'loading';
    // How far over its baseline a font's letters stand: on it, but Songti's, a Chinese font's (Larousse's words on a Mac),
    // .06 of their size over it. (The lowest line of an x drawn large: the pen says 0 of what does not reach the baseline.)
    const feet = {};
    function foot(cs) {
      const k = [cs.fontStyle, cs.fontWeight, cs.fontFamily].join('/');
      let part = feet[k];
      if (part === undefined) {
        const sheet = document.createElement('canvas'), wide = sheet.width = 240, high = sheet.height = 60;
        const p = sheet.getContext('2d', {willReadFrequently: true});
        p.font = cs.fontStyle + ' ' + cs.fontWeight + ' 200px ' + cs.fontFamily;
        p.fillText('x', 20, high);
        const dots = p.getImageData(0, 0, wide, high).data, row = 4 * wide;
        let up = 0;
        while (up < high && !dots.subarray((high - up - 1) * row, (high - up) * row).some((v, i) => i % 4 === 3 && v > 127)) up++;
        part = up < high ? up / 200 : 0;
        if (fontsAreIn()) feet[k] = part;
      }
      return part * parseFloat(cs.fontSize);
    }
    function letterMiddles(cs) { const up = foot(cs); return [(rise('x') + up) / 2, (rise('H') + up) / 2, square()]; }
    // How far a font reaches over and under its baseline, as its lines are laid out. (Asked at a large size: at the text's
    // own the pen gives whole points, half a point off.)
    const reaches = {};
    function reach(cs) {
      const k = [cs.fontStyle, cs.fontVariantCaps, cs.fontWeight, cs.fontFamily].join('/'), size = parseFloat(cs.fontSize);
      let far = reaches[k];
      if (!far) {
        if (!setPen(cs, '1000px')) return null;
        const m = pen.measureText('x');
        far = [m.fontBoundingBoxAscent / 1000, m.fontBoundingBoxDescent / 1000];
        if (fontsAreIn()) reaches[k] = far;
      }
      return far.map(v => v * size);
    }
    function wordMiddle(text, cs, accents) {
      setPen(cs);
      const [low, high, chinese] = letterMiddles(cs), up = foot(cs), most = 1.07 * rise('H');
      // (Twice each one's middle, by its width.)
      let width = 0, all = 0, han = false;
      for (const c of text) {
        const w = Math.max(pen.measureText(c).width, 1);
        if (isHan(c)) { han = true; width += w; all += w * 2 * chinese; continue; }
        if (!/[\\p{L}\\p{N}]/u.test(c)) continue;
        const b = accents ? c : c.normalize('NFD')[0];
        width += w;
        all += w * (Math.min(rise(b === 'i' ? '\\u0131' : b === 'j' ? '\\u0237' : b), most) + up);
      }
      return Math.min(Math.max(width ? all / width / 2 : low, low), han ? Math.max(high, chinese) : high);
    }
    // The middle of a word in a box of its own — a pill, the band of an expression found or of an entry's heading —, as the
    // app's own fields and lists have it (`WordMiddle.height`, in Swift, which says why): halfway between the middle of its
    // letters, their accents with them, and that of its outline, a tail counting for 0.7 of its depth. Chinese: its square's.
    function boxMiddle(text, cs) {
      const own = wordMiddle(text, cs, true), [low, high] = letterMiddles(cs);
      if ([...text].some(isHan)) return own;
      const ink = pen.measureText(text), tail = ink.actualBoundingBoxDescent;
      return Math.min(Math.max((own + (ink.actualBoundingBoxAscent + (tail > 0 ? -.7 * tail : foot(cs))) / 2) / 2, low), high);
    }
    // Where the baseline of an element's first line is, down from the page's top edge as it shows, and the box it has in that
    // line. (A mark of no size put before its text for a moment, and asked where it is: nothing is drawn meanwhile. The box
    // at the same moment: with the mark in it the lines can break elsewhere.)
    function firstLine(el) {
      const mark = document.createElement('span');
      mark.style.cssText = 'display:inline-block;width:0;height:0;margin:0;padding:0;border:0';
      el.prepend(mark);
      const line = {base: mark.getBoundingClientRect().bottom, box: el.getClientRects()[0]};
      mark.remove();
      return line;
    }
    const baselineOf = el => firstLine(el).base;
    """

    /// Runs in every article iframe: reports its height to the shell, highlights the looked-up
    /// expression inside a longer entry, and tells the app which words a recording belongs to.
    static let frameScript = """
    (function(){
      if (window === window.top || !window.name || window.name.charAt(0) !== 'f') return;
      \(letters)
      const params = new URLSearchParams(location.search);
      let last = -1;
      // No block of an entry scrolls up and down by itself: the page that holds the entries is what scrolls.
      // A block whose height its dictionary limits becomes as tall as what is in it; what still sticks out of a
      // block (the padding of its last line's boxes, in one dictionary) is nothing to scroll to.
      let scrollers = null;
      function findScrollers() {
        scrollers = [];
        if (!document.body) return;
        for (const e of document.body.querySelectorAll('*')) {
          const o = getComputedStyle(e).overflowY;
          if (o === 'auto' || o === 'scroll') scrollers.push(e);
        }
      }
      function settle() {
        if (!scrollers) findScrollers();
        for (const e of scrollers) {
          if (e.motStill || e.scrollHeight <= e.clientHeight + 1) continue;
          e.style.setProperty('max-height', 'none', 'important');
          e.style.setProperty('height', 'auto', 'important');
          if (e.scrollHeight > e.clientHeight + 1) {
            e.scrollTop = 0;
            e.style.setProperty('overflow-y', 'hidden', 'important');
            e.motStill = true;
          }
        }
      }
      // The entry is measured, and so shown, only in its dictionary's own style: read before its stylesheet has
      // arrived, its text is in the browser's style (larger), and jumps when the stylesheet does arrive. The same
      // for the fonts the style brings. Not for ever: what has not come when the page has loaded, or after 0.3 s,
      // is not waited for.
      // (Nothing of it is seen while it waits: its frame has no height before the first `report`. So nothing is done to it
      // to keep it out of sight. Made "hidden", it was hidden still in part as it was measured, where its style lets things
      // change slowly — Webster's row of tabs, "transition: all .1s" —, and stood a row too high; made transparent, one that
      // shows itself, by a script of its own, was never seen.)
      let styled = false, loaded = false, over = false, placed = null, fontsAsked = false, noted = false;
      function sheetsIn() {
        let all = true;
        for (const l of document.querySelectorAll('link[rel~="stylesheet" i]')) {
          if (l.sheet || l.motOver || !l.getAttribute('href')) continue;
          all = false;
          if (l.motAsked) continue;
          l.motAsked = true;
          l.addEventListener('load', style);
          l.addEventListener('error', function() { l.motOver = true; style(); });
        }
        return all;
      }
      function style() {
        if (styled || !document.body) return;
        if (!over) {
          if (!loaded && !sheetsIn()) return;
          // (A font is asked for when text is laid out in it.)
          void document.body.offsetHeight;
          if (document.fonts && document.fonts.status === 'loading') { fontsLater(); return; }
        }
        styled = true;
        if (placed) place(placed);
        report();
      }
      // Once the fonts are in: again, as a task — never straight from the promise. WebKit at times says a font is
      // loading while the promise for the fonts has already settled, and a promise's callbacks all run before any
      // timer: going round from it went round for good, the 0.3 s limit never came, and the page's process hung
      // (the hung process sampled, at this check). Where the two disagree, a note for the log,
      // once a page.
      function fontsLater() {
        if (fontsAsked) return;
        fontsAsked = true;
        const again = () => {
          if (!noted && document.fonts.status === 'loading') {
            noted = true;
            const late = [...document.fonts].filter(f => f.status === 'loading').map(f => f.family).join(', ');
            try { window.webkit.messageHandlers.mot.postMessage({type: 'note', text: 'fonts said to be in while loading: ' + (late || '?').slice(0, 160)}); } catch (_) {}
          }
          setTimeout(() => { fontsAsked = false; style(); }, 16);
        };
        document.fonts.ready.then(again, again);
      }
      // Where the entry's first and last lines are (text, pictures), and how far down something is drawn after the
      // last line or around it (a card's background, a button's border): for the room the page leaves under the entry.
      function drawn(n, r) {
        // (Inside a closed <details> — WordReference's folded phrases — a text still says where it would be.)
        const e = n.nodeType === 1 ? n : n.parentElement;
        if (e && e.checkVisibility && !e.checkVisibility()) return false;
        for (let p = e; p && p !== document.body; p = p.parentElement) {
          if (p.parentElement && p.parentElement.tagName === 'DETAILS' && !p.parentElement.open && p.tagName !== 'SUMMARY') return false;
          const cs = getComputedStyle(p);
          if (cs.visibility === 'hidden' || cs.opacity === '0') return false;
          if (cs.overflowX !== 'visible' || cs.overflowY !== 'visible') {
            const b = p.getBoundingClientRect();
            if (b.width < 1 || b.height < 1 || r.bottom <= b.top || r.top >= b.bottom) return false;
          }
        }
        return true;
      }
      // A colour that can be told from the page's near-white (#fbfbfa): a white card on it is not seen.
      function seen(c) {
        c = String(c);
        const v = c.slice(c.indexOf('(') + 1, c.indexOf(')')).split(',').map(parseFloat);
        if (v.length < 3 || v.some(isNaN)) return false;
        const a = v.length > 3 ? v[3] : 1;
        return a >= .05 && Math.max(Math.abs(v[0] - 251), Math.abs(v[1] - 251), Math.abs(v[2] - 250)) * a >= 10;
      }
      // What is seen of a box the dictionary's style draws, top and bottom: its background, its picture, its shadow, its
      // side borders — all of it; a border along its top or bottom alone — that line. Null: nothing.
      const solid = new Set(['IMG', 'HR', 'svg', 'CANVAS', 'VIDEO', 'PICTURE', 'INPUT', 'BUTTON', 'SELECT', 'TEXTAREA', 'OBJECT', 'EMBED', 'IFRAME']);
      // (A shadow nobody sees — a white card's, a few hundredths of black — is none.)
      const shaded = v => v !== 'none' && (v.match(/(rgba?|color)\\([^)]*\\)/g) || [v]).some(seen);
      function paint(e, q) {
        const cs = getComputedStyle(e), lined = (c, s) => parseFloat(c['border' + s + 'Width']) > 0 && seen(c['border' + s + 'Color']);
        const line = s => lined(cs, s);
        if (solid.has(e.tagName) || cs.backgroundImage !== 'none' || shaded(cs.boxShadow) || seen(cs.backgroundColor)
            || line('Left') || line('Right')) return {top: q.top, bottom: q.bottom};
        const t = line('Top'), b = line('Bottom');
        let out = t || b ? {top: t ? q.top : q.bottom - parseFloat(cs.borderBottomWidth), bottom: b ? q.bottom : q.top + parseFloat(cs.borderTopWidth)} : null;
        // (What the style writes or draws before or after it: a text by its letters; a picture, a badge, as all of the box.)
        for (const p of ['::before', '::after']) {
          const c = getComputedStyle(e, p), what = c.content;
          if (!what || what === 'none' || what === 'normal' || c.display === 'none' || c.visibility === 'hidden' || c.opacity === '0') continue;
          let m = null;
          const said = /^"((?:[^"\\\\]|\\\\.)*)"$/.exec(what);
          if (!said || c.backgroundImage !== 'none' || shaded(c.boxShadow) || seen(c.backgroundColor)
              || ['Top', 'Bottom', 'Left', 'Right'].some(s => lined(c, s))) m = {top: q.top, bottom: q.bottom};
          else if (said[1].trim()) m = written(e, cs, c, said[1].replace(/\\\\(.)/g, '$1'), q, p === '::after');
          if (m) out = out ? {top: Math.min(out.top, m.top), bottom: Math.max(out.bottom, m.bottom)} : m;
        }
        return out;
      }
      // A text's ink: its font leaves room above and under its letters that is not seen. Of a text in several lines, the
      // letters of its first line are what is seen first, those of its last what is seen last: found by halves, a text's
      // rectangles coming line by line.
      function cased(t, cs) {
        return cs.textTransform === 'uppercase' ? t.toUpperCase() : cs.textTransform === 'lowercase' ? t.toLowerCase()
          : cs.textTransform === 'capitalize' ? t.replace(/(^|\\s)\\S/g, c => c.toUpperCase()) : t;
      }
      const part = document.createRange();
      function onLine(n, line, end) {
        const t = n.nodeValue;
        const all = (a, b) => {
          part.setStart(n, a); part.setEnd(n, b);
          for (const r of part.getClientRects()) if (r.width > 0 && (end ? (r.top + r.bottom) / 2 <= line.top : (r.top + r.bottom) / 2 >= line.bottom)) return false;
          return true;
        };
        let lo = 0, hi = t.length;
        while (lo < hi) {
          const m = end ? (lo + hi) >> 1 : (lo + hi + 1) >> 1;
          if (end) { if (all(m, t.length)) hi = m; else lo = m + 1; } else if (all(0, m)) lo = m; else hi = m - 1;
        }
        return (end ? t.slice(lo) : t.slice(0, lo)).replace(/^[\\udc00-\\udfff]|[\\ud800-\\udbff]$/g, '');
      }
      function inked(n, r, head, tail) {
        try {
          const cs = getComputedStyle(n.parentElement), h = r.bottom - r.top, far = reach(cs);
          if (!far || !setPen(cs)) return r;
          const one = head.top === tail.top, first = one ? n.nodeValue : onLine(n, head, false), last = one ? first : onLine(n, tail, true);
          const a = pen.measureText(cased(first, cs).trim()), z = one ? a : pen.measureText(cased(last, cs).trim());
          if (!(far[0] > 0) || !(far[1] >= 0)) return r;
          return {top: r.top + Math.min(.4 * h, Math.max(0, far[0] - a.actualBoundingBoxAscent)),
                  bottom: r.bottom - Math.min(.4 * h, Math.max(0, far[1] - z.actualBoundingBoxDescent))};
        } catch (_) { return r; }
      }
      // A text the style writes before or after an element: on the baseline of the element's first line, or of its last (an
      // element in a line is as tall as its font; one that is a block has lines of its own height, in its padding).
      function written(e, cs, c, text, q, end) {
        try {
          const far = reach(cs);
          if (!far) return q;
          const [up, down] = far;
          let base;
          const of = k => parseFloat(cs[k]) || 0, half = cs.display === 'inline' ? 0 : ((parseFloat(cs.lineHeight) || up + down) - up - down) / 2;
          if (end) base = q.bottom - of('borderBottomWidth') - of('paddingBottom') - half - down;
          else base = q.top + of('borderTopWidth') + of('paddingTop') + half + up;
          if (!setPen(c)) return q;
          const m = pen.measureText(cased(text, c).trim());
          return {top: base - m.actualBoundingBoxAscent, bottom: base + m.actualBoundingBoxDescent};
        } catch (_) { return q; }
      }
      // What is seen first and last of the entry: where its first line's ink begins, or a box drawn above or around it
      // (a band, buttons); where its last line's ink ends, and how far down a box drawn after it or around it goes.
      function lines() {
        const out = {first: null, last: null, guard: 0}, b = document.body, g = document.createRange(), sy = window.scrollY;
        const wide = document.documentElement.clientWidth;
        function box(n) {
          let rs;
          if (n.nodeType === 3) { if (!n.nodeValue.trim()) return null; g.selectNodeContents(n); rs = [...g.getClientRects()]; }
          else if (n.tagName === 'IMG') rs = [n.getBoundingClientRect()];
          else return null;
          rs = rs.filter(r => r.width >= 1 && r.height >= 1);
          if (!rs.length) return null;
          // (The line it begins on and the one it ends on.)
          const head = rs.reduce((a, r) => r.top < a.top ? r : a), tail = rs.reduce((a, r) => r.bottom > a.bottom ? r : a);
          const r = {top: head.top, bottom: tail.bottom};
          // (Not a text put out of sight, to the side or over the page, nor one in a colour that is not seen.)
          if (Math.max(...rs.map(r => r.right)) <= 0 || Math.min(...rs.map(r => r.left)) >= wide || r.bottom + sy <= 0) return null;
          if (n.nodeType === 3) {
            const c = getComputedStyle(n.parentElement).color, v = c.slice(c.indexOf('(') + 1, c.indexOf(')')).split(',');
            if (v.length > 3 && parseFloat(v[3]) < .05) return null;
          }
          if (!drawn(n, r)) return null;
          const k = n.nodeType === 3 ? inked(n, r, head, tail) : r;
          return {top: k.top, bottom: k.bottom, lineTop: head.top, firstLineEnd: head.bottom, lastLineTop: tail.top, lineBottom: tail.bottom};
        }
        // (Not into what is not shown: a part folded away, an element hidden.)
        const shown = {acceptNode(n) {
          if (n.nodeType !== 1) return NodeFilter.FILTER_ACCEPT;
          if (n.checkVisibility && !n.checkVisibility()) return NodeFilter.FILTER_REJECT;
          const p = n.parentElement;
          return p && p.tagName === 'DETAILS' && !p.open && n.tagName !== 'SUMMARY' ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
        }};
        const kinds = NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT;
        const drawnBox = n => { const q = n.getBoundingClientRect(); return q.width >= 1 && q.height >= 1 && q.bottom + sy > 0 && drawn(n, q) ? paint(n, q) : null; };
        const inline = n => n.nodeType === 3 || n.tagName === 'IMG';
        let w = document.createTreeWalker(b, kinds, shown), n = w.firstChild(), top = Infinity, line = null;
        for (let i = 0; n && i < 1500; i++, n = w.nextNode()) {
          const r = box(n);
          if (r) { top = Math.min(top, r.top); line = r.firstLineEnd; break; }
          const p = n.nodeType === 1 ? drawnBox(n) : null;
          if (p) top = Math.min(top, p.top);
        }
        // (What else stands on that first line, after it: a word set higher, a badge.)
        for (let i = 0; line != null && i < 300 && (n = w.nextNode()); i++) {
          if (inline(n)) {
            const r = box(n);
            if (!r) continue;
            if (r.lineTop >= line) break;
            top = Math.min(top, r.top);
          } else {
            const q = n.getBoundingClientRect();
            if (q.width < 1 || q.height < 1) continue;
            if (q.top >= line) break;
            const p = drawnBox(n);
            if (p) top = Math.min(top, p.top);
          }
        }
        if (top < Infinity) out.first = Math.round((top + sy) * 10) / 10;
        w = document.createTreeWalker(b, kinds, shown);
        while (w.lastChild()) {}
        n = w.currentNode === b ? null : w.currentNode;
        let found = null, lowest = -Infinity;
        line = null;
        for (let i = 0; n && i < 1500; i++, n = w.previousNode()) {
          const r = box(n);
          if (r) { lowest = r.bottom; found = n; line = r.lastLineTop; break; }
          const p = n.nodeType === 1 ? drawnBox(n) : null;
          if (p) out.guard = Math.max(out.guard, p.bottom + sy);
        }
        // (What else stands on that last line, before it: a label set lower, a letter going further down — "‹glass›" is
        // not the lowest of "熔制 róngzhì ‹glass›".)
        for (let i = 0; line != null && i < 300 && (n = w.previousNode()) && n !== b; i++) {
          if (inline(n)) {
            const r = box(n);
            if (!r) continue;
            if (r.lineBottom <= line) break;
            lowest = Math.max(lowest, r.bottom);
          } else {
            const q = n.getBoundingClientRect();
            if (q.width < 1 || q.height < 1) continue;
            if (q.bottom <= line) break;
            const p = drawnBox(n);
            if (p) out.guard = Math.max(out.guard, p.bottom + sy);
          }
        }
        if (found) out.last = Math.round((lowest + sy) * 10) / 10;
        for (let p = found && found.parentElement; p && p !== b; p = p.parentElement) {
          const v = paint(p, p.getBoundingClientRect());
          if (v) out.guard = Math.max(out.guard, v.bottom + sy);
        }
        out.guard = Math.round(out.guard * 10) / 10;
        return out;
      }
      let lastLines = '';
      // The band of a highlighted expression has as much over the words as under them: an inline box is as tall as its
      // font, whose letters stand low in it. (What is moved is the shadow that rounds the band off, by no more than its
      // width, and by whole pixels: else its last line was not drawn in one place of five, its lower corners cut.)
      // An expression in several pieces ("<b>at</b> all") is one band: moved as one — a word in italics and the next upright
      // stood a pixel apart — and round at its two ends only.
      function level() {
        const hits = [...document.querySelectorAll('.mot-hit')], text = hits.map(e => e.textContent).join(' '), low = [];
        const pad = document.querySelector('.mot-pad') || document.body;
        // (Measured without the room it was given last time. Taken off what was measured with it, that room — not to a 64th
        // of a pixel what was asked for, in a page zoomed — was 3 px and 4 px in turn, and the entry trembled; and what is
        // placed by itself, which it does not move, was given more each time.)
        if (pad.style.paddingTop) pad.style.removeProperty('padding-top');
        // (Where it stands, in as many lines as it has. Not a text kept out of sight, over the page.)
        const top = Math.min(...hits.map(e => e.getClientRects()[0]).filter(r => r && r.bottom + window.scrollY > 0).map(r => r.top + window.scrollY));
        for (const e of hits) {
          const cs = getComputedStyle(e), was = e.style.whiteSpace;
          if (!setPen(cs)) continue;
          // (In one line: what a link leads to can be a block of several.)
          const middle = boxMiddle(cased(text, cs), cs);
          e.style.whiteSpace = 'nowrap';
          const {base, box} = firstLine(e);
          e.style.whiteSpace = was;
          if (!box) continue;
          low.push(Math.min(Math.max(base - middle - (box.top + box.bottom) / 2, -2), 2));
          // (Drawn as it is, not the darker of it and its ground (`.mot-hit`), on a ground darker than it in red, green or
          // blue: it was green on the Oxford Advanced's grey boxes, and in a dark one the words went with it. And where the
          // letters are white: their ground is dark, whatever draws it.)
          const [red, green, blue] = (cs.color.match(/[\\d.]+/g) || []).map(Number), white = .3 * red + .59 * green + .11 * blue > 160;
          e.style.mixBlendMode = white || ground(e).some((v, i) => v < [249, 227, 137][i]) ? 'normal' : '';
        }
        if (!low.length) return;
        const by = grid(low.reduce((a, b) => a + b) / low.length);
        hits.forEach((e, i) => {
          const last = i === hits.length - 1;
          e.style.setProperty('--mot-low', by + 'px');
          if (hits.length > 1) e.style.borderRadius = (i ? '0 ' : '3px ') + (last ? '3px 3px ' : '0 0 ') + (i ? '0' : '3px');
        });
        // (Nor is it cut by the entry's upper edge, where it is the first thing of it and taller than its line: WordReference's
        // headings began 3 px over it. The room it is given there is taken from what the page leaves over the entry.)
        const more = Math.ceil(2 - by - top);
        if (more > 0) pad.style.setProperty('padding-top', more + 'px', 'important');
      }
      // What an element stands on: the grounds of all that hold it, one over the other, on the page's, white. (A picture
      // among them: black, for all that is known of it.)
      function ground(e) {
        const all = [];
        for (let p = e.parentElement; p; p = p.parentElement) {
          const cs = getComputedStyle(p), own = cs.backgroundImage === 'none' ? (cs.backgroundColor.match(/[\\d.]+/g) || []).map(Number) : [0, 0, 0];
          if (own.length < 4) own.push(1);
          all.push(own);
          if (own[3] === 1) break;
        }
        return all.reduceRight((under, own) => under.map((v, i) => v + (own[i] - v) * own[3]), [255, 255, 255]);
      }
      // A small box beside a headword, or in a band — Larousse's pronunciation and its number, a part of speech — has its
      // middle at the word's, or the band's: on the word's baseline, its smaller text's box hung 1.5 to 3.5 px under them.
      // The words of a band of one line stand in its middle too, as the eye takes them: their line has as much over it as
      // under it, their letters stand 1 px low in it. (Not a box that went on to a line of its own.)
      function abreast() {
        const moves = [];
        for (const e of document.querySelectorAll('.larousse-fc :is(.headword-line>.pronunciation,.headword>.homograph-number,:is(.subentry,.pos-heading)>:is(.grammar-label,.source-metadata,.subentry-headword,.subentry-qualifier))')) {
          const p = e.parentElement, r = e.getBoundingClientRect(), b = p.getBoundingClientRect(), cs = getComputedStyle(e);
          const word = p.matches('.headword') ? p : p.querySelector('.headword');
          let to = null, at = (r.top + r.bottom) / 2;
          if (word) {
            const cs = getComputedStyle(word), own = [...word.childNodes].filter(n => n.className !== 'homograph-number').map(n => n.textContent).join('');
            if (setPen(cs)) to = baselineOf(word) - wordMiddle(cased(own, cs), cs);
          } else {
            const ps = getComputedStyle(p), line = b.height - parseFloat(ps.paddingTop) - parseFloat(ps.paddingBottom);
            if (line < 1.6 * parseFloat(ps.lineHeight)) to = (b.top + b.bottom) / 2;
            if (to !== null && !e.matches('.grammar-label')) { if (setPen(cs)) at = baselineOf(e) - boxMiddle(cased(e.textContent, cs), cs); else to = null; }
          }
          // (Nothing to be level with — the band went on to a second line, in a window made narrow —: back where it was.)
          const was = parseFloat(e.style.top) || 0, by = to === null ? 0 : to - at + was;
          if (to !== null || was) moves.push([e, Math.abs(by) < r.height / 3 ? by : 0]);
        }
        for (const [e, by] of moves) { e.style.position = 'relative'; e.style.top = Math.round(by * 100) / 100 + 'px'; }
      }
      function report() {
        const b = document.body; if (!b || !styled) return;
        settle();
        try { level(); abreast(); } catch (e) {}
        const h = Math.ceil(Math.max(b.getBoundingClientRect().bottom + window.scrollY, 0));
        let l = {first: null, last: null, guard: 0};
        try { l = lines(); } catch (e) {}
        const key = l.first + '/' + l.last + '/' + l.guard;
        if (h !== last || key !== lastLines) { last = h; lastLines = key; parent.postMessage({motFrame: window.name, type: 'height', height: h, first: l.first, last: l.last, guard: l.guard}, '*'); }
        // The looked-up place laid out anew — a wider window, a larger text, a picture come in above it —: where it is now.
        // (Its place as first measured led the page to another sense of the entry: the review of 7fa7382, A11.)
        if (placed) { const t = top(placed), l2 = lead(placed); if (t + '/' + l2 !== placedAt) place(placed); }
      }
      function top(el) { return Math.max(0, el.getBoundingClientRect().top + window.scrollY); }
      // How far over a place the page is cut: a little, and between two lines — a fixed distance over it went through
      // the line there, whose lower half showed under the header.
      function lead(el) {
        const t = el.getBoundingClientRect().top, aim = t - 34;
        let cut = aim;
        try {
          const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), range = document.createRange();
          w.currentNode = el;
          for (let i = 0, n = w.previousNode(); n && i < 400; i++, n = w.previousNode()) {
            if (!n.nodeValue.trim()) continue;
            range.selectNodeContents(n);
            const rects = range.getClientRects();
            let far = rects.length > 0;
            for (const q of rects) {
              if (q.height < 1 || q.width < 1) continue;
              if (q.bottom > aim - 90) far = false;
              if (q.top < aim && q.bottom > aim + 1 && q.top > aim - 60) cut = Math.min(cut, q.top);
            }
            if (far) break;
          }
        } catch (e) {}
        return Math.round((t - cut + (cut < aim ? 3 : 0)) * 10) / 10;
      }
      let placedAt = '';
      function place(el) {
        placed = el;
        const t = top(el), l = lead(el);
        placedAt = t + '/' + l;
        parent.postMessage({motFrame: window.name, type: 'anchor', top: t, lead: l}, '*');
      }
      // A place by the name a link gives it (one dictionary's links say "h4" for what it marks "h4-anchor").
      function byId(id) {
        return id ? (document.getElementById(id) || document.getElementById(id + '-anchor') || document.getElementsByName(id)[0] || null) : null;
      }
      // A place inside a part of the entry that is folded away (a tab that is not the chosen one):
      // the control that shows that part is pressed. True when something was unfolded.
      function reveal(el) {
        let changed = false;
        for (let p = el.parentElement; p && p !== document.body; p = p.parentElement) {
          if (p.tagName === 'DETAILS' && !p.open) { p.open = true; changed = true; continue; }
          if (!p.id || !/^[A-Za-z0-9_.-]+$/.test(p.id) || getComputedStyle(p).display !== 'none') continue;
          const c = document.querySelector(`[onclick*="'${p.id}'"],[aria-controls="${p.id}"],[data-target="#${p.id}"]`);
          if (c) { c.click(); changed = true; }
        }
        return changed;
      }
      function mark(el) {
        reveal(el);
        el.classList.add('mot-hit');
        place(el);
      }
      // Case- and accent-insensitive search for an expression in the article's text; the match
      // may span inline elements ("<b>se rendre</b> compte").
      function fold(s) { return s.normalize('NFD').replace(/[\\u0300-\\u036f]/g, '').toLowerCase().replace(/[\\u2019\\u2018]/g, "'"); }
      function findText(list) {
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {acceptNode: n => {
          const p = n.parentNode && n.parentNode.nodeName;
          return p === 'SCRIPT' || p === 'STYLE' ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT; }});
        // (Two texts of different blocks, or with a line break between them, are not one word: a heading that ends in
        // "up" and what follows it, which begins with "stop".)
        const blocks = 'address,article,aside,blockquote,caption,center,dd,details,div,dl,dt,figcaption,figure,footer,form,h1,h2,h3,h4,h5,h6,header,li,main,nav,ol,p,pre,section,summary,table,tbody,td,tfoot,th,thead,tr,ul';
        let block = null;
        // (What stands in a grid, or in a row laid out as one, is a block whatever it is, where the dictionary's style is in by
        // now: Webster's links "on the turn" and "out of turn", side by side, made one "turn out", the space between them marked
        // too — a cell of its own.)
        const rows = new Map(), row = p => { if (!rows.has(p)) rows.set(p, /flex|grid/.test(getComputedStyle(p).display)); return rows.get(p); };
        const blockOf = n => {
          let p = n.parentElement;
          while (p && p !== document.body && !p.matches(blocks) && !(p.parentElement && row(p.parentElement))) p = p.parentElement;
          return p || document.body;
        };
        const apart = (n, own) => {
          if (own !== block) return true;
          let p = n;
          while (p !== own && !p.previousSibling) p = p.parentNode;
          return p !== own && p.previousSibling.nodeName === 'BR';
        };
        const nodes = []; let text = '';
        for (let n = walker.nextNode(); n && text.length < 400000; n = walker.nextNode()) {
          const own = blockOf(n);
          if (nodes.length && apart(n, own)) text += '\\n';
          block = own;
          const t = fold(n.nodeValue).replace(/\\s/g, ' ');
          if (t.length !== n.nodeValue.length) { nodes.push({node: n, start: text.length, same: false}); text += ' '.repeat(n.nodeValue.length); }
          else { nodes.push({node: n, start: text.length, same: true}); text += t; }
        }
        const isWord = c => /[a-z0-9\\u00c0-\\u024f]/i.test(c);
        const holding = at => { let lo = 0, hi = nodes.length - 1; while (lo < hi) { const m = (lo + hi + 1) >> 1; if (nodes[m].start <= at) lo = m; else hi = m - 1; } return nodes[lo]; };
        // (A link to another expression, named with these words and more — a list's "go off on a tangent" for "go off
        // on" — is that one's name, not a place that says what these are. Not "go off on someone": whom it is said of.)
        const stands = new Set(\(LookupEngine.standIns.sorted().description)), leads = new Set(\(LookupEngine.leadIns.sorted().description));
        const namesLonger = (at, q) => {
          const link = holding(at).node.parentElement && holding(at).node.parentElement.closest('a');
          if (!link) return false;
          const t = fold(link.textContent).replace(/\\s+/g, ' ').trim();
          const i = t.indexOf(q);
          if (t === q || i < 0) return false;
          const words = s => s.split(/[^a-z\\u00c0-\\u024f']+/).filter(w => w);
          return words(t.slice(0, i)).some(w => !stands.has(w) && !leads.has(w)) || words(t.slice(i + q.length)).some(w => !stands.has(w));
        };
        for (const raw of list) {
          const q = fold(raw).replace(/\\s+/g, ' ').trim();
          if (q.length < 2) continue;
          let at = -1, from = 0;
          while ((at = text.indexOf(q, from)) >= 0) {
            const before = at > 0 ? text[at - 1] : ' ', after = at + q.length < text.length ? text[at + q.length] : ' ';
            if (!isWord(before) && !isWord(after)) { if (!namesLonger(at, q)) break; from = at + 1; continue; }
            // (Or an element's whole text: the expression, and its part of speech right after it.)
            const i = holding(at);
            if (text.slice(i.start, i.start + i.node.nodeValue.length).trim() === q) break;
            from = at + 1;
          }
          if (at < 0) continue;
          const end = at + q.length;
          let a = null, b = null;
          for (const item of nodes) {
            const len = item.node.nodeValue.length;
            if (!a && at < item.start + len) a = [item.node, at - item.start];
            if (end <= item.start + len) { b = [item.node, end - item.start]; break; }
          }
          if (!a || !b) continue;
          try {
            // (Its words in an element of their own, placed, and so drawn after all of the band: in a heading of two low
            // lines the second one's lay over the tails of the first. The letters it stands against, from the space before
            // them, the same: where it is drawn as it is — `level` —, it hid the apostrophe of Larousse's "s'abandonner à".)
            const placed = (n, from, to) => {
              // (The text they are a part of stays one: Larousse lays some of its headings out as a row, and each piece was a
              // column there, "Çà / et / là" on three lines. Its style is not in yet: whatever the text stands in.)
              if ((from > 0 || to < n.data.length) && n.parentNode.localName !== 'mot-text') { const whole = document.createElement('mot-text'); n.replaceWith(whole); whole.append(n); }
              const words = document.createElement('mot-words'), r = document.createRange();
              words.style.position = 'relative'; r.setStart(n, from); r.setEnd(n, to); r.surroundContents(words);
              return words;
            };
            const band = (n, from, to) => {
              const words = placed(n, from, to), m = document.createElement('span');
              m.className = 'mot-hit'; words.replaceWith(m); m.append(words);
              return m;
            };
            if (a[0] === b[0]) mark(band(a[0], a[1], b[1]));
            else {
              // Spans several nodes: highlight the pieces.
              const parts = [];
              for (const item of nodes) {
                const len = item.node.nodeValue.length, s = Math.max(at, item.start), e2 = Math.min(end, item.start + len);
                if (s < e2) parts.push([item.node, s - item.start, e2 - item.start]);
              }
              let first = null;
              for (const part of parts) { const w = band(...part); if (!first) first = w; }
              if (first) mark(first);
            }
            let left = at;
            while (left > 0 && text[left - 1].trim()) left--;
            if (left < at) { const {node, start} = holding(at - 1); placed(node, Math.max(left - start, 0), at - start); }
            return true;
          } catch (_) {}
        }
        return false;
      }
      function highlight() {
        const at = params.get('at');
        if (at) {
          const el = byId(at);
          if (el) { if (reveal(el)) setTimeout(() => place(el), 0); else place(el); return; }
        }
        const id = params.get('hl');
        if (id) {
          const el = document.getElementById(id);
          if (el) {
            // The expression's own heading ("give sth up") when the element is one; else the heading inside it.
            const ownText = Array.prototype.some.call(el.childNodes, n => n.nodeType === 3 && n.nodeValue.trim());
            mark(ownText ? el : (el.querySelector('.x_xoh') || el.firstElementChild || el));
            return;
          }
        }
        const find = params.get('find');
        if (find) { try { findText(JSON.parse(find)); } catch (_) {} }
      }
      // The words a recording belongs to (read aloud when the file can't be played): the text
      // right after the speaker icon, up to a line break, a new block or a translation — without another recording's
      // speaker, whose label is not this one's words ("fr 🔊 Canadian 🔊": "Canadian" was read, in French, for the word).
      // Words, that is: a label of one word ("fr", "UK") or a pronunciation written out ("bōⁿ-ˈzhür", "/ˈæpl/") is not
      // what the recording says — none then, and the entry's word is read.
      const cjk = /[\\u2E80-\\u9FFF\\uAC00-\\uD7AF\\uF900-\\uFAFF\\uFF00-\\uFFEF]/;
      const respelt = /[\\u0250-\\u036F\\u1D00-\\u1DBF\\u2070-\\u209F]|^[\\s]*[\\/\\[\\\\]/;
      const sayable = t => !respelt.test(t.normalize('NFC')) && (t.match(/[A-Za-z\\u00C0-\\u024F]{2,}/g) || []).length >= 2;
      function spoken(a) {
        let out = '';
        for (let n = a.nextSibling; n && out.length < 300; n = n.nextSibling) {
          if (n.nodeName === 'BR') { if (out.trim()) break; else continue; }
          if (n.nodeType === 1 && (n.matches('a[href^="sound:" i]') || n.querySelector('a[href^="sound:" i]'))) continue;
          const t = n.textContent || '';
          if (cjk.test(t)) { out += t.split(cjk)[0]; break; }
          if (n.nodeType === 1 && out.trim() && getComputedStyle(n).display !== 'inline') break;
          out += t;
        }
        out = out.replace(/\\s+/g, ' ').trim();
        if (sayable(out)) return out;
        const own = (a.textContent || '').replace(/\\s+/g, ' ').trim();
        return sayable(own) ? own : '';
      }
      document.addEventListener('click', e => {
        const a = e.target.closest && e.target.closest('a[href^="sound://"],a[href^="x-dictionary:"]');
        if (a) try {
          const sound = (a.getAttribute('href') || '').indexOf('sound') === 0;
          window.webkit.messageHandlers.mot.postMessage({type: 'soundText', text: sound ? spoken(a) : (a.textContent || '').replace(/\\s+/g, ' ').trim()});
        } catch (_) {}
      }, true);
      // Links between entries are handed to the app as they are written (a key may hold spaces),
      // and a link to another place of this article scrolls the page that holds it.
      document.addEventListener('click', e => {
        if (e.defaultPrevented || e.button > 0) return;
        const a = e.target.closest && e.target.closest('a[href]');
        if (!a) return;
        const href = a.getAttribute('href') || '';
        const link = new RegExp('^(entry|bword):///?(.*)$', 'i').exec(href);
        const rest = link ? link[2] : href;
        if (rest.charAt(0) === '#') {
          e.preventDefault();
          let id = rest.slice(1);
          try { id = decodeURIComponent(id); } catch (_) {}
          const el = byId(id);
          if (el) { reveal(el); setTimeout(() => parent.postMessage({motFrame: window.name, type: 'goto', top: top(el)}, '*'), 0); }
        } else if (link) {
          e.preventDefault();
          try { window.webkit.messageHandlers.mot.postMessage({type: 'link', href: href}); } catch (_) {}
        } else if (e.isTrusted && new RegExp('^(https?|mailto):', 'i').test(href)) {
          // A page on the web is for the browser: the article's frame may not go there.
          e.preventDefault();
          try { window.webkit.messageHandlers.mot.postMessage({type: 'web', href: a.href}); } catch (_) {}
        }
      });
      // A picture its dictionary hasn't got (its .mdd not beside it: Larousse French–English came without one): not a
      // broken picture's box with a "?" — one before each line of the entry. Hidden at once: the entry is measured as
      // it is drawn. One that stood for a recording, in a link to it: the header's speaker, in its grey (a click on it
      // says the words, as the box's did) — once the entry's own "onerror" has had its turn, if that left the picture
      // as it was (no other picture named for it, none put in its place). Given back if a picture comes after all — the
      // one its "onerror" names, or its script names later —, unless the entry has shown or hidden it itself meanwhile
      // (its "onload"). (One with no picture named is left to it.) The speaker is put beside the picture, which stays
      // where it was, hidden: an entry's script that finds it later by its id finds it. (Put in its place, it was out
      // of the page: "getElementById" found nothing, and the grey speaker stayed — the review of 24f0deb, B11.)
      function mend(m, now) {
        const failed = [m.getAttribute('src'), m.getAttribute('srcset')];
        if (!(m.currentSrc || failed[0] || failed[1])) return;
        if (!m.motShown) {
          m.motShown = [m.style.getPropertyValue('display'), m.style.getPropertyPriority('display')];
          m.style.setProperty('display', 'none', 'important');
          // (Told to the picture itself: taken out of the page for the speaker, it is not the page's.)
          m.addEventListener('load', shownAfterAll);
        }
        const speak = () => {
          if (m.motSpeaker || !m.isConnected || !m.closest('a[href^="sound:" i]') || !m.complete || m.naturalWidth > 0
              || m.getAttribute('src') !== failed[0] || m.getAttribute('srcset') !== failed[1] || !hiddenHere(m)) return;
          const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
          s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('fill', 'currentColor');
          s.setAttribute('style', 'width:1em;height:1em;vertical-align:-0.19em;color:#8e8e93');
          s.innerHTML = '<path d="M3 9v6h4l5 5V4L7 9H3zm13.5 3A4.5 4.5 0 0 0 14 8v8a4.47 4.47 0 0 0 2.5-4zM14 3.23v2.06a7 7 0 0 1 0 13.42v2.06A9 9 0 0 0 14 3.23z"/>';
          m.motSpeaker = s;
          m.after(s);
        };
        // (Told to the picture after its own "onerror", which was told first; one that failed before this script came
        // has had its "onerror" already.)
        if (now) speak(); else m.addEventListener('error', speak, {once: true});
      }
      // (Hidden by this, and left so by the entry.)
      function hiddenHere(m) {
        return m.style.getPropertyValue('display') === 'none' && m.style.getPropertyPriority('display') === 'important';
      }
      function shownAfterAll(e) {
        const m = e.currentTarget, shown = m.motShown, s = m.motSpeaker;
        m.removeEventListener('load', shownAfterAll);
        m.motShown = null; m.motSpeaker = null;
        if (s) s.remove();
        // (Its own "onload", told first, may have shown or hidden it already: that stays.)
        if (shown && hiddenHere(m)) m.style.setProperty('display', shown[0], shown[1]);
      }
      document.addEventListener('error', e => { const m = e.target; if (m && m.tagName === 'IMG') mend(m, false); }, true);
      // (Those that failed before this script came: a picture that can't be decoded. Not by its width — an SVG's can be 0.)
      for (const m of document.images) if (m.complete && m.naturalWidth === 0) m.decode().then(null, () => mend(m, true));
      try { highlight(); } catch (_) {}
      new ResizeObserver(report).observe(document.documentElement);
      window.addEventListener('load', function() { loaded = true; findScrollers(); style(); report(); });
      setTimeout(function() { over = true; style(); }, 300);
      style();
    })();
    """
}
