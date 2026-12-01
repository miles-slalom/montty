# montty

A macOS terminal where one process owns several windows, each holding tabs that
split into terminal surfaces, and that restores all of it on relaunch.

## Language

**Surface**:
One terminal region inside a tab, running its own shell.
_Avoid_: Pane, leaf

**Resume Command**:
The shell command a surface offers to re-run when montty restores it, so the
program that was running there can pick up where it left off.
_Avoid_: Restart command, startup command

**Mission**:
The one line a tab carries about what it is for, written by the session running in it.
Not the same as its status text.
_Avoid_: Goal, description

**Status text**:
The one line a tab carries about what it is doing now or, when stuck, exactly what it
waits for. Distinct from the activity state (working, waiting, idle) that drives the
sidebar icon.
_Avoid_: Status, when the activity state could be meant

**Orchestrator**:
A tab the user has marked so that a session in it may list, read and close the other
tabs, open new ones and drive the dashboard. Only the user grants the role.
_Avoid_: Manager, supervisor, controller

**Dashboard**:
The one window showing every tab in every window at once, plus the panel and events an
orchestrator writes.
_Avoid_: Overview, monitor
