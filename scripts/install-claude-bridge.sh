#!/bin/bash
#
# install-claude-bridge.sh
#
# Connects Claude Code to the Touch Bar's Claude panel:
#   1. copies claude-touchbar-bridge.sh to ~/Library/Application Support/Pock/ClaudeBridge/bin/
#   2. adds hook entries (SessionStart, UserPromptSubmit, PreToolUse, PostToolUse,
#      Notification, Stop, SessionEnd) to ~/.claude/settings.json
#   3. wraps the status line so the bridge sees rate_limits / context_window; an existing
#      status line command keeps working, chained after the bridge.
#
# A backup of settings.json is written next to it before any change.
# Run with --uninstall to remove everything this script added.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HOME/Library/Application Support/Pock/ClaudeBridge"
BIN="$ROOT/bin/claude-touchbar-bridge.sh"
SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
MODE="install"
[ "${1:-}" = "--uninstall" ] && MODE="uninstall"

mkdir -p "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
BACKUP="$SETTINGS.touchbar-backup-$(date +%Y%m%d-%H%M%S)"
cp "$SETTINGS" "$BACKUP"
echo "settings.json backed up to: $BACKUP"

if [ "$MODE" = "install" ]; then
	mkdir -p "$ROOT/bin" "$ROOT/sessions" "$ROOT/statusline"
	cp "$SCRIPT_DIR/claude-touchbar-bridge.sh" "$BIN"
	chmod +x "$BIN"
fi

SIDECAR="$ROOT/original-statusline-command.txt"
mkdir -p "$ROOT"

/usr/bin/osascript -l JavaScript - "$SETTINGS" "$BIN" "$MODE" "$SIDECAR" <<'JXA'
ObjC.import('Foundation');
function run(argv) {
	const [path, bin, mode, sidecar] = argv;
	const fm = $.NSFileManager.defaultManager;
	const readSidecar = () => {
		if (!fm.fileExistsAtPath(sidecar)) return null;
		const v = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(sidecar, $.NSUTF8StringEncoding, null));
		return v ? v : null;
	};
	const marker = 'claude-touchbar-bridge.sh';
	const raw = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
	let settings = {};
	const text = ObjC.unwrap(raw) || '{}';
	settings = JSON.parse(text.trim() === '' ? '{}' : text);

	const q = (s) => "'" + String(s).replace(/'/g, "'\\''") + "'";
	const hookCmd = q(bin) + ' hook';
	const events = ['SessionStart', 'UserPromptSubmit', 'PreToolUse', 'PostToolUse', 'Notification', 'Stop', 'SessionEnd'];

	settings.hooks = settings.hooks || {};
	// Remove our previous entries first (idempotent install / uninstall).
	for (const ev of Object.keys(settings.hooks)) {
		const groups = (settings.hooks[ev] || []).map(g => {
			const hooks = (g.hooks || []).filter(h => !(h.command || '').includes(marker));
			return Object.assign({}, g, { hooks });
		}).filter(g => (g.hooks || []).length > 0);
		if (groups.length) settings.hooks[ev] = groups; else delete settings.hooks[ev];
	}

	// Status line: unwrap a previous bridge wrapper, keep the user's own command.
	let original = null;
	if (settings.statusLine && settings.statusLine.type === 'command' && settings.statusLine.command) {
		const cmd = settings.statusLine.command;
		if (cmd.includes(marker)) {
			original = readSidecar();
		} else {
			original = cmd;
		}
	}

	if (mode === 'install') {
		for (const ev of events) {
			settings.hooks[ev] = settings.hooks[ev] || [];
			settings.hooks[ev].push({ hooks: [{ type: 'command', command: hookCmd, timeout: 5 }] });
		}
		const sl = Object.assign({}, settings.statusLine || {});
		sl.type = 'command';
		sl.command = original ? (q(bin) + ' statusline /bin/sh -c ' + q(original)) : (q(bin) + ' statusline');
		if (original) {
			$(original).writeToFileAtomicallyEncodingError(sidecar, true, $.NSUTF8StringEncoding, null);
		} else if (fm.fileExistsAtPath(sidecar)) {
			fm.removeItemAtPathError(sidecar, null);
		}
		settings.statusLine = sl;
	} else {
		if (original) {
			const sl = Object.assign({}, settings.statusLine);
			sl.command = original;
			settings.statusLine = sl;
		} else if (settings.statusLine && (settings.statusLine.command || '').includes(marker)) {
			delete settings.statusLine;
		}
		if (Object.keys(settings.hooks).length === 0) delete settings.hooks;
		if (fm.fileExistsAtPath(sidecar)) fm.removeItemAtPathError(sidecar, null);
	}

	const out = $(JSON.stringify(settings, null, 2) + '\n');
	out.writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null);
	return mode === 'install' ? 'Claude Code bridge installed.' : 'Claude Code bridge removed.';
}
JXA

echo "Done. Start a new Claude Code session (or run /hooks) for the changes to take effect."
