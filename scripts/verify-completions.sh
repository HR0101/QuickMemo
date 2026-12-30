#!/usr/bin/env bash
# 補完スクリプトを，導入されているシェルで読み込み，候補が出ることを確かめる．
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $(basename "$0") <quick-memo>" >&2
  exit 2
fi
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
cp "$1" "$WORK_DIR/quick-memo"
export PATH="$WORK_DIR:$PATH" QUICK_MEMO_DATA_DIR="$WORK_DIR/data"

# 名前に含まれる記号が，補完するだけで実行されないことも確かめる．
mkdir -p "$WORK_DIR/data/Templates"
for name in 'review code' 'x$(touch INJECTED)'; do echo text > "$WORK_DIR/data/Templates/$name.md"; done
cd "$WORK_DIR"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

expect() {
  grep -Fq -- "$2" <<< "$3" || fail "$1: expected '$2' in: $3"
}

check_bash() {
  local result
  result="$(/bin/bash --norc -c '
    eval "$(quick-memo --completions bash)"
    try() { COMP_WORDS=("$@"); COMP_CWORD=$(($# - 1)); _quick_memo; echo "[$*] ${COMPREPLY[*]}"; }
    try memo --tem; try m --color b; try quick-memo --template ""; try m --export --al; try m do; try m con; try m text do; try m --name ""
  ')"
  expect "bash options" "[memo --tem] --template --templates" "$result"
  expect "bash values" "[m --color b] blue" "$result"
  expect "bash templates" 'review\ code' "$result"
  expect "bash after an optional value" "[m --export --al] --all --allow-save" "$result"
  expect "bash doctor" "[m do] doctor" "$result"
  expect "bash config" "[m con] config" "$result"
  grep -Fxq "[m text do] " <<< "$result" || fail "bash completes memo text: $result"
}

# zsh の補完は，対話中のシェルで Tab を押したときだけ動く．
check_zsh() {
  cat > zshrc-test <<'ZSH'
PS1='' LISTMAX=0
autoload -Uz compinit && compinit -D -u
eval "$(quick-memo --completions zsh)"
show-line() { print -r -- "[$BUFFER]"; BUFFER=''; }
zle -N show-line
bindkey '^B' show-line
print READY
ZSH
  cat > drive.zsh <<'ZSH'
zmodload zsh/zpty
wait-for() { local chunk; repeat 100; do zpty -r -t shell chunk && output+=$chunk; [[ $output == *$1* ]] && return; sleep 0.05; done; return 1 }
output=''
zpty -b shell zsh -f -i
zpty -w shell 'source ./zshrc-test'
wait-for $'READY\r' || { print -r -- $output; exit 1 }
for line in 'memo --undel' 'm --color pur' 'quick-memo --template rev' 'm do' 'm --page 2 --re'; do
  zpty -w -n shell "$line"$'\t\x02'
  wait-for "[${line[1,6]}" || break
  sleep 0.2
  output+=$'\n'
done
print -r -- "$output"
zpty -d shell
ZSH
  local result
  result="$(zsh -f drive.zsh)"
  expect "zsh options" "[memo --undelete ]" "$result"
  expect "zsh values" "[m --color purple ]" "$result"
  expect "zsh templates" '[quick-memo --template review\ code ]' "$result"
  expect "zsh doctor" "[m doctor ]" "$result"
}

check_fish() {
  local result
  result="$(fish --no-config -c '
    quick-memo --completions fish | source
    for line in "memo --tem" "m --color b" "quick-memo --template " "m do" "m text do"
      echo "[$line]" (complete -C "$line" | string replace -a \t " ")
    end
  ')"
  expect "fish options" "--templates" "$result"
  expect "fish values" "[m --color b] blue" "$result"
  expect "fish templates" "review code" "$result"
  expect "fish doctor" "[m do] doctor" "$result"
  grep -Eq '^\[m text do\] *$' <<< "$result" || fail "fish completes memo text: $result"
}

for shell in bash zsh fish; do
  if command -v "$shell" >/dev/null; then
    "check_$shell"
    echo "ok: $shell"
  else
    echo "skipped: $shell is not installed"
  fi
done
[[ ! -e INJECTED ]] || fail "a template name was run as a command"
