# Orchestrator tabs and the dashboard: one session that coordinates the rest

## Goal

A person running a dozen Claude Code sessions, one per tab and spread across
windows, has no single place to see what all of them are doing, and no session
can look at another. This spec gives montty the pieces a coordinating session
needs, without putting any workflow in montty itself:

- every tab says **what it is for** and **what it is doing now**, in one line each;
- a tab the user designates an **orchestrator** can list, read and close the
  other tabs, and open new ones;
- a **dashboard** window shows every tab in every window at once, with a panel
  the orchestrator writes.

What an orchestrator does with these -- which phases a piece of work moves
through, which tracker it reads, when it closes a tab -- belongs in a skill the
user writes. `docs/orchestrator-guide.md` shows how.

## Behavior

### Mission and status text

Each tab carries two free-text lines, set by the session running in it:

- **mission**: what the tab is for. Set when the goal is known, changed rarely.
- **status**: what it is doing now and, when it is stuck, exactly what it waits for.

`montty tab mission <text>` and `montty tab status <text>` set them. Either takes
`--reset`, and with no value prints the current text. Both are one line: runs of
whitespace, newlines included, collapse to a single space, and text that is empty
after that clears the field. A value over 200 characters is rejected, not cut, so
the text that arrives is the text that was sent. Both are saved with the session
and reported by `montty info` as `mission` and `status_text`.

`status_text` is separate from the activity state (`working`, `waiting`, `idle`)
that `montty surface status` and the Claude hooks set. The activity state drives
the sidebar icon; the text is for people.

The sidebar shows both: as the row's tooltip, and, on a normal row, the status as
a line under the repository.

### Why a pane is waiting

When Claude Code raises a `Notification`, the hook forwards its message, and the
pane keeps it while it waits. `montty info` reports it as `waiting_reason`, and
`tab list` and the dashboard show it when a tab has no status text of its own.
It ends with any other hook event, when the user types into the pane, and when
the activity state is set by hand, so it never describes a different wait. It is
not saved: it describes a moment.

### The orchestrator role

A tab is an orchestrator only because **the user** made it one, with the
**Orchestrator Tab** item in the tab's right-click menu. It shows a checkmark
while on, and the row gets a small badge. No CLI command grants or removes the
role: reading other tabs' terminals is a privilege a person hands out, so a
session cannot promote itself. It is saved with the session. Several tabs may be
orchestrators.

Every command that reaches other tabs checks the role on each request, not once,
so a tab the user demotes loses the authority at once. A command from any other
tab exits 1 with `not an orchestrator tab`.

This is protection against mistakes, not a security boundary: the control socket
belongs to the user, and any process running as that user can reach it.

### Naming a tab

`tab read` and `tab close` take a `<tab>`, which is any one of:

- a tab id, in any case;
- the first eight or more characters of one;
- an exact tab name, matched across every window.

A name two tabs share is rejected as ambiguous, because acting on the wrong one
cannot be undone; use the id from `tab list`. An unknown tab is rejected as such.

### Listing, reading, closing

- `montty tab list [--json]` lists every tab in every window, in window order and
  then tab order: its id, window, name, mission, status text, activity (the most
  urgent state among its panes), when and why it is waiting, whether it is an
  orchestrator, directory, git repository, branch and worktree, and the id of
  each pane. Without `--json` it prints a table.
- `montty tab read <tab> [--surface <id>] [--lines <n>]` prints the last lines of
  a pane's terminal text, scrollback included: the focused pane unless `--surface`
  names one in that tab. 200 lines by default, at most 5000. The blank rows below
  the cursor are not counted. The text can be up to half a second old.
- `montty tab close <tab> [--force]` closes a tab with no confirmation, since the
  orchestrator has decided. It refuses a tab whose session is `working` unless
  `--force` is given, and never closes the tab that asked, even with `--force`.

### Opening tabs for the work

`montty tab new` (see `docs/montty-cli.md`) adds what an orchestrator needs to
start and then address a tab:

