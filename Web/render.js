// Markdown -> HTML. No DOM access in this file, so Tests/run.swift can run it in JavaScriptCore.
(function (root) {
  "use strict";

  const HIGHLIGHT_LIMIT = 100000;

  function escapeHtml(s) {
    return String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
  }

  // GitHub-style heading anchors, so links written for GitHub keep working.
  function slugify(text, used) {
    let base = String(text).trim().toLowerCase()
      .replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, "")
      .replace(/ /g, "-");
    if (!base) base = "section";
    let slug = base;
    for (let n = 1; used.has(slug); n++) slug = base + "-" + n;
    used.add(slug);
    return slug;
  }

  // ---- Front matter -------------------------------------------------------

  // A deliberately small YAML reader: scalars, inline lists and "- item" lists.
  // Anything richer is shown as written rather than guessed at.
  function splitFrontMatter(source) {
    const match = /^---[ \t]*\n([\s\S]*?)\n(?:---|\.\.\.)[ \t]*(?:\n|$)/.exec(source);
    if (!match) return { body: source, meta: null, offset: 0 };
    const block = match[1];
    // A document may simply open with a horizontal rule.
    if (!/^[A-Za-z0-9_.\-"' ]+:(\s|$)/m.test(block)) return { body: source, meta: null, offset: 0 };
    return {
      body: source.slice(match[0].length),
      meta: parseMeta(block),
      offset: match[0].split("\n").length - 1,
    };
  }

  function unquote(v) {
    const m = /^(["'])([\s\S]*)\1$/.exec(v);
    return m ? m[2] : v;
  }

  function parseMeta(block) {
    const rows = [];
    for (const line of block.split("\n")) {
      if (!line.trim() || line.trim().startsWith("#")) continue;
      const pair = /^([^\s:#-][^:]*):(?:\s+(.*))?$/.exec(line);
      if (pair) {
        let value = (pair[2] || "").trim();
        if (/^\[.*\]$/.test(value)) {
          value = value.slice(1, -1).split(",").map((v) => unquote(v.trim())).filter(Boolean);
        } else if (/^[|>][+-]?$/.test(value)) {
          value = "";
        } else {
          value = unquote(value);
        }
        rows.push({ key: pair[1].trim(), value });
        continue;
      }
      const last = rows[rows.length - 1];
      if (!last) continue;
      const item = /^\s*-\s+(.*)$/.exec(line);
      if (item && (last.value === "" || Array.isArray(last.value))) {
        if (last.value === "") last.value = [];
        last.value.push(unquote(item[1].trim()));
      } else if (Array.isArray(last.value)) {
        last.value[last.value.length - 1] += " " + line.trim();
      } else {
        last.value = (last.value ? last.value + "\n" : "") + line.trim();
      }
    }
    return rows;
  }

  function metaTable(rows) {
    if (!rows || !rows.length) return "";
    const body = rows.map((r) => {
      const value = Array.isArray(r.value)
        ? r.value.map((v) => `<span class="tag">${escapeHtml(v)}</span>`).join(" ")
        : escapeHtml(r.value);
      return `<tr><th>${escapeHtml(r.key)}</th><td>${value}</td></tr>`;
    }).join("");
    return `<table class="frontmatter"><tbody>${body}</tbody></table>\n`;
  }

  // ---- Math ---------------------------------------------------------------

  // Math is left as a placeholder and typeset after sanitising, so the sanitiser
  // never has to understand KaTeX's MathML.
  function mathPlaceholder(tex, display, line) {
    const tag = display ? "div" : "span";
    const data = line === undefined ? "" : ` data-line="${line}"`;
    return `<${tag} class="math${display ? " math-display" : ""}" data-display="${display ? 1 : 0}"${data}>${escapeHtml(tex)}</${tag}>`;
  }

  function mathPlugin(md) {
    md.block.ruler.before("fence", "math_block", (state, startLine, endLine, silent) => {
      if (state.sCount[startLine] - state.blkIndent >= 4) return false;
      const start = state.bMarks[startLine] + state.tShift[startLine];
      const first = state.src.slice(start, state.eMarks[startLine]);
      const open = first.startsWith("$$") ? "$$" : first.startsWith("\\[") ? "\\[" : null;
      if (!open) return false;
      const close = open === "$$" ? "$$" : "\\]";
      let rest = first.slice(2);
      const lines = [];
      let line = startLine;
      let closed = false;
      for (;;) {
        const at = rest.indexOf(close);
        if (at >= 0) {
          // Text after the closing mark means this was inline math in a paragraph.
          if (rest.slice(at + 2).trim()) return false;
          lines.push(rest.slice(0, at));
          closed = true;
          break;
        }
        lines.push(rest);
        if (++line >= endLine || state.sCount[line] < state.blkIndent) break;
        rest = state.src.slice(state.bMarks[line] + state.tShift[line], state.eMarks[line]);
      }
      if (!closed) return false;
      if (silent) return true;
      const token = state.push("math_block", "math", 0);
      token.content = lines.join("\n").trim();
      token.map = [startLine, line + 1];
      state.line = line + 1;
      return true;
    }, { alt: ["paragraph", "reference", "blockquote", "list"] });

    md.inline.ruler.before("escape", "math_inline", (state, silent) => {
      const src = state.src;
      const pos = state.pos;
      let open, close;
      if (src.startsWith("$$", pos)) { open = close = "$$"; }
      else if (src[pos] === "$") { open = close = "$"; }
      else if (src.startsWith("\\(", pos)) { open = "\\("; close = "\\)"; }
      else if (src.startsWith("\\[", pos)) { open = "\\["; close = "\\]"; }
      else return false;

      const from = pos + open.length;
      // "$ 5" is money, not math.
      if (open === "$" && (from >= src.length || /\s/.test(src[from]))) return false;
      let end = from;
      for (;;) {
        end = src.indexOf(close, end);
        if (end < 0) return false;
        let slashes = 0;
        while (src[end - 1 - slashes] === "\\") slashes++;
        if (close[0] === "$" && slashes % 2 === 1) { end += 1; continue; }
        break;
      }
      const tex = src.slice(from, end);
      if (!tex.trim()) return false;
      if (open === "$" && (/\s/.test(src[end - 1]) || /\d/.test(src[end + 1] || ""))) return false;
      if (!silent) {
        const token = state.push("math_inline", "math", 0);
        token.content = tex.trim();
        token.meta = { display: open === "$$" || open === "\\[" };
      }
      state.pos = end + close.length;
      return true;
    });

    md.renderer.rules.math_block = (tokens, i) =>
      mathPlaceholder(tokens[i].content, true, tokens[i].attrGet("data-line") ?? undefined) + "\n";
    md.renderer.rules.math_inline = (tokens, i) =>
      mathPlaceholder(tokens[i].content, tokens[i].meta.display);
  }

  // ---- GitHub extras ------------------------------------------------------

  const ALERTS = { NOTE: "Note", TIP: "Tip", IMPORTANT: "Important", WARNING: "Warning", CAUTION: "Caution" };

  function alertsPlugin(md) {
    md.core.ruler.after("block", "alerts", (state) => {
      const tokens = state.tokens;
      for (let i = 0; i < tokens.length; i++) {
        if (tokens[i].type !== "blockquote_open") continue;
        const inline = tokens[i + 2];
        if (!inline || tokens[i + 1].type !== "paragraph_open" || inline.type !== "inline") continue;
        const m = /^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*(?:\n|$)/i.exec(inline.content);
        if (!m) continue;
        const kind = m[1].toUpperCase();
        inline.content = inline.content.slice(m[0].length);
        tokens[i].attrJoin("class", "alert alert-" + kind.toLowerCase());
        const title = new state.Token("html_block", "", 0);
        title.content = `<p class="alert-title">${ALERTS[kind]}</p>\n`;
        tokens.splice(i + 1, 0, title);
        if (!inline.content) tokens.splice(i + 2, 3);
        else if (tokens[i + 2].map) tokens[i + 2].map = [tokens[i + 2].map[0] + 1, tokens[i + 2].map[1]];
      }
    });
  }

  function taskListPlugin(md) {
    md.core.ruler.after("inline", "task_lists", (state) => {
      const tokens = state.tokens;
      for (let i = 2; i < tokens.length; i++) {
        const inline = tokens[i];
        if (inline.type !== "inline" || tokens[i - 1].type !== "paragraph_open" || tokens[i - 2].type !== "list_item_open") continue;
        const m = /^\[([ xX])\](?=\s|$)/.exec(inline.content);
        const first = inline.children && inline.children[0];
        if (!m || !first || first.type !== "text" || !first.content.startsWith(m[0])) continue;
        first.content = first.content.slice(m[0].length);
        inline.content = inline.content.slice(m[0].length);
        const line = tokens[i - 2].map ? tokens[i - 2].map[0] + (state.env.lineOffset || 0) : -1;
        const box = new state.Token("html_inline", "", 0);
        box.content = `<input type="checkbox" class="task" data-task-line="${line}"${m[1] === " " ? "" : " checked"} disabled>`;
        inline.children.unshift(box);
        tokens[i - 2].attrJoin("class", "task-item");
      }
    });
  }

  // Source line numbers let the preview keep its place and follow the editor.
  function sourceLinesPlugin(md) {
    md.core.ruler.push("source_lines", (state) => {
      const offset = state.env.lineOffset || 0;
      for (const token of state.tokens) {
        if (token.map && token.level === 0 && token.nesting >= 0) token.attrSet("data-line", String(token.map[0] + offset));
      }
    });
  }

  // ---- Code ---------------------------------------------------------------

  function codeBlock(code, lang, line) {
    const data = line === null || line === undefined ? "" : ` data-line="${line}"`;
    const name = (lang || "").toLowerCase();
    if (name === "mermaid") {
      return `<div class="mermaid-block"${data}><pre class="mermaid-source">${escapeHtml(code)}</pre></div>\n`;
    }
    if (name === "math") return mathPlaceholder(code.trim(), true, line ?? undefined) + "\n";

    const hljs = root.hljs;
    let body;
    let known = false;
    if (hljs && name && code.length <= HIGHLIGHT_LIMIT && hljs.getLanguage(name)) {
      body = hljs.highlight(code, { language: name, ignoreIllegals: true }).value;
      known = true;
    } else {
      body = escapeHtml(code);
    }
    const label = lang ? `<span class="code-lang">${escapeHtml(lang)}</span>` : "";
    return `<div class="code-block"${data}>${label}<button type="button" class="copy">Copy</button>` +
      `<pre><code${known ? ' class="hljs"' : ""}>${body}</code></pre></div>\n`;
  }

  function codePlugin(md) {
    md.renderer.rules.fence = (tokens, i) => {
      const t = tokens[i];
      const lang = md.utils.unescapeAll(t.info || "").trim().split(/[\s{]+/).filter(Boolean)[0] ||
        (/^\{([A-Za-z0-9_+-]+)/.exec((t.info || "").trim()) || [])[1] || ""; // R Markdown: ```{r setup}
      return codeBlock(t.content.replace(/\n$/, ""), lang, t.attrGet("data-line"));
    };
    md.renderer.rules.code_block = (tokens, i) =>
      codeBlock(tokens[i].content.replace(/\n$/, ""), "", tokens[i].attrGet("data-line"));
  }

  // ---- Entry point --------------------------------------------------------

  function build(options) {
    const md = root.markdownit({
      html: true,
      linkify: true,
      breaks: !!options.hardBreaks,
      typographer: !!options.smartQuotes,
    });
    // Curly quotes only: never turn (c) into ©, which breaks "(a) (b) (c)" lists.
    md.disable("replacements", true);
    // Don't guess that "notes.md" is a web address.
    md.linkify.set({ fuzzyLink: false, fuzzyEmail: false });
    if (root.markdownitFootnote) md.use(root.markdownitFootnote);
    md.use(mathPlugin).use(alertsPlugin).use(taskListPlugin).use(sourceLinesPlugin).use(codePlugin);
    // Let local paths and data images through; the host decides what each link may do.
    md.validateLink = (url) => !/^\s*(javascript|vbscript):/i.test(url) && (!/^\s*data:/i.test(url) || /^\s*data:image\//i.test(url));
    return md;
  }

  function render(source, options) {
    options = options || {};
    let text = String(source).replace(/^﻿/, "").replace(/\r\n?/g, "\n");
    if (options.kind === "mermaid") {
      return { html: codeBlock(text.replace(/\n$/, ""), "mermaid", 0) };
    }
    const front = splitFrontMatter(text);
    const env = { lineOffset: front.offset };
    return { html: metaTable(front.meta) + build(options).render(front.body, env) };
  }

  // Flips one task checkbox in the source. Returns null if that line is not a task.
  function toggleTask(source, line, checked) {
    const parts = String(source).split(/(\r\n|\r|\n)/);
    const at = line * 2;
    if (line < 0 || at >= parts.length) return null;
    const m = /^((?:[ \t]*>)*[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+\[)([ xX])(\].*)$/.exec(parts[at]);
    if (!m) return null;
    parts[at] = m[1] + (checked ? "x" : " ") + m[3];
    return parts.join("");
  }

  root.MD = { render, slugify, escapeHtml, toggleTask };
})(typeof window !== "undefined" ? window : globalThis);
