#!/bin/bash
# Switches the daily database backup on or off for this Mac user (launchd; see backup.mjs).
#   backup-schedule.sh install        switch on, and make the first backup right away
#   backup-schedule.sh uninstall      switch off; backups and log stay
#   backup-schedule.sh status         is it on, and the last lines of its log
#   backup-schedule.sh render <file>  only write the filled-in plist, to look at
# HARBOR_BACKUP_DIR, if set when installing, is remembered.
set -euo pipefail

LABEL=app.harbor.service-backup
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
SERVICE=$(dirname "$HERE")
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/harbor-service-backup.log"
DOMAIN="gui/$(id -u)"

fail() {
  echo "$1" >&2
  exit 1
}

switch_off() {
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || return 0
  # It answers before the job is gone, and switching on again too early fails.
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1 || return 0
    sleep 0.5
  done
}

render() {
  local node
  # The real file: a version manager's shim is not there without its shell.
  node=$(node -p process.execPath) || fail "node is not on the PATH"
  node -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 22 || (a === 22 && b >= 19) ? 0 : 1)' ||
    fail "Node 22.19 or later is needed, by Wrangler too"
  cp "$HERE/backup-schedule.plist" "$1"
  plutil -replace ProgramArguments.4 -string "$node" "$1"
  plutil -replace ProgramArguments.5 -string "$HERE/backup.mjs" "$1"
  plutil -replace StandardOutPath -string "$LOG" "$1"
  plutil -replace StandardErrorPath -string "$LOG" "$1"
  if [ -n "${HARBOR_BACKUP_DIR:-}" ]; then
    case "$HARBOR_BACKUP_DIR" in
      /*) plutil -insert EnvironmentVariables.HARBOR_BACKUP_DIR -string "$HARBOR_BACKUP_DIR" "$1" ;;
      *) fail "HARBOR_BACKUP_DIR must be a full path" ;;
    esac
  fi
  plutil -lint -s "$1"
}

case "${1:-}" in
  install)
    # A worktree goes away with its branch, and the schedule would point at nothing.
    [ -d "$SERVICE/../.git" ] || fail "run this from the main checkout, not a worktree"
    [ -f "$SERVICE/node_modules/wrangler/bin/wrangler.js" ] || fail "run pnpm install in service/ first"
    mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
    switch_off
    render "$PLIST"
    launchctl bootstrap "$DOMAIN" "$PLIST"
    echo "On. The first backup is running now; see: $0 status"
    ;;
  uninstall)
    switch_off
    rm -f "$PLIST"
    echo "Off. Backups already made are still in their folder; delete them by hand if they should go."
    ;;
  status)
    if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then echo "On"; else echo "Off"; fi
    if [ -f "$LOG" ]; then tail -n 5 "$LOG"; fi
    ;;
  render)
    [ -n "${2:-}" ] || fail "usage: $0 render <file>"
    render "$2"
    ;;
  *)
    fail "usage: $0 install | uninstall | status | render <file>"
    ;;
esac
