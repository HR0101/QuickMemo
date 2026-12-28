#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
fi

DIST_DIR="$ROOT_DIR/dist"
STAGE_NAME="QuickMemo-v${VERSION}-macos-universal"
STAGE_DIR="$DIST_DIR/$STAGE_NAME"
ZIP_PATH="$DIST_DIR/${STAGE_NAME}.zip"
SHA_PATH="${ZIP_PATH}.sha256"

ARCHS=universal "$ROOT_DIR/scripts/build.sh"

rm -rf "$STAGE_DIR" "$ZIP_PATH" "$SHA_PATH"
mkdir -p "$STAGE_DIR/bin"

cp -R "$ROOT_DIR/build/QuickMemo.app" "$STAGE_DIR/QuickMemo.app"
cp "$ROOT_DIR/bin/quick-memo" "$STAGE_DIR/bin/quick-memo"
cp "$ROOT_DIR/scripts/install.sh" "$STAGE_DIR/install.sh"
cp "$ROOT_DIR/LICENSE" "$STAGE_DIR/LICENSE"
cp "$ROOT_DIR/README.md" "$STAGE_DIR/README.md"
if [[ -f "$ROOT_DIR/README.ja.md" ]]; then
  cp "$ROOT_DIR/README.ja.md" "$STAGE_DIR/README.ja.md"
fi
# README から開く説明も同梱する（画像と設計メモは含めない）．
mkdir -p "$STAGE_DIR/docs"
cp "$ROOT_DIR"/docs/*.md "$STAGE_DIR/docs/"
chmod +x "$STAGE_DIR/install.sh" "$STAGE_DIR/bin/quick-memo"

ditto -c -k --sequesterRsrc --keepParent "$STAGE_DIR" "$ZIP_PATH"
(cd "$DIST_DIR" && shasum -a 256 "$(basename "$ZIP_PATH")" > "$(basename "$SHA_PATH")")

"$ROOT_DIR/scripts/generate-cask.sh" "$VERSION" "$ZIP_PATH" "$DIST_DIR/quickmemo.rb"

echo "Packaged release archive:"
echo "  ZIP:    $ZIP_PATH"
echo "  SHA256: $SHA_PATH"
echo "  Cask:   $DIST_DIR/quickmemo.rb"
