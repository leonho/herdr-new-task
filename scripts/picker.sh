#!/usr/bin/env bash
# New Task picker: fuzzy-pick a project directory (space implied), capture a
# prompt, then open a new tab in that space and launch claude there.
set -euo pipefail

herdr="${HERDR_BIN_PATH:-herdr}"
state_dir="${HERDR_PLUGIN_STATE_DIR:-${TMPDIR:-/tmp}}"

# Pane commands are argv launches, not login shells; make sure fzf/jq resolve.
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# Candidate lines: ws_id \t label \t dir, hottest (most panes) first.
# Every pane's live cwd is a candidate; worktree workspaces are included
# because worktrees are normal workspaces.
candidates() {
  "$herdr" workspace list |
    jq -r '.result.workspaces[] | [.workspace_id, .label] | @tsv' |
    while IFS=$'\t' read -r ws_id label; do
      "$herdr" pane list --workspace "$ws_id" |
        jq -r --arg ws "$ws_id" --arg label "$label" \
          '.result.panes[] | select(.cwd != null and .cwd != "") | [$ws, $label, .cwd] | @tsv'
    done | sort | uniq -c | sort -rn | sed -E 's/^ *[0-9]+ //'
}

if [ "${1:-}" = "--candidates" ]; then
  candidates
  exit 0
fi

if ! command -v fzf >/dev/null 2>&1; then
  echo "new-task: fzf is required (brew install fzf). Press any key to close." >&2
  read -rsn1
  exit 1
fi

list="$(candidates)"

set +e
sel="$(printf '%s\n' "$list" | fzf \
  --delimiter='\t' --with-nth=2,3 --nth=2,3 --tabstop=24 \
  --prompt='project dir> ' --print-query --no-multi \
  --header='enter: select · type a path + enter (no match): use typed path · esc: cancel')"
fzf_status=$?
set -e
[ "$fzf_status" -ge 2 ] && exit 0  # esc / ctrl-c

query="$(sed -n 1p <<<"$sel")"
pick="$(sed -n 2p <<<"$sel")"

if [ -n "$pick" ]; then
  ws="$(cut -f1 <<<"$pick")"
  dir="$(cut -f3 <<<"$pick")"
else
  dir="${query/#\~/$HOME}"
  if [ -z "$dir" ]; then
    exit 0
  fi
  if [ ! -d "$dir" ]; then
    printf 'Directory %s does not exist. Create it? [y/N] ' "$dir"
    read -r yn
    [ "$yn" = "y" ] || [ "$yn" = "Y" ] || exit 0
    mkdir -p "$dir"
  fi
  # Resolve the space by longest matching candidate dir prefix.
  ws=""
  best_len=0
  while IFS=$'\t' read -r c_ws _c_label c_dir; do
    case "$dir/" in
      "$c_dir"/*)
        if [ "${#c_dir}" -gt "$best_len" ]; then
          best_len="${#c_dir}"
          ws="$c_ws"
        fi
        ;;
    esac
  done <<<"$list"
  if [ -z "$ws" ]; then
    set +e
    ws_pick="$("$herdr" workspace list |
      jq -r '.result.workspaces[] | [.workspace_id, .label] | @tsv' |
      fzf --delimiter='\t' --with-nth=2 --prompt='space> ' \
        --header="no space matches $dir — pick one")"
    fzf_status=$?
    set -e
    [ "$fzf_status" -ne 0 ] && exit 0
    ws="$(cut -f1 <<<"$ws_pick")"
  fi
fi

printf '\ndir:  %s\n\nTask prompt for claude — paste or type, finish with Ctrl-D.\nEmpty prompt opens claude without one.\n\n' "$dir"
prompt="$(cat || true)"

resp="$("$herdr" tab create --workspace "$ws" --cwd "$dir" --focus)"
pane="$(jq -r '.result.root_pane.pane_id' <<<"$resp")"

find "$state_dir" -name 'prompt-*.txt' -mmin +1440 -delete 2>/dev/null || true

sleep 0.3
if [ -n "$prompt" ]; then
  pf="$state_dir/prompt-$$.txt"
  printf '%s' "$prompt" >"$pf"
  "$herdr" pane run "$pane" "claude \"\$(cat '$pf')\""
else
  "$herdr" pane run "$pane" "claude"
fi
