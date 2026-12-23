#!/bin/bash

set -euo pipefail

readonly APP_NAME="AI Shell Switch"
readonly CLI_VERSION="1.8.0"
readonly PMSET="${AI_SHELL_SWITCH_PMSET:-/usr/bin/pmset}"
readonly SUDO="${AI_SHELL_SWITCH_SUDO:-/usr/bin/sudo}"
readonly OSASCRIPT="${AI_SHELL_SWITCH_OSASCRIPT:-/usr/bin/osascript}"
readonly INSTALLED_APP="${AI_SHELL_SWITCH_INSTALLED_APP:-$HOME/Applications/$APP_NAME.app}"
readonly APP_EXECUTABLE_OVERRIDE="${AI_SHELL_SWITCH_APP_EXECUTABLE:-}"
readonly NOTIFICATIONS_ENABLED="${AI_SHELL_SWITCH_NOTIFICATIONS:-1}"
readonly NOTIFYUTIL="${AI_SHELL_SWITCH_NOTIFYUTIL:-/usr/bin/notifyutil}"
readonly DEFAULTS="${AI_SHELL_SWITCH_DEFAULTS:-/usr/bin/defaults}"
readonly SYSADMINCTL="${AI_SHELL_SWITCH_SYSADMINCTL:-/usr/sbin/sysadminctl}"
readonly PGREP="${AI_SHELL_SWITCH_PGREP:-/usr/bin/pgrep}"
readonly BUNDLE_ID="dev.arisa.ai-shell-switch"
readonly DISPLAY_KEEP_KEY="KeepDisplayAwakeWhileOn"
readonly STATE_CHANGED_NOTIFICATION="dev.arisa.ai-shell-switch.state-changed"

resolve_script_path() {
  local path=$1
  local link

  while [ -L "$path" ]; do
    link=$(/usr/bin/readlink "$path")
    case "$link" in
      /*) path=$link ;;
      *) path=$(/usr/bin/dirname "$path")/$link ;;
    esac
  done

  local directory
  directory=$(/usr/bin/dirname "$path")
  printf '%s/%s\n' "$(cd "$directory" && /bin/pwd -P)" "$(/usr/bin/basename "$path")"
}

SCRIPT_PATH=$(resolve_script_path "$0")
readonly SCRIPT_PATH
SCRIPT_DIR=$(/usr/bin/dirname "$SCRIPT_PATH")
readonly SCRIPT_DIR
CONTENTS_DIR=$(cd "$SCRIPT_DIR/.." && /bin/pwd -P)
readonly CONTENTS_DIR

error() {
  printf 'エラー: %s\n' "$*" >&2
}

power_source() {
  local output
  output=$("$PMSET" -g ps 2>/dev/null) || return 1
  printf '%s\n' "$output" | /usr/bin/sed -n "s/^Now drawing from '\([^']*\)'.*/\1/p"
}

sleep_disabled_value() {
  local output
  local value

  output=$("$PMSET" -g 2>/dev/null) || return 1
  value=$(printf '%s\n' "$output" | /usr/bin/awk '$1 == "SleepDisabled" { print $2; exit }')
  case "$value" in
    0 | 1) printf '%s\n' "$value" ;;
    *) return 1 ;;
  esac
}

notify() {
  local message=$1
  local escaped

  [ "$NOTIFICATIONS_ENABLED" = "1" ] || return 0
  escaped=${message//\\/\\\\}
  escaped=${escaped//\"/\\\"}
  "$OSASCRIPT" -e "display notification \"${escaped}\" with title \"AIクラムシェル運転\"" >/dev/null 2>&1 || true
}

set_sleep_disabled() {
  local value=$1

  case "$value" in
    0 | 1) ;;
    *)
      error "内部値が不正です。"
      return 64
      ;;
  esac

  if "$SUDO" -n "$PMSET" -a disablesleep "$value" >/dev/null 2>&1; then
    return 0
  fi

  if [ "$PMSET" != "/usr/bin/pmset" ]; then
    error "テスト用pmsetでは管理者確認へフォールバックできません。"
    return 77
  fi

  "$OSASCRIPT" -e "do shell script \"/usr/bin/pmset -a disablesleep ${value}\" with administrator privileges" >/dev/null
}

