#!/usr/bin/env bash
# Builds build/Nur.app and opens it (quits a running copy first).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/build-app.sh"
osascript -e 'tell application id "dev.deendevelopers.nur" to quit' >/dev/null 2>&1 || true
pkill -x Nur >/dev/null 2>&1 || true
sleep 0.5
# Pass ANTHROPIC_API_KEY through if it is set in this shell (open does not inherit the environment).
if [[ -n "${ANTHROPIC_API_KEY:-}" ]]; then
  open "$ROOT/build/Nur.app" --env ANTHROPIC_API_KEY="$ANTHROPIC_API_KEY"
else
  open "$ROOT/build/Nur.app"
fi
echo "✓ Nur is running: look at the notch (menu bar: crescent icon)."
