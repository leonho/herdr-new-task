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
- Paste/type the task prompt, finish with `Ctrl-D`; empty prompt just opens `claude`
- `Esc` anywhere cancels

Requires `fzf` and `jq`.

## Debug

```bash
bash scripts/picker.sh --candidates   # print the directory candidate list
herdr plugin log list --plugin leon.new-task
```
