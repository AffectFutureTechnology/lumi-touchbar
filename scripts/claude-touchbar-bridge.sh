#!/bin/sh
#
# claude-touchbar-bridge.sh
#
# Copies the JSON that Claude Code already hands to hooks and to the status line
# into ~/Library/Application Support/Pock/ClaudeBridge/, so that Touch Bar.app can
# show Claude Code sessions, rate limits (5h / 7d) and context usage.
#
# - Reads only stdin from Claude Code. Never reads tokens, keychains or credentials.
# - Never prints anything for hooks (so it can't change Claude Code's behaviour)
#   and always exits 0.
#
# Usage (wired up by install-claude-bridge.sh):
#   claude-touchbar-bridge.sh hook
#   claude-touchbar-bridge.sh statusline [original status line command ...]
#

ROOT="${POCK_CLAUDE_BRIDGE_DIR:-$HOME/Library/Application Support/Pock/ClaudeBridge}"
MODE="${1:-hook}"
[ $# -gt 0 ] && shift

INPUT="$(cat)"

json_get() {
	printf '%s' "$INPUT" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null
}

write_atomic() {
	_tmp="$1.tmp.$$"
	printf '%s' "$2" > "$_tmp" 2>/dev/null && mv -f "$_tmp" "$1" 2>/dev/null
	rm -f "$_tmp" 2>/dev/null
}

SID="$(json_get session_id)"
case "$SID" in
	''|*/*|*..*|.*) SID="unknown" ;;
esac

case "$MODE" in
	statusline)
		mkdir -p "$ROOT/statusline" 2>/dev/null
		write_atomic "$ROOT/statusline/$SID.json" "$INPUT"
		if [ $# -gt 0 ]; then
			# Chain to the user's original status line command.
			printf '%s' "$INPUT" | "$@"
		else
			MODEL="$(json_get model.display_name)"
			CTX="$(json_get context_window.used_percentage)"
			if [ -n "$CTX" ]; then
				printf '%s · ctx %.0f%%\n' "${MODEL:-Claude}" "$CTX" 2>/dev/null || printf '%s\n' "${MODEL:-Claude}"
			else
				printf '%s\n' "${MODEL:-Claude}"
			fi
		fi
		;;
	hook|*)
		DIR="$ROOT/sessions"
		mkdir -p "$DIR" 2>/dev/null
		EVENT="$(json_get hook_event_name)"
		if [ "$EVENT" = "SessionEnd" ]; then
			rm -f "$DIR/$SID.json" "$DIR/$SID.env" "$ROOT/statusline/$SID.json" 2>/dev/null
			exit 0
		fi
		# The Claude Code process: our parent, or its parent when we run under `sh -c`.
		CC_PID="$PPID"
		PCOMM="$(ps -o comm= -p "$PPID" 2>/dev/null)"
		case "$PCOMM" in
			*sh|*/sh|*bash|*zsh|*dash)
				GP="$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -d ' ')"
				[ -n "$GP" ] && CC_PID="$GP"
				;;
		esac
		write_atomic "$DIR/$SID.env" "bundle=${__CFBundleIdentifier:-}
term=${TERM_PROGRAM:-}
pid=$CC_PID
"
		write_atomic "$DIR/$SID.json" "$INPUT"
		;;
esac

exit 0
