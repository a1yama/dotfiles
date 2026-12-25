#!/bin/bash
# stop-quality-gate.sh のテスト結果の分類テスト。`bash tests/stop-quality-gate.test.sh` で実行する。
# スタブ本体・引用符入りコマンド・差し戻し文は展開させないリテラルとして書いている
# shellcheck disable=SC2016
set -u

# 呼び出し元(git フック等)の git 環境が一時リポジトリの操作に漏れないようにする
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_CONFIG_COUNT GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG_PARAMETERS

HOOK="$(cd "$(dirname "$0")/.." && pwd)/stop-quality-gate.sh"
pass=0
fail=0

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export QG_CACHE_DIR="$work/cache"

# 実ツールチェーンに依存しないよう、go と make はカレントの out.txt を出して exit.txt の値で終わるスタブにする
mkdir -p "$work/bin"
for tool in go make; do
  printf '#!/bin/sh\ncat out.txt\nexit "$(cat exit.txt)"\n' > "$work/bin/$tool"
  chmod +x "$work/bin/$tool"
done
export PATH="$work/bin:$PATH"

check() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$actual" = "$expected" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL: %s\n  expected=%s\n  actual=%s\n' "$desc" "$expected" "$actual"
  fi
}

# $1: go | make(ランナー検出の決め手), $2: テスト出力, $3: 終了コード
make_repo() {
  local repo
  repo=$(mktemp -d "$work/repo.XXXXXX")
  if [ "$1" = go ]; then
    printf 'module x\n' > "$repo/go.mod"
  else
    printf 'test:\n\t@true\n' > "$repo/Makefile"
  fi
  printf '%s\n' "$2" > "$repo/out.txt"
  printf '%s' "$3" > "$repo/exit.txt"
  git -C "$repo" init -q
  git -C "$repo" add -A
  git -C "$repo" -c user.name=t -c user.email=t@t commit -qm init
  echo 'package x' > "$repo/x.go"
  echo "$repo"
}

# transcript の1行。形は実際の ~/.claude/projects/**/*.jsonl から写した
bash_call() {
  jq -nc --arg c "$1" '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"Bash",input:{command:$c}}]}}'
}

# $1: リポジトリ, $2: transcript の追加行。code-review の痕跡は常に入れて、テスト判定だけを見る
run_gate() {
  local t
  t=$(mktemp "$work/t.XXXXXX")
  { printf '{"input":{"skill":"code-review"}}\n'; printf '%s' "$2"; } > "$t"
  jq -nc --arg c "$1" --arg t "$t" '{cwd:$c,transcript_path:$t}' | bash "$HOOK"
}

# 通すときフックは何も出力しない
reason() { if [ -z "$1" ]; then echo ALLOW; else printf '%s' "$1" | jq -r '.reason'; fi; }
has() { printf '%s' "$1" | grep -q -- "$2" && echo yes || echo no; }

# SDK とリンカの版ずれ時の go test の実出力(集約行 `FAIL <pkg> [build failed]` を含む)
tapi_out='# example.com/x.test
/go/pkg/tool/darwin_arm64/link: running clang failed: exit status 1
ld: multiple errors: tapi error: malformed file
/Library/Developer/CommandLineTools/SDKs/MacOSX27.2.sdk/usr/lib/libresolv.9.tbd:4:20: error: unknown architecture
 in '/Library/Developer/CommandLineTools/SDKs/MacOSX27.2.sdk/usr/lib/libresolv.9.tbd'; tapi error: malformed file
clang: error: linker command failed with exit code 1 (use -v to see invocation)

FAIL	example.com/x [build failed]
FAIL'
ran_go_test=$(bash_call 'go test ./...')

# 正常系
check "テスト成功は通す" "ALLOW" "$(reason "$(run_gate "$(make_repo go 'ok x 0.1s' 0)" "")")"

# 再発防止: リンク失敗の集約行があっても環境エラーとして扱い、コード修正を求めない
r=$(reason "$(run_gate "$(make_repo go "$tapi_out" 1)" "")")
check "環境エラー: 環境の問題として報告を求める" "yes" "$(has "$r" 'ビルド環境の問題')"
check "環境エラー: コード修正を求めない" "no" "$(has "$r" '修正してください')"
check "環境エラー: 該当行を添える" "yes" "$(has "$r" 'tapi error')"

