#!/bin/bash
# README の「専用 worktree をどの位置に合わせるか」の説明が、実行器の実装と合っているかのテスト。
# `bash tests/readme-loop-base-doc.test.sh` で実行する。
# 合わせる位置は設定の BASE で決まる。説明が既定値だけを固定の位置として書くと、
# 既定のブランチ名が違うリポジトリのループ(BASE を設定している)の動きと食い違う。
set -u
PKG="$(cd "$(dirname "$0")/../../.." && pwd)"
README="$PKG/README.md"
LOOP="$PKG/.local/bin/claude-loop"
pass=0; fail=0
ok() { if [ "$2" = "1" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; fi; }
eq() { if [ "$1" = "$2" ]; then echo 1; else echo 0; fi; }

# $1 のうち、worktree を合わせる位置を説明している行
sync_line() {
  grep -m1 -F -- 'worktree を毎回' "$1" 2>/dev/null
}

# 文字列 $1 が挙げる origin/<名前> を、並べ替えて空白区切りで返す
named_refs() {
  printf '%s\n' "$1" | grep -oE 'origin/[A-Za-z0-9._-]+' | sort -u | tr '\n' ' ' | sed 's/ $//'
}

# 文字列 $1 が設定の項目 BASE を挙げているか
# shellcheck disable=SC2016 # バッククォートは文書の書式そのもので、展開させない
names_base() {
  case "$1" in *'`BASE`'*) echo 1 ;; *) echo 0 ;; esac
}

# 実行器 $1 が BASE に入れている既定値
default_base() {
  grep -m1 -oE '^[[:space:]]*BASE="[^"]*"' "$1" 2>/dev/null | sed -E 's/^[[:space:]]*BASE="([^"]*)"$/\1/'
}

ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
# shellcheck disable=SC2016 # 同上
printf -- '- 前置き\n- 専用 worktree を毎回、設定の `BASE`(既定は `origin/main`)に合わせてから始める\n' > "$ROOT/good.md"
# shellcheck disable=SC2016 # 同上
printf -- '- 専用 worktree を毎回 `origin/main` に合わせてから始める\n' > "$ROOT/fixed.md"
printf -- '- worktree の説明は無い\n' > "$ROOT/none.md"
: > "$ROOT/blank.md"
printf '# BASE=origin/trunk の説明\nload() {\n  BASE="origin/trunk" LINKS=""\n}\n' > "$ROOT/loop"
printf 'load() {\n  LINKS=""\n}\n' > "$ROOT/loop-nobase"

ok "位置を説明している行を返す" "$(eq "$(named_refs "$(sync_line "$ROOT/good.md")")" "origin/main")"
ok "説明の行が無ければ空" "$(eq "$(sync_line "$ROOT/none.md")" "")"
ok "空の文書では空" "$(eq "$(sync_line "$ROOT/blank.md")" "")"
ok "文書が無ければ空" "$(eq "$(sync_line "$ROOT/missing.md")" "")"
ok "BASE を挙げている説明を見分ける" "$(eq "$(names_base "$(sync_line "$ROOT/good.md")")" "1")"
ok "固定の位置だけを書いた説明は BASE を挙げていない" "$(eq "$(names_base "$(sync_line "$ROOT/fixed.md")")" "0")"
ok "位置を挙げていない文字列では空" "$(eq "$(named_refs "位置の名前は無い")" "")"
ok "複数の位置は並べ替えて重複を除く" "$(eq "$(named_refs "origin/b と origin/a と origin/b")" "origin/a origin/b")"
ok "実行器の既定値を返す(コメントの例は数えない)" "$(eq "$(default_base "$ROOT/loop")" "origin/trunk")"
ok "既定値の代入が無ければ空" "$(eq "$(default_base "$ROOT/loop-nobase")" "")"
ok "実行器が無ければ空" "$(eq "$(default_base "$ROOT/missing")" "")"

real_line=$(sync_line "$README")
real_default=$(default_base "$LOOP")
ok "README に位置の説明がある" "$([ -n "$real_line" ] && echo 1 || echo 0)"
ok "実行器に BASE の既定値がある" "$([ -n "$real_default" ] && echo 1 || echo 0)"
ok "README の説明が設定の BASE を挙げている" "$(names_base "$real_line")"
ok "README が挙げる位置 [$(named_refs "$real_line")] が実行器の既定値 [$real_default] と一致する" \
  "$(eq "$(named_refs "$real_line")" "$real_default")"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = "0" ]
