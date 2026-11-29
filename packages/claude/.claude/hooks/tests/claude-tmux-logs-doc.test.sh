#!/bin/bash
# claude-tmux logs の説明(README と usage)が、ログを書き出す実装の有無と合っているかのテスト。
# `bash tests/claude-tmux-logs-doc.test.sh` で実行する。
# spawn はログファイルを書かないので logs は必ずエラーで終わるのに、説明は使える機能として書かれたままだった。
set -u
CLAUDE_PKG="$(cd "$(dirname "$0")/../../.." && pwd)"
BIN="$CLAUDE_PKG/.local/bin/claude-tmux"
README="$CLAUDE_PKG/README.md"
MARK="未実装"
pass=0; fail=0
ok() { if [ "$2" = "1" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; fi; }
eq() { if [ "$1" = "$2" ]; then echo 1; else echo 0; fi; }

# 実装が未実装と名乗っている($1 = 1)間だけ、説明($2)も未実装と書いていれば 1。
# 逆向きも見るのは、ログを実装したあとに説明の「未実装」だけが残るのを捕まえるため
doc_matches() {
  dm_has=0
  case "$2" in *"$MARK"*) dm_has=1 ;; esac
  if [ -n "$2" ] && [ "$1" = "$dm_has" ]; then echo 1; else echo 0; fi
}

# $1 の中で `claude-tmux logs` を実行例として挙げている行の、直前の行(例の説明)を返す
readme_logs_comment() {
  awk '/^claude-tmux logs / { print prev; exit } { prev = $0 }' "$1" 2>/dev/null
}

# $1 の中に、エージェントのログファイルに触れている行が2つ以上あれば 1。
# logs が読む1箇所しか無いうちは、書き出す側がまだ無い。
# 未実装を知らせる文言の有無では判定しない(文言を言い換えただけで落ち、書き出しを実装しても
# 文言が残っていれば古い説明が通る)。変数を経由して書く形もあるので、書き込みの構文までは見ない
log_has_writer() {
  lw_n=$(grep -cE 'agent_dir\}/log([^A-Za-z0-9_-]|$)' "$1" 2>/dev/null)
  if [ "${lw_n:-0}" -ge 2 ]; then echo 1; else echo 0; fi
}

ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
# shellcheck disable=SC2016
printf '%s\n' 'local log_file="${agent_dir}/log"' 'old="${agent_dir}/log-archive"' 'echo "Note: ログ機能は現在未実装です"' > "$ROOT/reader.sh"
# shellcheck disable=SC2016
printf '%s\n' 'local log_file="${agent_dir}/log"' 'claude -p 2>&1 | tee -a "\${agent_dir}/log"' 'echo "Note: ログ機能は現在未実装です"' > "$ROOT/writer.sh"
printf '# 一覧\nclaude-tmux status\n\n# ログを表示(未実装)\nclaude-tmux logs x\n' > "$ROOT/marked.md"
printf '# 一覧\nclaude-tmux status\n' > "$ROOT/no-logs.md"

ok "未実装の実装に、未実装と書いた説明は合う" "$(eq "$(doc_matches 1 "ログを表示(未実装)")" 1)"
ok "未実装の実装に、使える機能として書いた説明は合わない" "$(eq "$(doc_matches 1 "ログをリアルタイム表示")" 0)"
ok "実装済みに、未実装と書いた説明は合わない" "$(eq "$(doc_matches 0 "ログを表示(未実装)")" 0)"
ok "実装済みに、使える機能として書いた説明は合う" "$(eq "$(doc_matches 0 "ログをリアルタイム表示")" 1)"
ok "説明が取れなければ合わない" "$(eq "$(doc_matches 1 "")" 0)"
ok "実行例の直前の行を返す" "$(eq "$(readme_logs_comment "$ROOT/marked.md")" "# ログを表示(未実装)")"
ok "実行例が無ければ空" "$(eq "$(readme_logs_comment "$ROOT/no-logs.md")" "")"
ok "文書が無ければ空" "$(eq "$(readme_logs_comment "$ROOT/none.md")" "")"

ok "読む側しか無ければ書き出しは無い(名前が似た別のファイルは数えない)" "$(eq "$(log_has_writer "$ROOT/reader.sh")" 0)"
ok "書き出す側があれば、未実装の文言が残っていても実装済みと判定する(再発防止: 文言で判定していた)" "$(eq "$(log_has_writer "$ROOT/writer.sh")" 1)"
ok "コマンドが無ければ書き出しは無い" "$(eq "$(log_has_writer "$ROOT/none.sh")" 0)"

unimpl=1
[ "$(log_has_writer "$BIN")" = "1" ] && unimpl=0
usage_line=$("$BIN" --help 2>/dev/null | grep -E '^  logs ' | head -n 1)
ok "usage に logs の行がある" "$([ -n "$usage_line" ] && echo 1 || echo 0)"
ok "usage の logs の説明が実装と合う" "$(doc_matches "$unimpl" "$usage_line")"
ok "README の logs の説明が実装と合う" "$(doc_matches "$unimpl" "$(readme_logs_comment "$README")")"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = "0" ]
