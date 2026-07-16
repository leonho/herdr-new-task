# herdr-new-task

One keystroke → fuzzy-pick a project directory → paste a prompt → new tab opens in the right space with `claude` running in that directory.

A [herdr](https://herdr.dev) plugin. The picker is a floating popup (no layout churn). Directory candidates come from herdr itself: every pane's live cwd, tagged with its workspace and sorted by how many panes work there. Typing any other path works too; the space is resolved by prefix match (or asked explicitly).

## Install

```bash
herdr plugin link ~/workspace/herdr-new-task
```

Keybinding (`~/.config/herdr/config.toml`):

```toml
[[keys.command]]
key = "alt+n"
type = "plugin_action"
command = "leon.new-task.open"
description = "new task: pick dir, launch claude"
```

Then `herdr server reload-config`.

## Usage

- `alt+n` (or action "New task: pick dir, launch claude")
- Pick a directory, or type a path (offers to create it if missing)
- Paste/type the task prompt: `enter` or `cmd+enter` launches, `shift+enter`/`alt+enter` inserts a newline, pasted newlines stay literal (bracketed paste), `Ctrl-D` still works; empty prompt just opens `claude`
- `Esc` anywhere cancels

`cmd+enter` requires the terminal to forward it; for Ghostty add
`keybind = super+enter=text:\x1b[13;9u` (else macOS default toggles fullscreen).
The reader accepts both CSI-u (`ESC[13;<mod>u`) and xterm modifyOtherKeys
(`ESC[27;<mod>;13~`) Enter encodings.

Requires `fzf`, `jq`, and `python3`.

## Tab labels

The new tab gets a short, noun-first, hyphen-joined label derived from the prompt (no LLM), first match wins:

1. ticket ref (`LH-482`, `#327`)
2. `` `backticked` `` code token
3. path basename (`src/pages/pricing.astro` → `pricing.astro`)
4. camelCase / snake_case identifier
5. "quoted phrase"
6. first two nouns via macOS NLTagger (`scripts/noun-extract.swift`, auto-built to `bin/` when `swiftc` exists)
7. fallback: stopwords and leading verbs dropped, first two words

Examples: "fix the login redirect bug" → `login-bug`, "add stripe webhook retries" → `webhook-retries`. Empty prompt keeps herdr's cwd-based label.

## Debug

```bash
bash scripts/picker.sh --candidates   # print the directory candidate list
herdr plugin log list --plugin leon.new-task
```
