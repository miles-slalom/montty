# Writing an orchestrator skill

An orchestrator is a Claude Code session, in a montty tab you have marked, that
watches your other tabs and keeps work moving between them. montty supplies the
tools; the judgment is a skill you write. This guide covers the tools, the shape of
a good skill, and a skeleton to adapt. The behavior of each command is in
[spec/spec-orchestrator.md](spec/spec-orchestrator.md) and
[montty-cli.md](montty-cli.md).

## What you have to work with

| You want to | Use |
|---|---|
| see every tab, in every window | `montty tab list --json` |
| read what a tab's terminal shows | `montty tab read <tab> --lines 200` |
| start work in a new tab | `montty tab new --name <name> --mission "..." --claude "<prompt>"` |
| close finished work | `montty tab close <tab>` |
| show a summary to the person | `montty dashboard set --file panel.html`, `dashboard event "..."` |
| know what a tab is for and doing | each tab's `mission` and `status_text`, which its own session keeps current |
| know why a tab is stuck | `waiting_reason`, from Claude's own notification |

Every one of these works only from a tab you have made an orchestrator: right-click
the tab in the sidebar and choose **Orchestrator Tab**. No session can do that for
itself, on purpose. The tab shows a badge, and the role is saved with the session.

Sessions in the other tabs are told, when they start, to keep their mission and
status current, so `tab list` is usually enough to know where things stand; reach
for `tab read` when you need evidence.

## The shape of a good skill

**Rebuild state every time; remember nothing.** Each pass, read `tab list --json`,
read your tracker, and decide from those. If the skill depends on what it did last
time, a restart, a crash or a tab closed by hand leaves it believing something
untrue. A pass that finds nothing to do should do nothing, and running it twice
should be the same as running it once.

**Name tabs so a pass can find them.** A convention such as
`<ISSUE>-ticket`, `<ISSUE>-plan`, `<ISSUE>-dev` and `<ISSUE>-review`, with a real
issue key where `ABC-123` is, lets the skill answer "does this phase have a tab?"
with an exact-name lookup and no bookkeeping. `tab new --name` also names the Claude
session after the tab, so the same name reaches that session from another one that
can message sessions by name.

**Open the successor before closing the predecessor.** When a phase ends, start the
next tab and confirm it exists in `tab list`, then close the old one. If the second
step fails, you have two tabs, not none.

**Close only what is done, and never a working tab.** `tab close` refuses a tab
whose session is working unless you pass `--force`; treat that refusal as the answer.
Close a tab when its phase's exit condition is true in the tracker *and* its activity
is not `working`. Reach for `--force` only for work you know is abandoned.

**Decide from the tracker and the tab together.** The tracker says what state the
work is in; the tab says whether the session has finished handing it over. A ticket
marked approved while its tab is still `working` is not ready to close.

**Use `tab read` as evidence, not as a feed.** Read the last 50 to 200 lines when a
tab's status text and the tracker disagree, or a tab has waited a long time. Reading
every tab every pass is slow and fills your context.

**Surface what needs a person.** A tab that is `waiting` is waiting on the user.
Put it at the top of the panel with its `waiting_reason`, and add an event when
something changes state. The dashboard already orders waiting tabs first.

**Let each tab own its own mission.** Pass `--mission` when you open a tab; after
that the session in it keeps both lines current. Do not overwrite them from the
orchestrator.

## Running it on a loop

Run the skill on an interval with `/loop`, for example every few minutes. Pick a
cadence that matches how fast the tracker changes, not how fast tabs change: tab
state is local and cheap, tracker calls are not. Keep each pass short and print
what it did, so the tab's own transcript is a log.

## The panel

`dashboard set` replaces a panel under the table. Keep it to what the table cannot
say: a pipeline, a short list of what is blocked and on whom, links as text. It is
styled HTML in a sandbox: **no scripts run and nothing loads from the network**, so
write plain markup and inline styles, and do not reference images or fonts by URL.

```html
<h3>Pipeline</h3>
<table>
  <tr><td>ABC-123</td><td>plan approved</td><td>dev in progress</td></tr>
  <tr><td>ABC-124</td><td>ticket drafted</td><td>waiting on you</td></tr>
</table>
<p style="color:#898781">Updated by the orchestrator</p>
```

Write it to a file or pipe it in; the HTML never goes on the command line:

```bash
montty dashboard set --file /tmp/panel.html
generate-panel | montty dashboard set -
montty dashboard event "ABC-123 moved to review"
```

## A skeleton to adapt

Save as `~/.claude/skills/orchestrate/SKILL.md`, then replace every line that names a
tracker or code host with a call to your own skill for it. Nothing here assumes which
ones you use.

````markdown
---
name: orchestrate
description: One pass of the orchestrator for my montty tabs. Use when asked to
  orchestrate, or on a /loop. Reads tabs and the tracker, opens and closes tabs for
  each phase of a piece of work, and refreshes the dashboard.
---

# Orchestrate

You are in a montty orchestrator tab. Do one pass, then stop.

## 1. Read the state
- `montty tab list --json` -> the tabs, with `name`, `activity`, `status_text`,
  `waiting_reason`, `mission`.
- Your tracker skill -> the items in flight and the phase each is in.

## 2. For each item, make the tabs match its phase
Phases and the tab each one has (names are `<ISSUE>-<phase>`):

| Phase in the tracker | Tab that should exist | Tab to close |
|---|---|---|
| needs a ticket written | `<ISSUE>-ticket` | |
| ticket approved | `<ISSUE>-plan` | `<ISSUE>-ticket` |
| plan approved | `<ISSUE>-dev` | `<ISSUE>-plan` |
| change request open | `<ISSUE>-review` | `<ISSUE>-dev` |
| merged | | `<ISSUE>-review` |

For each row:
1. If the tab that should exist is missing, open it, and check it is in `tab list`:
   `montty tab new --name <ISSUE>-<phase> --mission "<one line>" --claude "<brief>"`
2. Only then, if the tab to close exists and its `activity` is not `working`:
   `montty tab close <ISSUE>-<oldphase>`. If it is working, leave it and say so.
3. Do the tracker updates this phase calls for, using your tracker skill.

## 3. Look into anything odd
If a tab has been `waiting` for a long time, or its `status_text` and the tracker
disagree, run `montty tab read <tab> --lines 100` and decide whether to leave it,
ask the user, or tell the tab. Do not edit another tab's mission or status.

## 4. Refresh the dashboard
Write `/tmp/panel.html`: items grouped by phase, anything blocked first, with what it
waits on. Then `montty dashboard set --file /tmp/panel.html`, and
`montty dashboard event "<what changed this pass>"` for each change you made.

## 5. Report
Say in a few lines what you opened, closed and changed, and what is waiting on the user.
````

## Things that go wrong

- **A name that matches two tabs.** Names are matched exactly and a duplicate is
  refused as ambiguous. If your convention can produce one, use the id from `tab list`.
- **A phase with no exit condition.** If the skill cannot say when a phase is done,
  tabs pile up. Write the condition down in the table.
- **Closing on the tab's word alone.** A session can say "done" and be wrong. Check
  the tracker too.
- **Assuming the dashboard is open.** `dashboard set` works either way and the panel
  is saved, but the person only sees it with the window open. `dashboard open` brings
  it up without taking the keyboard.
- **A long panel.** It is capped at 256 KiB and refused whole if over. Keep it short
  enough to read at a glance.
