#!/usr/bin/env bash
# Upload the debug symbols of the last release build to Sentry. Run it from the mobile folder after `flutter build`.
# SENTRY_AUTH_TOKEN comes from ./.env, so no global export is needed.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -f .env ]; then set -a; . ./.env; set +a; fi
: "${SENTRY_AUTH_TOKEN:?Put SENTRY_AUTH_TOKEN=... in mobile/.env}"
dart run sentry_dart_plugin
