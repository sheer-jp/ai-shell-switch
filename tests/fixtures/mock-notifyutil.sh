#!/bin/bash

set -euo pipefail

readonly NOTIFY_LOG=${AI_SHELL_SWITCH_TEST_NOTIFY_LOG:?AI_SHELL_SWITCH_TEST_NOTIFY_LOG is required}

if [ "${1:-}" = "-p" ] && [ "$#" -eq 2 ]; then
  # 知らせた時点のSleepDisabledも残す(切り替えの後に送っていることの確認用)。
  printf '%s %s\n' "$2" "$(/bin/cat "${AI_SHELL_SWITCH_TEST_STATE:?}")" >>"$NOTIFY_LOG"
  exit 0
fi

printf 'unsupported mock notifyutil invocation\n' >&2
exit 64
