# montty CLI

`montty` restyles the terminal surface and tab it runs in. It ships inside the
app bundle, and montty appends that bundle directory to `PATH` for every shell
it spawns, so `montty` resolves in any montty pane with no install step. Panes
also get `MONTTY_BIN` pointing at it by absolute path, for scripts that rewrite
`PATH`.

Most commands only work from inside a montty pane -- run one anywhere else and
it exits 2, because there is no surface for it to act on. The exceptions:
`montty --version` and `montty --help` print and exit 0 from anywhere,
`montty install-hooks` and `montty uninstall-hooks` only edit a file and run
from anywhere, and `montty hook <event>` also exits 0 outside a pane, since a
hook firing there is normal, not an error.

Anything montty cannot parse exits 64 and prints the usage text: a bad
property, value, or color; a mistyped verb such as `montty tabb color green`;
and an argument past the end of a command, so `montty tab name MR 123` is an
error rather than a tab named `MR`. The GUI launches only with no arguments at
all, or with a flag montty does not define, which is how macOS starts the app
(`-psn_0_12345`, `-NSDocumentRevisionsDebugMode`).

A GUI launch while montty is already running raises every window already open
and exits, rather than starting a second app. So a mistyped flag such as
`montty --verison` costs a window raise, not a second montty taking over the
first one's socket and session file. See [One instance](../README.md#one-instance).

## Commands

```
montty surface color <spec>          montty surface color --reset
montty tab     color <spec>          montty tab     color --reset
montty repo    color <spec>          montty repo    color --reset
montty tab     name  <text>          montty tab     name  --reset
montty tab     new   [--dir <path>] [--name <text>] [--focus] [--claude <prompt>]
                     [--mission <text>] [--json] [--session-name <text>] [--no-session-name]
montty tab     mission <text>        montty tab     mission --reset
montty tab     status  <text>        montty tab     status  --reset
montty tab     list  [--json]                           (orchestrator tabs only)
montty tab     read  <tab> [--surface <id>] [--lines <n>]   (orchestrator tabs only)
montty tab     close <tab> [--force]                    (orchestrator tabs only)
montty dashboard open | clear | event <text>            (orchestrator tabs only)
montty dashboard set --file <path>   montty dashboard set -   (orchestrator tabs only)
montty surface status <working|waiting|idle|clear>
montty surface resume-command <cmd>  montty surface resume-command --reset
montty info
montty hook <event>
montty install-hooks claude          montty uninstall-hooks claude
montty --version
montty --help
```

`<spec>` is 1 to 3 comma-separated stops rendered as a left-to-right gradient.
A stop is a palette name resolved through your Ghostty theme (`green`,
`brightMagenta`, `neutralBright`; case and `-`/`_` are ignored) or a six-digit
hex value with or without a leading `#`.

A tab name is capped at 256 characters, and a whole request at 1 MiB. Either
limit rejects the request rather than truncating it, so a name that arrives is
always the name that was typed. An over-long name exits 1, an over-size request
exits 64.

## Scopes

Colors resolve surface first, then tab, then repo, then the automatic git
signature:

| scope | affects |
|---|---|
| `surface` | the one pane that ran the command |
| `tab` | every pane in the tab that has no surface override |
| `repo` | every tab whose focused pane sits in this repo or worktree |

Each scope has its own Reset in the tab's right-click menu, so anything set here
can be cleared from the GUI.

Every command targets the surface it runs in, which resolves no matter which
window holds it. There is no window scope.

## Opening tabs

`montty tab new` opens a tab in the window of the pane that ran it, so a Claude
Code session can start more work without anyone driving the GUI, and with no
system accessibility permission.

| flag | effect |
|---|---|
| `--dir <path>` | where the tab's shell starts; relative to where you ran the command, `~` allowed. Default: the directory of the pane that ran it. Exit 64 if it is not a directory |
| `--name <text>` | the tab's name (256 characters at most) |
| `--claude <prompt>` | run `claude` in the tab, seeded with `<prompt>` as its first message. `--claude ""` runs it with no prompt |
| `--focus` | select the new tab. Without it the tab opens in the background and you stay where you are |
| `--mission <text>` | the tab's mission, set before its session starts (see [Mission and status](#mission-and-status)) |
| `--session-name <text>` | with `--claude`, what the Claude session is called. Default: the tab's `--name` |
| `--no-session-name` | with `--claude`, leave the session unnamed even though the tab has a name |
| `--json` | print `{"ok":true,"tab_id":...,"surface_id":...}` instead of just the tab id |

