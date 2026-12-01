// ABOUTME: The montty command-line client, reached from main.swift when argv
// ABOUTME: looks like a command rather than an app launch. Talks to MONTTY_SOCKET.

import Foundation

enum ControlCLI {
    static func run(arguments: [String]) -> Never {
        // A montty that closes the connection mid-write has to read as an
        // error, not as a killed process. The process-wide ignore ghostty_init
        // installs is not in play here: this path never creates NSApplication.
        signal(SIGPIPE, SIG_IGN)

        let invocation = parseOrExit(arguments)
        runIfPaneless(invocation)

        let environment = ProcessInfo.processInfo.environment
        guard let surface = environment["MONTTY_SURFACE_ID"], !surface.isEmpty else {
            // A hook fired outside montty is normal, not an error worth surfacing to
            // Claude Code.
            if case .hook = invocation { exit(ExitCode.ok.rawValue) }
            fail("not running inside a montty pane", .notInPane)
        }

        let socketPath = AppIdentity.current.socketPath(
            environment: environment, temporaryDirectory: NSTemporaryDirectory()
        )

        switch invocation {
        case .version, .help, .installHooks, .uninstallHooks:
            fatalError("\(invocation) already exited above; it needs no surface")
        case .showColor(let scope):
            runShowColor(scope: scope, surface: surface, socketPath: socketPath)
        case .showTabText(let field):
            runShowTabText(field, surface: surface, socketPath: socketPath)
        case .listTabs(let json):
            runListTabs(json: json, surface: surface, socketPath: socketPath)
        case .setDashboardPanel(let source):
            runSetDashboardPanel(source, surface: surface, socketPath: socketPath)
        case .openTab(let spec, let json):
            runOpenTab(spec, json: json, surface: surface, socketPath: socketPath)
        case .hook(let event, let hooksVersion):
            runHook(event: event, hooksVersion: hooksVersion, surface: surface, socketPath: socketPath)
        case .control(let command):
            runControl(command: command, surface: surface, socketPath: socketPath)
        }
    }

    /// Runs and exits for the invocations that need no montty pane; returns
    /// for every other one.
    private static func runIfPaneless(_ invocation: ParsedInvocation) {
        switch invocation {
        case .version:
            print(version())
            exit(ExitCode.ok.rawValue)
        case .help:
            print(ControlArgs.usage)
            exit(ExitCode.ok.rawValue)
        case .installHooks(let agent):
            runHookSettings(agent: agent, install: true)
        case .uninstallHooks(let agent):
            runHookSettings(agent: agent, install: false)
        case .control, .showColor, .showTabText, .listTabs, .openTab, .setDashboardPanel, .hook:
            return
        }
    }

