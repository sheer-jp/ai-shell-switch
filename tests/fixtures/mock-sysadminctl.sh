#!/bin/bash

set -euo pipefail

if [ "${1:-}" = "-screenLock" ] && [ "${2:-}" = "status" ]; then
  # 本物と同じく、結果は標準エラーへ日時つきで出す。
  case "${AI_SHELL_SWITCH_TEST_SCREENLOCK:-off}" in
    off) printf '2026-01-01 00:00:00.000 sysadminctl[1:1] screenLock is off\n' >&2 ;;
    on) printf '2026-01-01 00:00:00.000 sysadminctl[1:1] screenLock delay is immediate\n' >&2 ;;
    *) printf 'unexpected output\n' >&2 ;;
  esac
  exit 0
fi

printf 'unsupported mock sysadminctl invocation\n' >&2
exit 64