status() {
  local source
  local value

  source=$(power_source) || source="不明"
  value=$(sleep_disabled_value) || {
    error "macOSのSleepDisabled状態を取得できませんでした。"
    return 1
  }

  if [ "$value" = "1" ]; then
    printf 'AIクラムシェル運転: ON\n'
    printf '電源: %s\n' "${source:-不明}"
    printf '蓋を閉じてもMacのスリープを禁止しています。\n'
    if [ "$source" != "AC Power" ]; then
      printf '警告: バッテリー駆動中です。電源アダプタを接続するか、ai-offを実行してください。\n'
    fi
    return 0
  fi

  printf 'AIクラムシェル運転: OFF\n'
  printf '電源: %s\n' "${source:-不明}"
  printf '通常のmacOSスリープ動作です。\n'
}

confirm_battery_on() {
  local answer=""

  if [ "$FORCE" -eq 1 ]; then
    return 0
  fi

  if [ -t 0 ] && [ -t 1 ]; then
    printf 'バッテリー駆動中です。電池の消耗と発熱が進みやすくなります。\n'
    printf 'ONにしますか? [y/N]: '
    IFS= read -r answer || answer=""
    case "$answer" in
      y | Y | yes | Yes | YES)
        return 0
        ;;
      *)
        printf '中止しました。--force を付けると確認なしでONにできます。\n'
        return 1
        ;;
    esac
  fi

  error "バッテリー駆動中のため、ONにしませんでした。"
  error "電源アダプタを接続するか、--force を付けて実行してください（例: ai-on --force）。"
  return 1
}

turn_on() {
  local source
  local value

  value=$(sleep_disabled_value) || {
    error "現在の状態を確認できないため、ONにしませんでした。"
    return 1
  }
  if [ "$value" = "1" ]; then
    printf 'すでにONです。\n'
    warn_display_not_kept
    status
    return 0
  fi

  source=$(power_source) || source=""
  if [ "$source" != "AC Power" ]; then
    confirm_battery_on || return 2
  fi

  set_sleep_disabled 1
  notify_app
  value=$(sleep_disabled_value) || value="unknown"
  if [ "$value" != "1" ]; then
    error "ONへの切り替えを確認できませんでした。"
    return 1
  fi

  notify "ON：蓋を閉じてもAI処理を継続します"
  printf 'ONにしました。作業後は ai-off で必ず解除してください。\n'
  warn_display_not_kept
  status
}

turn_off() {
  local value

  value=$(sleep_disabled_value) || value="unknown"
  if [ "$value" != "0" ]; then
    set_sleep_disabled 0
    notify_app
  fi

  value=$(sleep_disabled_value) || value="unknown"
  if [ "$value" != "0" ]; then
    error "OFFへの切り替えを確認できませんでした。"
    return 1
  fi

  notify "OFF：通常のスリープ動作に戻しました"
  printf 'OFFにしました。通常のmacOSスリープ動作に戻っています。\n'
  status
}

toggle() {
  local value
  value=$(sleep_disabled_value) || {
    error "現在の状態を確認できないため、切り替えませんでした。"
    return 1
  }

  if [ "$value" = "1" ]; then
    turn_off
  else
    turn_on
  fi
}

