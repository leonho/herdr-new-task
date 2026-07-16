#!/usr/bin/env bash
# New Task picker: fuzzy-pick a project directory (space implied), capture a
# prompt, then open a new tab in that space and launch the selected code agent.
set -euo pipefail

herdr="${HERDR_BIN_PATH:-herdr}"
state_dir="${HERDR_PLUGIN_STATE_DIR:-${TMPDIR:-/tmp}}"

# Pane commands are argv launches, not login shells; make sure fzf/jq resolve.
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

plugin_root="${HERDR_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"

# Build the NLTagger noun extractor in the background if it's missing, so
# noun-based tab labels work from the next run even without a manual build.
if [ ! -x "$plugin_root/bin/noun-extract" ] && command -v swiftc >/dev/null 2>&1; then
  (bash "$plugin_root/scripts/build-noun-extract.sh" >/dev/null 2>&1 &)
fi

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

# Short, noun-first tab label derived from the prompt, hyphen-joined.
sanitize_label() {
  tr -cs 'A-Za-z0-9.#_-' '-' <<<"$1" | sed -E 's/^-+//; s/-+$//' | cut -c1-24 | sed -E 's/-+$//'
}

label_from_prompt() {
  local p="$1" label="" tok=""

  # 1. ticket / issue ref
  label="$(grep -oE '[A-Z]{2,10}-[0-9]+|#[0-9]{2,6}' <<<"$p" | head -1)" || true

  # 2. backticked code token
  if [ -z "$label" ]; then
    label="$(grep -oE '`[^`]{2,30}`' <<<"$p" | head -1 | tr -d '`')" || true
  fi

  # 3. path basename
  if [ -z "$label" ]; then
    tok="$(tr ' ' '\n' <<<"$p" | grep -E '^[A-Za-z0-9._~/-]*/[A-Za-z0-9._-]+$' | head -1)" || true
    [ -n "$tok" ] && label="$(basename "$tok")"
  fi

  # 4. camelCase / snake_case identifier
  if [ -z "$label" ]; then
    label="$(tr -c 'A-Za-z0-9_' '\n' <<<"$p" | grep -E '[a-z0-9][A-Z]|[A-Za-z0-9]_[A-Za-z0-9]' | head -1)" || true
  fi

  # 5. "quoted phrase"
  if [ -z "$label" ]; then
    label="$(grep -oE '"[^"]{2,40}"' <<<"$p" | head -1 | tr -d '"' |
      awk '{ if (NF > 1) print $1 "-" $2; else print $1 }')" || true
  fi

  # 6. first two nouns via macOS NLTagger
  if [ -z "$label" ] && [ -x "$plugin_root/bin/noun-extract" ]; then
    label="$(printf '%s' "$p" | "$plugin_root/bin/noun-extract")" || true
  fi

  # 7. fallback: drop stopwords and leading verbs, keep first two words
  if [ -z "$label" ]; then
    local stop=" the a an to of in on for with and or is are was were be been being do does did can could should would will please you your i we my our this that these those it its at by from as about into over under after before while when where why how new some any all more most just also very really let lets me us "
    local verbs=" fix add update create remove delete refactor check review write build implement debug investigate look explore test run improve change rename move clean help draft plan make set setup get find show open close use try "
    local w first="" second=""
    for w in $(tr -c 'A-Za-z0-9' ' ' <<<"$p" | tr 'A-Z' 'a-z'); do
      case "$stop" in *" $w "*) continue ;; esac
      if [ -z "$first" ]; then
        case "$verbs" in *" $w "*) continue ;; esac
        first="$w"
      else
        second="$w"
        break
      fi
    done
    label="$first${second:+-$second}"
  fi

  sanitize_label "$label"
}

if [ "${1:-}" = "--candidates" ]; then
  candidates
  exit 0
fi

if [ "${1:-}" = "--label-from" ]; then
  label_from_prompt "${2:-}"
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

mkdir -p "$state_dir"
agent_file="$state_dir/agent-$$.txt"
set +e
prompt="$(python3 "$plugin_root/scripts/prompt-input.py" \
  --agent-output "$agent_file" --directory "$dir")"
input_status=$?
set -e
if [ "$input_status" -ne 0 ]; then
  rm -f "$agent_file"
  exit 0
fi
agent="$(cat "$agent_file")"
rm -f "$agent_file"

label="$(label_from_prompt "$prompt")"
if [ -n "$label" ]; then
  resp="$("$herdr" tab create --workspace "$ws" --cwd "$dir" --label "$label" --focus)"
else
  resp="$("$herdr" tab create --workspace "$ws" --cwd "$dir" --focus)"
fi
pane="$(jq -r '.result.root_pane.pane_id' <<<"$resp")"

find "$state_dir" \( -name 'prompt-*.txt' -o -name 'agent-*.txt' \) -mmin +1440 -delete 2>/dev/null || true

sleep 0.3
if [ -n "$prompt" ]; then
  pf="$state_dir/prompt-$$.txt"
  printf '%s' "$prompt" >"$pf"
  "$herdr" pane run "$pane" "$agent \"\$(cat '$pf')\""
else
  "$herdr" pane run "$pane" "$agent"
fi
