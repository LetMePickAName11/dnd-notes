#!/usr/bin/env bash
# Asks who will use the server (only this computer, home network or online) and saves the answers in .env.
exec bash "$(dirname "$0")/start.sh" setup "$@"
