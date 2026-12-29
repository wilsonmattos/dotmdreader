// Turns markdown into the page, keeps it current, and answers the app. One global: `page`.
// The app calls page.*; the page talks back with small messages (see `tell`).
(() => {
  "use strict";
  const doc = document.getElementById("doc"), root = document.documentElement;
  const tell = (m) => window.webkit?.messageHandlers?.app?.postMessage(m);
  const calm = () => matchMedia("(prefers-reduced-motion:reduce)").matches;
  let folder = "/", text = "", blocks = [], lines = [], huge = false;

  // ---------- markdown ----------
  // HTML that may be used in a file. Every other tag is shown as the text it is, so <path>, <your name> and even
  // <script> stay readable, and nothing after them can disappear.
  const known = new Set(("a abbr address article aside audio b bdi bdo blockquote br caption center cite code col colgroup dd del details dfn div dl dt em figcaption figure font footer h1 h2 h3 h4 h5 h6 header hr i img input ins kbd label li main mark nav ol p picture pre q rp rt ruby s samp section small source span strike strong sub summary sup table tbody td tfoot th thead time tr tt u ul var video wbr").split(" "));
  const esc = (s) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const showUnknownTags = (html) => html.replace(/<!--[\s\S]*?(?:-->|$)|<[?!][\s\S]*?(?:>|$)|<\/?([A-Za-z][\w:-]*)(?:"[^"]*"|'[^']*'|[^'">])*>?/g, (tag, name) => tag.startsWith("<!--") || known.has(name?.toLowerCase()) ? tag : esc(tag));

  const md = window.markdownit({ html: true, linkify: true, typographer: true }).use(window.markdownitFootnote).use(window.markdownitTaskLists);
  md.disable("replacements"); // keeps (c), +- and ... as they were written; only the quotes are set properly
  md.renderer.rules.html_block = (t, i) => showUnknownTags(t[i].content);
  md.renderer.rules.html_inline = (t, i) => showUnknownTags(t[i].content);
  md.validateLink = (url) => !/^\s*(javascript|vbscript|data(?!:image\/(png|gif|jpeg|webp|svg\+xml)))\s*:/i.test(url);

  // A line that starts with <script>, <style> or <textarea> is not a block of code that runs to the end of the file.
  const blockRule = md.block.ruler.__rules__.find((r) => r.name === "html_block").fn;
  md.block.ruler.at("html_block", (st, a, b, silent) => /^\s*<(?:script|style|textarea)\b|^\s*<[?!](?!--)/i.test(st.src.slice(st.bMarks[a], st.eMarks[a])) ? false : blockRule(st, a, b, silent), { alt: ["paragraph", "reference", "blockquote"] });

  const word = /[\p{L}\p{N}]/u;
  md.inline.ruler.after("escape", "math", (s, silent) => {
    const { src, pos, posMax } = s;
    if (src.startsWith("\\(", pos)) return false;
    if (src[pos] !== "$") return false;
    const big = src[pos + 1] === "$", w = big ? 2 : 1, from = pos + w;
    if (!big && (/\s/.test(src[from] ?? " ") || (pos > 0 && word.test(src[pos - 1])))) return false;
    let to = from;
    for (;;) {
      to = src.indexOf(big ? "$$" : "$", to);
      if (to < 0 || to >= posMax) return false;
      if (src[to - 1] === "\\") { to += w; continue; }
      break;
    }
    if (to === from || (!big && (/\s/.test(src[to - 1]) || word.test(src[to + 1] ?? " ")))) return false;
    if (!silent) { const t = s.push("math", "", 0); t.content = src.slice(from, to); t.markup = src.slice(pos, to + w); t.block = big; }
    s.pos = to + w;
    return true;
  });
  md.block.ruler.before("fence", "math_block", (s, start, end, silent) => {
    const at = (n) => s.src.slice(s.bMarks[n] + s.tShift[n], s.eMarks[n]);
    const first = at(start);
    if (!first.startsWith("$$") || s.sCount[start] - s.blkIndent >= 4) return false;
    let n = start, body;
    const one = first.slice(2).trimEnd();
    if (one.length > 2 && one.endsWith("$$")) body = one.slice(0, -2);
    else { const got = [one]; for (n = start + 1; n < end; n++) { const l = at(n).trimEnd(); if (l.endsWith("$$")) { got.push(l.slice(0, -2)); break; } got.push(l); } if (n >= end) return false; body = got.join("\n"); }
    if (silent) return true;
    const t = s.push("math", "", 0); t.block = true; t.content = body.trim(); t.markup = "$$" + body + "$$"; t.map = [start, n + 1]; s.line = n + 1;
    return true;
  }, { alt: ["paragraph", "blockquote", "list"] });
  const mathHTML = (tex, block, source) => `<span class="math${block ? " block" : ""}" data-tex="${esc(tex)}">${esc(source)}</span>`;
  md.renderer.rules.math = (t, i) => mathHTML(t[i].content, t[i].block, t[i].markup);
  const fence = md.renderer.rules.fence;
  md.renderer.rules.fence = (t, i, o, e, self) => t[i].info.trim() === "math" ? mathHTML(t[i].content, true, t[i].content) : fence(t, i, o, e, self);

  // Lines written one under the other stay on lines of their own, unless the writer wrapped the text at a fixed width.
  // A file counts as wrapped when most lines (3 of 5, and at least 3) end where the next word no longer fitted in one width
  // for the whole file, and a third of them stop inside a sentence. There a line flows on when the next word did not fit, or
  // when it stops inside a sentence, also before code, a link or a number, and is more than half full. When in doubt a line
  // stays on its own.
  const ended = /[.!?:;][\])}"'”’*_`]*$/, small = /^["'“‘(*_]*\p{Ll}/u, goes = /^(?:[\d`[(]|["'“‘*_]*\p{Ll})/u, whole = /^(?:`[^`]*`|!?\[[^\]]*\]\([^)]*\)|\S)\S*/; // a piece of code or a link counts as one word
  const formed = /(?: {2}|\\|(?:<br\s*\/?>|\$\$|^\[!\w+\]) ?)$/i; // what ends a line by itself: a break of the writer, a formula, the name of an alert
  // A line that holds only pictures, with or without links. Rows of badges are written this way, and they stay a row.
  const row = /^\s*(?:(?:!\[[^\]]*\](?:\([^)]*\)|\[[^\][]*\])?|\[(?=!\[)|\](?:\([^)]*\)|\[[^\][]*\])|<\/?(?:a|img|picture|source)\b[^>]*>)\s*)+$/i, pictures = (l) => /!\[|<img\b/i.test(l) && row.test(l);
  const slack = 10, turn = (l, next) => { const a = l.trimEnd(), b = next.trimStart(); return { at: a.length, to: a.length + 1 + (whole.exec(b)?.[0].length ?? 0), inside: !ended.test(a) && small.test(b), on: !ended.test(a) && goes.test(b) }; };
  function widthOf(turns) {
    if (turns.length < 3 || turns.filter((t) => t.inside).length * 3 < turns.length) return 0;
    let best = 0, most = 0;
    for (let w = 55; w <= 130; w++) { let n = 0; for (const t of turns) if (t.at <= w && t.to > w - slack) n++; if (n > most) { most = n; best = w; } }
    return most >= 3 && most * 5 >= turns.length * 3 ? best : 0;
  }
  function stays(l, next, width) {
    if (formed.test(l) || /^\s*<br\b/i.test(next)) return false;
    const a = pictures(l), b = pictures(next); if (a || b) return a !== b;
    const t = turn(l, next); return !width || !(t.on ? t.to > width / 2 : t.at <= width + slack && t.to > width - slack);
  }
  md.core.ruler.before("inline", "width", (s) => { s.env.width = widthOf(s.tokens.flatMap((t, k) => t.type !== "inline" || !t.content.includes("\n") || s.tokens[k - 1]?.type === "heading_open" ? [] : t.content.split("\n").flatMap((l, i, all) => i + 1 < all.length && !formed.test(l) && !pictures(l) && !pictures(all[i + 1]) ? [turn(l, all[i + 1])] : []))); });
  const newline = md.inline.ruler.__rules__.find((r) => r.name === "newline").fn;
  md.inline.ruler.at("newline", (s, silent) => {
    const { src, pos } = s; if (!newline(s, silent)) return false;
    const t = s.tokens.at(-1), end = src.indexOf("\n", pos + 1);
    if (!silent && t.type === "softbreak" && stays(src.slice(src.lastIndexOf("\n", pos - 1) + 1, pos), src.slice(pos + 1, end < 0 ? src.length : end), s.env.width)) { t.type = "hardbreak"; t.info = "kept"; }
    return true;
  });

  const slug = (s) => s.trim().toLowerCase().replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, "").replace(/ /g, "-");
  md.core.ruler.push("anchors", (s) => {
    const used = new Map();
    s.tokens.forEach((t, i) => {
      if (t.type !== "heading_open") return;
      for (const c of s.tokens[i + 1].children) if (c.info === "kept") c.type = "softbreak"; // a heading over two lines is one heading
      const base = slug(s.tokens[i + 1].children.filter((c) => c.type === "text" || c.type === "code_inline").map((c) => c.content).join("")) || "section";
      let n = used.get(base) ?? 0, id = n ? `${base}-${n}` : base; while (used.has(id)) id = `${base}-${++n}`;
      used.set(base, n + 1); if (id !== base) used.set(id, 1);
      t.attrSet("id", id);
    });
  });

  // Front matter: from --- on the first line to the next ---. Everything after a # is a comment, except in quotes that open
  // and close on the same line. Simple facts become a table. When a line is anything else, the block is shown as it was
  // written if it holds a comment, so that a comment is never taken for a heading. Without one it is ordinary text between two
  // rules, and so is a title that has an empty line above it and no facts around it.
  const front = /^---[ \t\r]*\n([\s\S]*?)\n(?:---|\.\.\.)[ \t\r]*(?:\n|$)/;
  const cut = (l) => { for (const m of l.matchAll(/(?<=^\s*|:\s+|[[{,]\s*|-\s+)(?:"(?:[^"\\]|\\.)*"|'(?:[^']|'')*')|(?:^|\s)#.*/g)) if (/^\s?#/.test(m[0])) return [l.slice(0, m.index), m[0].trim()]; return [l, ""]; };
  function factsHTML(yaml) {
    const bare = (v) => v.trim().replace(/^(["'])(.*)\1$/, "$2"), note = (c) => c ? ` <span class="comment">${esc(c)}</span>` : "";
    const lines = yaml.split(/\r?\n|\r/).map(cut), rows = []; let last = null, odd = false;
    for (const [l, c] of lines) {
      const m = /^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|(?:[-?:](?=\S)|[^\s"'#\-?:[\]{}&*!|>%@,`]).*?)\s*:(?:\s+(.*))?$/.exec(l);
      if (!l.trim()) { if (c) rows.push(["", "", c]); }
      else if (m) rows.push(last = [bare(m[1]), bare(m[2] ?? ""), c]);
      else if (last && /^(\s|-\s|[\]}])/.test(l)) { last[1] += (last[1] ? ", " : "") + l.trim().replace(/^- /, ""); last[2] += (last[2] && c ? " " : "") + c; }
      else odd = true;
    }
    if (last && !odd) return `<table class="facts"><tbody>${rows.map(([k, v, c]) => `<tr${k ? "" : ' class="comment"'}><th>${esc(k)}</th><td>${esc(v)}${note(c)}</td></tr>`).join("")}</tbody></table>`;
    if (!lines.some(([, c]) => c) || (!last && !yaml.split("\n")[0].trim())) return null;
    return `<pre class="facts">${lines.map(([l, c]) => esc(l) + note(c)).join("\n")}</pre>`;
  }

  const voids = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]);
  function depth(html, closes, line) {
    let d = 0;
    for (const m of html.replace(/<!--[\s\S]*?(-->|$)/g, "").matchAll(/<(\/?)([A-Za-z][\w-]*)\b[^>]*?(\/?)>/g)) {
      const t = m[2].toLowerCase(); if (!known.has(t) || voids.has(t) || m[3]) continue;
      if (m[1]) d--; else if ((closes.get(t) ?? -1) >= line) d++; // a tag that is never closed opens nothing
    }
    return d;
  }

  // Splits a text into its top blocks: { html, line, source }. HTML that opens in one block and closes later stays together.
  function parse(source) {
    const all = source.split("\n"), out = [];
    let body = source;
    const f = front.exec(source), facts = f && factsHTML(f[1]);
    if (facts) { const n = f[0].split("\n").length - 1; out.push({ html: facts, line: 0, source: f[0].trimEnd(), facts: true }); body = "\n".repeat(n) + source.slice(f[0].length); }
    const env = {}, tokens = md.parse(body, env), closes = new Map(); let budget = 300000;
    all.forEach((l, i) => { if (l.includes("</")) for (const m of l.matchAll(/<\/([A-Za-z][\w-]*)/g)) closes.set(m[1].toLowerCase(), i); });
    const notes = noteLines(all, env.footnotes?.refs);
    for (let i = 0; i < tokens.length;) {
      let j = i, d = 0;
      do { d += tokens[j].nesting; j++; } while (d > 0 && j < tokens.length);
      if (tokens[i].type === "html_block") {
        const from = tokens[i].map[0]; let open = depth(tokens[i].content, closes, from), k = j;
        while (open > 0 && k < tokens.length && budget-- > 0) { if (tokens[k].type === "html_block" || tokens[k].type === "html_inline") open += depth(tokens[k].content, closes, from); else if (tokens[k].type === "inline") for (const c of tokens[k].children) if (c.type === "html_inline") open += depth(c.content, closes, from); k++; }
        if (open <= 0 && k > j) { let n = 0; for (let x = j; x < k; x++) n += tokens[x].nesting; while (n > 0 && k < tokens.length) n += tokens[k++].nesting; j = k; }
      }
      const foot = tokens[i].type === "footnote_block_open";
      const group = tokens.slice(i, j), maps = group.filter((t) => t.map).map((t) => t.map), line = maps.length && !foot ? maps.reduce((a, m) => Math.min(a, m[0]), Infinity) : all.length - 1;
      const html = md.renderer.render(group, md.options, env);
      if (html.trim()) out.push({ html, line, source: foot ? notes.used.join("\n") : maps.length ? all.slice(line, maps.reduce((a, m) => Math.max(a, m[1]), 0)).join("\n").trimEnd() : html, foot, level: tokens[i].type === "heading_open" ? +tokens[i].tag[1] : 0 });
      i = j;
    }
    for (const n of notes.unused) { const at = out.findIndex((b) => b.line > n.line || b.foot); out.splice(at < 0 ? out.length : at, 0, { html: `<p>${n.text.split("\n").map((l, i, all) => esc(l) + (i + 1 < all.length && stays(l, all[i + 1], env.width) ? "<br>" : "")).join("\n")}</p>`, line: n.line, source: n.text }); }
    return { blocks: out, lines: all };
  }
  // The lines of every footnote. One that nothing points to is still shown, where it was written.
  function noteLines(all, refs) {
    const used = [], unused = []; if (!refs) return { used, unused };
    for (let i = 0; i < all.length; i++) {
      const m = /^ {0,3}\[\^([^\]\s]+)\]:/.exec(all[i]); if (!m || refs[":" + m[1]] === undefined) continue;
      let e = i + 1; while (e < all.length && all[e].trim() && !/^ {0,3}\[\^/.test(all[e])) e++;
      const words = all.slice(i, e).join("\n"); refs[":" + m[1]] < 0 ? unused.push({ line: i, text: words }) : used.push(words); i = e - 1;
    }
    return { used, unused };
  }

  // ---------- from HTML to safe elements ----------
  const classes = /^(language-[\w+#.-]+|contains-task-list|task-list-item|task-list-item-checkbox|enabled|footnote(s|-ref|-item|-backref|s-list|s-sep|-anchor)?|math|block|facts|comment)$/;
  const fileURL = (src) => { try { const u = new URL(src, "dotmd://file" + encodeURI(folder.endsWith("/") ? folder : folder + "/").replace(/[?#]/g, encodeURIComponent)); return u.protocol === "file:" ? "dotmd://file" + u.pathname : u.href; } catch { return ""; } };
  DOMPurify.addHook("afterSanitizeAttributes", (n) => {
    if (n.hasAttribute("style") && !/^text-align:\s*(left|center|right)$/.test(n.getAttribute("style"))) n.removeAttribute("style");
    if (n.hasAttribute("class")) { const keep = n.getAttribute("class").split(/\s+/).filter((c) => classes.test(c)); keep.length ? n.setAttribute("class", keep.join(" ")) : n.removeAttribute("class"); }
    if (n.nodeName === "INPUT" && n.type !== "checkbox") n.remove();
    if (n.nodeName === "INPUT") n.disabled = true;
    if (!/^(IMG|VIDEO|AUDIO|SOURCE)$/.test(n.nodeName)) for (const a of ["src", "srcset", "poster"]) n.removeAttribute(a);
    for (const a of ["src", "poster"]) if (n.hasAttribute(a) && !/^data:/i.test(n.getAttribute(a))) n.setAttribute(a, fileURL(n.getAttribute(a)));
    if (n.hasAttribute("srcset")) n.setAttribute("srcset", n.getAttribute("srcset").split(/,\s+/).map((p) => { const [u, ...r] = p.trim().split(/\s+/); return [fileURL(u), ...r].join(" "); }).join(", "));
    if (n.nodeName === "A") { n.removeAttribute("target"); const h = n.getAttribute("href"); if (h?.startsWith("#") && h.length > 1 && !h.startsWith("#" + own)) n.setAttribute("href", "#" + own + h.slice(1)); }
  });
  const own = "user-content-"; // before every id of a file, so that no heading can take the name of something in the page
  const rules = { RETURN_DOM_FRAGMENT: true, SANITIZE_NAMED_PROPS: true, ALLOW_DATA_ATTR: true, FORBID_TAGS: ["style", "form", "button", "select", "textarea", "dialog", "svg", "math"], FORBID_ATTR: ["autoplay", "background", "srcdoc", "cite", "longdesc", "usemap", "hidden", "inert"], ALLOWED_URI_REGEXP: /^(?:(?:https?|mailto|tel|file|dotmd):|[^a-z]|[a-z+.-]+(?:[^a-z+.\-:]|$)|data:image\/)/i };

  const look = new IntersectionObserver((es) => { for (const e of es) if (e.isIntersecting) { look.unobserve(e.target); color(e.target); } }, { rootMargin: "1200px" });
  function color(code) {
    if (code.dataset.done) return;
    code.dataset.done = 1; requestAnimationFrame(() => more(code));
    const lang = /language-([\w+#.-]+)/.exec(code.className)?.[1]?.toLowerCase();
    if (lang && hljs.getLanguage(lang) && code.textContent.length < 200000) code.innerHTML = hljs.highlight(code.textContent, { language: lang, ignoreIllegals: true }).value;
  }

  const names = { note: "Note", tip: "Tip", important: "Important", warning: "Warning", caution: "Caution" };
  function build(b, now) {
    const frag = DOMPurify.sanitize(b.html, rules);
    let el = frag.children.length === 1 && [...frag.childNodes].every((n) => n.nodeType === 1 || !n.textContent.trim()) ? frag.firstElementChild : null;
    if (!el) { if (!frag.textContent.trim() && !frag.querySelector("img,video,hr,input")) return null; el = document.createElement("div"); el.append(frag); }
    if (el.tagName === "TABLE") { const w = document.createElement("div"); w.className = "tablewrap"; w.append(el); el = w; }
    const each = (q, f) => { if (el.matches(q)) f(el); el.querySelectorAll(q).forEach(f); };
    each("table", (t) => { if (!t.parentElement?.matches(".tablewrap")) { const w = document.createElement("div"); w.className = "tablewrap"; t.replaceWith(w); w.append(t); } });
    each("video,audio", (v) => { // films from the web are offered as a link, never fetched by themselves
      const all = [v, ...v.querySelectorAll("source")].map((n) => n.getAttribute("src")).filter(Boolean), src = all.find((s) => /^https?:/.test(s)) ?? all[0] ?? ""; v.removeAttribute("poster"); if (!/^https?:/.test(src)) { v.controls = true; return; }
      const a = document.createElement("a"); a.href = src; a.textContent = (v.nodeName === "VIDEO" ? "Video: " : "Sound: ") + (src.split(/[?#]/)[0].split("/").pop() || src); if (v === el) { el = document.createElement("p"); el.append(a); } else v.replaceWith(a);
    });
    each("img:not([src])", (i) => i.replaceWith(i.alt));
    each("td", (d) => { if (d.textContent.length <= 12) d.classList.add("tight"); });
    each("td code", (c) => { if (c.textContent.length <= 14) c.classList.add("tight"); });
    each("blockquote", (q) => {
      const p = q.firstElementChild, m = p?.tagName === "P" && /^\s*\[!(note|tip|important|warning|caution)\]\s*/i.exec(p.textContent);
      if (!m) { if (q.textContent.length > 280 || q.children.length > 2) q.classList.add("long"); return; }
      const kind = m[1].toLowerCase(), a = document.createElement("div"), n = document.createElement("p"); a.className = "alert " + kind; n.className = "name"; n.textContent = names[kind];
      const t = p.firstChild; t.textContent = t.textContent.replace(/^\s*\[![a-z]+\]\s*/i, ""); if (p.firstChild?.nodeName === "BR") p.firstChild.remove(); if (p.firstChild && !p.firstChild.textContent && p.childNodes[1]?.nodeName === "BR") p.childNodes[1].remove();
      if (!p.textContent.trim() && !p.children.length) p.remove();
      a.append(n, ...q.childNodes); if (q === el) el = a; else q.replaceWith(a);
    });
    each("pre", (p) => {
      const code = p.querySelector("code"); if (!code) return;
      if (code.classList.contains("language-mermaid")) { draw(p, code.textContent, now); return; }
      const c = document.createElement("button"); c.className = "copy"; c.type = "button"; c.textContent = "Copy"; p.append(c);
      now && code.textContent.length < 40000 ? color(code) : look.observe(code);
    });
    if (el.querySelector?.(".math") || el.matches(".math")) { const n = el; ready("katex", () => each.call(null, ".math", tex), n); }
    if (el.tagName === "H1") { const n = el.textContent.length; if (n > 24) el.classList.add(n > 52 ? "longer" : "long"); }
    if (b.facts) el.classList.add("facts");
    return el;
  }

  // Math and diagrams load their library the first time a file needs it.
  const loads = {}, work = new Set();
  const keep = (p) => { work.add(p); p.finally(() => work.delete(p)); return p; };
  function ready(name, then) {
    if (window[name]) return then();
    loads[name] ??= new Promise((ok, no) => { const s = document.createElement("script"); s.src = `vendor/${name}.min.js`; s.onload = ok; s.onerror = no; document.head.append(s); });
    keep(loads[name].then(then).catch(() => {}));
  }
  function tex(n) {
    if (n.dataset.done || !n.dataset.tex) return;
    n.dataset.done = 1;
    const source = n.textContent;
    try { if (/\\begin\s*\{align(ed)?at\*?\}\s*\{?\s*0*[1-9]\d\d/.test(n.dataset.tex)) throw 0; katex.render(n.dataset.tex, n, { displayMode: n.classList.contains("block"), throwOnError: true, trust: false, strict: false, maxSize: 40, maxExpand: 500 }); }
    catch { n.textContent = source; trouble(n, "This formula could not be typeset, so its source is shown."); }
  }
  function trouble(n, words) { const block = n.closest("pre") ?? n.closest("p") ?? n; if (block.nextElementSibling?.className === "trouble") return; const p = document.createElement("p"); p.className = "trouble"; p.textContent = words; block.parentNode ? block.after(p) : (n._trouble = words); }

  let drawn = 0, chain = Promise.resolve();
  const dark = matchMedia("(prefers-color-scheme:dark)");
  const inks = (d) => d ? { bg: "#1B1F38", ink: "#E3E6F3", soft: "#B4BAD6", line: "#8289B0", wash: "#2B3157", accent: "#F2BE68", alt: "#343B66" } : { bg: "#F5F6FB", ink: "#1D2242", soft: "#4A5072", line: "#6B7196", wash: "#E3E7F4", accent: "#8E5400", alt: "#D8DDF0" };
  async function svg(code, d) {
    const c = inks(d); if (/^\s*block(-beta)?\b/m.test(code) && [...code.matchAll(/:\s*(\d+)/g)].reduce((n, m) => n + +m[1], 0) > 2000) throw 0; // a few lines can ask for millions of cells, which would stop the whole page
    mermaid.initialize({ startOnLoad: false, securityLevel: "strict", suppressErrorRendering: true, theme: "base", fontFamily: "Seravek, sans-serif", themeVariables: { darkMode: d, background: c.bg, primaryColor: c.wash, primaryTextColor: c.ink, primaryBorderColor: c.line, secondaryColor: c.alt, tertiaryColor: c.bg, lineColor: c.soft, textColor: c.ink, mainBkg: c.wash, nodeBorder: c.line, clusterBkg: c.bg, clusterBorder: c.line, titleColor: c.ink, edgeLabelBackground: c.bg, noteBkgColor: c.alt, noteTextColor: c.ink, noteBorderColor: c.line, actorBkg: c.wash, actorBorder: c.line, actorTextColor: c.ink, signalColor: c.soft, signalTextColor: c.ink, labelBoxBkgColor: c.wash, labelTextColor: c.ink, loopTextColor: c.ink, activationBkgColor: c.alt, sectionBkgColor: c.wash, altSectionBkgColor: c.bg, sectionBkgColor2: c.alt, taskBkgColor: c.alt, taskBorderColor: c.line, taskTextColor: c.ink, taskTextDarkColor: c.ink, taskTextLightColor: c.ink, taskTextOutsideColor: c.ink, activeTaskBkgColor: c.wash, activeTaskBorderColor: c.accent, doneTaskBkgColor: c.bg, doneTaskBorderColor: c.line, critBkgColor: c.wash, critBorderColor: c.accent, todayLineColor: c.accent, gridColor: c.line, errorBkgColor: c.wash, errorTextColor: c.ink } });
    const d2 = new DOMParser().parseFromString("<body>" + (await mermaid.render("diagram-" + ++drawn, code)).svg, "text/html"); d2.querySelectorAll("image,img").forEach((i) => { const u = i.getAttribute("href") ?? i.getAttribute("xlink:href") ?? i.getAttribute("src") ?? ""; if (!u.startsWith("data:")) i.remove(); });
    return d2.body.innerHTML;
  }
  function draw(pre, code) {
    pre.dataset.diagram = code; pre.classList.add("waiting");
    const go = () => keep(chain = chain.then(async () => {
      try { const s = await svg(code, dark.matches), f = document.createElement("div"); f.className = "diagram"; f.dataset.diagram = code; f.innerHTML = s; swap(pre, f); }
      catch { pre.classList.remove("waiting"); const s = document.createElement("p"); s.className = "trouble"; s.textContent = "This diagram could not be drawn, so its source is shown."; if (pre.parentNode && pre.nextElementSibling?.className !== "trouble") pre.after(s); pre._extra = s; changed(); }
    }));
    ready("mermaid", go);
  }
  // A drawn diagram takes the place of its source, in the page and in the list of blocks.
  function swap(from, to) { pass(from, to); for (const b of blocks) if (b.el === from) b.el = to; to._before = from._before; to._after = from._after; const y = place(); from.replaceWith(to); y(); if (query) find(query, true); changed(); }
  dark.addEventListener("change", () => { for (const f of doc.querySelectorAll(".diagram")) keep(chain = chain.then(async () => { f.innerHTML = await svg(f.dataset.diagram, dark.matches); }).catch(() => {})); });

  // ---------- the page: a title, then sections with their heading at the side ----------
  const sectionOf = new WeakMap(); let leads = [];
  // Only the sections around the window get a side heading that stays: thousands of them would weigh the window down.
  const near = new Set(), around = new IntersectionObserver((es) => { for (const e of es) { e.target.classList.toggle("near", e.isIntersecting); e.isIntersecting ? near.add(e.target) : near.delete(e.target); } changed(); }, { rootMargin: "1500px 0px" });
  function fill(parent, want) { // puts children in order and touches only what is not in place yet, so a selection survives
    const keep = new Set(want); for (let n = parent.firstChild; n;) { const next = n.nextSibling; if (!keep.has(n)) n.remove(); n = next; }
    let at = parent.firstChild;
    for (const n of want) { if (n === at) at = at.nextSibling; else parent.insertBefore(n, at); }
  }
  function arrange() {
    let live = blocks.filter((b) => b.el); const first = live.find((b) => !b.facts), rest = live.filter((b) => b.level && b !== first), count = (l) => rest.filter((b) => b.level === l).length;
    let level = 0;
    if (first?.level > 1 || (first?.level === 1 && count(1) > count(2))) rest.unshift(first);
    if (count(1) > 1 && count(1) > count(2)) level = 1; else if (count(2)) level = 2; else if (count(1)) level = 1; else for (let l = 3; l < 7 && !level; l++) if (count(l) > 1) level = l;
    const title = first?.level === 1 && level !== 1 ? first : first?.level === 1 && count(1) === 0 ? first : null;
    if (title && live[0].facts) live = [title, live[0], ...live.slice(2)]; // the title comes first, then the facts about the file
    const out = []; let cur = null, lead = 0;
    const open = (h) => {
      let s = h ? sectionOf.get(h.el) : leads[lead];
      if (!s) { s = document.createElement("section"); s._main = document.createElement("div"); s._main.className = "main"; if (h) { s._side = document.createElement("div"); s._side.className = "side"; s.append(s._side); sectionOf.set(h.el, s); } else { s.className = "lead"; leads[lead] = s; } s.append(s._main); around.observe(s); }
      if (!h) lead++;
      s._want = []; s._head = h; s._parts = []; cur = s; out.push(s);
    };
    for (const b of live) {
      if (b === title) { if (b.el._before) out.push(b.el._before); out.push(b.el); if (b.el._after) out.push(b.el._after); cur = null; continue; }
      if (level && b.level && b.level <= level) { open(b); if (b.el._after) cur._want.push(b.el._after); continue; }
      if (!cur) open(null);
      if (b.el._before) cur._want.push(b.el._before);
      cur._want.push(b.el); if (b.el._extra) cur._want.push(b.el._extra); if (b.el._after) cur._want.push(b.el._after);
      if (b.level === level + 1) cur._parts.push(b);
    }
    doc.classList.toggle("plain", !level);
    fill(doc, out);
    for (const s of out) {
      if (!s._want) continue;
      fill(s._main, s._want);
      if (!s._head) { s._want.forEach((n, i) => n.classList.toggle("opening", !!title && s === out.find((x) => x._want) && i === s._want.findIndex((x) => !x.classList.contains("facts")) && n.tagName === "P" && n.textContent.length < 340)); continue; }
      const key = s._parts.map((p) => p.el.id + "\n" + p.el.textContent).join("\n");
      if (s._key !== key) {
        s._key = key; s._nav?.remove(); s._nav = null;
        if (s._parts.length) { s._nav = document.createElement("nav"); s._nav.className = "parts"; s._nav.setAttribute("aria-label", "Parts of " + s._head.el.textContent); s._nav.append(...s._parts.map((p) => { const a = document.createElement("a"); a.href = "#" + p.el.id; a.textContent = words(p.el); return a; })); }
      }
      if (s._nav) [...s._nav.children].forEach((a, i) => a._goes = s._parts[i].el);
      fill(s._side, [s._head.el._before, s._head.el, s._nav].filter(Boolean));
    }
  }

  // What is cut at the right edge fades out there, until it is scrolled into view.
  const more = (n) => n.classList.toggle("more", n.scrollLeft + n.clientWidth < n.scrollWidth - 2);
  doc.addEventListener("scroll", (e) => { if (e.target.matches?.(".tablewrap,pre code")) more(e.target); }, true);

  // Wide tables may use the room of the side column and the free room at the right.
  function fit() {
    const wraps = [...doc.querySelectorAll(".tablewrap:not(.facts)")]; if (!wraps.length) return;
    const roomy = innerWidth > 920 && !doc.classList.contains("plain");
    for (const w of wraps) { w.style.width = ""; w.style.removeProperty("--drop"); w.classList.remove("wide", "fits", "squeeze", "crush"); w.firstChild.style.width = "max-content"; for (const h of w.firstChild.rows[0]?.cells ?? []) h.style.width = ""; }
    const size = wraps.map((w) => [w.firstChild.offsetWidth, w.clientWidth]);
    wraps.forEach((w, i) => { w.firstChild.style.width = ""; if (roomy && w.closest(".main") === w.parentElement && size[i][0] > size[i][1] * 1.02) w.classList.add("wide"); });
    const right = doc.getBoundingClientRect().right, end = document.body.clientWidth - 48;
    wraps.forEach((w, i) => {
      if (!w.classList.contains("wide")) return;
      // At the start of a section the table leaves room for the heading at its side.
      const sec = w.closest("section"), under = sec?._head ? sec._main.getBoundingClientRect().top + sec._head.el.offsetHeight + 24 - w.getBoundingClientRect().top : 0;
      if (under > 0) w.style.setProperty("--drop", Math.round(parseFloat(getComputedStyle(w).marginTop) + under) + "px");
      const box = w.getBoundingClientRect(); w.style.width = Math.max(box.width, Math.min(size[i][0], Math.max(end, right - 48) - box.left)) + "px";
      const rows = [...w.firstChild.rows].slice(0, 200); if (rows.length < 2) return; const n = rows[0].cells.length;
      const len = Array.from({ length: n }, (_, c) => Math.pow(rows.slice(1).reduce((a, r) => a + (r.cells[c]?.textContent.length ?? 0), 0) / (rows.length - 1), .8)), sum = len.reduce((a, b) => a + b, 0) || 1;
      len.forEach((v, c) => rows[0].cells[c].style.width = Math.round(100 * v / sum) + "%");
    });
    for (const c of ["squeeze", "crush"]) for (const w of wraps) if (w.scrollWidth > w.clientWidth + 1) w.classList.add(c);
    for (const w of wraps) { const fits = w.scrollWidth <= w.clientWidth + 1; w.classList.toggle("fits", fits); more(w); }
  }

  // ---------- where things are ----------
  let heads = [], tops = [], stale = true, frame = 0, unseen = [];
  const boxOf = (e) => e.closest(".side") ? e.closest("section") : e;
  const top = (e) => boxOf(e).getBoundingClientRect().top + scrollY;
  function measure() { if (!stale) return; stale = false; heads = [...doc.querySelectorAll("h1,h2,h3,h4,h5,h6")]; tops = heads.map(top); }
  function changed() { stale = true; if (!frame) frame = requestAnimationFrame(() => { frame = 0; mark(); }); }
  // Pictures and diagrams that arrive late push the text down. What is being read is put back at once.
  let pin = null; const pinTo = (el, line) => { pin = el ? { el, line, at: boxOf(el).getBoundingClientRect().top, y: scrollY } : null; };
  new ResizeObserver(() => { if (pin?.el.isConnected && scrollY > 2) { const d = boxOf(pin.el).getBoundingClientRect().top - (pin.at - (scrollY - pin.y)); if (Math.abs(d) > 1) scrollBy({ top: d, behavior: "instant" }); } changed(); }).observe(doc);
  addEventListener("scroll", () => { if (!frame) frame = requestAnimationFrame(() => { frame = 0; mark(); }); }, { passive: true });
  // Another width makes the page longer or shorter, and the scroll position then points to other words, or past the end.
  // The line that was at the top goes back there at once.
  let refit; addEventListener("resize", () => {
    if (pin?.el.isConnected && pin.y > 2) { move(yOf(pin.line)); pinTo(pin.el, pin.line); }
    clearTimeout(refit); refit = setTimeout(() => { const y = place(); fit(); y(); changed(); }, 120); });
  doc.addEventListener("error", (e) => { // a picture that is not there says so, with its description
    const i = e.target; if (i.tagName !== "IMG" || !i.isConnected) return;
    const n = document.createElement("span"); n.className = "nopic"; let f = ""; try { f = decodeURIComponent((i.getAttribute("src") ?? "").split(/[?#]/)[0].split("/").pop()); } catch {}
    n.textContent = "Picture not found: " + [i.alt, f].filter(Boolean).join(", "); i.replaceWith(n);
  }, true);

  const owner = (e) => { const y = top(e) + 1; let a = 0, b = tops.length; while (a < b) { const m = (a + b) >> 1; if (tops[m] <= y) a = m + 1; else b = m; } return heads[a - 1]; };
  let said = "";
  function mark() {
    measure();
    const h = innerHeight, y = scrollY;
    let c = tops.findIndex((t) => t > y + 120); c = c < 0 ? heads.length - 1 : Math.max(0, c - 1);
    if (y > 0 && y + h >= root.scrollHeight - 4 && heads.length) c = heads.length - 1;
    const cur = heads[c], side = cur?.closest(".side") ? cur : cur?.closest("section")?._head?.el;
    unseen = unseen.filter((e) => { if (!e.isConnected) return false; const r = e.getBoundingClientRect(); if (r.top > 4 && r.top < h - 50) { settle(e); return false; } return true; });
    const news = new Set(unseen.map(owner));
    for (const s of near) {
      if (!s._side || !s.isConnected) continue;
      s._head.el.classList.toggle("new", news.has(s._head.el));
      let on = null; if (s === side?.closest("section")) for (const p of s._parts) if (heads.indexOf(p.el) <= c) on = p.el;
      for (const a of s._nav?.children ?? []) {
        const is = a._goes === on; a.setAttribute("aria-current", is); a.classList.toggle("new", news.has(a._goes));
        if (is && a.offsetParent) { const n = a.parentElement; if (a.offsetTop + a.offsetHeight > n.scrollTop + n.clientHeight || a.offsetTop < n.scrollTop) n.scrollTop = a.offsetTop - n.clientHeight / 2; }
      }
    }
    const wide = innerWidth > 920 ? [...doc.querySelectorAll(".wide")].map((w) => w.getBoundingClientRect()).filter((r) => r.bottom > 0 && r.top < h) : [];
    for (const { _side: s } of near) { const r = s?.getBoundingClientRect(); if (r && r.bottom > -200 && r.top < h + 200) for (const n of s.children) { const q = n.getBoundingClientRect(); n.classList.toggle("away", wide.some((w) => w.top < q.bottom + 8 && w.bottom > q.top - 8)); } }
    { const live = shownBlocks(); let i = firstShown(live); while (live[i]?.el.closest(".side") && boxOf(live[i].el).getBoundingClientRect().top < 0) i++; pinTo(live[i]?.el, lineAt(y)); }
    const under = unseen.filter((e) => e.getBoundingClientRect().top >= h - 50), next = under[0] ?? unseen.at(-1), k = under.length || unseen.length;
    const where = next && words(owner(next));
    const state = { type: "state", line: lineAt(y), section: words(side), part: cur && cur !== side ? words(cur) : "", changes: k, below: under.length > 0, where: where ?? "" }, s = JSON.stringify(state);
    if (s !== said) { said = s; tell(state); }
  }
  // Where a block ends, and at which line: at the next one, or for the last one at the end of the file.
  const after = (live, i, t) => live[i + 1] ? [top(live[i + 1].el), live[i + 1].line] : [t + boxOf(live[i].el).getBoundingClientRect().height, lines.length];
  function lineAt(y) {
    const live = blocks.filter((b) => b.el?.isConnected && !b.facts); let a = 0, b = live.length;
    while (a < b) { const m = (a + b) >> 1; if (top(live[m].el) <= y + 10) a = m + 1; else b = m; }
    if (!a) return 0;
    const [t, l] = [top(live[a - 1].el), live[a - 1].line], [end, next] = after(live, a - 1, t);
    return l + Math.max(0, Math.min(1, (y + 10 - t) / Math.max(1, end - t))) * Math.max(0, next - l);
  }
  function yOf(line) {
    const live = blocks.filter((b) => b.el?.isConnected && !b.facts), i = live.findLastIndex((b) => b.line <= line); if (i < 0 || line <= 0) return 0;
    const t = top(live[i].el), [end, next] = after(live, i, t); return t - 10 + Math.min(1, (line - live[i].line) / Math.max(1, next - live[i].line)) * (end - t);
  }
  const move = (y, soft) => scrollTo({ top: Math.max(0, y), behavior: soft && !calm() ? "smooth" : "instant" });
  const show = (e, gap = 24) => { for (let d = e.closest("details"); d; d = d.parentElement?.closest("details")) d.open = true; move(top(e) - gap, true); };

  // ---------- keeping the place ----------
  const words = (e) => (e?.textContent ?? "").replace(/\s+/g, " ").trim();
  // The parts of a block that change on their own: the items of a list at every depth, the rows of a table, the notes.
  function units(e) {
    if (/^[UO]L$/.test(e.tagName)) return [...e.querySelectorAll("li")];
    if (e.matches("table,.tablewrap")) return [...e.querySelectorAll("tr")];
    const f = e.querySelector?.(":scope>.footnotes>ol"); return f ? [...f.children] : [e];
  }
  const ownWords = (u) => u.tagName !== "LI" ? u.textContent : [...u.childNodes].filter((n) => !/^[UO]L$/.test(n.nodeName)).map((n) => n.nodeName === "INPUT" ? (n.checked || n.hasAttribute("checked") ? "[x]" : "[ ]") : n.textContent).join("").trim();
  const shownBlocks = () => blocks.filter((b) => b.el?.isConnected && !b.facts);
  function firstShown(live) { let a = 0, b = live.length; while (a < b) { const m = (a + b) >> 1; if (boxOf(live[m].el).getBoundingClientRect().bottom <= 0) a = m + 1; else b = m; } return a; }
  // Remembers what is on screen. The returned function puts the first of it that still exists back where it was;
  // `to` says which new blocks came from an old one, so a list with the same words elsewhere is never mistaken for it.
  function place() {
    if (scrollY < 2) return () => {};
    const line = lineAt(scrollY), seen = [], live = shownBlocks();
    for (let i = firstShown(live); i < live.length; i++) {
      const b = live[i], r = boxOf(b.el).getBoundingClientRect(); if (r.top > innerHeight) break;
      if (b.el.closest(".side")) { if (r.top >= 0) seen.push({ b, el: b.el, at: r.top }); continue; } // a heading that is held at the top says nothing
      const count = new Map();
      for (const u of units(b.el)) { const key = ownWords(u), n = count.get(key) ?? 0, q = u.getBoundingClientRect(); count.set(key, n + 1); if (q.bottom > 0 && q.top < innerHeight) seen.push({ b, el: u, key, n, at: q.top, tall: q.height }); }
    }
    return (to) => {
      for (const x of seen) {
        let e = x.el.isConnected ? x.el : null;
        if (!e && to && x.key) { let n = x.n; const all = (to.get(x.b) ?? []).flatMap((b) => b.el ? units(b.el) : []).filter((u) => ownWords(u) === x.key); e = all[Math.min(n, all.length - 1)]; }
        // The same source in another shape: a paragraph cut by the top of the window stays cut at the same words, more or less.
        if (e) { const r = boxOf(e).getBoundingClientRect(), d = r.top - (x.at < 0 && x.tall && to?.get(x.b)?.[0]?.source === x.b.source ? x.at * r.height / x.tall : x.at); if (Math.abs(d) > .5) scrollBy({ top: d, behavior: "instant" }); return; }
      }
      move(yOf(line));
    };
  }

  // ---------- what changed ----------
  function pass(from, to) { for (const c of ["fresh", "settled"]) if (from.classList.contains(c)) to.classList.add(c); if (from._timer) settle(to); unseen = unseen.map((u) => u === from ? to : u); } // the marks of one element go to another
  function settle(e) { if (e._timer) return; e._timer = setTimeout(() => e.classList.add("settled"), 6000); }
  // Where two lists differ: { from, to } in the first, { at, end } in the second. Exact for small stretches;
  // long ones are first split at the entries that both have exactly once.
  function gaps(a, b) {
    const out = [];
    (function walk(s, ea, t, eb) {
      while (s < ea && t < eb && a[s] === b[t]) { s++; t++; }
      while (ea > s && eb > t && a[ea - 1] === b[eb - 1]) { ea--; eb--; }
      const n = ea - s, m = eb - t;
      if (!n && !m) return;
      if (!n || !m) return void out.push({ from: s, to: ea, at: t, end: eb });
      const pairs = [];
      if (n * m <= 250000) {
        const w = m + 1, c = new Uint16Array((n + 1) * w);
        for (let i = n - 1; i >= 0; i--) for (let j = m - 1; j >= 0; j--) c[i * w + j] = a[s + i] === b[t + j] ? c[(i + 1) * w + j + 1] + 1 : Math.max(c[(i + 1) * w + j], c[i * w + j + 1]);
        for (let i = 0, j = 0; i < n && j < m;) if (a[s + i] === b[t + j]) pairs.push([s + i++, t + j++]); else if (c[(i + 1) * w + j] >= c[i * w + j + 1]) i++; else j++;
        let x = s, y = t; for (const [i, j] of [...pairs, [ea, eb]]) { if (i > x || j > y) out.push({ from: x, to: i, at: y, end: j }); x = i + 1; y = j + 1; }
        return;
      }
      const once = (l, i, e) => { const k = new Map(); for (; i < e; i++) k.set(l[i], k.has(l[i]) ? -1 : i); return k; };
      const ua = once(a, s, ea), ub = once(b, t, eb), both = []; for (const [k, i] of ua) if (i >= 0 && (ub.get(k) ?? -1) >= 0) both.push([i, ub.get(k)]);
      const tails = [], back = new Array(both.length); // the longest run that rises in both
      both.forEach(([, j], k) => { let lo = 0, hi = tails.length; while (lo < hi) { const q = (lo + hi) >> 1; if (both[tails[q]][1] < j) lo = q + 1; else hi = q; } back[k] = lo ? tails[lo - 1] : -1; tails[lo] = k; });
      for (let k = tails.at(-1) ?? -1; k >= 0; k = back[k]) pairs.unshift(both[k]);
      if (!pairs.length) return void out.push({ from: s, to: ea, at: t, end: eb });
      let x = s, y = t; for (const [i, j] of pairs) { walk(x, i, y, j); x = i + 1; y = j + 1; } walk(x, ea, y, eb);
    })(0, a.length, 0, b.length);
    return out;
  }
  const plain = (l) => l.trim().replace(/^([-*+]|\d+[.)])\s+\[[ xX]\]/, "$1 [ ]"); // a ticked box is a change, not a lost line
  const tally = (ls) => { const m = new Map(); for (const l of ls) { const p = plain(l); m.set(p, (m.get(p) ?? 0) + 1); } return m; };
  const bare = (b) => { const f = DOMPurify.sanitize(b.html, rules), d = document.createElement("div"); d.append(f); return units(d.children.length === 1 ? d.firstElementChild : d); };
  // Marks what is new in `blocks`, and notes what is gone.
  function compare(old, oldLines, found) {
    const before = tally(oldLines), now = tally(lines), fresh = [];
    for (const g of found) {
      const from = old.slice(g.from, g.to), to = blocks.slice(g.at, g.end), had = [], has = [];
      for (const b of from) { const u = bare(b); u.length > 1 || /^[-*+|\d]/.test(b.source) ? had.push(...u.map(ownWords)) : had.push(b.source); }
      for (const b of to) { if (!b.el) continue; const u = bare(b), live = units(b.el); if ((u.length > 1 || /^[-*+|\d]/.test(b.source)) && u.length === live.length) u.forEach((x, i) => has.push([ownWords(x), live[i]])); else has.push([b.source, b.el]); }
      const start = fresh.length; for (const x of gaps(had, has.map((h) => h[0]))) for (let i = x.at; i < x.end; i++) fresh.push(has[i][1]);
      const is = to.flatMap((b) => b.source.split("\n").map(plain)), gone = [];
      for (const l of from.flatMap((b) => b.source.split("\n"))) { const p = plain(l), left = (before.get(p) ?? 0) - (now.get(p) ?? 0); if (!p || /^[\s|:\-]+$/.test(p) || left <= 0) continue; before.set(p, before.get(p) - 1); if (!is.some((x) => x.startsWith(p))) gone.push({ l, left: now.get(p) ?? 0 }); }
      if (gone.length) { const host = blocks.slice(0, g.end).findLast((b) => b.el), next = host ? null : blocks.find((b) => b.el); note(host?.el ?? next?.el, host ? "_after" : "_before", gone); }
      else if (fresh.length === start) for (const b of to) if (b.el) fresh.push(b.el); // the words are the same, but a link or a style is not
    }
    return fresh;
  }
  function note(host, side, gone) {
    if (!host) return;
    let n = host[side];
    if (!n) { n = host[side] = document.createElement("div"); n.className = "removed"; n._lines = []; const b = document.createElement("button"); b.type = "button"; b.setAttribute("aria-expanded", "false"); n.append(b); unseen.push(n); }
    n._lines.push(...gone); label(n);
  }
  function label(n) { n.firstChild.textContent = `${n._lines.length} ${n._lines.length === 1 ? "line" : "lines"} removed`; if (n.children[1]) n.children[1].textContent = n._lines.map((x) => x.l).join("\n"); }

  // ---------- showing a text ----------
  // how: { keep: hold the place, mark: show what changed, since: the text as it was last read }
  function render(next, how = {}) {
    const hold = how.keep ? place() : null, old = blocks, oldLines = lines, p = parse(next), found = gaps(old.map((b) => b.source), p.blocks.map((b) => b.source)), to = new Map();
    huge = p.blocks.length > 6000; root.classList.toggle("huge", huge);
    text = next; lines = p.lines; blocks = p.blocks;
    const pairs = [], heads2 = []; let i = 0, j = 0;
    for (const g of [...found, { from: old.length, to: old.length, at: blocks.length, end: blocks.length }]) {
      for (; i < g.from; i++, j++) { to.set(old[i], [blocks[j]]); pairs.push([old[i], blocks[j]]); if (old[i].el && old[i].html === blocks[j].html) blocks[j].el = old[i].el; }
      const now = blocks.slice(g.at, g.end), was = old.slice(g.from, g.to), h = now.filter((b) => b.level); was.filter((b) => b.level).forEach((b, k) => { if (h[k]) heads2.push([b, h[k]]); });
      for (; i < g.to; i++) to.set(old[i], now); j = g.end;
    }
    for (const b of blocks) b.el ??= build(b, how.keep);
    // The same source can get another shape, as when the file starts to count as wrapped. What was marked in it stays marked.
    for (const [o, n] of pairs) if (o.el && n.el && o.el !== n.el) { const to = [n.el, ...units(n.el)]; [o.el, ...units(o.el)].forEach((e, i) => { if (to[i] && e.classList.contains("fresh")) pass(e, to[i]); }); }
    // A renamed heading keeps its section, and with it everything a person selected there.
    for (const [o, n] of [...pairs.filter(([o]) => o.level), ...heads2]) if (o.el && n.el && o.el !== n.el && sectionOf.has(o.el) && !sectionOf.has(n.el)) { sectionOf.set(n.el, sectionOf.get(o.el)); sectionOf.delete(o.el); }
    // Notes about removed lines move on when the block they belong to goes.
    const alive = new Set(blocks.map((b) => b.el)); let last = null;
    for (const o of old) {
      const t = to.get(o)?.filter((b) => b.el) ?? [];
      if (o.el && !alive.has(o.el)) for (const side of ["_before", "_after"]) if (o.el[side]) { const h = t.length ? t.at(side === "_after" ? -1 : 0) : last ?? blocks.find((b) => b.el); note(h?.el, t.length ? side : last ? "_after" : "_before", o.el[side]._lines); }
      if (t.length) last = t.at(-1);
    }
    if (how.mark || how.since != null) {
      const b = how.since != null ? parse(how.since) : null, fresh = b ? compare(b.blocks, b.lines, gaps(b.blocks.map((x) => x.source), blocks.map((x) => x.source))) : compare(old, oldLines, found);
      for (const e of fresh) { e.classList.add("fresh"); e.classList.remove("settled"); clearTimeout(e._timer); e._timer = 0; }
      unseen = [...new Set([...unseen, ...fresh])];
    }
    const now = tally(lines); // lines that came back are no longer missing
    for (const b of blocks) for (const side of ["_before", "_after"]) { const n = b.el?.[side]; if (!n) continue; n._lines = n._lines.filter((x) => (now.get(plain(x.l)) ?? 0) <= x.left); n._lines.length ? label(n) : b.el[side] = null; }
    arrange(); fit(); stale = true; hold?.(to); measure();
    unseen = unseen.filter((e) => e.isConnected); const at = new Map(unseen.map((e) => [e, top(e)])); unseen.sort((a, b) => at.get(a) - at.get(b));
    if (query) find(query, true);
    mark();
    tell({ type: "shown" });
  }

  // ---------- find ----------
  let query = "", hits = [], hit = -1;
  const fold = (s) => { const l = s.toLowerCase(); return l.length === s.length ? l : [...s].map((c) => { const x = c.toLowerCase(); return x.length === c.length ? x : c; }).join(""); };
  function find(q, quiet) {
    query = q; hits = []; const low = fold(q);
    CSS.highlights?.clear();
    if (!q) { hit = -1; return { count: 0, at: 0 }; }
    for (const b of blocks) {
      if (!b.el?.isConnected) continue;
      b.el.querySelectorAll("pre code").forEach((c) => { if (!c.dataset.done && fold(c.textContent).includes(low)) color(c); }); // coloring later would drop the marks
      const walk = document.createTreeWalker(b.el, NodeFilter.SHOW_TEXT, (n) => n.parentElement.closest(".copy,.removed,.katex-mathml,style") ? 2 : 1), nodes = []; let all = "", n;
      while ((n = walk.nextNode())) { nodes.push([all.length, n]); all += n.data; }
      const text = fold(all), spot = (i, end) => { const k = nodes.findLastIndex(([s]) => end ? s < i : s <= i); return [nodes[k][1], i - nodes[k][0]]; };
      for (let i = text.indexOf(low); i >= 0 && hits.length < 20000; i = text.indexOf(low, i + low.length)) { const r = new Range(); r.setStart(...spot(i)); r.setEnd(...spot(i + low.length, true)); hits.push(r); }
    }
    if (CSS.highlights && hits.length) CSS.highlights.set("find", new Highlight(...hits));
    if (!quiet) { hit = hits.findIndex((r) => r.getBoundingClientRect().top >= 0); if (hit < 0) hit = hits.length ? 0 : -1; point(); } else hit = Math.min(hit, hits.length - 1);
    return { count: hits.length, at: hit + 1 };
  }
  function point() {
    if (hit < 0) return; const r = hits[hit];
    for (let d = r.startContainer.parentElement.closest("details"); d; d = d.parentElement?.closest("details")) d.open = true;
    CSS.highlights?.set("found", new Highlight(r)); const b = r.getBoundingClientRect(); if (b.top < 60 || b.bottom > innerHeight - 60) move(b.top + scrollY - innerHeight / 3);
  }
  function step(d) { if (hits.length) { hit = (hit + d + hits.length) % hits.length; point(); } return { count: hits.length, at: hit + 1 }; }

  // ---------- leaving the app ----------
  async function settled() {
    doc.querySelectorAll("pre code").forEach(color);
    while (work.size) await Promise.allSettled([...work]);
    await chain.catch(() => {});
    const imgs = [...doc.querySelectorAll("img")]; imgs.forEach((i) => i.loading = "eager");
    await Promise.race([Promise.all([document.fonts.ready, ...imgs.map((i) => i.complete ? 0 : new Promise((ok) => { i.onload = i.onerror = ok; }))]), new Promise((ok) => setTimeout(ok, 8000))]);
    fit(); return true;
  }
  const remarks = ".facts .comment"; // comments in the front matter: on the page, and in nothing that leaves the app
  const gone = ".copy,.removed,annotation," + remarks;
  // On paper a heading never stands alone at the foot of a page: it is tied to what follows it.
  function paper() {
    root.classList.add("paper"); doc.querySelectorAll(remarks).forEach((n) => n.remove()); doc.querySelectorAll("details").forEach((d) => d.open = true);
    const head = (n) => n && (n.matches(".side") || /^H[1-6]$/.test(n.tagName));
    for (const s of doc.querySelectorAll("section")) if (s._side) { const t = document.createElement("div"); s.insertBefore(t, s._main); t.append(s._side); s._tie = t; tie(t, s._main); t.classList.add("start"); }
    for (const m of doc.querySelectorAll(".main")) for (let n = m.firstElementChild; n; n = n.nextElementSibling) if (head(n)) { const t = document.createElement("div"); n.replaceWith(t); t.append(n); tie(t, m, t.nextElementSibling); n = t; }
    for (const q of doc.querySelectorAll(".main>.math.block")) { // a formula stays with the words before it
      const p = q.previousElementSibling; if (p?.classList.contains("tied")) p.append(q); else if (p?.tagName === "P" && p.offsetHeight < 200) { const t = document.createElement("div"); t.className = "tied"; p.replaceWith(t); t.append(p, q); }
    }
    function tie(t, m, next = m.firstElementChild) {
      while (head(next)) { const after = next.nextElementSibling; t.append(next); next = after; }
      if (next && next.offsetHeight < 420) t.append(next); else t.lastElementChild.classList.add("room");
      t.classList.add("tied");
    }
    return true;
  }
  // What leaves the app. An address stays only in a link or a picture, and only when it is one of the web, of mail, a phone
  // number, data, or a place on the page: any other one helps nobody else and says where things lie on this Mac. On HTML
  // elements only the attributes named here stay. Drawings and formulas keep theirs, without addresses.
  const plainly = /^(?:class|id|name|style|lang|dir|title|alt|role|aria-[\w-]+|width|height|align|valign|colspan|rowspan|scope|headers|abbr|span|start|reversed|value|type|checked|disabled|open|datetime|color|face|size|border|bgcolor|cellpadding|cellspacing|nowrap|hspace|vspace|clear|compact)$/i;
  const outside = (v) => /^(?:https?:|mailto:|tel:|data:image\/|#)/i.test(v.replace(/[\x00-\x20]+/g, ""));
  const inward = /url\(\s*(?!["']?(?:#|data:image\/))|@import|\\/i; // in a style: an address, or a sign that can hide one
  function clean(a) {
    for (const n of a.querySelectorAll("*")) {
      if (n.localName === "style" && inward.test(n.textContent)) n.textContent = n.textContent.replace(/@import[^;]*;?|\\/gi, "").replace(/url\(\s*(?!["']?(?:#|data:image\/))[^)]*\)?/gi, "none");
      for (const { name, value } of [...n.attributes]) {
        const keep = /^(?:xlink:)?href$/i.test(name) ? /^(?:a|image|use|textPath|linearGradient|radialGradient|pattern|marker)$/i.test(n.localName) && outside(value) : /^src$/i.test(name) ? n.localName === "img" && outside(value)
          : (n.namespaceURI !== "http://www.w3.org/1999/xhtml" ? !/^(?:on|data-|srcset$|xml:base$)/i.test(name) && (/^(?:xmlns|aria-)/i.test(name) || !/^\s*[a-z][a-z\d+.-]*:\/|^\s*[\/\\]/i.test(value)) : plainly.test(name)) && !inward.test(/^(?:title|alt|aria-[\w-]+)$/i.test(name) ? "" : value);
        if (!keep) n.removeAttribute(name);
      }
    }
  }
  const inside = (q) => [...doc.querySelectorAll(q)].filter((n) => !n.closest(gone)); // the same ones as in a stripped copy, in the same order
  const strip = (from) => {
    const a = from.cloneNode(true); a.removeAttribute("id");
    a.querySelectorAll(gone).forEach((n) => n.remove());
    a.querySelectorAll("*").forEach((n) => { for (const c of ["fresh", "settled", "new", "away", "near", "fits", "more", "waiting"]) n.classList.remove(c); if (!n.getAttribute("class")) n.removeAttribute("class"); for (const k of Object.keys(n.dataset)) if (!n.closest("svg")) delete n.dataset[k]; n.removeAttribute("aria-current"); if (n.matches(".tablewrap")) n.style.removeProperty("width"); if (!n.getAttribute("style")) n.removeAttribute("style"); });
    return a;
  };
  const dataURL = async (url, from = () => {}) => { const r = await fetch(url.startsWith("http") ? "dotmd://remote/?" + encodeURIComponent(url) : url); if (!r.ok) throw 0; const b = await r.blob(); from(decodeURIComponent(r.headers.get("X-Place") ?? "")); return new Promise((ok, no) => { const f = new FileReader(); f.onload = () => ok(f.result); f.onerror = no; f.readAsDataURL(b); }); };
  async function html(title) {
    await settled();
    const live = inside("img"), a = strip(doc), missing = [...doc.querySelectorAll(".nopic")].map(words);
    const imgs = [...a.querySelectorAll("img")], near = folder.replace(/\/?$/, "/"); let far = 0; // pictures from other folders are counted, so the person can be told
    for (const [i, img] of imgs.entries()) {
      const url = live[i].currentSrc || live[i].getAttribute("src") || ""; img.removeAttribute("srcset"); img.removeAttribute("loading");
      if (url.startsWith("data:")) img.src = url; else try { if (!url) throw 0; let place = ""; img.src = await dataURL(url, (p) => place = p); if (place && !place.startsWith(near)) far++; } catch { missing.push(img.alt || "a picture"); const s = document.createElement("em"); s.textContent = img.alt ? `[Picture: ${img.alt}]` : "[Picture]"; img.replaceWith(s); }
    }
    a.querySelectorAll("video,audio").forEach((n) => { missing.push("a film"); const e = document.createElement("em"); e.textContent = n.nodeName === "VIDEO" ? "[Video]" : "[Sound]"; n.replaceWith(e); });
    a.querySelectorAll("source").forEach((n) => n.remove());
    const pics = inside(".diagram");
    for (const [i, d] of [...a.querySelectorAll(".diagram")].entries()) d.innerHTML = `<div class="only-light">${await svg(pics[i].dataset.diagram, false)}</div><div class="only-dark">${await svg(pics[i].dataset.diagram, true)}</div>`;
    clean(a); let css = await (await fetch("doc.css")).text();
    if (a.querySelector(".katex")) {
      let k = await (await fetch("vendor/katex.min.css")).text(); const used = new Set();
      a.querySelectorAll(".katex-html").forEach((n) => n.querySelectorAll("*").forEach((x) => x.classList.forEach((c) => used.add(c))));
      const fonts = [...k.matchAll(/@font-face\{[^}]*\}/g)].map((m) => m[0]); k = k.replace(/@font-face\{[^}]*\}/g, "");
      for (const f of fonts) { const u = /url\((fonts\/[^)]+\.woff2)\)/.exec(f)?.[1]; if (u) k = f.replace(/src:[^;}]*/, `src:url(${await dataURL("vendor/" + u)}) format("woff2")`) + k; }
      css = k + css;
    }
    const page = `<!doctype html>\n<html lang="en" data-face="${root.dataset.face}">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width,initial-scale=1">\n<meta name="generator" content="dotMD Reader">\n<title>${esc(title)}</title>\n<style>${css}</style>\n</head>\n<body>\n${a.outerHTML}\n</body>\n</html>\n`;
    return { html: page, missing, far };
  }
  async function rich() { // for Mail, Docs and Word: plain structure, no layout
    await settled();
    const a = strip(doc); a.querySelectorAll(".parts,.katex-html").forEach((n) => n.remove());
    for (const s of a.querySelectorAll("section,.side,.main,.tablewrap")) s.replaceWith(...s.childNodes);
    a.querySelectorAll("input").forEach((i) => i.replaceWith(i.checked || i.hasAttribute("checked") ? "☑ " : "☐ "));
    a.querySelectorAll("source,video,audio").forEach((n) => n.remove());
    a.querySelectorAll("img").forEach((i) => { i.removeAttribute("srcset"); if (!/^https?:/.test(i.getAttribute("src") ?? "")) i.replaceWith(i.alt ? `[${i.alt}]` : ""); });
    clean(a); const hide = [...doc.querySelectorAll(".removed,.copy," + remarks)]; hide.forEach((n) => n.style.display = "none"); const text = doc.innerText; hide.forEach((n) => n.style.display = "");
    return { html: `<meta charset="utf-8">${a.innerHTML}`, text };
  }

  // ---------- clicks ----------
  doc.addEventListener("click", (e) => {
    const c = e.target.closest(".copy");
    if (c) { tell({ type: "copy", text: c.parentElement.querySelector("code").textContent }); c.textContent = "Copied"; setTimeout(() => c.textContent = "Copy", 1400); return; }
    const r = e.target.closest(".removed>button");
    if (r) { const n = r.parentElement, open = !n.children[1]; r.setAttribute("aria-expanded", open); if (open) { const p = document.createElement("pre"); p.textContent = n._lines.map((x) => x.l).join("\n"); n.append(p); } else n.children[1].remove(); return; }
    const a = e.target.closest("a[href]"); if (!a) return;
    e.preventDefault(); if (a._goes) return show(a._goes);
    const h = a.getAttribute("href"); h.startsWith("#") ? anchor(h.slice(1)) : tell({ type: "link", href: h });
  });
  function anchor(id) {
    let want = id; try { want = decodeURIComponent(id); } catch {}
    want = want.startsWith(own) ? want : own + want; measure();
    const e = [...doc.querySelectorAll("[id],a[name]")].find((n) => n.id === want || n.getAttribute("name") === want) ?? heads.find((h) => h.id === own + slug(want.slice(own.length)));
    if (e) show(e); return !!e;
  }

  window.page = {
    show(o) { folder = o.folder; root.dataset.face = o.face; unseen = []; render(o.text, { since: o.since }); if (o.line) move(yOf(o.line)); if (o.anchor) anchor(o.anchor); mark(); return true; },
    update(t, marked) { render(t, { keep: true, mark: marked }); return true; },
    async wide(w) { for (let i = 0; i < 60 && Math.abs(innerWidth - w) > 1; i++) await new Promise((ok) => setTimeout(ok, 16)); return true; },
    folder(f) { folder = f; return true; },
    anchor, face(f) { const y = place(); root.dataset.face = f; fit(); y(); changed(); return true; },
    outline() { measure(); const y = scrollY, c = tops.findLastIndex((t) => t <= y + 120), news = new Set(unseen.map(owner)); return heads.map((h, i) => ({ text: words(h), level: +h.tagName[1], here: i === c, fresh: news.has(h) })); },
    jump(i) { measure(); if (heads[i]) show(heads[i]); return true; },
    next() { mark(); const h = innerHeight, e = unseen.find((x) => x.getBoundingClientRect().top >= h - 50) ?? unseen.at(-1); if (e) show(e, 140); return !!e; },
    clear() { unseen = []; doc.querySelectorAll(".fresh").forEach((n) => n.classList.remove("fresh", "settled")); for (const b of blocks) if (b.el) b.el._before = b.el._after = null; arrange(); changed(); return true; },
    line: () => lineAt(scrollY), y: () => scrollY, toY(y) { move(y); mark(); return true; }, to(l) { move(yOf(l)); mark(); return true; },
    find, step, settled, paper, html, rich,
  };
  tell({ type: "ready" });
})();