resolve_app_executable() {
  local candidate

  if [ -n "$APP_EXECUTABLE_OVERRIDE" ] && [ -x "$APP_EXECUTABLE_OVERRIDE" ]; then
    printf '%s\n' "$APP_EXECUTABLE_OVERRIDE"
    return 0
  fi

  for candidate in \
    "$CONTENTS_DIR/MacOS/$APP_NAME" \
    "$INSTALLED_APP/Contents/MacOS/$APP_NAME" \
    "$SCRIPT_DIR/.build/$APP_NAME.app/Contents/MacOS/$APP_NAME"; do
    if [ -x "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done

  return 1
}

passwordless_status() {
  local executable
  executable=$(resolve_app_executable) || return 2
  "$executable" --passwordless-status >/dev/null 2>&1
}

setup_passwordless() {
  local executable
  executable=$(resolve_app_executable) || {
    error "インストール済みアプリが見つかりません。先に ./install.sh を実行してください。"
    return 1
  }

  if passwordless_status; then
    printf 'パスワード省略はすでに設定済みです。\n'
    return 0
  fi

  printf 'macOSの確認画面を表示します。許可するのはpmsetのON/OFF 2コマンドだけです。\n'
  "$executable" --install-passwordless
  if ! passwordless_status; then
    error "パスワード省略設定を確認できませんでした。"
    return 1
  fi
  printf '設定完了: 次回からON/OFF時のパスワード入力は不要です。\n'
}

remove_passwordless() {
  local executable
  executable=$(resolve_app_executable) || {
    error "インストール済みアプリが見つかりません。"
    return 1
  }

  if ! passwordless_status; then
    printf 'パスワード省略はすでに解除されています。\n'
    return 0
  fi

  "$executable" --uninstall-passwordless
  if passwordless_status; then
    error "パスワード省略設定が残っています。"
    return 1
  fi
  printf '解除完了: 次回から切り替え時にmacOSの管理者確認が表示されます。\n'
}

display_keep_enabled() {
  local value
  value=$("$DEFAULTS" read "$BUNDLE_ID" "$DISPLAY_KEEP_KEY" 2>/dev/null) || return 1
  [ "$value" = "1" ]
}

app_is_running() {
  "$PGREP" -x "$APP_NAME" >/dev/null 2>&1
}

warn_display_not_kept() {
  if display_keep_enabled && ! app_is_running; then
    printf '注意: 常駐アプリが動いていないため、画面は保たれません。\n'
  fi
}

# 切り替えの直後に、常駐アプリへ1回だけ知らせる。中身は持たせず、
# アプリ側は実際のSleepDisabledを読み直す。届かなくても切り替え自体は成立する。
notify_app() {
  "$NOTIFYUTIL" -p "$STATE_CHANGED_NOTIFICATION" >/dev/null 2>&1 || true
}

# `pmset -g custom` から「電源名=分」を1行ずつ出す。読むだけ。
display_sleep_values() {
  local output
  output=$("$PMSET" -g custom 2>/dev/null) || return 1
  printf '%s\n' "$output" | /usr/bin/awk '
    /^[A-Za-z].*:$/ { section = $0; sub(/:$/, "", section); next }
    $1 == "displaysleep" && $2 ~ /^[0-9]+$/ { printf "%s=%s\n", section, $2 }
  '
}

# sysadminctlは結果を標準エラーへ出す。off / on / unknown のいずれかを返す。
screen_lock_state() {
  local output
  output=$("$SYSADMINCTL" -screenLock status 2>&1 >/dev/null) || true
  case "$output" in
    *"screenLock is off"*) printf 'off\n' ;;
    *"screenLock delay is"*) printf 'on\n' ;;
    *) printf 'unknown\n' ;;
  esac
}

doctor_display_keep() {
  local keep_enabled=0
  local values=""
  local line
  local never_sleeps=0
  local lock_state

  if display_keep_enabled; then
    keep_enabled=1
    printf '[INFO] ONの間は画面を消さない: オン\n'
  else
    printf '[INFO] ONの間は画面を消さない: オフ\n'
  fi

  values=$(display_sleep_values) || values=""
  if [ -z "$values" ]; then
    printf '[INFO] 画面を消すまでの時間: 確認できません\n'
  else
    while IFS= read -r line; do
      if [ "${line##*=}" = "0" ]; then
        never_sleeps=1
        printf '[INFO] 画面を消すまでの時間（%s）: 消えない設定\n' "${line%%=*}"
      else
        printf '[INFO] 画面を消すまでの時間（%s）: %s分\n' "${line%%=*}" "${line##*=}"
      fi
    done <<EOF_VALUES
$values
EOF_VALUES
  fi

  lock_state=$(screen_lock_state)
  case "$lock_state" in
    off) printf '[INFO] 画面ロック: オフ\n' ;;
    on) printf '[INFO] 画面ロック: オン\n' ;;
    *) printf '[INFO] 画面ロック: 確認できません\n' ;;
  esac

  [ "$keep_enabled" -eq 1 ] || return 0

  if [ "$lock_state" = "off" ]; then
    printf '[WARN] 画面ロックがオフのため、OFFにしても画面はロックされません。システム設定の「ロック画面」でパスワード要求を設定してください。\n'
  elif [ "$never_sleeps" -eq 1 ]; then
    printf '[WARN] 画面が消えない設定です。OFFにしても自動ではロックされない場合があります。システム設定の「ロック画面」で、画面を消すまでの時間を設定してください。\n'
  fi
  if ! app_is_running; then
    printf '[WARN] 常駐アプリが動いていません。ONの間に画面を保つのは、アプリが動いている時だけです。\n'
  fi
}

