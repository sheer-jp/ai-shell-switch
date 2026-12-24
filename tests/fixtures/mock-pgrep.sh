#!/bin/bash

set -euo pipefail

if [ "$#" -ne 2 ] || [ "$1" != "-x" ] || [ "$2" != "AI Shell Switch" ]; then
  printf 'unsupported mock pgrep invocation: %s\n' "$*" >&2
  exit 64
fi

[ "${AI_SHELL_SWITCH_TEST_APP_RUNNING:-1}" = "1" ]
