// ABOUTME: JSON envelope for the montty control socket: one versioned request
// ABOUTME: per connection, one response, then close.

import Foundation

enum ControlWire {
    /// Bumped only when the envelope shape changes incompatibly.
    static let version = 1

    /// Longest tab name a client may set. A tab name is a sidebar label, and a
    /// row shows a few dozen characters, so 256 is room for a full pull request
    /// title with decoration. Past that the value is not a label, and every one
    /// of its characters is re-encoded into the session file on each autosave.
    static let maxNameCharacters = 256
}

/// The one request that reaches no tab and changes nothing: it asks only
/// whether a montty is on the other end of a socket. A startup guard uses it to
/// tell a running montty apart from a socket file left by a crash or from
/// another program squatting on the path.
enum ControlPing {
    static let command = "ping"

    /// What a client sends. No surface, because being alive is a property of
    /// the process rather than of a pane.
    static let request = Data(#"{"cmd":"\#(command)","v":\#(ControlWire.version)}"#.utf8)

    /// True when `data` asks for liveness. The server checks this before
    /// decoding a request, which requires a surface and so would call a ping
    /// malformed.
    static func isRequest(_ data: Data) -> Bool {
        root(of: data)?["cmd"] as? String == command
    }

    /// True when `data` is the answer a montty that knows the ping gives. A
    /// server that predates it answers `ok: false`, so the caller reads no
    /// montty rather than failing.
    static func isReply(_ data: Data) -> Bool {
        root(of: data)?["ok"] as? Bool == true
    }

    private static func root(of data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// One request carries exactly one command, matching one ControlCommand.
struct ControlRequest: Equatable {
    let surface: String
    let command: ControlCommand

    enum DecodeFailure: Error, Equatable {
        case malformed
        case unsupportedVersion
        /// A name past `ControlWire.maxNameCharacters`. Rejected rather than
        /// truncated, so a caller is never told a name it never chose is set.
        case nameTooLong
        /// A resume command that is empty, past `ResumeCommand.maxCharacters`,
        /// or holds a control character that would act on its own when typed.
        case invalidResumeCommand
        /// A new-tab request whose directory is not absolute or whose prompt
        /// cannot be an environment variable.
        case invalidNewTab
        /// A mission or status text past `TabText.maxCharacters`. Rejected
        /// rather than truncated, for the same reason as `nameTooLong`.
        case textTooLong
        /// A list, read or close request with no tab named, or a line count
        /// outside `1...ScreenText.maxLines`.
        case invalidTabRequest
        /// A dashboard command with no known action, or without the text it needs.
        case invalidDashboard
        /// A panel past `DashboardState.maxPanelBytes`.
        case panelTooLarge
        /// No `cmd` field: a hook event from the shell wrapper, which the
        /// legacy ClaudeHookMessage path still owns.
        case legacyHook
    }

    static func decode(_ data: Data) throws -> ControlRequest {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else {
            throw DecodeFailure.malformed
        }
        guard let cmd = root["cmd"] as? String else {
            throw DecodeFailure.legacyHook
        }
        guard ((root["v"] as? Int) ?? 0) <= ControlWire.version else {
            throw DecodeFailure.unsupportedVersion
        }
        guard let surface = root["surface"] as? String, !surface.isEmpty else {
            throw DecodeFailure.malformed
        }

        switch cmd {
        case "info":
            return ControlRequest(surface: surface, command: .info)
        case "new-tab":
            return ControlRequest(surface: surface, command: .newTab(try newTabCommand(root)))
        case "dashboard":
            return ControlRequest(surface: surface, command: .dashboard(try dashboardCommand(root)))
        case "list-tabs", "read-tab", "close-tab":
            return ControlRequest(surface: surface, command: try orchestratorCommand(cmd, root))
        case "set":
            return ControlRequest(
                surface: surface,
                command: try setCommand(root)
            )
        default:
            throw DecodeFailure.malformed
        }
    }

    private static func dashboardCommand(_ root: [String: Any]) throws -> DashboardCommand {
        let value = root["value"] as? String
        switch root["action"] as? String {
        case "open": return .open
        case "clear": return .clear
        case "event":
            guard let value else { throw DecodeFailure.invalidDashboard }
            return .event(value)
        case "set":
            guard let value else { throw DecodeFailure.invalidDashboard }
            guard value.utf8.count <= DashboardState.maxPanelBytes else { throw DecodeFailure.panelTooLarge }
            return .set(html: value)
        default:
            throw DecodeFailure.invalidDashboard
        }
    }

    private static func orchestratorCommand(_ cmd: String, _ root: [String: Any]) throws -> ControlCommand {
        switch cmd {
        case "read-tab": return .readTab(try readTabRequest(root))
        case "close-tab": return .closeTab(try closeTabRequest(root))
        default: return .listTabs
        }
    }

    /// The tab a request names. Its pane goes under `pane`, because `surface`
    /// is the envelope's own key for the pane that is asking.
    private static func readTabRequest(_ root: [String: Any]) throws -> TabReadRequest {
        var request = TabReadRequest(tab: try tabReference(root))
        request.surface = root["pane"] as? String
        if let lines = root["lines"] {
            guard let count = lines as? Int, (1...ScreenText.maxLines).contains(count) else {
                throw DecodeFailure.invalidTabRequest
            }
            request.lines = count
        }
        return request
    }

    private static func closeTabRequest(_ root: [String: Any]) throws -> TabCloseRequest {
        TabCloseRequest(tab: try tabReference(root), force: root["force"] as? Bool ?? false)
    }

    private static func tabReference(_ root: [String: Any]) throws -> String {
        guard let tab = root["tab"] as? String, !tab.isEmpty else { throw DecodeFailure.invalidTabRequest }
        return tab
    }

    private static func newTabCommand(_ root: [String: Any]) throws -> NewTab {
        var spec = NewTab()
        if let directory = root["dir"] as? String {
            guard NewTab.isValidDirectory(directory) else { throw DecodeFailure.invalidNewTab }
            spec.directory = directory
        }
        if let name = root["name"] as? String {
            guard name.count <= ControlWire.maxNameCharacters else { throw DecodeFailure.nameTooLong }
            spec.name = name
        }
        if let prompt = root["claude"] as? String {
            guard NewTab.isValidPrompt(prompt) else { throw DecodeFailure.invalidNewTab }
            spec.claudePrompt = prompt
        }
        spec.focus = root["focus"] as? Bool ?? false
        if let mission = root["mission"] as? String {
            let line = TabText.normalized(mission)
            guard TabText.isWithinLimit(line) else { throw DecodeFailure.textTooLong }
            spec.mission = line.isEmpty ? nil : line
        }
        if let session = root["session"] as? String {
            guard NewTab.isValidSessionName(session) else { throw DecodeFailure.invalidNewTab }
            spec.sessionName = session
        }
        spec.unnamedSession = root["noSession"] as? Bool ?? false
        return spec
    }

    private static func setCommand(_ root: [String: Any]) throws -> ControlCommand {
        guard let prop = root["prop"] as? String else { throw DecodeFailure.malformed }
        // NSNull is how JSONSerialization reports an explicit null, which is
        // the clear form. A missing key is malformed, not a clear.
        guard root.keys.contains("value") else { throw DecodeFailure.malformed }
        let value = root["value"]
        let isNull = value == nil || value is NSNull

        switch prop {
        case "color":
            return try colorCommand(root: root, value: value, isNull: isNull)
        case "name":
            return try nameCommand(value: value, isNull: isNull)
        case "status":
            return try statusCommand(value: value, isNull: isNull)
        case "tintStrength":
            return try tintStrengthCommand(value: value)
        case "resumeCommand":
            return try resumeCommand(value: value, isNull: isNull)
        case "mission":
            return .setMission(try tabText(value: value, isNull: isNull))
        case "statusText":
            return .setStatusText(try tabText(value: value, isNull: isNull))
        default:
            throw DecodeFailure.malformed
        }
    }

    private static func colorCommand(
        root: [String: Any], value: Any?, isNull: Bool
    ) throws -> ControlCommand {
        let scope = ControlScope(rawValue: root["scope"] as? String ?? "")
        guard let scope else { throw DecodeFailure.malformed }
        if isNull { return .clearColor(scope: scope) }
        guard let texts = value as? [String] else { throw DecodeFailure.malformed }
        let stops = texts.compactMap(TintStop.parse)
        guard stops.count == texts.count, !stops.isEmpty,
              stops.count <= PaneTint.maxStops else {
            throw DecodeFailure.malformed
        }
        return .setColor(scope: scope, tint: PaneTint(stops: stops))
    }

    private static func nameCommand(value: Any?, isNull: Bool) throws -> ControlCommand {
        if isNull { return .clearName }
        guard let name = value as? String else { throw DecodeFailure.malformed }
        guard name.count <= ControlWire.maxNameCharacters else {
            throw DecodeFailure.nameTooLong
        }
        return .setName(name)
    }

    private static func statusCommand(value: Any?, isNull: Bool) throws -> ControlCommand {
        if isNull { return .setStatus(nil) }
        guard let text = value as? String else { throw DecodeFailure.malformed }
        switch text {
        case "working": return .setStatus(.working)
        case "waiting": return .setStatus(.waiting)
        case "idle": return .setStatus(.idle)
        default: throw DecodeFailure.malformed
        }
    }

    private static func resumeCommand(value: Any?, isNull: Bool) throws -> ControlCommand {
        if isNull { return .setResumeCommand(nil) }
        guard let command = value as? String else { throw DecodeFailure.malformed }
        guard ResumeCommand.isValid(command) else { throw DecodeFailure.invalidResumeCommand }
        return .setResumeCommand(command)
    }

    /// A mission or status as one line. Text that is nothing but whitespace
    /// normalizes to empty, which is the clear form too.
    private static func tabText(value: Any?, isNull: Bool) throws -> String? {
        if isNull { return nil }
        guard let text = value as? String else { throw DecodeFailure.malformed }
        let line = TabText.normalized(text)
        guard TabText.isWithinLimit(line) else { throw DecodeFailure.textTooLong }
        return line.isEmpty ? nil : line
    }

    private static func tintStrengthCommand(value: Any?) throws -> ControlCommand {
        guard let strength = value as? Double else { throw DecodeFailure.malformed }
        return .setTintStrength(strength)
    }

    /// The wire fields of the commands that open, list, read or close tabs.
    private func tabCommandFields(_ command: ControlCommand) -> [String: Any] {
        switch command {
        case .newTab(let spec):
            let fields: [String: Any?] = [
                "cmd": "new-tab", "dir": spec.directory, "name": spec.name,
                "claude": spec.claudePrompt, "focus": spec.focus, "mission": spec.mission,
                "session": spec.sessionName, "noSession": spec.unnamedSession ? true : nil
            ]
            return fields.compactMapValues { $0 }
        case .readTab(let request):
            let fields: [String: Any?] = [
                "cmd": "read-tab", "tab": request.tab, "pane": request.surface, "lines": request.lines
            ]
            return fields.compactMapValues { $0 }
        case .closeTab(let request):
            return ["cmd": "close-tab", "tab": request.tab, "force": request.force]
        case .dashboard(let command):
            return Self.dashboardFields(command)
        default:
            return ["cmd": "list-tabs"]
        }
    }

    private static func dashboardFields(_ command: DashboardCommand) -> [String: Any] {
        switch command {
        case .open: return ["cmd": "dashboard", "action": "open"]
        case .clear: return ["cmd": "dashboard", "action": "clear"]
        case .set(let html): return ["cmd": "dashboard", "action": "set", "value": html]
        case .event(let text): return ["cmd": "dashboard", "action": "event", "value": text]
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    func encoded() throws -> Data {
        var root: [String: Any] = ["v": ControlWire.version, "surface": surface]
        switch command {
        case .info:
            root["cmd"] = "info"
        case .setColor(let scope, let tint):
            root["cmd"] = "set"
            root["prop"] = "color"
            root["scope"] = scope.rawValue
            root["value"] = tint.stops.map(\.text)
        case .clearColor(let scope):
            root["cmd"] = "set"
            root["prop"] = "color"
            root["scope"] = scope.rawValue
            root["value"] = NSNull()
        case .setName(let name):
            root["cmd"] = "set"
            root["prop"] = "name"
            root["value"] = name
        case .clearName:
            root["cmd"] = "set"
            root["prop"] = "name"
            root["value"] = NSNull()
        case .setStatus(let status):
            root["cmd"] = "set"
            root["prop"] = "status"
            root["value"] = status.map(\.wireName) ?? NSNull()
        case .setTintStrength(let strength):
            root["cmd"] = "set"
            root["prop"] = "tintStrength"
            root["value"] = strength
        case .setResumeCommand(let command):
            root["cmd"] = "set"
            root["prop"] = "resumeCommand"
            root["value"] = command ?? NSNull()
        case .setMission(let text):
            root["cmd"] = "set"
            root["prop"] = "mission"
            root["value"] = text ?? NSNull()
        case .setStatusText(let text):
            root["cmd"] = "set"
            root["prop"] = "statusText"
            root["value"] = text ?? NSNull()
        case .newTab, .listTabs, .readTab, .closeTab, .dashboard:
            root.merge(tabCommandFields(command)) { _, new in new }
        }
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }
}

enum ControlResponse {
    // swiftlint:disable:next identifier_name
    case ok
    case failure(String)
    case info(ControlInfo)
    case tabs([TabListEntry])
    case screen(ScreenRead)
    case closed(tabID: String)
    case opened(tabID: String, surfaceID: String)

    func encoded() throws -> Data {
        switch self {
        case .ok:
            return try JSONSerialization.data(
                withJSONObject: ["ok": true], options: [.sortedKeys]
            )
        case .failure(let message):
            return try JSONSerialization.data(
                withJSONObject: ["ok": false, "error": message], options: [.sortedKeys]
            )
        case .info(let info):
            return try Self.encodedObject(info)
        case .tabs(let entries):
            return try Self.encodedObject(["tabs": entries])
        case .screen(let read):
            return try JSONSerialization.data(
                withJSONObject: ["ok": true, "tab_id": read.tabID, "surface_id": read.surfaceID, "text": read.text],
                options: [.sortedKeys]
            )
        case .opened(let tabID, let surfaceID):
            return try JSONSerialization.data(
                withJSONObject: ["ok": true, "tab_id": tabID, "surface_id": surfaceID],
                options: [.sortedKeys]
            )
        case .closed(let tabID):
            return try JSONSerialization.data(
                withJSONObject: ["ok": true, "tab_id": tabID], options: [.sortedKeys]
            )
        }
    }

    /// A payload as a JSON object with snake_case keys, dates as ISO 8601 text,
    /// and `"ok": true` added.
    private static func encodedObject<Payload: Encodable>(_ payload: Payload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(payload)
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return try ControlResponse.failure("reply encoding failed").encoded()
        }
        root["ok"] = true
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }
}
