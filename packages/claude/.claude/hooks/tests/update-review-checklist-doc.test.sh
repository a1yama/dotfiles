#!/bin/bash
# update-review-checklist スキルが挙げる言語と、code-review の言語別チェックリストの実ファイルが一致するかのテスト。
# `bash tests/update-review-checklist-doc.test.sh` で実行する。
# 言語の一覧は手で書いているので、チェックリストを足したときに取り残される。
# 一覧に無い言語は追加先として選ばれず、ファイルの無い言語を選ぶと追加先が存在しない。
set -u
SKILLS="$(cd "$(dirname "$0")/../../skills" && pwd)"
SKILL="$SKILLS/update-review-checklist/SKILL.md"
LANG_DIR="$SKILLS/code-review/languages"
pass=0; fail=0
ok() { if [ "$2" = "1" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; fi; }
eq() { if [ "$1" = "$2" ]; then echo 1; else echo 0; fi; }

# $1 の「**言語**:」の行が挙げる名前を、並べ替えて空白区切りで返す。
# 括弧の中は補足(その言語のファイルが受け持つ別名)なので、名前として数えない
doc_languages() {
  grep -m1 -F -- '**言語**:' "$1" 2>/dev/null \
    | sed -e 's/^.*\*\*言語\*\*://' -e 's/([^)]*)//g' -e 's/（[^）]*）//g' \
    | tr '/' '\n' | grep -oE '^ *[a-z][a-z0-9+-]*' | tr -d ' ' | sort | tr '\n' ' ' | sed 's/ $//'
}

# $1 の直下にある `<名前>.md` の名前を、並べ替えて空白区切りで返す
file_languages() {
  for fl_file in "$1"/*.md; do
    [ -f "$fl_file" ] || continue
    basename "$fl_file" .md
  done | sort | tr '\n' ' ' | sed 's/ $//'
}

ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/langs" "$ROOT/empty" "$ROOT/langs/sub"
: > "$ROOT/langs/go.md"; : > "$ROOT/langs/shell.md"; : > "$ROOT/langs/typescript.md"; : > "$ROOT/langs/notes.txt"
printf '前置き\n1. **言語**: typescript / go / shell のいずれか\n2. **カテゴリ**: a / b\n' > "$ROOT/plain.md"
printf '1. **言語**: go / typescript(JavaScript を含む) / shell（Bash も） のいずれか\n' > "$ROOT/paren.md"
printf '1. **言語**: go / typescript / javascript のいずれか\n' > "$ROOT/stale.md"
printf '言語は go と shell\n' > "$ROOT/prose.md"
: > "$ROOT/blank.md"

ok "一覧の行から名前を並べ替えて返す" "$(eq "$(doc_languages "$ROOT/plain.md")" "go shell typescript")"
ok "括弧の中の補足は名前に数えない" "$(eq "$(doc_languages "$ROOT/paren.md")" "go shell typescript")"
ok "ファイルの無い言語と欠けた言語は不一致になる" "$(eq "$(doc_languages "$ROOT/stale.md")" "go javascript typescript")"
ok "一覧の形でない言及は数えない" "$(eq "$(doc_languages "$ROOT/prose.md")" "")"
ok "空の文書では空" "$(eq "$(doc_languages "$ROOT/blank.md")" "")"
ok "文書が無ければ空" "$(eq "$(doc_languages "$ROOT/none.md")" "")"
ok "md だけを名前として返す" "$(eq "$(file_languages "$ROOT/langs")" "go shell typescript")"
ok "ファイルが無ければ空" "$(eq "$(file_languages "$ROOT/empty")" "")"

ok "スキルの文書がある" "$([ -s "$SKILL" ] && echo 1 || echo 0)"
real_files=$(file_languages "$LANG_DIR")
ok "チェックリストのファイルがある" "$([ -n "$real_files" ] && echo 1 || echo 0)"
real_doc=$(doc_languages "$SKILL")
ok "言語の一覧 [$real_doc] と実ファイル [$real_files] が一致する" "$(eq "$real_doc" "$real_files")"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = "0" ]
