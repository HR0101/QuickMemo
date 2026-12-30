#!/usr/bin/env bash
# リリース用のアーカイブを作る．次の 2 つを指定すると，署名と公証も行う．
#   CODESIGN_IDENTITY  Developer ID Application 証明書の名前
#   NOTARY_PROFILE     xcrun notarytool store-credentials で保存した認証情報の名前
set -euo pipefail

NOTARY_PROFILE="${NOTARY_PROFILE:-}"
if [[ -n "$NOTARY_PROFILE" && -z "${CODESIGN_IDENTITY:-}" ]]; then
  echo "Error: NOTARY_PROFILE needs CODESIGN_IDENTITY (a Developer ID Application certificate)" >&2
  exit 2
fi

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
cp "$ROOT_DIR/scripts/install.sh" "$ROOT_DIR/scripts/uninstall.sh" "$STAGE_DIR/"
mkdir -p "$STAGE_DIR/completions"
"$ROOT_DIR/bin/quick-memo" --completions zsh > "$STAGE_DIR/completions/_quick-memo"
"$ROOT_DIR/bin/quick-memo" --completions bash > "$STAGE_DIR/completions/quick-memo.bash"
"$ROOT_DIR/bin/quick-memo" --completions fish > "$STAGE_DIR/completions/quick-memo.fish"
cp "$ROOT_DIR/LICENSE" "$STAGE_DIR/LICENSE"
cp "$ROOT_DIR/README.md" "$STAGE_DIR/README.md"
if [[ -f "$ROOT_DIR/README.ja.md" ]]; then
  cp "$ROOT_DIR/README.ja.md" "$STAGE_DIR/README.ja.md"
fi
# README から開く説明も同梱する（画像と設計メモは含めない）．
mkdir -p "$STAGE_DIR/docs"
cp "$ROOT_DIR"/docs/*.md "$STAGE_DIR/docs/"
chmod +x "$STAGE_DIR/install.sh" "$STAGE_DIR/uninstall.sh" "$STAGE_DIR/bin/quick-memo"

make_zip() {
  rm -f "$ZIP_PATH"
  ditto -c -k --sequesterRsrc --keepParent "$STAGE_DIR" "$ZIP_PATH"
}
make_zip

if [[ -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  # 公証されていなければ，ここで失敗する．
  xcrun stapler staple "$STAGE_DIR/QuickMemo.app"
  spctl --assess --type execute --verbose=2 "$STAGE_DIR/QuickMemo.app"
  make_zip
fi
(cd "$DIST_DIR" && shasum -a 256 "$(basename "$ZIP_PATH")" > "$(basename "$SHA_PATH")")

QUICKMEMO_NOTARIZED="${NOTARY_PROFILE:+1}" "$ROOT_DIR/scripts/generate-cask.sh" "$VERSION" "$ZIP_PATH" "$DIST_DIR/quickmemo.rb"

echo "Packaged release archive:"
echo "  ZIP:    $ZIP_PATH"
echo "  SHA256: $SHA_PATH"
echo "  Cask:   $DIST_DIR/quickmemo.rb"
