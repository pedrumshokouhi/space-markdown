---
title: Sample document
tags: [preview, test]
---

# Everything at once

A paragraph with **bold**, *italic*, ~~struck~~, `inline code`, a [web link](https://example.com)
and a [section link](#math). This second source line should flow on, and (a) (b) (c) stay as typed.

## Images

Relative, with a space in the name:

![app icon](images/app%20icon.png) <img src="images/small.png" alt="small">

Blocked remote: ![remote](https://example.com/x.png) — missing: ![gone](nope.png)

## Tasks and tables

- [x] Rendered
- [ ] Clickable in the app

| Feature | State |
|:--------|------:|
| Tables  | yes   |

> [!TIP]
> Alerts work.

> [!CAUTION]
> So do the serious ones.

## Code

```swift
struct Page { let title: String }  // a comment
let n = 42
```

## Math

Inline $e^{i\pi} + 1 = 0$ and \(a^2+b^2=c^2\) sit in the line. It costs $5 and $10.

$$
\int_0^\infty e^{-x^2}\,dx = \frac{\sqrt{\pi}}{2}
$$

## Diagram

```mermaid
flowchart LR
    A[Finder] -->|Space| B(Quick Look)
    B --> C{Markdown?}
    C -->|yes| D[Preview]
```

Footnote here.[^1]

[^1]: The footnote.

<details><summary>Raw HTML</summary>Kept.</details>

<script>window.pwned = true</script>
<img src="x" onerror="window.pwned = true">
<iframe src="https://example.com"></iframe>
<a href="#" onclick="window.pwned = true">click</a>
<img src="peek://file/etc/hosts">
