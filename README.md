# Montty

A macOS terminal app built on [GhosttyKit](https://github.com/ghostty-org/ghostty) (MIT licensed) with vertical tabs, splits, and session persistence.

![Montty screenshot](docs/screenshot.png)

## Features

- Vertical tab sidebar with large, scannable names, and a minimap of terminal surfaces across tabs
- Per-tab color coding (user-assignable or auto from directory)
- Horizontal and vertical splits within tabs
- Session restore (tabs, splits, names, colors, focus state survive restart)
- Claude Code sessions come back after a relaunch: each surface that was running one has `claude --resume <id>` typed at its prompt, ready to run (see [Claude Code hooks](#claude-code-hooks))
- Click any minimap pane to jump directly to that surface
- Git branch and directory info in tab sidebar
- Claude Code status indicators, ranked by how much they want you: a `?` badge for waiting, which holds until you type in that pane, a solid star for idle, and a dim, slowly breathing star for working (see [Claude Code hooks](#claude-code-hooks))
- Compact tabs (View → Compact Tabs, checked while on) swap the minimap for a single status icon beside the tab name, so a dozen Claude sessions fit in the sidebar; a tab with several panes shows its most urgent one. Every compact row is washed in its tab's color, so tabs stay tellable apart at a glance
- A mission and a status line on every tab, set by the Claude session in it (`montty tab mission`, `montty tab status`), shown as the row's tooltip and under the repository on normal rows. A waiting tab also says what it is waiting for
- Orchestrator tabs: mark a tab (right-click → Orchestrator Tab) and a Claude session in it can list every tab in every window, read their terminals, open tabs and close finished ones. montty supplies the tools; the workflow is a skill you write (see [docs/orchestrator-guide.md](docs/orchestrator-guide.md))
- A dashboard window (Window → Dashboard) showing every tab in every window at once, waiting first, with what each is doing and how long it has waited. Click a row to go to that tab. An orchestrator can add a sandboxed panel and a feed of events
- Standard Ghostty theming from `~/.config/ghostty/config`
- Multiple windows from one process, opened with `Cmd-N`, each owning its own tabs. Drag a tab to reorder it, onto another window's sidebar to move it there, or out onto empty space to open it in a window of its own. A line shows where it will land, and its shells keep running
- The `montty` CLI for setting colors, names, and activity status, and for opening tabs, from a shell or a script (see [docs/montty-cli.md](docs/montty-cli.md))
- `montty tab new --claude "<prompt>"` opens a tab running Claude Code seeded with a prompt, so a session can start more work without driving the GUI or needing accessibility permission. It prints the new tab's id, and names the Claude session after the tab
- Colors resolving surface, then tab, then repo, then the automatic git signature, with repo colors shared across every tab in a repo
- Gradient tints of up to three stops, with a worktree's gradient carrying its parent repo's colors on the leading edge and its own color on the trailing edge
- Opening the focused pane's directory in an editor (`Cmd-Shift-E`)
- Surface jump (`Cmd+;`) for ace-jump/easy-motion style navigation across all panes

Easy Motion allows movement directly to any terminal surface across tabs:

![Montty easy motion screenshot](docs/screenshot-easymotion.png)

`Cmd-N` opens another window from the same process. Each window keeps its own tabs and splits. Drag a tab onto another window's sidebar to move it there, or drag it out onto empty space to tear it off into a new window. The tab takes its panes with it, so nothing running in them is interrupted:

![Montty two windows screenshot](docs/screenshot-windows.png)

The `montty` command line tool sets colors, names, and activity status on the pane it runs in, from a shell or a script. Run `montty --help` for the full command list, or see [docs/montty-cli.md](docs/montty-cli.md):

![Montty CLI help screenshot](docs/screenshot-cli.png)

## Install

### Homebrew

```bash
brew install --cask tednaleid/montty/montty
```

To upgrade to the latest version:

```bash
brew update && brew upgrade --cask montty
```

### Manual download

Download the latest DMG from [Releases](https://github.com/tednaleid/montty/releases).

### Claude Code hooks

If you use Claude Code, install montty's Claude Code hooks once after installing montty. They drive the Claude status indicators and session resume. From a montty pane:

```bash
montty install-hooks claude
```

This adds six hook entries to `~/.claude/settings.json` (or `$CLAUDE_CONFIG_DIR/settings.json`) and changes nothing else in the file. It keeps the hooks already there and saves the previous file as `settings.json.montty-backup`. The entries do nothing in other terminals, so every Claude session started in a montty pane reports, however it was launched. If a later montty needs different entries, Claude says so when a session starts; run the same command again to update. `montty uninstall-hooks claude` removes them. When `~/.claude` exists and the hooks are not in its settings, `brew install` and `brew upgrade` print this reminder too. See [docs/montty-cli.md](docs/montty-cli.md#claude-code-hooks).

## Build from source

Requires macOS 14+, Xcode, [zig](https://ziglang.org/) 0.17.x, and [just](https://github.com/casey/just).

```bash
just setup      # init submodules, build GhosttyKit
just build      # compile the app
just run        # build and launch
just test       # run unit tests
just lint        # run SwiftLint
```

## Configuration

Terminal theming is configured through Ghostty's config file at `~/.config/ghostty/config`. Tab state (names, colors, positions, splits) is persisted automatically in a session file. No separate montty config file is needed.

### Session files

The session lives in `~/Library/Application Support/montty/`. Setting `MONTTY_SESSION_DIR` points montty at a different directory, which is how a development build keeps its tabs out of the installed app's session.

The windows open when montty quits are the windows it restores on the next launch. A window closed by hand before quitting is not saved, so it does not come back.

| File | Meaning |
|---|---|
| `session.json` | the live session: tabs, splits, names, colors, focus |
| `session.corrupt-<timestamp>.json` | a `session.json` montty could not read, moved aside before the first save overwrote it |
| `session.v<n>.json` | a copy of a session written in an older format, kept before montty upgrades it |

If montty opens with tabs missing, look for those two recovery files. Quitting montty and copying one back over `session.json` restores what it holds.

### One instance

Before montty starts, it takes an exclusive lock on `MONTTY_SOCKET` with `.lock` appended, and holds it until the process ends. A launch that finds the lock held raises every window of the running instance and exits. The kernel hands that lock to one process at a time, so two launches cannot both pass it however closely they are timed, and it releases the lock when the holder dies for any reason, so a lock file left on disk is never a stale lock.

With the lock in hand, montty then asks whatever is listening on the socket whether it is a montty, and exits the same way if one answers. That finds the owner the lock cannot: a montty from a build older than the lock. Only a live answer counts, so the socket file a crash leaves behind is taken over as it always was.

If the lock cannot be taken for any reason other than another montty holding it, montty logs why and launches with that question as its only guard. Refusing to start would be worse than the collision the lock prevents.

Both are scoped to the socket path, so a build with its own `MONTTY_SOCKET` runs alongside an installed montty. That is what `just run` sets, along with `MONTTY_SESSION_DIR`. Two montty processes sharing a socket would each rebind it, sending every hook and `montty` command to the newer one, and each would autosave over the same `session.json`.

The surface jump shortcut (default `Cmd+;`) can be changed through macOS System Settings under Keyboard, Keyboard Shortcuts, App Shortcuts. Add an entry for Montty with the menu title "Jump to Surface".

## Architecture

- `Sources/Ghostty/` contains MIT-licensed Swift bindings copied from Ghostty. Modifications are marked with `// MONTTY:` comments.
- `Sources/Model/` contains the data model (tabs, splits, session snapshots, jump labels). This is where most testable logic lives.
- `Sources/View/` contains SwiftUI views.
- `Sources/App/` contains the app entry point, AppDelegate, and servers (debug HTTP, hook socket).

## License

MIT. See [LICENSE](LICENSE).

GhosttyKit is used under its MIT license. The Ghostty submodule at `ghostty/` is MIT licensed.
