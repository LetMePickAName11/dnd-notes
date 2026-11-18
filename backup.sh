#!/usr/bin/env bash
# Copies the database and uploads into ./backups/<date>, keeping the newest 14 (KEEP_BACKUPS in .env).
exec bash "$(dirname "$0")/start.sh" backup "$@"
