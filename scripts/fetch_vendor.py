#!/usr/bin/env python3
"""Fetches the pinned rendering libraries into Web/vendor and checks each against jsDelivr's SHA-256."""
import base64, hashlib, json, os, urllib.request

VENDOR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Web", "vendor")
PACKAGES = {
    "markdown-it@14.1.0": ["/dist/markdown-it.min.js", "/LICENSE"],
    "markdown-it-footnote@4.0.0": ["/dist/markdown-it-footnote.min.js", "/LICENSE"],
    "dompurify@3.2.6": ["/dist/purify.min.js", "/LICENSE"],
    "@highlightjs/cdn-assets@11.11.1": ["/highlight.min.js", "/LICENSE"],
    "katex@0.16.22": ["/dist/katex.min.js", "/dist/katex.min.css", "/LICENSE", "/dist/fonts/*.woff2"],
    "mermaid@11.12.0": ["/dist/mermaid.min.js", "/LICENSE"],
}

def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "vendor-fetch"})) as r:
        return r.read()

for package, wanted in PACKAGES.items():
    listing = json.loads(get(f"https://data.jsdelivr.com/v1/packages/npm/{package}?structure=flat"))["files"]
    for entry in listing:
        name = entry["name"]
        is_font = "/dist/fonts/*.woff2" in wanted and name.startswith("/dist/fonts/") and name.endswith(".woff2")
        if name not in wanted and not is_font:
            continue
        data = get(f"https://cdn.jsdelivr.net/npm/{package}{name}")
        if base64.b64encode(hashlib.sha256(data).digest()).decode() != entry["hash"]:
            raise SystemExit(f"hash mismatch: {package}{name}")
        base = os.path.basename(name)
        if base == "LICENSE":
            base = "LICENSE-" + package.rsplit("@", 1)[0].split("/")[-1].replace("cdn-assets", "highlight")
        out = os.path.join(VENDOR, "fonts" if is_font else "", base)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with open(out, "wb") as f:
            f.write(data)
        print(f"{len(data):>9}  {os.path.relpath(out, VENDOR)}")