The tab goes at the end of the window's tabs. It is an ordinary pane in an
ordinary login shell, so it reports its own status through the Claude Code
hooks and shows its own icon in the sidebar.

The command prints the new tab's id, which is what `tab read` and `tab close` take.
With `--claude` and `--name`, Claude is started as `claude -n <name>`, so the session
is called what the sidebar calls the tab and another session can reach it by that
name. The session name, like the prompt, goes in an environment variable
(`MONTTY_SESSION_NAME`) and never into the typed line. `--session-name` and
`--no-session-name` apply only with `--claude`, and cannot be given together.

A prompt can be anything, including multiple lines, quotes, `$(...)`, and a
leading `-`. It never passes through the shell's parser: it goes to the new
shell in an environment variable (`MONTTY_SEED`), and the only line typed there
is `claude -- "$MONTTY_SEED"`. The prompt is capped at 100,000 characters.

```bash
montty tab new --name "review" --dir ~/work/montty --claude "review the last commit for bugs"
montty tab new --claude "$(cat brief.md)" --focus
```

## Mission and status

Every tab carries two one-line texts that the session running in it keeps current:
a **mission** (what the tab is for) and a **status** (what it is doing now, and when
it is stuck, what exactly it waits for).

```bash
montty tab mission "Write the ticket for ABC-123"
montty tab status "Waiting on the reviewer to approve the draft"
montty tab status            # print the current text
montty tab status --reset
montty info | jq '{mission, status_text, waiting_reason}'
```

Whitespace, newlines included, collapses to one space, and text that is empty after
that clears the field. Over 200 characters is rejected (exit 1), not cut. Both are
saved with the session, shown as the row's tooltip, and on a normal row the status
is a line under the repository. This is separate from `montty surface status`, which
sets the working/waiting/idle indicator.

When a Claude session is waiting, `montty info` also reports `waiting_reason`: the
message from Claude's notification, such as that it needs permission to run a tool.
It lasts only while the pane waits.

## Orchestrator tabs

A tab is an **orchestrator** when you make it one: right-click it in the sidebar and
choose **Orchestrator Tab**. There is no CLI command for that, on purpose, because
the role lets a session read other tabs' terminals. `montty info` reports
`is_orchestrator`. From an orchestrator tab:

```bash
montty tab list                       # a table of every tab in every window
montty tab list --json | jq '.tabs[] | select(.activity == "waiting")'
montty tab read ABC-123-plan --lines 100
montty tab read 2F6B7C1E --surface <pane id>
montty tab close ABC-123-ticket
montty tab close ABC-123-dev --force  # even though a session in it is working
```

A `<tab>` is a tab id, the first eight or more characters of one, or an exact tab
name, matched across all windows. A name two tabs share is refused as ambiguous; use
the id from `tab list`.

- `tab read` prints the last `--lines` lines of a pane's text, scrollback included:
  the focused pane unless `--surface` names another in that tab. 200 by default, 5000
  at most. It can be up to half a second behind the screen.
- `tab close` closes without asking. It refuses a tab whose session is working unless
  `--force`, and never closes the tab that ran it.
- Every one of these exits 1 with `not an orchestrator tab` from any other tab.

See [orchestrator-guide.md](orchestrator-guide.md) for building a skill on them, and
[spec/spec-orchestrator.md](spec/spec-orchestrator.md) for the full behavior.

## The dashboard

**Window > Dashboard** opens a window showing every tab in every window: counts of
waiting, idle and working tabs, then a table ordered by who needs you, with each tab's
status, mission and how long it has waited. Click a row to go to that tab. An
orchestrator can add a panel and events:

```bash
montty dashboard set --file panel.html     # replace the panel with HTML
cat panel.html | montty dashboard set -
montty dashboard clear
montty dashboard event "ABC-123 moved to review"
montty dashboard open                      # bring the window up, without taking the keyboard
```

The panel is at most 256 KiB of UTF-8. The HTML is read by the CLI, from a file or
standard input, and never taken from the command line. A panel that is too large, is
not UTF-8 or cannot be read exits 64 before anything is sent. The panel is shown in a
sandbox: **no scripts run and nothing is loaded from the network**; styling works.
The window reopens, with its panel, after a restart.

## Examples

```bash
montty tab name "MR !123 fix auth"
montty tab color neutralBright,green
montty surface color "#1a7f37"
montty info | jq -r .git.branch
```

## Exit codes