check "環境エラー + テスト実行の痕跡は通す" "ALLOW" \
  "$(reason "$(run_gate "$(make_repo go "$tapi_out" 1)" "$ran_go_test")")"

# 再発防止: 値の中に二重引用符があるコマンドもテスト実行の痕跡として拾う
check "引用符を含むコマンドも痕跡になる" "ALLOW" \
  "$(reason "$(run_gate "$(make_repo go "$tapi_out" 1)" "$(bash_call 'cd "$(git rev-parse --show-toplevel)" && go test ./...')")")"

# 再発防止: フック自身の差し戻し文(本文中の go test)はテスト実行の痕跡に数えない
r=$(reason "$(run_gate "$(make_repo go "$tapi_out" 1)" '{"type":"user","message":{"content":"テスト(`go test ./...`)をビルド環境の問題で実行できませんでした"}}')")
check "差し戻し文だけでは痕跡にならない" "yes" "$(has "$r" 'ビルド環境の問題')"

r=$(reason "$(run_gate "$(make_repo go 'xcrun: error: invalid active developer path (/Library/Developer/CommandLineTools)' 1)" "")")
check "developer path 不正は環境エラー" "yes" "$(has "$r" 'ビルド環境の問題')"

# 再発防止: 環境エラーと本物の失敗が同居したら、本物の失敗を隠さず差し戻す
r=$(reason "$(run_gate "$(make_repo go "$tapi_out
--- FAIL: TestY (0.00s)
FAIL	example.com/y	0.123s" 1)" "$ran_go_test")")
check "環境エラー + テスト失敗はテスト失敗" "yes" "$(has "$r" 'テスト失敗')"

r=$(reason "$(run_gate "$(make_repo go "$tapi_out
y/y.go:3:2: undefined: foo
FAIL	example.com/y [build failed]" 1)" "$ran_go_test")")
check "環境エラー + コンパイルエラーはテスト失敗" "yes" "$(has "$r" 'テスト失敗')"

r=$(reason "$(run_gate "$(make_repo go "$tapi_out
Undefined symbols for architecture arm64: \"_foo\"" 1)" "$ran_go_test")")
check "環境エラー + 未定義シンボルはテスト失敗" "yes" "$(has "$r" 'テスト失敗')"

r=$(reason "$(run_gate "$(make_repo go "$tapi_out
x/foo.c:12:3: error: use of undeclared identifier 'bar'" 1)" "$ran_go_test")")
check "環境エラー + cgo の C コンパイルエラーはテスト失敗" "yes" "$(has "$r" 'テスト失敗')"

# 再発防止: リポジトリ内の .tbd 由来の tapi error はコード側の原因なので環境エラー扱いしない
r=$(reason "$(run_gate "$(make_repo go "ld: tapi error: malformed file
 in '/repo/third_party/libfoo.tbd'; tapi error: malformed file
FAIL	example.com/x [build failed]" 1)" "")")
check "リポジトリ内 .tbd の tapi error はテスト失敗" "yes" "$(has "$r" 'テスト失敗')"

# 再発防止: xcrun の汎用エラーはビルド設定起因でも出るので環境エラー扱いしない
r=$(reason "$(run_gate "$(make_repo go 'xcrun: error: unable to find utility "foo", not a developer tool or in PATH' 1)" "")")
check "xcrun unable to find utility はテスト失敗" "yes" "$(has "$r" 'テスト失敗')"

# 再発防止: go 以外のランナーは失敗形式を網羅できないので、環境エラー行があってもテスト失敗
r=$(reason "$(run_gate "$(make_repo make "tapi error: malformed file
error[E0308]: mismatched types" 1)" "$(bash_call 'make test')")")
check "go 以外では環境エラー扱いしない" "yes" "$(has "$r" 'テスト失敗')"

check "通常のテスト失敗は痕跡があっても差し戻す" "yes" \
  "$(has "$(reason "$(run_gate "$(make_repo go '--- FAIL: TestX (0.00s)' 1)" "$ran_go_test")")" 'テスト失敗')"

printf 'pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
