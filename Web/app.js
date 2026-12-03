// Everything that touches the page. The native side calls Peek.render(payload).
(function () {
  "use strict";

  const $ = (id) => document.getElementById(id);
  const doc = $("doc");
  const outline = $("outline");
  const sourceView = $("source");
  const state = { source: "", options: {}, baseDir: "/", editable: false, generation: 0 };

  function post(message) {
    const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.peek;
    if (handler) handler.postMessage(message);
  }

  // ---- Local files --------------------------------------------------------

  function encodePath(path) {
    return path.split("/").map(encodeURIComponent).join("/");
  }

  function safeDecode(s) {
    try { return decodeURIComponent(s); } catch (e) { return s; }
  }

  // Resolves a link or image written in the document to an absolute file path.
  function localPath(ref) {
    const clean = ref.replace(/[?#].*$/, "");
    if (/^file:/i.test(clean)) return safeDecode(clean.replace(/^file:\/*/i, "/"));
    const base = "peek://file" + encodePath(state.baseDir.replace(/\/?$/, "/"));
    return safeDecode(new URL(clean.replace(/%(?![0-9A-Fa-f]{2})/g, "%25"), base).pathname);
  }

  function isRemote(url) {
    return /^(https?:)?\/\//i.test(url);
  }

  function missingImage(img, text) {
    const note = document.createElement("span");
    note.className = "missing-image";
    note.textContent = text + (img.getAttribute("alt") ? ": " + img.getAttribute("alt") : "");
    note.title = img.dataset.original || "";
    img.replaceWith(note);
  }

  function fixImages(fragment) {
    // <picture> and srcset would bypass the rewrite below, so fall back to plain src.
    fragment.querySelectorAll("source").forEach((s) => { if (s.closest("picture")) s.remove(); });
    fragment.querySelectorAll("[srcset]").forEach((e) => e.removeAttribute("srcset"));
    fragment.querySelectorAll("video, audio, track").forEach((e) => e.remove());
    fragment.querySelectorAll("img").forEach((img) => {
      const src = (img.getAttribute("src") || "").trim();
      img.dataset.original = src;
      if (!src) return missingImage(img, "Image not loaded");
      if (/^data:image\//i.test(src)) return;
      if (isRemote(src)) {
        if (!state.options.remoteImages) return missingImage(img, "Remote image blocked");
        if (src.startsWith("//")) img.setAttribute("src", "https:" + src);
        return;
      }
      if (/^[a-z][a-z0-9+.-]*:/i.test(src) && !/^file:/i.test(src)) return missingImage(img, "Image not loaded");
      img.setAttribute("src", "peek://file" + encodePath(localPath(src)));
    });
  }

  // ---- Rendering ----------------------------------------------------------

  function sanitize(html) {
    const fragment = DOMPurify.sanitize(html, {
      RETURN_DOM_FRAGMENT: true,
      SANITIZE_DOM: false,
      FORBID_TAGS: ["style", "form", "textarea", "select", "iframe", "frame", "object", "embed", "base", "meta", "link"],
      FORBID_ATTR: ["autofocus", "ping", "background"],
      ADD_ATTR: ["target"],
    });
    fragment.querySelectorAll("input").forEach((i) => { if (i.type !== "checkbox") i.remove(); });
    return fragment;
  }

  function typesetMath(scope) {
    scope.querySelectorAll(".math").forEach((el) => {
      const tex = el.textContent;
      try {
        katex.render(tex, el, { displayMode: el.dataset.display === "1", throwOnError: false, trust: false, strict: "ignore" });
      } catch (e) {
        el.classList.add("render-error");
        el.title = String(e.message || e);
      }
    });
  }

  function assignHeadingIds() {
    const used = new Set();
    return Array.from(doc.querySelectorAll("h1, h2, h3, h4, h5, h6")).map((h) => {
      const text = h.textContent.trim();
      h.id = MD.slugify(text, used);
      return { id: h.id, text, level: Number(h.tagName[1]) };
    });
  }

  function buildOutline(headings) {
    outline.textContent = "";
    if (!headings.length) {
      const p = document.createElement("p");
      p.className = "outline-empty";
      p.textContent = "No headings";
      outline.appendChild(p);
      return;
    }
    const top = Math.min(...headings.map((h) => h.level));
    for (const h of headings) {
      const a = document.createElement("a");
      a.href = "#" + h.id;
      a.textContent = h.text;
      a.style.paddingLeft = 10 + (h.level - top) * 12 + "px";
      a.dataset.target = h.id;
      outline.appendChild(a);
    }
    markCurrentHeading();
  }

  function markCurrentHeading() {
    let current = null;
    for (const h of doc.querySelectorAll("h1, h2, h3, h4, h5, h6")) {
      if (h.getBoundingClientRect().top > 90) break;
      current = h.id;
    }
    const links = outline.querySelectorAll("a");
    links.forEach((a, i) => a.classList.toggle("current", current ? a.dataset.target === current : i === 0));
  }

  let mermaidLoading = null;
  function loadMermaid() {
    if (!mermaidLoading) {
      mermaidLoading = new Promise((resolve, reject) => {
        const s = document.createElement("script");
        s.src = "vendor/mermaid.min.js";
        s.onload = () => resolve(window.mermaid);
        s.onerror = () => { mermaidLoading = null; reject(new Error("Mermaid failed to load")); };
        document.head.appendChild(s);
      });
    }
    return mermaidLoading;
  }

  const diagramCache = new Map();

  async function drawDiagrams(generation) {
    const blocks = Array.from(doc.querySelectorAll(".mermaid-block"));
    if (!blocks.length) return;
    const mermaid = await loadMermaid();
    const dark = matchMedia("(prefers-color-scheme: dark)").matches;
    mermaid.initialize({
      startOnLoad: false,
      securityLevel: "strict",
      theme: dark ? "dark" : "neutral",
      fontFamily: "-apple-system, BlinkMacSystemFont, sans-serif",
    });
    let n = 0;
    for (const block of blocks) {
      if (generation !== state.generation) return;
      const code = block.querySelector(".mermaid-source").textContent;
      const key = (dark ? "d\n" : "l\n") + code;
      try {
        let svg = diagramCache.get(key);
        if (!svg) {
          svg = (await mermaid.render(`diagram-${generation}-${n++}`, code)).svg;
          diagramCache.set(key, svg);
          if (diagramCache.size > 50) diagramCache.delete(diagramCache.keys().next().value);
        }
        if (generation !== state.generation) return;
        block.innerHTML = svg;
        block.dataset.code = code;
      } catch (e) {
        document.querySelectorAll('body > [id^="ddiagram-"], body > [id^="diagram-"]').forEach((x) => x.remove());
        const message = document.createElement("p");
        message.className = "render-error";
        message.textContent = "Diagram error: " + String(e.message || e).split("\n")[0];
        block.querySelector(".render-error")?.remove();
        block.appendChild(message);
      }
    }
  }

  // The first visible block and how far it sits from the top, to survive a re-render.
  function anchor() {
    for (const el of doc.querySelectorAll("[data-line]")) {
      const rect = el.getBoundingClientRect();
      if (rect.bottom > 0) return { line: Number(el.dataset.line), top: rect.top };
    }
    return null;
  }

  function restore(at) {
    if (!at) return;
    let best = null;
    for (const el of doc.querySelectorAll("[data-line]")) {
      if (Number(el.dataset.line) <= at.line) best = el; else break;
    }
    if (best) scrollBy(0, best.getBoundingClientRect().top - at.top);
  }

  function countWords() {
    const clone = doc.cloneNode(true);
    clone.querySelectorAll("pre, .math, .mermaid-block, .frontmatter, button, .code-lang, svg").forEach((e) => e.remove());
    const text = clone.textContent;
    const cjk = (text.match(/[぀-ヿ㐀-鿿가-힯]/g) || []).length;
    const other = (text.replace(/[぀-ヿ㐀-鿿가-힯]/g, " ").match(/[\p{L}\p{N}]+(?:['’.\-][\p{L}\p{N}]+)*/gu) || []).length;
    return cjk + other;
  }

  function applyOptions(options) {
    const root = document.documentElement;
    root.style.setProperty("--text-size", (options.textSize || 16) + "px");
    root.dataset.font = options.font || "sans";
    root.dataset.width = options.width || "normal";
    document.body.classList.toggle("show-outline", !!options.showOutline);
    document.body.classList.toggle("show-source", !!options.showSource);
    document.body.classList.toggle("quicklook", !!options.quickLook);
    for (const button of document.querySelectorAll("#tools [data-toggle]")) {
      button.setAttribute("aria-pressed", String(!!options[button.dataset.toggle]));
    }
  }

  async function render(payload) {
    const generation = ++state.generation;
    const keep = payload.keepPosition ? anchor() : null;
    state.source = payload.source;
    state.options = payload.options || {};
    state.baseDir = payload.baseDir || "/";
    state.editable = !!payload.editable;
    applyOptions(state.options);

    const result = MD.render(payload.source, {
      hardBreaks: state.options.hardBreaks,
      smartQuotes: state.options.smartQuotes,
      kind: payload.kind,
    });
    const fragment = sanitize(result.html);
    fixImages(fragment);
    doc.textContent = "";
    doc.appendChild(fragment);

    if (payload.notice) {
      const p = document.createElement("p");
      p.className = "notice";
      p.textContent = payload.notice;
      doc.prepend(p);
    }
    if (!doc.textContent.trim() && !doc.querySelector("img, hr, input, svg")) {
      doc.innerHTML = '<p class="empty">This file is empty.</p>';
    }

    typesetMath(doc);
    // Images settle after the first layout and change heights above the reader, so put the
    // place back each time one does, unless the reader has moved since.
    state.readerMoved = false;
    doc.querySelectorAll("img").forEach((img) => {
      img.addEventListener("error", () => missingImage(img, "Image not found"), { once: true });
      if (!keep) return;
      const again = () => { if (generation === state.generation && !state.readerMoved) restore(keep); };
      img.addEventListener("load", again, { once: true });
      img.addEventListener("error", again, { once: true });
    });
    doc.querySelectorAll("input.task").forEach((box) => { box.disabled = !state.editable; });
    // Wide tables scroll on their own instead of stretching the page.
    doc.querySelectorAll("table:not(.frontmatter)").forEach((table) => {
      const wrap = document.createElement("div");
      wrap.className = "table-wrap";
      if (table.dataset.line) { wrap.dataset.line = table.dataset.line; delete table.dataset.line; }
      table.replaceWith(wrap);
      wrap.appendChild(table);
    });

    const headings = assignHeadingIds();
    buildOutline(headings);
    sourceView.textContent = payload.source;
    restore(keep);

    const words = countWords();
    // Diagrams arrive after the text so a large one never delays the first paint.
    const diagrams = drawDiagrams(generation).then(
      () => { if (generation === state.generation) restore(keep); },
      (e) => post({ type: "log", text: String(e.message || e) }),
    );
    if (payload.waitForDiagrams) {
      await diagrams;
      await document.fonts.ready;
      await Promise.all(Array.from(doc.querySelectorAll("img"), (img) => img.complete ? null : new Promise((done) => {
        img.addEventListener("load", done, { once: true });
        img.addEventListener("error", done, { once: true });
        setTimeout(done, 3000);
      })));
    }
    return { words, headings: headings.length };
  }

  // ---- Export -------------------------------------------------------------

  async function asDataURL(url) {
    const response = await fetch(url);
    if (!response.ok) throw new Error(url);
    const blob = await response.blob();
    return await new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result);
      reader.onerror = reject;
      reader.readAsDataURL(blob);
    });
  }

  // One self-contained .html file: styles, math fonts and local images inside it.
  async function exportHTML(title) {
    const clone = doc.cloneNode(true);
    clone.querySelectorAll("button.copy").forEach((b) => b.remove());
    clone.querySelectorAll("[data-line], [data-task-line], [data-original], [data-code]").forEach((e) => {
      for (const name of ["data-line", "data-task-line", "data-original", "data-code"]) e.removeAttribute(name);
    });
    clone.querySelectorAll("input.task").forEach((b) => b.setAttribute("disabled", ""));
    for (const img of clone.querySelectorAll('img[src^="peek://"]')) {
      try { img.setAttribute("src", await asDataURL(img.getAttribute("src"))); } catch (e) { img.removeAttribute("src"); }
    }
    let css = await (await fetch("app.css")).text();
    if (clone.querySelector(".katex")) {
      let math = await (await fetch("vendor/katex.min.css")).text();
      // Keep only the woff2 source of each face, inlined.
      math = math.replace(/,url\(fonts\/[^)]+\.(?:woff|ttf)\) format\("(?:woff|truetype)"\)/g, "");
      const fonts = Array.from(new Set(math.match(/fonts\/[^)]+\.woff2/g) || []));
      for (const font of fonts) math = math.split(font).join(await asDataURL("vendor/" + font));
      css = math + "\n" + css;
    }
    const root = document.documentElement;
    return "<!doctype html>\n" +
      `<html data-font="${root.dataset.font}" data-width="${root.dataset.width}" style="--text-size:${state.options.textSize || 16}px">\n` +
      '<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n' +
      `<title>${MD.escapeHtml(title)}</title>\n<style>\n${css}\n</style>\n</head>\n` +
      `<body class="exported">\n<main><article id="doc">${clone.innerHTML}</article></main>\n</body>\n</html>\n`;
  }

  // ---- Interaction --------------------------------------------------------

  function scrollToId(id) {
    const target = document.getElementById(id) || document.getElementsByName(id)[0] ||
      document.getElementById(safeDecode(id).toLowerCase());
    if (target) target.scrollIntoView({ block: "start" });
  }

  document.addEventListener("click", (event) => {
    const copy = event.target.closest("button.copy");
    if (copy) {
      const code = copy.parentElement.querySelector("pre code");
      if (code) post({ type: "copy", text: code.textContent });
      copy.textContent = "Copied";
      setTimeout(() => { copy.textContent = "Copy"; }, 1200);
      return;
    }
    const box = event.target.closest("input.task");
    if (box) {
      if (state.editable) post({ type: "task", line: Number(box.dataset.taskLine), checked: box.checked });
      else event.preventDefault();
      return;
    }
    const link = event.target.closest("a");
    if (link) {
      event.preventDefault();
      const href = (link.getAttribute("href") || link.getAttribute("xlink:href") || "").trim();
      if (!href) return;
      if (href.startsWith("#")) {
        scrollToId(href.slice(1));
        if (innerWidth <= 760 && outline.contains(link)) toggle("showOutline", false);
      } else if (/^[a-z][a-z0-9+.-]*:/i.test(href) && !/^file:/i.test(href)) {
        post({ type: "open", url: href });
      } else if (href.startsWith("//")) {
        post({ type: "open", url: "https:" + href });
      } else {
        post({ type: "openFile", path: localPath(href) });
      }
      return;
    }
    const tool = event.target.closest("#tools button");
    if (tool) {
      if (tool.dataset.toggle) toggle(tool.dataset.toggle, !state.options[tool.dataset.toggle]);
      else if (tool.dataset.size) {
        const size = Math.min(28, Math.max(11, (state.options.textSize || 16) + Number(tool.dataset.size)));
        state.options.textSize = size;
        applyOptions(state.options);
        post({ type: "option", key: "textSize", value: size });
      }
    }
  });

  function toggle(key, value) {
    state.options[key] = value;
    const at = anchor();
    applyOptions(state.options);
    restore(at);
    post({ type: "option", key, value });
  }

  let scrollTimer = 0;
  for (const type of ["wheel", "keydown", "mousedown", "touchstart"]) {
    addEventListener(type, () => { state.readerMoved = true; }, { passive: true, capture: true });
  }

  addEventListener("scroll", () => {
    markCurrentHeading();
    clearTimeout(scrollTimer);
    scrollTimer = setTimeout(() => post({ type: "scroll", y: scrollY }), 250);
  }, { passive: true });
  // Mermaid bakes its colours into the drawing, so a theme change means drawing again.
  async function redraw() {
    const blocks = doc.querySelectorAll(".mermaid-block[data-code]");
    if (!blocks.length) return;
    blocks.forEach((b) => {
      const pre = document.createElement("pre");
      pre.className = "mermaid-source";
      pre.textContent = b.dataset.code;
      b.textContent = "";
      b.appendChild(pre);
    });
    await drawDiagrams(++state.generation);
  }
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { redraw(); });

  // Used by the editor to follow the line being typed.
  function revealLine(line) {
    let best = null;
    for (const el of doc.querySelectorAll("[data-line]")) {
      if (Number(el.dataset.line) <= line) best = el; else break;
    }
    if (!best) return;
    const rect = best.getBoundingClientRect();
    if (rect.top < 0 || rect.top > innerHeight - 80) scrollBy(0, rect.top - innerHeight * 0.3);
  }

  window.Peek = {
    render,
    exportHTML,
    revealLine,
    redraw,
    getScroll: () => scrollY,
    setScroll: (y) => scrollTo(0, y),
    setOptions: (options) => { state.options = options; applyOptions(options); },
  };
  post({ type: "ready" });
})();
