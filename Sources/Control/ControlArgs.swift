// ABOUTME: Translates montty's argv into a ControlCommand without touching the
// ABOUTME: environment or the network, so the whole grammar is unit-testable.

import Foundation

enum ParsedInvocation: Equatable {
    case control(ControlCommand)
    /// `montty <scope> color` with no value: print what that scope resolves to.
    case showColor(ControlScope)
    /// `montty tab mission` or `montty tab status` with no value: print it.
    case showTabText(TabTextField)
    /// `montty dashboard set`: replace the panel with HTML the CLI reads from this source.
    case setDashboardPanel(PanelSource)
    /// `montty tab new`, with whether to print the reply as JSON.
    case openTab(NewTab, json: Bool)
    /// `montty tab list`: every tab in every window, as a table or as JSON.
    case listTabs(json: Bool)
    /// A Claude Code hook event name, forwarded on the legacy wire format,
    /// with the version of the installed entry that ran it, when it says.
    case hook(event: String, hooksVersion: Int?)
    case installHooks(HookAgent)
    case uninstallHooks(HookAgent)
    case version
    case help
}

/// The two free-text lines a tab carries.
enum TabTextField: Equatable {
    case mission, status
}

/// An agent whose own settings `montty install-hooks` knows how to edit.
enum HookAgent: String, Equatable {
    case claude
}

enum ExitCode: Int32 {
    // swiftlint:disable:next identifier_name
    case ok = 0
    case rejected = 1
    case notInPane = 2
    case notRunning = 3
    case usage = 64
}

enum ControlArgs {
    enum UsageError: Error, Equatable {
        case noArguments
        case unknownScope(String)
        case unknownProperty(String)
        case unknownStatus(String)
        case missingValue(String)
        case badColor(String)
        case tooManyStops
        case badTintStrength(String)
        case unexpectedArgument(String)
        case unknownFlag(String)
        case unknownAgent(String)
        case badLineCount(String)
    }

    static var usage: String {
        """
        usage: montty <scope> <property> <value>

          montty surface color <spec>      montty surface color --reset
          montty tab     color <spec>      montty tab     color --reset
          montty repo    color <spec>      montty repo    color --reset
          montty <scope> color             prints what that scope resolves to
          montty tab     name  <text>      montty tab     name  --reset
          montty tab     mission <text>    montty tab     mission --reset
          montty tab     status  <text>    montty tab     status  --reset
          montty tab     new   [--dir <path>] [--name <text>] [--focus]
                               [--claude <prompt>] [--mission <text>] [--json]
                               [--session-name <text>] [--no-session-name]
          montty tab     list  [--json]
          montty tab     read  <tab> [--surface <id>] [--lines <n>]
          montty tab     close <tab> [--force]
          montty dashboard open | clear | event <text>
          montty dashboard set --file <path>    montty dashboard set -
          montty surface status <working|waiting|idle|clear>
          montty surface resume-command <cmd>
                                           montty surface resume-command --reset
          montty hook <event>
          montty install-hooks claude      montty uninstall-hooks claude
          montty tint-strength <value>     montty tint-strength --reset
          montty info
          montty --version                 montty -v
          montty --help                    montty -h

        `tab new` opens a tab beside the one that ran it and leaves you where you
        are unless --focus is given. --claude runs claude in it, seeded with
        <prompt> (an empty prompt runs it unseeded), and names that session after
        the tab unless --session-name picks another or --no-session-name opts out.
        --mission sets the tab's mission. It prints the new tab's id, or with --json
        the id of the tab and of its pane.

        `tab mission` is one line on what a tab is for, and `tab status` one line on
        what it is doing now or waiting for, at most \(TabText.maxCharacters) characters each. With no
        value they print the current text. `surface status` is the separate
        working/waiting/idle indicator.

        `tab list`, `tab read` and `tab close` act on the other tabs, in every window,
        and work only from a tab the user has made an orchestrator. <tab> is a tab id,
        an id prefix of at least eight characters, or an exact name. `tab read` prints
        the last --lines lines of the focused pane, or of the pane --surface names:
        \(ScreenText.defaultLines) by default, at most \(ScreenText.maxLines). `tab close` refuses a tab whose
        session is working unless --force is given, and never closes the tab that ran it.

        `dashboard` drives the window that shows every tab at once, and works only from an
        orchestrator tab. `set` replaces the panel under the table with HTML read from a file
        or standard input, at most \(DashboardState.maxPanelBytes / 1024) KB; it is shown with no
        scripts and no network. `event` adds a line to the recent-events feed.

        <spec> is 1 to 3 comma-separated stops. A stop is a palette name
        (green, brightMagenta, neutralBright) or a six-digit hex value with
        or without a leading #.

        <value> for tint-strength is between \(SurfaceTintStrength.range.lowerBound) and \
        \(SurfaceTintStrength.range.upperBound); the default is \(SurfaceTintStrength.default).

        palette names:
        \(colorNameList)
        """
    }

