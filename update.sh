#!/usr/bin/env bash
# Backs up, brings this folder's files and the app up to date, asks about new settings, and restarts.
exec bash "$(dirname "$0")/start.sh" update "$@"
