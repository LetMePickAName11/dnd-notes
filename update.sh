#!/usr/bin/env bash
# Backs up, downloads the newest version and restarts.
exec bash "$(dirname "$0")/start.sh" update "$@"
