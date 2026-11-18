#!/usr/bin/env bash
# Follows the app's log (Ctrl+C stops following; the app keeps running).
exec bash "$(dirname "$0")/start.sh" logs "$@"
