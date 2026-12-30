#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/../Sources/Shared/IPCProtocol.swift" ]]; then
  ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
  IS_REPO=1
else
  ROOT_DIR="$SCRIPT_DIR"
  IS_REPO=0
fi

INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
APP_DIR="${APP_DIR:-$HOME/Applications}"
CREATE_SHORT_ALIAS=1
COPY_TO_APPLICATIONS=0
RELEASE=""
RELEASES_URL="https://github.com/HR0101/QuickMemo/releases"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-dir)
      INSTALL_DIR="$2"
      shift 2
      ;;
    --app-dir)
      APP_DIR="$2"
      COPY_TO_APPLICATIONS=1
      shift 2
      ;;
    --release)
      RELEASE="${2:?--release needs a version such as v1.2.3, or latest}"
      shift 2
      ;;
    --copy-app)
      COPY_TO_APPLICATIONS=1
      shift
      ;;
    --no-short-alias)
      CREATE_SHORT_ALIAS=0
      shift
      ;;
    -h|--help)
      cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --release <version>   Download a release (such as v1.2.3, or latest) from GitHub, check its SHA-256, and install it
  --install-dir <dir>   CLI install directory (default: ~/.local/bin)
  --app-dir <dir>       Copy QuickMemo.app to <dir> (default: ~/Applications for release archives)
  --copy-app            Also copy QuickMemo.app & CLI binary instead of symlinking repo build
  --no-short-alias      Do not create the single-letter 'm' alias (installs quick-memo & memo only)
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

download() {
  curl --fail --location --silent --show-error --proto '=https' --tlsv1.2 --output "$2" "$1"
}

# 配布ファイルを取得して確かめ，展開したフォルダを ROOT_DIR にする．
fetch_release() {
  local version="$RELEASE" archive expected actual
  if [[ "$version" == latest ]]; then
    # 最新版のページは，その版のページに転送される．
    version="$(curl --fail --location --silent --show-error --head --proto '=https' --tlsv1.2 \
      --output /dev/null --write-out '%{url_effective}' "$RELEASES_URL/latest")"
    version="${version##*/}"
  fi
  if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Error: '$version' is not a release version such as v1.2.3." >&2
    exit 1
  fi
  WORK_DIR="$(mktemp -d)"
  trap 'rm -rf "$WORK_DIR"' EXIT
  archive="QuickMemo-$version-macos-universal.zip"
  echo "Downloading $archive"
  download "$RELEASES_URL/download/$version/$archive" "$WORK_DIR/$archive"
  download "$RELEASES_URL/download/$version/$archive.sha256" "$WORK_DIR/$archive.sha256"

  expected="$(awk 'NR == 1 { print $1 }' "$WORK_DIR/$archive.sha256")"
  actual="$(shasum -a 256 "$WORK_DIR/$archive" | awk '{ print $1 }')"
  if [[ ! "$expected" =~ ^[0-9a-f]{64}$ || "$expected" != "$actual" ]]; then
    echo "Error: the SHA-256 of $archive does not match. Nothing was installed." >&2
    exit 1
  fi
  echo "SHA-256 matches: $actual"

  mkdir "$WORK_DIR/release"
  ditto -x -k "$WORK_DIR/$archive" "$WORK_DIR/release"
  ROOT_DIR="$WORK_DIR/release/${archive%.zip}"
  IS_REPO=0
  # ブラウザで取得したときと同じように，macOS の確認を受ける．許可は利用者に任せる．
  xattr -rw com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");QuickMemo;" \
    "$ROOT_DIR/QuickMemo.app" "$ROOT_DIR/bin/quick-memo"
}

if [[ -n "$RELEASE" ]]; then
  fetch_release
elif [[ "$IS_REPO" -eq 0 && ! -d "$ROOT_DIR/QuickMemo.app" ]]; then
  echo "Error: QuickMemo.app is not next to this script. To download it, add: --release latest" >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR"