    /// The app's own marketing version, falling back only when the bundle
    /// genuinely has none (an unbundled or malformed build).
    private static func version() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            ?? "montty (development build)"
    }

    /// Parses argv into an invocation, exiting with the usage error text on
    /// any failure so every caller sees a fully resolved grammar.
    private static func parseOrExit(_ arguments: [String]) -> ParsedInvocation {
        switch ControlArgs.parse(arguments) {
        case .success(let parsed):
            return parsed
        case .failure(let error):
            fail("\(usageErrorDetail(error))\n\n\(ControlArgs.usage)", .usage)
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func usageErrorDetail(_ error: ControlArgs.UsageError) -> String {
        switch error {
        case .noArguments: return "no arguments"
        case .unknownScope(let value): return "unknown scope \"\(value)\""
        case .unknownProperty(let value): return "unknown property \"\(value)\""
        case .unknownStatus(let value): return "unknown status \"\(value)\""
        case .missingValue(let value): return "\(value) needs a value"
        case .badColor(let value): return "not a color: \"\(value)\" (use a palette name or #rrggbb)"
        case .tooManyStops: return "at most \(PaneTint.maxStops) comma-separated stops"
        case .badTintStrength(let value):
            return "not a number between \(SurfaceTintStrength.range.lowerBound) and "
                + "\(SurfaceTintStrength.range.upperBound): \"\(value)\""
        case .unexpectedArgument(let value):
            return "unexpected argument \"\(value)\"; quote a value that contains spaces"
        case .unknownFlag(let value): return "unknown flag \"\(value)\""
        case .unknownAgent(let value): return "unknown agent \"\(value)\" (supported: claude)"
        case .badLineCount(let value):
            return "not a line count between 1 and \(ScreenText.maxLines): \"\(value)\""
        }
    }

    /// Claude Code delivers its payload on stdin; forward the cwd, session id,
    /// and end reason it reports, for interactive sessions only. At session
    /// start, tell the user when the installed entries are out of date. Best
    /// effort: never make a montty-less environment look broken.
    private static func runHook(event: String, hooksVersion: Int?, surface: String, socketPath: String) -> Never {
        let entrypoint = ProcessInfo.processInfo.environment["CLAUDE_CODE_ENTRYPOINT"]
        guard ClaudeHooks.reportsSession(entrypoint: entrypoint) else { exit(ExitCode.ok.rawValue) }
        if event == "session-start" {
            let context = sessionContext(surface: surface, socketPath: socketPath)
            if let reply = ClaudeHooks.sessionStartReply(installedVersion: hooksVersion, context: context) {
                print(reply)
            }
        }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let payload = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any]
        var message: [String: Any] = ["event": event, "surface": surface]
        for key in ["cwd", "session_id", "reason", "message"] {
            if let value = payload?[key] as? String, !value.isEmpty { message[key] = value }
        }
        if let payload = try? JSONSerialization.data(withJSONObject: message) {
            _ = ControlTransport.roundTrip(payload, socketPath: socketPath, expectReply: false)
        }
        exit(ExitCode.ok.rawValue)
    }

    /// Adds or removes montty's hooks in Claude Code's user settings. Runs from
    /// any terminal, since it only edits a file. The previous file is kept
    /// next to it as a backup whenever it changes.
    /// The tab this session started in, from montty. Best effort: a hook that
    /// cannot reach montty just gives the session no context.
    private static func sessionContext(surface: String, socketPath: String) -> SessionContext? {
        let request = ControlRequest(surface: surface, command: .info)
        guard let payload = try? request.encoded(),
              case .success(let reply) = ControlTransport.roundTrip(payload, socketPath: socketPath, expectReply: true),
              let info = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any],
              info["ok"] as? Bool == true else { return nil }
        return SessionContext(info: info)
    }

    private static func runHookSettings(agent: HookAgent, install: Bool) -> Never {
        let url = claudeSettingsURL()
        let original = FileManager.default.contents(atPath: url.path)
        var settings = JSONValue.object([])
        if let original {
            guard let text = String(data: original, encoding: .utf8),
                  let parsed = JSONValue.parse(text), case .object = parsed else {
                fail("\(url.path) is not a JSON object; left it unchanged", .rejected)
            }
            settings = parsed
        }
        let updated = install
            ? ClaudeHooks.installing(into: settings)
            : ClaudeHooks.uninstalling(from: settings)

        if updated == settings && (original != nil || !install) {
            print(install ? "montty hooks already current in \(url.path)" : "no montty hooks in \(url.path)")
            exit(ExitCode.ok.rawValue)
        }
        let endsWithNewline = original.map { $0.last == UInt8(ascii: "\n") } ?? true
        let output = updated.formatted() + (endsWithNewline ? "\n" : "")
        writeSettings(Data(output.utf8), to: url, replacing: original)
        if install {
            print("installed montty hooks version \(ClaudeHooks.version) in \(url.path)")
            print("Claude sessions started from now on report to montty; restart running ones to include them")
        } else {
            print("removed montty hooks from \(url.path)")
        }
        exit(ExitCode.ok.rawValue)
    }

    /// Claude Code's user settings file, honoring CLAUDE_CONFIG_DIR as Claude
    /// does. A symlinked file is written through, so a settings file kept in a
    /// dotfiles repository stays a link.
    private static func claudeSettingsURL() -> URL {
        let configured = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? ""
        let directory = configured.isEmpty ? NSHomeDirectory() + "/.claude" : configured
        return URL(fileURLWithPath: directory)
            .appendingPathComponent("settings.json")
            .resolvingSymlinksInPath()
    }

    private static func writeSettings(_ output: Data, to url: URL, replacing original: Data?) {
        do {
            if let original {
                try original.write(to: URL(fileURLWithPath: url.path + ".montty-backup"), options: .atomic)
            }
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try output.write(to: url, options: .atomic)
        } catch {
            fail("could not write \(url.path): \(error.localizedDescription)", .rejected)
        }
    }

    /// Reads the colors back through the existing info command, so no new
    /// wire verb is needed. A scope with no override of its own reports what
    /// it inherits instead, since that is what the pane actually renders.
    private static func runShowTabText(
        _ field: TabTextField, surface: String, socketPath: String
    ) -> Never {
        let info = requestInfo(surface: surface, socketPath: socketPath)
        let key = field == .mission ? "mission" : "status_text"
        print(info[key] as? String ?? "")
        exit(ExitCode.ok.rawValue)
    }

    private static func runShowColor(
        scope: ControlScope, surface: String, socketPath: String
    ) -> Never {
        let info = requestInfo(surface: surface, socketPath: socketPath)
        let scopes = info["scopes"] as? [String: Any]
        let own = (scopes?[scope.rawValue] as? [String: Any])?["stops"] as? [String]
        if let own {
            print(own.joined(separator: ","))
        } else {
            let effective = (info["effective"] as? [String: Any])?["stops"] as? [String]
            print("not set (effective \(effective?.joined(separator: ",") ?? "none"))")
        }
        exit(ExitCode.ok.rawValue)
    }

    /// The info reply as a raw dictionary. `ControlInfo` is not decoded here:
    /// it is encoded with a snake-case strategy that renders `surfaceID` as
    /// `surface_id`, and the matching decode strategy restores that as
    /// `surfaceId`, which no longer matches the property.
    private static func requestInfo(surface: String, socketPath: String) -> [String: Any] {
        sendRequest(.info, surface: surface, socketPath: socketPath).parsed
    }

    /// Sends one command and returns montty's reply, as bytes and parsed. Exits
    /// with the reason when montty is not reachable or refuses the command.
    private static func sendRequest(
        _ command: ControlCommand, surface: String, socketPath: String
    ) -> (data: Data, parsed: [String: Any]) {
        let request = ControlRequest(surface: surface, command: resolvingDirectory(of: command))
        guard let payload = try? request.encoded() else {
            fail("could not encode the request", .usage)
        }
        guard payload.count <= ControlTransport.maxRequestBytes else {
            fail("request is larger than \(ControlTransport.maxRequestBytes) bytes", .usage)
        }
        let reply: Data
        switch ControlTransport.roundTrip(payload, socketPath: socketPath, expectReply: true) {
        case .success(let data) where !data.isEmpty:
            reply = data
        case .success:
            fail(ControlTransportError.disconnected.message, .notRunning)
        case .failure(let error):
            fail(error.message, .notRunning)
        }
        let parsed = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any]
        guard let parsed, parsed["ok"] as? Bool == true else {
            fail(parsed?["error"] as? String ?? "request rejected", .rejected)
        }
        return (reply, parsed)
    }

    /// A `--dir` is relative to where the caller ran this, which the app cannot
    /// know, so it is made absolute here, and refused if nothing is there.
    private static func resolvingDirectory(of command: ControlCommand) -> ControlCommand {
        guard case .newTab(let spec) = command, spec.directory != nil else { return command }
        let resolved = spec.resolvingDirectory(
            cwd: FileManager.default.currentDirectoryPath, home: NSHomeDirectory()
        )
        var isDirectory: ObjCBool = false
        guard let path = resolved.directory,
              FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            fail("not a directory: \(spec.directory ?? "")", .usage)
        }
        return .newTab(resolved)
    }

    private static func runControl(command: ControlCommand, surface: String, socketPath: String) -> Never {
        let reply = sendRequest(command, surface: surface, socketPath: socketPath)
        switch command {
        case .info:
            FileHandle.standardOutput.write(reply.data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        case .readTab:
            print(reply.parsed["text"] as? String ?? "")
        case .closeTab:
            print("closed \(reply.parsed["tab_id"] as? String ?? "")")
        default:
            break
        }
        exit(ExitCode.ok.rawValue)
    }

    /// `dashboard set`: reads the HTML here, where the file and standard input are, and sends it whole.
    private static func runSetDashboardPanel(_ source: PanelSource, surface: String, socketPath: String) -> Never {
        let data: Data
        switch source {
        case .standardInput:
            data = FileHandle.standardInput.readDataToEndOfFile()
        case .file(let path):
            guard let contents = FileManager.default.contents(atPath: path) else {
                fail("cannot read \(path)", .usage)
            }
            data = contents
        }
        switch PanelSource.validate(data) {
        case .failure(.tooLarge(let bytes)):
            fail("panel is \(bytes) bytes; the limit is \(DashboardState.maxPanelBytes)", .usage)
        case .failure(.notText):
            fail("panel is not UTF-8 text", .usage)
        case .success(let html):
            _ = sendRequest(.dashboard(.set(html: html)), surface: surface, socketPath: socketPath)
            exit(ExitCode.ok.rawValue)
        }
    }

    /// `tab new`: the id of the tab that opened, so the caller can address it.
    private static func runOpenTab(_ spec: NewTab, json: Bool, surface: String, socketPath: String) -> Never {
        let reply = sendRequest(.newTab(spec), surface: surface, socketPath: socketPath)
        if json {
            FileHandle.standardOutput.write(reply.data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } else {
            print(reply.parsed["tab_id"] as? String ?? "")
        }
        exit(ExitCode.ok.rawValue)
    }

    /// `tab list`: the reply as JSON for a program, or a table for a person.
    private static func runListTabs(json: Bool, surface: String, socketPath: String) -> Never {
        let reply = sendRequest(.listTabs, surface: surface, socketPath: socketPath)
        if json {
            FileHandle.standardOutput.write(reply.data)
            FileHandle.standardOutput.write(Data("\n".utf8))
            exit(ExitCode.ok.rawValue)
        }
        guard let tabs = TabListEntry.decodeReply(reply.data) else {
            fail("montty sent a tab list this client cannot read", .rejected)
        }
        print(TabListFormatter.table(tabs))
        exit(ExitCode.ok.rawValue)
    }

    private static func fail(_ message: String, _ code: ExitCode) -> Never {
        FileHandle.standardError.write(Data("montty: \(message)\n".utf8))
        exit(code.rawValue)
    }
}
