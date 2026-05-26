import Foundation

enum HookTarget {
    case claude
    case gemini
    case codex

    var settingsPath: String {
        switch self {
        case .claude: return NSHomeDirectory() + "/.claude/settings.json"
        case .gemini: return NSHomeDirectory() + "/.gemini/settings.json"
        case .codex: return NSHomeDirectory() + "/.codex/hooks.json"
        }
    }

    var hookEvents: [String] {
        switch self {
        case .claude: return [
                "PreToolUse", "PostToolUse", "Stop", "SessionStart",
                "SessionEnd", "Notification", "UserPromptSubmit", "PermissionRequest",
            ]
        case .gemini: return [
                "SessionStart", "SessionEnd", "Notification",
                "BeforeAgent", "AfterAgent", "BeforeTool", "AfterTool",
            ]
        case .codex: return [
                "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop",
            ]
        }
    }
}

enum HookInstaller {
    private static let hookScriptDir = NSHomeDirectory() + "/.NemoNotch/hooks"
    private static let hookScriptPath = hookScriptDir + "/hook-sender.sh"
    private static var hookCommand: String {
        "~/.NemoNotch/hooks/hook-sender.sh"
    }

    private static let scriptVersion = "# version: 14"

    /// Case-insensitive suffix match so we recognize both the older
    /// "~/.nemonotch/hooks/hook-sender.sh" and the current
    /// "~/.NemoNotch/hooks/hook-sender.sh" forms as ours.
    private static func isOurHookCommand(_ command: String?) -> Bool {
        guard let command else { return false }
        return command.lowercased().hasSuffix("nemonotch/hooks/hook-sender.sh")
    }

