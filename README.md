# Space Markdown

Press Space on a Markdown file in Finder and read it properly. Open it to search, edit or export.

**[Download for Mac](https://spacemarkdown.pedrumshokouhi.com/SpaceMarkdown.dmg)** · free · macOS 14 or later. Also under [Releases](https://github.com/pedrumshokouhi/space-markdown/releases/latest).

1. Drag the app into Applications and open it.
2. **The app is not notarised by Apple**, so macOS will say it cannot check it. Click **Done**, open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
3. Select any `.md` file in Finder and press Space.

If Space still shows plain text, run this and open the app again:

```sh
xattr -dr com.apple.quarantine "/Applications/Space Markdown.app"
```

That command removes macOS's download warning flag from this one app. Only do it if you are happy to trust the download; the source is here to read and build yourself.

No account, no analytics, no update pings. Previews make no network requests unless you switch on remote images.

<p>
  <img src="docs/preview-light.png" alt="A Markdown document previewed in light mode: headings, images, tasks, a table, code, math and a diagram" width="49%">
  <img src="docs/preview-dark.png" alt="The same document in dark mode with the outline open" width="49%">
</p>

## What it does

**In Quick Look**

- GitHub-style Markdown: tables, task lists, alerts, footnotes, front matter
- Math (KaTeX), diagrams (Mermaid), code highlighting with a Copy button
- Images stored next to the document
- Outline and raw-text views, adjustable text size, light and dark

**In the app**

- Edit beside a live preview. Saving is explicit (⌘S), and keeps the file's encoding and line endings
- Tick a task in the preview and the source updates
- Follows changes made by other programs
- Find (⌘F), PDF export, self-contained HTML export, print

**Defaults that keep your text as written**

- Single line breaks flow into one paragraph (there is a setting to keep them)
- `(c)` stays `(c)`, never ©
- `$5 and $10` is money, not math

File types: `.md` `.markdown` `.mdown` `.mdwn` `.mkd` `.mkdn` `.mkdown` `.mdx` `.rmd` `.qmd` `.mdoc` `.mdc` `.livemd` `.mmd` `.mermaid`

## Build from source

Needs macOS 14 or later and Xcode. There is no package manager step: the rendering libraries are in the repository.

```sh
scripts/build.sh install
open "/Applications/Space Markdown.app"
```

To build it yourself, set your own Apple Developer team in `scripts/gen_project.py` (`TEAM`) and `Shared/Preferences.swift` (`suite`), then run `python3 scripts/gen_project.py`. `scripts/release.sh` makes the `.dmg`.

If Space still shows plain text, open the app once, then run `qlmanage -r`.

## How it is built

| Folder | What is in it |
|---|---|
| `App/` | The viewer and editor (AppKit, with SwiftUI settings) |
| `Preview/` | The Quick Look extension |
| `Shared/` | The web view both use, and the handler that feeds it |
| `Web/` | The renderer: Markdown to HTML, then math, diagrams and outline |

Document HTML is sanitised, the page's content security policy blocks scripts from the document and all network loads, and only image files can be read from disk. The sandboxed preview has read access to your home folder and other volumes so that it can show a document's images.

## Tests

```sh
swift Tests/run.swift
```

Debug builds also take `--selftest <folder>`, which drives a real document window off screen.

## Not here yet

Typst, Vega and Graphviz diagrams, translations, automatic updates, search inside the Quick Look panel (open the file for ⌘F).

## Credits

The idea follows [FluxMarkdown](https://github.com/xykong/flux-markdown) by xykong. This is a separate implementation and shares none of its code.

Bundled libraries, with their licences in `Web/vendor/`: markdown-it and markdown-it-footnote (MIT), highlight.js (BSD-3-Clause), KaTeX (MIT), Mermaid (MIT), DOMPurify (Apache-2.0 or MPL-2.0).

MIT licensed.