doctor() {
  local failures=0
  local source
  local value
  local executable
  local app_version="不明"
  local cli_command=""

  printf 'AI Shell Switch doctor %s\n' "$CLI_VERSION"
  printf 'CLI実体: %s\n' "$SCRIPT_PATH"

  if [ -x "$PMSET" ]; then
    printf '[OK] pmset: %s\n' "$PMSET"
  else
    printf '[NG] pmsetが実行できません: %s\n' "$PMSET"
    failures=$((failures + 1))
  fi

  source=$(power_source) || source="不明"
  value=$(sleep_disabled_value) || value="unknown"
  printf '[INFO] 電源: %s\n' "${source:-不明}"
  case "$value" in
    1) printf '[INFO] モード: ON\n' ;;
    0) printf '[INFO] モード: OFF\n' ;;
    *)
      printf '[NG] モードを読み取れません\n'
      failures=$((failures + 1))
      ;;
  esac

  if executable=$(resolve_app_executable); then
    printf '[OK] アプリ実行ファイル: %s\n' "$executable"
  else
    printf '[NG] アプリ実行ファイルが見つかりません\n'
    failures=$((failures + 1))
  fi

  if [ -f "$INSTALLED_APP/Contents/Info.plist" ]; then
    app_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INSTALLED_APP/Contents/Info.plist" 2>/dev/null || printf '不明')
    printf '[INFO] インストール済みアプリ: %s (%s)\n' "$INSTALLED_APP" "$app_version"
  fi

  doctor_display_keep

  if passwordless_status; then
    printf '[OK] パスワード省略: 設定済み\n'
  else
    printf '[WARN] パスワード省略: 未設定または確認不能（ai-setupで設定）\n'
  fi

  cli_command=$(command -v ai-shell-switch 2>/dev/null || true)
  if [ -n "$cli_command" ]; then
    printf '[OK] PATH: %s\n' "$cli_command"
  else
    printf '[WARN] ai-shell-switchがPATH上にありません。./install.shを再実行してください。\n'
  fi

  if [ "$failures" -gt 0 ]; then
    printf '診断結果: NG (%s件)\n' "$failures"
    return 1
  fi

  printf '診断結果: OK\n'
}

usage() {
  cat <<'EOF'
使い方: ai-shell-switch COMMAND

Commands:
  on        AI稼働モードをONにする（バッテリー駆動中は確認あり）
  off       通常のmacOSスリープへ戻す
  toggle    ON/OFFを切り替える
  status    現在の状態を表示する
  setup     初回だけ、切り替え時のパスワード省略を設定する
  unsetup   パスワード省略設定を解除する
  doctor    構成を変更せず診断する
  version   バージョンを表示する
  help      このヘルプを表示する

Options:
  --force, -f   バッテリー駆動中でも確認なしでONにする（on / toggle と併用）

Shortcuts:
  ai-on  ai-off  ai-toggle  ai-status  ai-setup  ai-unsetup  ai-doctor
EOF
}

INVOCATION=$(/usr/bin/basename "$0")
readonly INVOCATION
default_command=status
case "$INVOCATION" in
  ai-on) default_command=on ;;
  ai-off) default_command=off ;;
  ai-toggle) default_command=toggle ;;
  ai-status) default_command=status ;;
  ai-setup) default_command=setup ;;
  ai-unsetup) default_command=unsetup ;;
  ai-doctor) default_command=doctor ;;
esac

FORCE=0
filtered_args=()
for arg in "$@"; do
  case "$arg" in
    --force | -f) FORCE=1 ;;
    *) filtered_args+=("$arg") ;;
  esac
done
readonly FORCE
set -- ${filtered_args[@]+"${filtered_args[@]}"}

command_name=${1:-$default_command}
if [ "$#" -gt 0 ]; then
  shift
fi
if [ "$#" -ne 0 ]; then
  error "余分な引数があります: $*"
  usage >&2
  exit 64
fi

case "$command_name" in
  on) turn_on ;;
  off) turn_off ;;
  toggle) toggle ;;
  status) status ;;
  setup) setup_passwordless ;;
  unsetup) remove_passwordless ;;
  doctor) doctor ;;
  version | -v | --version) printf 'AI Shell Switch CLI %s\n' "$CLI_VERSION" ;;
  help | -h | --help) usage ;;
  *)
    error "不明なコマンドです: $command_name"
    usage >&2
    exit 64
    ;;
esac
