#!/bin/bash
# =====================================================================
#  Kext-Droplet-macOS — Build_App.tool
#
#  Created by chris1111 on 03/12/26.
#
#  Builds the .app from the command line with xcodebuild (no need to
#  open the Xcode GUI). Works with Xcode 16 → 26.x.
#
#  Usage:
#      ./Build_App.tool
#
#  Result: Kext-Droplet-macOS.app next to this script (Finder opens it).
# =====================================================================

set -e
set -o pipefail

cd "$(cd "$(dirname "$0")" && pwd)"

PROJECT="Kext-Droplet.xcodeproj"
APP_NAME="Kext-Droplet-macOS"
DERIVED="build"

echo "==> Kext-Droplet-macOS — Release build (xcodebuild)"
echo "==> Project: $PROJECT"

if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "ERROR: xcodebuild not found."
    echo "Install Xcode 16 or newer, then run:"
    echo "    sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
    exit 1
fi

mkdir -p "$DERIVED"

# A leftover UNSIGNED kext-helper in the product (from an earlier failed
# build) makes the CodeSign step fail with "code object is not signed at
# all". Remove it so the "Compile kext-helper" phase — which compiles AND
# ad-hoc signs the helper — always reruns.
rm -f "$DERIVED/Build/Products/Release/$APP_NAME.app/Contents/MacOS/kext-helper"
rm -f "$DERIVED/Release/$APP_NAME.app/Contents/MacOS/kext-helper"

# Prefer the auto-generated scheme, fall back to -target mode.
if xcodebuild -project "$PROJECT" -list 2>/dev/null | grep -q "$APP_NAME"; then
    MODE="-scheme $APP_NAME -derivedDataPath $DERIVED"
    PRODUCT_DIR="$DERIVED/Build/Products/Release"
else
    MODE="-target $APP_NAME"
    PRODUCT_DIR="$DERIVED/Release"
fi

echo "==> Building (Release, deployment target 10.15, ad-hoc signing)..."
if ! xcodebuild -project "$PROJECT" $MODE -configuration Release \
        CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual ENABLE_HARDENED_RUNTIME=NO \
        build > "$DERIVED/build.log" 2>&1; then
    echo "ERROR: build failed — last 40 lines of $DERIVED/build.log:"
    echo "-------------------------------------------------------------"
    tail -n 40 "$DERIVED/build.log"
    exit 1
fi

APP_PATH=""
for CANDIDATE in "$PRODUCT_DIR/$APP_NAME.app" "$DERIVED/Build/Products/Release/$APP_NAME.app"; do
    if [ -d "$CANDIDATE" ]; then
        APP_PATH="$CANDIDATE"
        break
    fi
done

if [ -z "$APP_PATH" ]; then
    echo "ERROR: built app not found."
    echo "Looked in: $PRODUCT_DIR and $DERIVED/Build/Products/Release"
    exit 1
fi

if [ ! -x "$APP_PATH/Contents/MacOS/kext-helper" ]; then
    echo ""
    echo "WARNING: kext-helper was not embedded in the app —"
    echo "         installs will use the slower POSIX fallback script."
fi

rm -rf "./$APP_NAME.app"
ditto "$APP_PATH" "./$APP_NAME.app"

echo ""
echo "==> Build OK: $(pwd)/$APP_NAME.app"
echo "==> Full log: $DERIVED/build.log"
echo ""
echo "    Launch the app, then drop your third-party .kext bundles on it."
echo ""
open -R "./$APP_NAME.app"
