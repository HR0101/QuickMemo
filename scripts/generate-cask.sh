#!/usr/bin/env bash
# Homebrew Cask（quickmemo.rb）を生成する．
# 生成したファイルは HR0101/homebrew-tap の Casks/quickmemo.rb に置く．
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: $(basename "$0") <version> <release-zip> <output.rb>" >&2
  exit 2
fi

VERSION="$1"
ZIP_PATH="$2"
OUTPUT_PATH="$3"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: invalid version '$VERSION' (expected X.Y.Z)" >&2
  exit 2
fi
if [[ ! -f "$ZIP_PATH" ]]; then
  echo "Error: release archive not found: $ZIP_PATH" >&2
  exit 1
fi

SHA256="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
# CI とローカル検証では，公開前のアーカイブを file:// で指定する．
DEFAULT_URL='https://github.com/HR0101/QuickMemo/releases/download/v#{version}/QuickMemo-v#{version}-macos-universal.zip'
URL="${QUICKMEMO_CASK_URL:-$DEFAULT_URL}"

# 公証を受けた版では，macOS にブロックされないため，許可の手順を載せない．
APPROVAL_NOTE='    QuickMemo is ad-hoc signed and not notarized by Apple, so macOS blocks it
    until you allow it. After checking that you trust this release, run:
      xattr -dr com.apple.quarantine "#{appdir}/QuickMemo.app" "#{staged_path}"
    This is needed again after every upgrade.

'
if [[ -n "${QUICKMEMO_NOTARIZED:-}" ]]; then APPROVAL_NOTE=""; fi

cat > "$OUTPUT_PATH" <<RUBY
cask "quickmemo" do
  version "$VERSION"
  sha256 "$SHA256"

  url "$URL"
  name "QuickMemo"
  desc "Per-tab floating scratchpad for AI CLI workflows"
  homepage "https://github.com/HR0101/QuickMemo"

  depends_on macos: :ventura

  app "QuickMemo-v#{version}-macos-universal/QuickMemo.app"
  binary "QuickMemo-v#{version}-macos-universal/bin/quick-memo"
  binary "QuickMemo-v#{version}-macos-universal/bin/quick-memo", target: "memo"
  binary "QuickMemo-v#{version}-macos-universal/bin/quick-memo", target: "m"
  bash_completion "QuickMemo-v#{version}-macos-universal/completions/quick-memo.bash"
  fish_completion "QuickMemo-v#{version}-macos-universal/completions/quick-memo.fish"
  fish_completion "QuickMemo-v#{version}-macos-universal/completions/quick-memo.fish", target: "memo"
  fish_completion "QuickMemo-v#{version}-macos-universal/completions/quick-memo.fish", target: "m"
  zsh_completion "QuickMemo-v#{version}-macos-universal/completions/_quick-memo"

  uninstall quit: "io.github.hr0101.quickmemo"

  zap trash: [
    "~/Library/Application Support/QuickMemo",
    "~/Library/Preferences/io.github.hr0101.quickmemo.plist",
  ]

  caveats <<~EOS
${APPROVAL_NOTE}    Upgrading or uninstalling quits QuickMemo. Unless you turned on saving,
    this discards all memos, so export anything you need first (memo --export).
  EOS
end
RUBY

echo "Generated cask: $OUTPUT_PATH"
