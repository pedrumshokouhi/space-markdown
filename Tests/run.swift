// Checks the Markdown renderer in JavaScriptCore, with no browser needed.
// Usage: swift Tests/run.swift
import Foundation
import JavaScriptCore

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let context = JSContext()!
context.exceptionHandler = { _, error in print("JS exception: \(error!)"); exit(1) }
context.evaluateScript("var window = this, self = this;")
for file in ["vendor/markdown-it.min.js", "vendor/markdown-it-footnote.min.js", "vendor/highlight.min.js", "render.js"] {
    context.evaluateScript(try String(contentsOf: root.appendingPathComponent("Web/\(file)"), encoding: .utf8))
}

var failures = 0
var count = 0

func render(_ source: String, _ options: [String: Any] = [:]) -> String {
    context.objectForKeyedSubscript("MD").invokeMethod("render", withArguments: [source, options])
        .objectForKeyedSubscript("html").toString()
}

func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    count += 1
    if !ok {
        failures += 1
        print("FAIL \(name)\n  \(detail)")
    }
}

func has(_ name: String, _ source: String, _ expected: String, _ options: [String: Any] = [:]) {
    let html = render(source, options)
    check(name, html.contains(expected), "wanted \(expected)\n  got \(html)")
}

func lacks(_ name: String, _ source: String, _ unwanted: String, _ options: [String: Any] = [:]) {
    let html = render(source, options)
    check(name, !html.contains(unwanted), "unwanted \(unwanted)\n  got \(html)")
}

// Typography
has("(c) stays (c)", "(a) (b) (c) (r) (tm)", "(a) (b) (c) (r) (tm)")
has("(c) stays with curly quotes on", "(c) \"hi\"", "(c) “hi”", ["smartQuotes": true])
lacks("soft breaks reflow", "one\ntwo", "<br>")
has("hard breaks option", "one\ntwo", "<br>", ["hardBreaks": true])
lacks("file names are not links", "see notes.md and setup.sh", "<a ")
has("real URLs are links", "see https://example.com/x", "<a href=\"https://example.com/x\"")

// Math
has("inline dollar math", "area $\\pi r^2$ here", "<span class=\"math\" data-display=\"0\">\\pi r^2</span>")
has("inline paren math", "space \\(A\\) is", "<span class=\"math\" data-display=\"0\">A</span> is")
has("block math", "$$\nx = 1\n$$", "class=\"math math-display\"")
has("bracket block math", "\\[\nx = 1\n\\]", "class=\"math math-display\"")
has("one-line block math", "$$E=mc^2$$", "math-display")
has("math fence", "```math\na+b\n```", "math-display")
lacks("money is not math", "it costs $5 and $10 today", "class=\"math")
lacks("money range is not math", "between $5-$10", "class=\"math")
lacks("code keeps dollars", "`$x$`", "class=\"math")
has("escaped dollar", "\\$x\\$", "$x$")
has("underscores survive math", "$a_1 + b_2$", "a_1 + b_2")
has("math is escaped", "$a<b$", "a&lt;b")

// GitHub extras
has("task unchecked", "- [ ] todo", "data-task-line=\"0\" disabled> todo")
has("task checked", "- [x] done", "data-task-line=\"0\" checked")
has("task line after front matter", "---\ntitle: x\n---\n\n- [ ] a", "data-task-line=\"4\"")
has("nested task", "- one\n  - [ ] two", "data-task-line=\"1\"")
lacks("brackets in text are not tasks", "hello [x] world", "checkbox")
has("alert", "> [!WARNING]\n> careful", "alert alert-warning")
has("alert title", "> [!NOTE]\n> hi", "<p class=\"alert-title\">Note</p>")
lacks("alert marker removed", "> [!TIP]\n> hi", "[!TIP]")
has("plain quote", "> hi", "<blockquote")
has("table", "|a|b|\n|-|-|\n|1|2|", "<table")
has("strikethrough", "~~no~~", "<s>no</s>")
has("footnote", "hi[^1]\n\n[^1]: note", "class=\"footnotes\"")

// Code
has("highlighting", "```swift\nlet x = 1\n```", "hljs-keyword")
has("copy button", "```\nx\n```", "class=\"copy\"")
has("code is escaped", "```\n<script>\n```", "&lt;script&gt;")
has("unknown language", "```nope\n<a>\n```", "&lt;a&gt;")
has("r markdown chunk", "```{r setup}\nx <- 1\n```", "class=\"code-lang\">r<")
has("mermaid fence", "```mermaid\ngraph TD; A-->B\n```", "class=\"mermaid-block\"")
has("mermaid file", "graph TD\n A-->B", "class=\"mermaid-block\"", ["kind": "mermaid"])

// Front matter
has("front matter table", "---\ntitle: \"Hello\"\ntags: [a, b]\n---\nbody", "<th>title</th><td>Hello</td>")
has("front matter tags", "---\ntags:\n  - one\n  - two\n---\n", "<span class=\"tag\">one</span> <span class=\"tag\">two</span>")
has("front matter escaped", "---\nt: <img src=x>\n---\n", "&lt;img")
lacks("leading rule is not front matter", "---\n\nhello\n\n---\n", "frontmatter")

// Safety and line numbers
lacks("javascript links", "[x](javascript:alert(1))", "href=\"javascript")
lacks("data html links", "[x](data:text/html,hi)", "href=\"data:text")
has("data images", "![x](data:image/png;base64,AA==)", "<img src=\"data:image/png")
has("crlf", "# a\r\n\r\ntext\r\n", "<h1 data-line=\"0\">a</h1>")
has("source lines", "# a\n\ntext", "<p data-line=\"2\">")

// Helpers
func toggle(_ source: String, _ line: Int, _ checked: Bool) -> JSValue {
    context.objectForKeyedSubscript("MD").invokeMethod("toggleTask", withArguments: [source, line, checked])
}
check("toggle on", toggle("a\n- [ ] b\n- [ ] c", 1, true).toString() == "a\n- [x] b\n- [ ] c")
check("toggle off keeps crlf", toggle("1. [X] b\r\nz", 0, false).toString() == "1. [ ] b\r\nz")
check("toggle in quote", toggle("> - [ ] q", 0, true).toString() == "> - [x] q")
check("toggle wrong line", toggle("plain", 0, true).isNull)

context.evaluateScript("var used = new Set()")
func slug(_ s: String) -> String {
    context.objectForKeyedSubscript("MD").invokeMethod("slugify", withArguments: [s, context.objectForKeyedSubscript("used")!]).toString()
}
check("slug", slug("Hello, World!") == "hello-world")
check("slug repeat", slug("Hello World") == "hello-world-1")
check("slug unicode", slug("安装 指南") == "安装-指南")

print(failures == 0 ? "all \(count) checks passed" : "\(failures) of \(count) checks failed")
exit(failures == 0 ? 0 : 1)