    /// Every palette name paired with its bright counterpart, matching the
    /// grouping `TabColor.hueFamily` already draws. `gray` has no bright
    /// pair, so it stands alone.
    private static let pairedColorNames: [(TabColor, TabColor)] = [
        (.red, .brightRed), (.green, .brightGreen), (.yellow, .brightYellow),
        (.blue, .brightBlue), (.magenta, .brightMagenta), (.cyan, .brightCyan),
        (.neutral, .neutralBright)
    ]

    private static func swatch(_ color: TabColor) -> String {
        "\u{1B}[\(color.ansiCode)m\u{25A0}\u{1B}[0m"
    }

    private static var colorNameList: String {
        let rows = pairedColorNames.map { base, bright -> String in
            let name = base.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)
            return "  \(swatch(base)) \(name)\(swatch(bright)) \(bright.rawValue)"
        }
        return (rows + ["  \(swatch(.gray)) gray"]).joined(separator: "\n")
    }

    /// Flags montty answers itself. Every other flag belongs to macOS.
    private static let ownFlags: Set<String> = ["--version", "-v", "--help", "-h"]

    /// True when montty should handle these arguments as a command rather than
    /// launch the GUI. Any first argument that is not a flag is montty's own
    /// grammar, so a mistyped verb becomes a usage error instead of a second
    /// app instance fighting the first over the socket and the session file.
    /// Flags montty does not define are macOS launch arguments
    /// (`-psn_0_12345`, `-NSDocumentRevisionsDebugMode`), and those launch the
    /// GUI, as does an empty argument list.
    static func isInvocation(_ arguments: [String]) -> Bool {
        guard let first = arguments.first else { return false }
        guard first.hasPrefix("-") else { return true }
        return ownFlags.contains(first)
    }

    // swiftlint:disable:next cyclomatic_complexity
    static func parse(_ arguments: [String]) -> Result<ParsedInvocation, UsageError> {
        guard let first = arguments.first else { return .failure(.noArguments) }

        if let topLevel = parseTopLevel(first, arguments: arguments) {
            return topLevel
        }

        guard let scope = ControlScope(rawValue: first) else {
            return .failure(.unknownScope(first))
        }
        guard arguments.count >= 2 else { return .failure(.missingValue("property")) }
        if arguments.count > 3 { return .failure(.unexpectedArgument(arguments[3])) }
        let property = arguments[1]
        let value = arguments.count >= 3 ? arguments[2] : nil

        switch (scope, property) {
        case (_, "color"):
            return parseColor(scope: scope, value: value)
        case (.tab, "name"):
            return parseName(value)
        case (.tab, "mission"):
            return parseTabText(value, field: .mission)
        case (.tab, "status"):
            return parseTabText(value, field: .status)
        case (.surface, "status"):
            return parseStatus(value)
        case (.surface, "resume-command"):
            return parseResumeCommand(value)
        default:
            return .failure(.unknownProperty(property))
        }
    }

    /// Handles the invocations that stand outside the scope/property/value
    /// grammar. Returns nil when `first` is not one of those keywords, so the
    /// caller falls through to scope parsing.
    private static func parseTopLevel(
        _ first: String, arguments: [String]
    ) -> Result<ParsedInvocation, UsageError>? {
        switch first {
        case "--version", "-v":
            return exactly(1, of: arguments, is: .version)
        case "--help", "-h":
            return exactly(1, of: arguments, is: .help)
        case "info":
            return exactly(1, of: arguments, is: .control(.info))
        case "hook":
            guard arguments.count >= 2 else { return .failure(.missingValue("hook")) }
            return .success(.hook(event: arguments[1], hooksVersion: hooksVersion(in: arguments)))
        case "install-hooks", "uninstall-hooks":
            return parseHookSettings(first, arguments: arguments)
        case "tab" where arguments.count >= 2 && tabVerbs.contains(arguments[1]):
            return parseTabVerb(arguments[1], Array(arguments.dropFirst(2)))
        case "tint-strength":
            return parseTintStrength(arguments: arguments)
        case "dashboard":
            return parseDashboard(Array(arguments.dropFirst()))
        default:
            return nil
        }
    }

    /// The `tab` verbs that take flags of their own rather than one value.
    private static let tabVerbs: Set<String> = ["new", "list", "read", "close"]

    private static func parseTabVerb(_ verb: String, _ rest: [String]) -> Result<ParsedInvocation, UsageError> {
        switch verb {
        case "new": return parseNewTab(rest)
        case "list": return parseListTabs(rest)
        case "read": return parseReadTab(rest)
        default: return parseCloseTab(rest)
        }
    }

    /// Hook entries are written by whichever montty installed them, which can
    /// be newer than the one running, so `hook` reads `--hooks-version` and
    /// skips every argument it does not know rather than failing a hook.
    private static func hooksVersion(in arguments: [String]) -> Int? {
        guard let flag = arguments.firstIndex(of: "--hooks-version"), flag + 1 < arguments.count else {
            return nil
        }
        return Int(arguments[flag + 1])
    }

    private static func parseHookSettings(
        _ verb: String, arguments: [String]
    ) -> Result<ParsedInvocation, UsageError> {
        guard arguments.count >= 2 else { return .failure(.missingValue(verb)) }
        guard let agent = HookAgent(rawValue: arguments[1]) else {
            return .failure(.unknownAgent(arguments[1]))
        }
        let invocation: ParsedInvocation = verb == "install-hooks"
            ? .installHooks(agent) : .uninstallHooks(agent)
        return exactly(2, of: arguments, is: invocation)
    }

    private static func parseTintStrength(arguments: [String]) -> Result<ParsedInvocation, UsageError> {
        guard arguments.count >= 2 else { return .failure(.missingValue("tint-strength")) }
        guard arguments.count <= 2 else { return .failure(.unexpectedArgument(arguments[2])) }
        let value = arguments[1]
        if value == "--reset" {
            return .success(.control(.setTintStrength(SurfaceTintStrength.default)))
        }
        guard let strength = Double(value), SurfaceTintStrength.range.contains(strength) else {
            return .failure(.badTintStrength(value))
        }
        return .success(.control(.setTintStrength(strength)))
    }

    /// Every invocation has a fixed arity. An argument past it means the caller
    /// left a value unquoted, and parsing the prefix would silently apply a
    /// different command than the one they typed.
    private static func exactly(
        _ count: Int, of arguments: [String], is invocation: ParsedInvocation
    ) -> Result<ParsedInvocation, UsageError> {
        arguments.count > count
            ? .failure(.unexpectedArgument(arguments[count]))
            : .success(invocation)
    }

    private static func parseColor(
        scope: ControlScope, value: String?
    ) -> Result<ParsedInvocation, UsageError> {
        guard let value else { return .success(.showColor(scope)) }
        if value == "--reset" { return .success(.control(.clearColor(scope: scope))) }
        return parseTint(value).map { .control(.setColor(scope: scope, tint: $0)) }
    }

    /// `tab new` takes its options as flags in any order. A flag's value is the
    /// argument after it, whatever it looks like, since a prompt is free text.
    private static func parseDashboard(_ rest: [String]) -> Result<ParsedInvocation, UsageError> {
        guard let verb = rest.first else { return .failure(.missingValue("dashboard")) }
        let operands = Array(rest.dropFirst())
        switch verb {
        case "open", "clear":
            if let extra = operands.first { return .failure(.unexpectedArgument(extra)) }
            return .success(.control(.dashboard(verb == "open" ? .open : .clear)))
        case "event":
            guard let text = operands.first else { return .failure(.missingValue("event")) }
            if operands.count > 1 { return .failure(.unexpectedArgument(operands[1])) }
            return .success(.control(.dashboard(.event(text))))
        case "set":
            return parseDashboardSet(operands)
        default:
            return .failure(.unknownProperty(verb))
        }
    }

    /// `set --file <path>` or `set -`, never both and never the HTML itself on the command line, where
    /// it would be at the mercy of the shell's quoting.
    private static func parseDashboardSet(_ operands: [String]) -> Result<ParsedInvocation, UsageError> {
        guard let first = operands.first else { return .failure(.missingValue("--file or -")) }
        if first == "-" {
            if operands.count > 1 { return .failure(.unexpectedArgument(operands[1])) }
            return .success(.setDashboardPanel(.standardInput))
        }
        guard first == "--file" else { return .failure(.unexpectedArgument(first)) }
        guard operands.count >= 2 else { return .failure(.missingValue("--file")) }
        if operands.count > 2 { return .failure(.unexpectedArgument(operands[2])) }
        return .success(.setDashboardPanel(.file(operands[1])))
    }

    private static let newTabFlags: Set<String> = [
        "--dir", "--name", "--claude", "--focus", "--mission", "--session-name", "--no-session-name", "--json"
    ]

    private static func parseNewTab(_ flags: [String]) -> Result<ParsedInvocation, UsageError> {
        var spec = NewTab()
        var json = false
        var seen = Set<String>()
        var index = 0
        while index < flags.count {
            let flag = flags[index]
            index += 1
            guard newTabFlags.contains(flag) else {
                return .failure(flag.hasPrefix("-") ? .unknownFlag(flag) : .unexpectedArgument(flag))
            }
            guard seen.insert(flag).inserted, !namesAndUnnamesSession(seen) else {
                return .failure(.unexpectedArgument(flag))
            }
            switch flag {
            case "--focus": spec.focus = true
            case "--json": json = true
            case "--no-session-name": spec.unnamedSession = true
            default:
                guard index < flags.count else { return .failure(.missingValue(flag)) }
                setNewTabValue(flag, flags[index], in: &spec)
                index += 1
            }
        }
        return .success(.openTab(spec, json: json))
    }

    /// A session is either named or deliberately not, never both.
    private static func namesAndUnnamesSession(_ seen: Set<String>) -> Bool {
        seen.contains("--session-name") && seen.contains("--no-session-name")
    }

    /// A flag's value is the argument after it, whatever it looks like, since a
    /// prompt is free text.
    private static func setNewTabValue(_ flag: String, _ value: String, in spec: inout NewTab) {
        switch flag {
        case "--dir": spec.directory = value
        case "--name": spec.name = value
        case "--mission": spec.mission = value
        case "--session-name": spec.sessionName = value
        default: spec.claudePrompt = value
        }
    }

    private static func parseListTabs(_ flags: [String]) -> Result<ParsedInvocation, UsageError> {
        var json = false
        for flag in flags {
            guard flag == "--json" else {
                return .failure(flag.hasPrefix("-") ? .unknownFlag(flag) : .unexpectedArgument(flag))
            }
            json = true
        }
        return .success(.listTabs(json: json))
    }

    /// `tab read <tab> [--surface <id>] [--lines <n>]`. The tab is the one
    /// argument that is not a flag; a flag's value is the argument after it.
    private static func parseReadTab(_ arguments: [String]) -> Result<ParsedInvocation, UsageError> {
        var tab: String?
        var request = TabReadRequest(tab: "")
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            switch argument {
            case "--surface", "--lines":
                guard index < arguments.count else { return .failure(.missingValue(argument)) }
                let value = arguments[index]
                index += 1
                if argument == "--surface" {
                    request.surface = value
                } else {
                    guard let count = Int(value), (1...ScreenText.maxLines).contains(count) else {
                        return .failure(.badLineCount(value))
                    }
                    request.lines = count
                }
            case _ where argument.hasPrefix("-"):
                return .failure(.unknownFlag(argument))
            default:
                guard tab == nil else { return .failure(.unexpectedArgument(argument)) }
                tab = argument
            }
        }
        guard let tab else { return .failure(.missingValue("tab")) }
        request.tab = tab
        return .success(.control(.readTab(request)))
    }

    private static func parseCloseTab(_ arguments: [String]) -> Result<ParsedInvocation, UsageError> {
        var tab: String?
        var force = false
        for argument in arguments {
            if argument == "--force" {
                force = true
            } else if argument.hasPrefix("-") {
                return .failure(.unknownFlag(argument))
            } else if tab == nil {
                tab = argument
            } else {
                return .failure(.unexpectedArgument(argument))
            }
        }
        guard let tab else { return .failure(.missingValue("tab")) }
        return .success(.control(.closeTab(TabCloseRequest(tab: tab, force: force))))
    }

    private static func parseName(_ value: String?) -> Result<ParsedInvocation, UsageError> {
        guard let value else { return .failure(.missingValue("name")) }
        if value == "--reset" { return .success(.control(.clearName)) }
        return .success(.control(.setName(value)))
    }

    private static func parseTabText(
        _ value: String?, field: TabTextField
    ) -> Result<ParsedInvocation, UsageError> {
        guard let value else { return .success(.showTabText(field)) }
        let text: String? = value == "--reset" ? nil : value
        return .success(.control(field == .mission ? .setMission(text) : .setStatusText(text)))
    }

    private static func parseResumeCommand(_ value: String?) -> Result<ParsedInvocation, UsageError> {
        guard let value else { return .failure(.missingValue("resume-command")) }
        if value == "--reset" { return .success(.control(.setResumeCommand(nil))) }
        return .success(.control(.setResumeCommand(value)))
    }

    private static func parseStatus(_ value: String?) -> Result<ParsedInvocation, UsageError> {
        guard let value else { return .failure(.missingValue("status")) }
        switch value {
        case "working": return .success(.control(.setStatus(.working)))
        case "waiting": return .success(.control(.setStatus(.waiting)))
        case "idle":    return .success(.control(.setStatus(.idle)))
        case "clear":   return .success(.control(.setStatus(nil)))
        default:        return .failure(.unknownStatus(value))
        }
    }

    private static func parseTint(_ spec: String) -> Result<PaneTint, UsageError> {
        let parts = spec.components(separatedBy: ",")
        guard parts.count <= PaneTint.maxStops else { return .failure(.tooManyStops) }

        var stops: [TintStop] = []
        for part in parts {
            guard let stop = TintStop.parse(part) else { return .failure(.badColor(part)) }
            stops.append(stop)
        }
        guard !stops.isEmpty else { return .failure(.badColor(spec)) }
        return .success(PaneTint(stops: stops))
    }
}
