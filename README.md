# herdr-new-task

One keystroke → fuzzy-pick a project directory → paste a prompt → new tab opens in the right space with your chosen code agent running in that directory.

A [herdr](https://herdr.dev) plugin. The picker is a floating popup (no layout churn). Directory candidates come from herdr itself: every pane's live cwd, tagged with its workspace and sorted by how many panes work there. Typing any other path works too; the space is resolved by prefix match (or asked explicitly).

## Install

```bash
herdr plugin install leonho/herdr-new-task
```

Or link a local checkout for development:

```bash
herdr plugin link /path/to/herdr-new-task
```

Keybinding (`~/.config/herdr/config.toml`):

```toml
[[keys.command]]
key = "alt+n"
type = "plugin_action"
command = "leonho.new-task.open"
description = "new task: pick dir, launch code agent"
```

Then `herdr server reload-config`.

## Usage

- `alt+n` (or action "New task: pick dir, launch code agent")
- Pick a directory, or type a path (offers to create it if missing)
- Paste/type the task prompt. It starts with `claude`; press `tab` to cycle through `claude` → `codex` → `pi`. `enter` launches, `shift+enter`/`alt+enter` inserts a newline, pasted newlines and tabs stay literal (bracketed paste), and `Ctrl-D` still submits. An empty prompt opens the selected agent without a prompt.
- `Esc` anywhere cancels

The reader accepts both CSI-u (`ESC[13;<mod>u`) and xterm modifyOtherKeys
(`ESC[27;<mod>;13~`) Enter encodings; a modifier-Enter with `super` also
submits, so `cmd+enter` works too in terminals that forward it.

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
herdr plugin log list --plugin leonho.new-task
```
