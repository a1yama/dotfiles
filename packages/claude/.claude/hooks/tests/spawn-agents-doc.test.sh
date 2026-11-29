#!/bin/bash
# spawn-agents スキルが挙げているエージェントディレクトリのファイル名が、claude-tmux に実在するかのテスト。
# `bash tests/spawn-agents-doc.test.sh` で実行する。
# 一覧は手で書いているので、claude-tmux 側でファイル名を変えたときに取り残される
# (作業者と監督にペインを分けた後も、分ける前の名前が残っていた)。
set -u
CLAUDE_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
SKILL="$CLAUDE_ROOT/.claude/skills/spawn-agents/SKILL.md"
TOOL="$CLAUDE_ROOT/.local/bin/claude-tmux"
pass=0; fail=0
ok() { if [ "$2" = "1" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; fi; }
eq() { if [ "$1" = "$2" ]; then echo 1; else echo 0; fi; }

# $1 の「エージェントディレクトリ」の項に続く行が挙げているファイル名を、1行に1つ返す。
# 次の項(行頭の `- `)・空行・見出しまでを一覧として読む。直後の1行だけを読むと、
# 一覧が2行に折り返されたとき、2行目の名前が検査されないまま通る
listed_agent_files() {
  # shellcheck disable=SC2016
  awk 'found && (/^- / || /^$/ || /^#/) { exit } found { print } /エージェントディレクトリ/ { found = 1 }' "$1" 2>/dev/null \
    | grep -oE '`[^`]+`' | tr -d '`'
}

# $1 が挙げているファイル名のうち、$2 が `agent_dir}/名前` の形で扱っていないものを空白区切りで返す。
# 名前の直後まで見るのは、pane-id が worker-pane-id の一部として一致しないようにするのと、
# prompt が prompt_file のような別の名前で一致しないようにするため。
# 見ているのは「コマンドがその名前を扱っているか」までで、書き出しているかは区別しない。
# 書き出しは変数を経由したり(prompt)、作業者への指示文で行われたり(review-result)するので、
# 書き込みの構文で絞ると実在する名前まで落ちる。読むだけの名前(logs が読む log)は素通りする
unknown_agent_files() {
  uf_out=""
  for uf_name in $(listed_agent_files "$1"); do
    grep -qE -- "agent_dir\}/${uf_name}([^A-Za-z0-9_-]|\$)" "$2" 2>/dev/null || uf_out="${uf_out:+$uf_out }$uf_name"
  done
  printf '%s' "$uf_out"
}

ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
# shellcheck disable=SC2016
printf '%s\n' 'echo x > "${agent_dir}/worker-pane-id"' 'f="${agent_dir}/prompt"' 'cat "\${agent_dir}/status")' > "$ROOT/tool.sh"
# shellcheck disable=SC2016
printf '%s\n' '- エージェントディレクトリ: `/tmp/x/<name>/`' '  - `worker-pane-id`, `prompt`, `status`' > "$ROOT/all.md"
# shellcheck disable=SC2016
printf '%s\n' '- エージェントディレクトリ: `/tmp/x/<name>/`' '  - `pane-id`, `prompt`, `log`' > "$ROOT/stale.md"
# shellcheck disable=SC2016
printf '%s\n' '- エージェントディレクトリ: `/tmp/x/<name>/`' '  - `promp`' > "$ROOT/prefix.md"
# shellcheck disable=SC2016
printf '%s\n' '- エージェントディレクトリ: `/tmp/x/<name>/`' '  - `worker-pane-id`, `prompt`,' '    `gone`' '- ウィンドウ構成: `next-item`' > "$ROOT/wrapped.md"
printf '%s\n' '- エージェントディレクトリ: 説明だけ' '  - 名前を挙げていない' > "$ROOT/no-names.md"
: > "$ROOT/blank.md"

ok "全部実在すれば空" "$(eq "$(unknown_agent_files "$ROOT/all.md" "$ROOT/tool.sh")" "")"
ok "別の名前の一部でしかない名前と、無い名前を返す" "$(eq "$(unknown_agent_files "$ROOT/stale.md" "$ROOT/tool.sh")" "pane-id log")"
ok "別の名前の前半でしかない名前を返す" "$(eq "$(unknown_agent_files "$ROOT/prefix.md" "$ROOT/tool.sh")" "promp")"
ok "コマンドが無ければ全部を返す" "$(eq "$(unknown_agent_files "$ROOT/all.md" "$ROOT/none.sh")" "worker-pane-id prompt status")"
ok "折り返した2行目の名前も検査し、次の項の名前は数えない(再発防止: 直後の1行しか読まなかった)" "$(eq "$(unknown_agent_files "$ROOT/wrapped.md" "$ROOT/tool.sh")" "gone")"
ok "名前を挙げていない文書からは何も取り出さない" "$(eq "$(listed_agent_files "$ROOT/no-names.md")" "")"
ok "空の文書からは何も取り出さない" "$(eq "$(listed_agent_files "$ROOT/blank.md")" "")"
ok "文書が無ければ何も取り出さない" "$(eq "$(listed_agent_files "$ROOT/none.md")" "")"

ok "スキルの文書とコマンドがある" "$([ -s "$SKILL" ] && [ -s "$TOOL" ] && echo 1 || echo 0)"
# 一覧の書式が変わって1件も取り出せなくなると、下の照合が何も見ないまま通ってしまう
ok "スキルの文書からファイル名を取り出せる" "$([ -n "$(listed_agent_files "$SKILL")" ] && echo 1 || echo 0)"
real=$(unknown_agent_files "$SKILL" "$TOOL")
ok "claude-tmux に無いファイル名: ${real:-なし}" "$(eq "$real" "")"

# 実行のしかたは usage の Note にも書いてある。スキルの文書だけ直して、usage に分ける前の説明が残っていた
usage=$("$TOOL" --help 2>/dev/null)
ok "usage を取り出せる" "$([ -n "$usage" ] && echo 1 || echo 0)"
ok "usage に分ける前の説明(インタラクティブモード)が残っていない(再発防止)" "$(printf '%s' "$usage" | grep -q 'インタラクティブ' && echo 0 || echo 1)"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = "0" ]
