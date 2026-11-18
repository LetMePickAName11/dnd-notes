#!/usr/bin/env bash
# Maintenance commands, e.g. ./admin.sh reset-link <username>. See ./admin.sh help
exec bash "$(dirname "$0")/start.sh" admin "$@"