| exit | meaning |
|---|---|
| 0 | ok |
| 1 | montty rejected the request (unknown surface, not in a repo, tab name over 256 characters, mission or status over 200, invalid resume command, a new-tab prompt that is too long or holds a NUL byte, a settings file that is not a JSON object, or a command that needs an orchestrator tab, a tab that does not exist or is ambiguous, a close of a working tab without `--force` or of the caller's own tab) |
| 2 | not running inside a montty pane |
| 3 | montty is not reachable: not running, or busy and refusing connections |
| 64 | usage error: unknown verb or property or flag, bad color spec, extra arguments, a `--dir` that is not a directory, a `--lines` outside 1 to 5000, a dashboard panel file that is too large, not UTF-8 or unreadable, request over 1 MiB |

## Claude Code hooks

montty learns what Claude Code is doing through Claude's hooks: they drive the
activity status and keep the resume command current. Add them to Claude Code's
user settings once:

```bash
montty install-hooks claude
montty uninstall-hooks claude
```

`install-hooks` adds a `SessionStart`, `UserPromptSubmit`, `PreToolUse`,
`Notification`, `Stop`, and `SessionEnd` entry to `~/.claude/settings.json`
(`$CLAUDE_CONFIG_DIR/settings.json` when that is set), each running:

```sh
[ -z "$MONTTY_BIN" ] || "$MONTTY_BIN" hook <event> --hooks-version <n>
```

Every montty pane sets `MONTTY_BIN` to the running app's binary, so a session
reports to the montty that owns its pane, and the entry does nothing in any
other terminal. What montty does with each event lives in that binary and
updates with montty.

`--hooks-version` is the version of the entries themselves, separate from
montty's release version. It changes only when montty needs different entries,
such as another event. When a Claude session starts with entries older than the
running montty's, Claude shows a message asking you to run
`montty install-hooks claude` again. Entries newer than the running montty say
nothing.

`install-hooks` brings montty's entries to the current set: it adds missing
ones, replaces outdated ones, and leaves current ones where they are, so
running it again is how you update. Both commands change only montty's entries
and leave every other setting and hook in place. The file keeps its key order
and Claude Code's own 2-space formatting, so the change is only the lines
montty adds or removes, and uninstalling gives back the file as it was. Before
changing the file, they save the previous one next to it as
`settings.json.montty-backup`. A symlinked settings file is written through,
so it stays a link. A file that is not a JSON object is left alone, and the
command exits 1. Claude Code reads hooks when a session starts, so sessions
already running pick them up after a restart.

Only interactive sessions report. `claude -p` and SDK sessions set
`CLAUDE_CODE_ENTRYPOINT` to something other than `cli`, and `montty hook`
ignores them, so a script or an agent's tool call running `claude -p` in a pane
cannot replace that pane's status or resume command.

## Activity status

`montty surface status` drives the same pane indicator Claude Code's hooks use,
so any long-running foreground process can report progress:

```bash
montty surface status working
just check
montty surface status idle
```

`waiting` marks the pane as needing you, and it stays marked after control
returns to the shell prompt:

```bash
just deploy && montty surface status waiting
```

A `waiting` is a pane waiting on you, so it ends when you answer: when you type
into that pane, it becomes `idle`. Nothing else ends it behind your back, not a
timer and not the terminal title changing, so a shell redrawing its prompt does
not wipe it and a question left unanswered is still there when you come back.
For Claude Code's panes a hook can also replace it: a prompt submission or a
tool run sets `working`, `Stop` sets `idle`, and `SessionEnd` clears it. `working`
and `idle` persist until something changes them.

## Resume command

A surface's resume command is typed at its prompt, without pressing Enter,
when a relaunch restores the session. You see it, can edit it, and run it with
one keystroke.

Claude Code sessions keep it current on their own: every Claude hook event sets
it to `claude --resume <session id>`, so a `/branch`, `/clear`, or `/resume`
moves it to the session you are in. Ending Claude yourself (`/exit`, Ctrl-D)
clears it. Claude ending because montty quit, the machine shut down, or its
surface closed keeps it.

Any other program can register one:

```bash
montty surface resume-command "nvim -S session.vim"
montty surface resume-command --reset
montty info | jq -r .resume_command
```

The command stays until something replaces or clears it, so a second relaunch
before you act on it offers it again. It takes one quoted value, at most 4096
characters, with no control characters: a newline would run the command
instead of waiting at the prompt, so montty rejects one with exit 1.
