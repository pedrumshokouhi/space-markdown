#!/bin/sh
# Builds into ~/SpaceMarkdownBuild. "install" also copies a Release build to /Applications and registers it.
# Usage: scripts/build.sh [Debug|Release|install]
set -e
cd "$(dirname "$0")/.."
NAME=$(sed -n 's/^NAME = "\(.*\)"/\1/p' scripts/gen_project.py)
TITLE=$(sed -n 's/^TITLE = "\(.*\)"/\1/p' scripts/gen_project.py)
OUT="$HOME/${NAME}Build"
CONFIG="${1:-Debug}"
[ "$CONFIG" = install ] && CONFIG=Release
mkdir -p "$OUT"
xcodebuild -project "$NAME.xcodeproj" -scheme "$NAME" -configuration "$CONFIG" \
    -derivedDataPath "$OUT/derived" -allowProvisioningUpdates build > "$OUT/build.log" 2>&1 || {
    grep -E "error:|warning: .*sign" "$OUT/build.log" | head -40; exit 1; }
APP="$OUT/derived/Build/Products/$CONFIG/$TITLE.app"
echo "built $APP"
if [ "$1" = install ]; then
    # A running copy would keep serving the old build.
    pkill -x "$TITLE" || true
    pkill -x "${NAME}Preview" || true
    rm -rf "/Applications/$TITLE.app"
    ditto "$APP" "/Applications/$TITLE.app"
    LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    "$LSREGISTER" -u "$OUT"/derived/Build/Products/*/"$TITLE.app" 2>/dev/null || true
    "$LSREGISTER" -f -R "/Applications/$TITLE.app"
    qlmanage -r > /dev/null 2>&1
    echo "installed /Applications/$TITLE.app"
fi
