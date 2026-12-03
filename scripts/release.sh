#!/bin/sh
# Website and GitHub download: ~/SpaceMarkdownBuild/release/SpaceMarkdown.dmg.
# Signed with the Apple Development certificate and NOT notarised (Pedrum's choice, 2026-12-02), so
# macOS warns on first launch. The certificate keeps the team ID, which the App Group needs.
# Usage: scripts/release.sh
set -e
cd "$(dirname "$0")/.."
TITLE="Space Markdown"
out="$HOME/SpaceMarkdownBuild/release"
rm -rf "$out"
mkdir -p "$out/dmg"
python3 scripts/gen_project.py > /dev/null
xcodebuild -project SpaceMarkdown.xcodeproj -scheme SpaceMarkdown -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$out/derived" -archivePath "$out/SpaceMarkdown.xcarchive" OTHER_CODE_SIGN_FLAGS=--timestamp archive \
  > "$out/archive.log" 2>&1 || { grep "error:" "$out/archive.log" | head; exit 1; }
app="$out/dmg/$TITLE.app"
ditto "$out/SpaceMarkdown.xcarchive/Products/Applications/$TITLE.app" "$app"
codesign --verify --deep --strict "$app"
if codesign -d --entitlements - --xml "$app/Contents/PlugIns/SpaceMarkdownPreview.appex" 2>/dev/null | grep -q get-task-allow; then
  echo "debug entitlement present"; exit 1
fi
ln -s /Applications "$out/dmg/Applications"
cat > "$out/dmg/Read me first.txt" <<'TXT'
Space Markdown

1. Drag Space Markdown into Applications.
2. Open it. macOS will say it cannot check the app, because it is not notarised by Apple.
   Click Done, then open System Settings > Privacy & Security, scroll down and click Open Anyway.
3. In Finder, select a .md file and press Space.

If Space still shows plain text, run this in Terminal and open the app again:
xattr -dr com.apple.quarantine "/Applications/Space Markdown.app"
TXT
hdiutil create -volname "$TITLE" -srcfolder "$out/dmg" -format UDZO -ov "$out/SpaceMarkdown.dmg" > /dev/null
# Only the .dmg is the product; the copies would otherwise register as extra apps.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$app" 2>/dev/null || true
rm -rf "$out/dmg" "$out/derived"
ls -lh "$out/SpaceMarkdown.dmg"