    static func isInstalled(_ target: HookTarget) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: target.settingsPath)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hooks = json["hooks"] as? [String: Any] else {
            return false
        }
        for event in target.hookEvents {
            if let entries = hooks[event] as? [[String: Any]],
               entries.contains(where: { entry in
                   guard let innerHooks = entry["hooks"] as? [[String: Any]] else { return false }
                   return innerHooks.contains { isOurHookCommand($0["command"] as? String) }
               }) {
                return true
            }
        }
        return false
    }

    static func install(_ target: HookTarget) throws {
        try ensureScriptExists()

        var settings: [String: Any] = [:]
        if let data = try? Data(contentsOf: URL(fileURLWithPath: target.settingsPath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            settings = json
        }

        var hooks = settings["hooks"] as? [String: Any] ?? [:]

        // 1. Clean up ALL existing nemonotch hooks from ALL events first
        for (event, entries) in hooks {
            if var eventEntries = entries as? [[String: Any]] {
                eventEntries.removeAll { entry in
                    guard let innerHooks = entry["hooks"] as? [[String: Any]] else { return false }
                    return innerHooks.contains { isOurHookCommand($0["command"] as? String) }
                }
                if eventEntries.isEmpty {
                    hooks.removeValue(forKey: event)
                } else {
                    hooks[event] = eventEntries
                }
            }
        }

        // 2. Register only currently supported events
        let hookEntry: [String: Any] = [
            "matcher": "",
            "hooks": [["type": "command", "command": hookCommand]],
        ]

        for event in target.hookEvents {
            var entries = hooks[event] as? [[String: Any]] ?? []
            entries.append(hookEntry)
            hooks[event] = entries
        }

        settings["hooks"] = hooks
        try writeSettings(settings, to: target)
    }

    static func uninstall(_ target: HookTarget) throws {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: target.settingsPath)),
              var settings = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var hooks = settings["hooks"] as? [String: Any] else {
            return
        }

        for event in target.hookEvents {
            guard var entries = hooks[event] as? [[String: Any]] else { continue }
            entries.removeAll { entry in
                guard let innerHooks = entry["hooks"] as? [[String: Any]] else { return false }
                return innerHooks.contains { isOurHookCommand($0["command"] as? String) }
            }
            if entries.isEmpty {
                hooks.removeValue(forKey: event)
            } else {
                hooks[event] = entries
            }
        }

        if hooks.isEmpty {
            settings.removeValue(forKey: "hooks")
        } else {
            settings["hooks"] = hooks
        }

        try writeSettings(settings, to: target)
    }

    static func ensureScriptExists() throws {
        let scriptURL = URL(fileURLWithPath: hookScriptPath)
        let port = NotchConstants.hookServerPort
        let portMarker = "# port: \(port)"

        // Re-write if version OR port has changed (HookServer may have fallen
        // back to a non-default port; we need the script to match).
        if FileManager.default.fileExists(atPath: hookScriptPath),
           let contents = try? String(contentsOf: scriptURL, encoding: .utf8),
           contents.contains(scriptVersion),
           contents.contains(portMarker) {
            return
        }

        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: hookScriptDir),
            withIntermediateDirectories: true
        )

        let script = """
        #!/bin/bash
        \(scriptVersion)
        \(portMarker)
        # hook-sender.sh — forwards Claude Code / Gemini CLI / Codex CLI hook events to NemoNotch over TCP loopback.
        # Bails instantly when the desktop server isn't running, so the CLI never blocks waiting for nc.
        URL_BASE="http://127.0.0.1:\(port)"
        curl -s --connect-timeout 0.3 "$URL_BASE/health" >/dev/null 2>&1 || exit 0

        # Detect which CLI invoked this hook
        if [ -n "$GEMINI_SESSION_ID" ]; then
            CLI_SOURCE="gemini"
        elif [ -n "$CLAUDE_SESSION_ID" ]; then
            CLI_SOURCE="claude"
        elif [ -n "$CODEX_SESSION_ID" ]; then
            CLI_SOURCE="codex"
        else
            PARENT_PID=$PPID
            COMMAND_LINE=$(ps -o args= -p "$PARENT_PID" 2>/dev/null || echo "")
            if echo "$COMMAND_LINE" | grep -q "gemini"; then
                CLI_SOURCE="gemini"
            elif echo "$COMMAND_LINE" | grep -q "claude"; then
                CLI_SOURCE="claude"
            elif echo "$COMMAND_LINE" | grep -q "codex"; then
                CLI_SOURCE="codex"
            else
                PARENT=$(ps -o comm= -p "$PARENT_PID" 2>/dev/null || echo "")
                case "$PARENT" in
                    *gemini*)  CLI_SOURCE="gemini" ;;
                    *claude*)  CLI_SOURCE="claude" ;;
                    *codex*)   CLI_SOURCE="codex" ;;
                    *)         CLI_SOURCE="unknown" ;;
                esac
            fi
        fi

        INPUT=$(cat 2>/dev/null || echo '{}')

        # Inject cli_source into the JSON payload
        if command -v python3 &>/dev/null; then
            INPUT=$(echo "$INPUT" | python3 -c "
        import sys, json
        try:
            d = json.load(sys.stdin)
            d['cli_source'] = '$CLI_SOURCE'
            json.dump(d, sys.stdout)
        except Exception:
            sys.exit(1)
        " 2>/dev/null || echo "$INPUT")
        fi

        EVENT_NAME=$(echo "$INPUT" | grep -o '"hook_event_name":"[^"]*"' | head -1 | cut -d'"' -f4)

        if [ "$EVENT_NAME" = "PermissionRequest" ]; then
            # Blocking: hold the connection until NemoNotch returns a decision (up to 120s).
            # Run curl in background so the script can clean it up if Claude Code kills us.
            TMPFILE=$(mktemp /tmp/nemonotch-hook.XXXXXX)
            curl -s -X POST -H "Content-Type: application/json" -d "$INPUT" \\
                "$URL_BASE/hook" --connect-timeout 2 --max-time 120 >"$TMPFILE" 2>/dev/null &
            CURL_PID=$!
            trap 'kill $CURL_PID 2>/dev/null; rm -f "$TMPFILE"; exit 0' TERM HUP INT
            wait $CURL_PID
            BODY=$(cat "$TMPFILE")
            rm -f "$TMPFILE"
            [ -n "$BODY" ] && echo "$BODY"
            exit 0
        else
            curl -s -X POST -H "Content-Type: application/json" -d "$INPUT" \\
                "$URL_BASE/hook" --connect-timeout 1 --max-time 2 >/dev/null 2>&1 || true
            exit 0
        fi
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: hookScriptPath
        )
    }

    private static func writeSettings(_ settings: [String: Any], to target: HookTarget) throws {
        let dir = (target.settingsPath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: dir,
            withIntermediateDirectories: true
        )
        let data = try JSONSerialization.data(
            withJSONObject: settings,
            options: [.prettyPrinted, .sortedKeys]
        )
        try data.write(to: URL(fileURLWithPath: target.settingsPath))
    }
}
