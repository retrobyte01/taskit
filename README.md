# Taskit

An Omarchy shell bar-widget plugin for managing tasks with categories, deadlines, and completion tracking.

## Features

- Add, edit, tick/untick, delete, and clear completed tasks right from the bar.
- Built-in default categories (`General`, `Work`, `Personal`) plus a **+ New category** button to create a custom category per task.
- Deadlines with quick presets (`None`, `Today`, `Tomorrow`, `+3d`, `+1w`) or custom `YYYY-MM-DD` / `YYYY-MM-DD HH:MM` input.
- Automatic sorting (overdue and earliest deadlines first, completed tasks below) and bar indicator count (turns urgent color when tasks are overdue).
- Live file-backed persistence at `~/.local/state/omarchy/taskit/tasks.json` (cross-monitor sync).
- Translation-ready (`i18n/en.json`), follows Omarchy themes and animations, and sanitizes text sinks.

## Install

```bash
omarchy plugin add https://github.com/retrobyte01/taskit.git --enable
```

To place it on the left section after the workspace numbers:

```bash
omarchy bar move dih.taskit --section left --after omarchy.workspaces
```

## Optional Hotkey

Add a binding in `~/.config/hypr/bindings.lua` (check first with `omarchy menu keybindings --print` that your chosen key is free):

```lua
o.bind("SUPER + D", "Taskit", { panel = "dih.taskit" })
```

Then run `hyprctl reload && hyprctl configerrors`.

## Usage

- **Left-click bar icon**: Toggle the Taskit panel.
- **Right-click bar icon**: Open the panel straight into the new-task composer.
- **Panel keyboard shortcuts** (when not typing in a field):
  - `N` / `A` — New task
  - `J` / `K` or `↑` / `↓` — Move selection
  - `Space` / `Enter` — Tick or untick selected task
  - `E` — Edit selected task
  - `D` / `X` / `Delete` — Delete selected task
  - `H` / `L` or `←` / `→` — Switch category filter
  - `C` — Show/hide completed tasks
  - `Shift+C` — Clear completed tasks
  - `Esc` — Close composer or panel

## Development & Tests

```bash
omarchy plugin validate ~/.config/omarchy/plugins/dih.taskit
node ~/.config/omarchy/plugins/dih.taskit/tests/test_model.mjs
omarchy agent look plugin ~/.config/omarchy/plugins/dih.taskit
```
