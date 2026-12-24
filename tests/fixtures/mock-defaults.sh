#!/bin/bash

set -euo pipefail

if [ "${1:-}" = "read" ] && [ "$#" -eq 3 ] &&
  [ "$2" = "dev.arisa.ai-shell-switch" ] && [ "$3" = "KeepDisplayAwakeWhileOn" ]; then
  case "${AI_SHELL_SWITCH_TEST_DISPLAY_KEEP:-unset}" in
    0 | 1)
      printf '%s\n' "$AI_SHELL_SWITCH_TEST_DISPLAY_KEEP"
      exit 0
      ;;
  esac
  printf 'The domain/default pair does not exist\n' >&2
  exit 1
fi

printf 'unsupported mock defaults invocation: %s\n' "$*" >&2
exit 64
