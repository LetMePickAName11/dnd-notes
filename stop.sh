#!/usr/bin/env bash
# Stops everything. Your data stays; start again with ./start.sh
exec bash "$(dirname "$0")/start.sh" stop "$@"