if [[ "$IS_REPO" -eq 1 ]]; then
  SOURCE_BIN="$ROOT_DIR/bin/quick-memo"
  SOURCE_APP="$ROOT_DIR/build/QuickMemo.app"
  if [[ ! -x "$SOURCE_BIN" || ! -d "$SOURCE_APP" ]]; then
    "$ROOT_DIR/scripts/build.sh"
  fi
else
  SOURCE_BIN="$ROOT_DIR/bin/quick-memo"
  SOURCE_APP="$ROOT_DIR/QuickMemo.app"
  COPY_TO_APPLICATIONS=1
fi

# 途中で止まっても，今のアプリがなくならないように，コピーを終えてから入れ替える．
replace_app() {
  local current="$APP_DIR/QuickMemo.app"
  local staged="$APP_DIR/.QuickMemo.app.new"
  local previous="$APP_DIR/.QuickMemo.app.old"
  rm -rf "$staged"
  cp -R "$SOURCE_APP" "$staged"
  rm -rf "$previous"
  if [[ -e "$current" ]]; then
    mv "$current" "$previous"
  fi
  if ! mv "$staged" "$current"; then
    if [[ -e "$previous" ]]; then
      mv "$previous" "$current"
    fi
    echo "Error: could not replace $current. The previous app was kept." >&2
    exit 1
  fi
  rm -rf "$previous"
}

if [[ "$COPY_TO_APPLICATIONS" -eq 1 ]]; then
  mkdir -p "$APP_DIR"
  replace_app
  cp "$SOURCE_BIN" "$INSTALL_DIR/.quick-memo.new"
  chmod +x "$INSTALL_DIR/.quick-memo.new"
  mv -f "$INSTALL_DIR/.quick-memo.new" "$INSTALL_DIR/quick-memo"
  TARGET_BIN="$INSTALL_DIR/quick-memo"
  echo "Installed App: $APP_DIR/QuickMemo.app"
  echo "Installed CLI: $INSTALL_DIR/quick-memo"
else
  TARGET_BIN="$SOURCE_BIN"
  ln -sfn "$TARGET_BIN" "$INSTALL_DIR/quick-memo"
  echo "Linked: $INSTALL_DIR/quick-memo -> $TARGET_BIN"
fi

link_alias() {
  local name="$1"
  local dest="$INSTALL_DIR/$name"
  if [[ -L "$dest" ]]; then
    local existing
    existing="$(readlink "$dest" || true)"
    if [[ "$existing" == "$TARGET_BIN" ]]; then
      echo "Already linked: $dest -> $TARGET_BIN"
      return 0
    fi
  fi
  if [[ -e "$dest" && ! -L "$dest" ]]; then
    echo "Skipping $dest (existing non-symlink file preserved)" >&2
    return 0
  fi
  ln -sfn "$TARGET_BIN" "$dest"
  echo "Linked: $dest -> $TARGET_BIN"
}

link_alias "memo"
if [[ "$CREATE_SHORT_ALIAS" -eq 1 ]]; then
  link_alias "m"
fi

# 2 か所に入れると，PATH の順番によって古い版が動くことがある．
for other in /opt/homebrew/bin/quick-memo /usr/local/bin/quick-memo; do
  if [[ -e "$other" && "$(dirname "$other")" != "$INSTALL_DIR" ]]; then
    echo ""
    echo "Warning: another quick-memo is installed at $other."
    echo "Remove one of them (for Homebrew: brew uninstall --cask quickmemo)."
  fi
done

if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
  echo ""
  echo "Note: $INSTALL_DIR is not currently in your PATH."
  echo "Add this line to ~/.zshrc:"
  echo "  export PATH=\"$INSTALL_DIR:\$PATH\""
fi

if [[ -n "$RELEASE" ]]; then
  echo ""
  echo "macOS may block QuickMemo the first time. If you trust this release, allow it with:"
  echo "  xattr -dr com.apple.quarantine \"$APP_DIR/QuickMemo.app\" \"$INSTALL_DIR/quick-memo\""
fi

echo ""
echo "Installation complete. Try running in your terminal or AI CLI:"
echo "  !memo"
if [[ "$CREATE_SHORT_ALIAS" -eq 1 ]]; then
  echo "  !m"
fi
echo "  !memo check API response types"