- it **prints the new tab's id** (`--json` prints the pane's too);
- `--mission <text>` sets the mission before the session starts;
- with `--claude`, the session is **named after the tab**: `claude -n <name>`, so
  the name in the sidebar and the name another session uses to reach this one are
  the same. `--session-name <text>` picks another and `--no-session-name` leaves
  the session unnamed. The name travels in an environment variable, never in the
  typed line, like the prompt.

### What a session is told

At session start the hook asks montty about the tab the session is in and gives
Claude Code context: the tab's name, its mission if it has one, how to keep the
mission and status current, and to say exactly what it is waiting for. An
orchestrator tab is also told its commands and not to force-close a working tab.
The text is built when the hook runs, so hooks that are already installed pick it
up without a reinstall.

### The dashboard

**Window > Dashboard** opens one window for the whole app, whichever window it is
chosen from. It shows:

- three count tiles: tabs waiting, idle and working;
- a table with one row per tab in every window, ordered by who needs the user:
  waiting first (the longest-waiting leading), then idle, then working, then tabs
  with no session. Each row has the tab's color and name, its window number, its
  activity, its status text (or what it waits for), its mission, and for a waiting
  tab how long it has waited;
- the orchestrator's **panel**, when there is one;
- the last 50 **events**: tabs opened, tabs closed and, when an orchestrator did
  it, by whom, and lines an orchestrator adds.

It updates as tabs change. Clicking a row raises that tab's window and focuses its
pane. It follows light and dark mode. A state is always an icon and a word, never
a color alone, and only *waiting* wears a status color.

An orchestrator drives it with:

- `montty dashboard set --file <path>` or `set -` to replace the panel with HTML;
- `montty dashboard clear` to empty it;
- `montty dashboard event <text>` to add a line to the feed;
- `montty dashboard open` to bring the window up without taking the keyboard.

The panel is at most 256 KiB of UTF-8 and is refused whole if it is over, so a bad
write never blanks the panel that was showing.

Whether the window was open, where it stood, and the panel survive a restart; the
event feed does not. Quitting with the dashboard open does not count as closing
it, so it comes back.

### The panel is data

A panel is written by a Claude session, so it is treated as content, not as part
of the app. It renders in a frame with **no scripts** and no way to navigate, under
a policy that allows **no network requests**. Styling works. Everything else on the
page -- tab names, status text, missions -- is inserted as text and never parsed as
markup. The page itself can navigate nowhere and load nothing.

## Limits

| What | Limit |
|---|---|
| Mission, status text | 200 characters each, one line |
| `tab read` | 200 lines by default, 5000 at most |
| Tab id prefix | 8 characters or more |
| Dashboard panel | 256 KiB of UTF-8 |
| Dashboard events kept | 50 |
| A request | 1 MiB |

## Exit codes

The new commands use the existing codes (`docs/montty-cli.md`). Refusals exit 1
with a message: `not an orchestrator tab`, `unknown tab`, `ambiguous tab name`,
`tab is working; pass --force to close it anyway`, `an orchestrator cannot close
its own tab`, `dashboard panel is larger than 256 KB`. A panel file that is too
large, is not UTF-8, or cannot be read exits 64 before anything is sent.

## Out of scope

- Any workflow: phases, trackers, change requests, review. That is the user's skill.
- Granting the orchestrator role from the CLI or from a session.
- Scripts or network access in the panel.
- Keeping the event feed across a restart.
- A keyboard shortcut for the dashboard: the obvious ones belong to Ghostty or the
  system. Use the menu or `montty dashboard open`.
- Reading a pane's text as it is this instant: `tab read` is up to 500 ms old.

## Where it lives

Decisions are in `Sources/UseCase`: `OrchestratorUseCases` (who may do what, which
tab and pane a reference names, whether a close is allowed), `DashboardSnapshot`
(the rows and their order) and `DashboardUseCases` (who may drive the dashboard).
`Sources/App` reads the terminal text, closes the tab, owns the window and the web
view, and runs the effects those return. The page is `Resources/dashboard/index.html`.
