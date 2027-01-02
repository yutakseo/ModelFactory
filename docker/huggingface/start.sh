#!/bin/bash
set -uo pipefail

CODEX_DIR=/root/.codex
CLAUDE_VERSIONS=/root/.local/share/claude/versions
CLAUDE_COMMAND=/root/.local/bin/claude
INSTALL_LIMIT=300

prepareCodex() {
  [[ -x "$CODEX_DIR/packages/standalone/current/codex" ]] && return
  cp -a /opt/codex-default/. "$CODEX_DIR/"
}

linkClaude() {
  local newest_version
  newest_version=$(ls "$CLAUDE_VERSIONS" 2>/dev/null | sort -V | tail -n 1)
  [[ -n "$newest_version" ]] || return 1
  mkdir -p "$(dirname "$CLAUDE_COMMAND")"
  ln -sfn "$CLAUDE_VERSIONS/$newest_version" "$CLAUDE_COMMAND"
  "$CLAUDE_COMMAND" --version
}

installClaude() {
  echo "Installing Claude Code into the persistent folder."
  timeout "$INSTALL_LIMIT" bash -c \
    'set -o pipefail; curl -fsSL https://claude.ai/install.sh | bash'
}

startCodex() {
  if [[ -x "$CODEX_DIR/bin/remote-control-start.sh" ]]; then
    exec "$CODEX_DIR/bin/remote-control-start.sh"
  fi
  echo "Codex remote startup script not found; keeping the container available."
  exec sleep infinity
}

prepareCodex
linkClaude || installClaude || echo "Claude Code is not available. Restart to retry." >&2
startCodex
