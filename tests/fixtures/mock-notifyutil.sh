#!/bin/bash

set -euo pipefail

readonly NOTIFY_LOG=${AI_SHELL_SWITCH_TEST_NOTIFY_LOG:?AI_SHELL_SWITCH_TEST_NOTIFY_LOG is required}

if [ "${1:-}" = "-p" ] && [ "$#" -eq 2 ]; then
  printf '%s\n' "$2" >>"$NOTIFY_LOG"
  exit 0
fi

printf 'unsupported mock notifyutil invocation\n' >&2
exit 64
