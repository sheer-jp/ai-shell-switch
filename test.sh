#!/bin/bash

set -euo pipefail

ROOT=$(cd "$(/usr/bin/dirname "$0")" && /bin/pwd -P)
readonly ROOT
readonly SWITCH="$ROOT/ai-shell-switch.sh"
readonly FIXTURES="$ROOT/tests/fixtures"
SOURCE_FILES=("$ROOT"/Sources/*.swift)
SHELLCHECK_BIN=$(command -v shellcheck || true)
readonly SHELLCHECK_BIN
SHFMT_BIN=$(command -v shfmt || true)
readonly SHFMT_BIN
JQ_BIN=$(command -v jq || true)
readonly JQ_BIN

if [ -z "$SHELLCHECK_BIN" ] || [ -z "$SHFMT_BIN" ] || [ -z "$JQ_BIN" ]; then
  printf 'test tools missing: install shellcheck, shfmt, and jq\n' >&2
  exit 69
fi

temp_dir=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/ai-shell-switch-test.XXXXXX")
cleanup() {
  /bin/rm -rf "$temp_dir"
}
trap cleanup EXIT

scripts=(
  "$SWITCH"
  "$ROOT/build.sh"
  "$ROOT/install.sh"
  "$FIXTURES/mock-pmset.sh"
  "$FIXTURES/mock-sudo.sh"
  "$FIXTURES/mock-osascript.sh"
  "$FIXTURES/mock-app.sh"
  "$FIXTURES/mock-defaults.sh"
  "$FIXTURES/mock-sysadminctl.sh"
  "$FIXTURES/mock-pgrep.sh"
  "$FIXTURES/mock-notifyutil.sh"
)

for script in "${scripts[@]}"; do
  /bin/bash -n "$script"
done

"$SHELLCHECK_BIN" "${scripts[@]}"
"$SHFMT_BIN" -d -i 2 -ci "${scripts[@]}"
/usr/bin/swiftc -typecheck -module-cache-path "$temp_dir/module-cache" -framework AppKit -framework Carbon -framework IOKit "${SOURCE_FILES[@]}"
/usr/bin/swiftc \
  -module-cache-path "$temp_dir/module-cache" \
  -framework AppKit \
  -framework IOKit \
  -o "$temp_dir/display-keep-test" \
  "$ROOT/Sources/DisplayKeeper.swift" \
  "$ROOT/Sources/PowerController.swift" \
  "$ROOT/Sources/PrivilegedToggleManager.swift" \
  "$ROOT/tests/display-keep/main.swift"
"$temp_dir/display-keep-test" >/dev/null
/usr/bin/plutil -lint "$ROOT/Info.plist" >/dev/null
"$JQ_BIN" -e . "$ROOT/done-criteria.json" >/dev/null
"$JQ_BIN" -e . "$ROOT/trust/tech-decision.json" "$ROOT/trust/roadmap.json" >/dev/null

icon_width=$(/usr/bin/sips -g pixelWidth "$ROOT/Assets/AppIcon.png" 2>/dev/null | /usr/bin/awk '$1 == "pixelWidth:" { print $2; exit }')
icon_height=$(/usr/bin/sips -g pixelHeight "$ROOT/Assets/AppIcon.png" 2>/dev/null | /usr/bin/awk '$1 == "pixelHeight:" { print $2; exit }')
icon_alpha=$(/usr/bin/sips -g hasAlpha "$ROOT/Assets/AppIcon.png" 2>/dev/null | /usr/bin/awk '$1 == "hasAlpha:" { print $2; exit }')
if [ "$icon_width" != "1024" ] || [ "$icon_height" != "1024" ] || [ "$icon_alpha" != "yes" ]; then
  printf 'AppIcon source must be a 1024x1024 PNG with alpha\n' >&2
  exit 1
fi

plist_icon=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$ROOT/Info.plist")
if [ "$plist_icon" != "AppIcon.icns" ]; then
  printf 'CFBundleIconFile must point to AppIcon.icns\n' >&2
  exit 1
fi

state_file="$temp_dir/sleep-disabled"
rule_file="$temp_dir/passwordless-rule"
bin_dir="$temp_dir/bin"
/bin/mkdir -p "$bin_dir"
printf '0\n' >"$state_file"
printf '1\n' >"$rule_file"

for alias_name in ai-shell-switch ai-on ai-off ai-toggle ai-status ai-setup ai-unsetup ai-doctor; do
  /bin/ln -s "$SWITCH" "$bin_dir/$alias_name"
done

export AI_SHELL_SWITCH_PMSET="$FIXTURES/mock-pmset.sh"
export AI_SHELL_SWITCH_SUDO="$FIXTURES/mock-sudo.sh"
export AI_SHELL_SWITCH_OSASCRIPT="$FIXTURES/mock-osascript.sh"
export AI_SHELL_SWITCH_APP_EXECUTABLE="$FIXTURES/mock-app.sh"
export AI_SHELL_SWITCH_INSTALLED_APP="$temp_dir/AI Shell Switch.app"
export AI_SHELL_SWITCH_NOTIFICATIONS=0
export AI_SHELL_SWITCH_NOTIFYUTIL="$FIXTURES/mock-notifyutil.sh"
export AI_SHELL_SWITCH_DEFAULTS="$FIXTURES/mock-defaults.sh"
export AI_SHELL_SWITCH_SYSADMINCTL="$FIXTURES/mock-sysadminctl.sh"
export AI_SHELL_SWITCH_PGREP="$FIXTURES/mock-pgrep.sh"
export AI_SHELL_SWITCH_TEST_NOTIFY_LOG="$temp_dir/notify.log"
: >"$AI_SHELL_SWITCH_TEST_NOTIFY_LOG"
export AI_SHELL_SWITCH_TEST_PASSWORDLESS=1
export AI_SHELL_SWITCH_TEST_POWER="AC Power"
export AI_SHELL_SWITCH_TEST_RULE_STATE="$rule_file"
export AI_SHELL_SWITCH_TEST_STATE="$state_file"
export PATH="$bin_dir:$PATH"

assert_state() {
  local expected=$1
  local actual
  actual=$(/bin/cat "$state_file")
  if [ "$actual" != "$expected" ]; then
    printf 'expected SleepDisabled=%s, got %s\n' "$expected" "$actual" >&2
    exit 1
  fi
}

status_output=$("$SWITCH" status)
case "$status_output" in
  *"AIクラムシェル運転: OFF"*"電源: AC Power"*) ;;
  *)
    printf 'status output contract failed\n' >&2
    exit 1
    ;;
esac

assert_notify_count() {
  local expected=$1
  local expected_state=${2:-}
  local actual
  local last_state
  actual=$(/usr/bin/grep -c '^dev.arisa.ai-shell-switch.state-changed [01]$' "$AI_SHELL_SWITCH_TEST_NOTIFY_LOG" || true)
  if [ "$actual" != "$expected" ]; then
    printf 'expected %s state-changed notifications, got %s\n' "$expected" "$actual" >&2
    exit 1
  fi
  # 知らせは切り替えの後に送る。送った時点で、新しい状態になっていること。
  if [ -n "$expected_state" ]; then
    last_state=$(/usr/bin/tail -n 1 "$AI_SHELL_SWITCH_TEST_NOTIFY_LOG" | /usr/bin/awk '{ print $2 }')
    if [ "$last_state" != "$expected_state" ]; then
      printf 'notification must follow the change: expected state %s, saw %s\n' "$expected_state" "$last_state" >&2
      exit 1
    fi
  fi
}

"$SWITCH" on >/dev/null
assert_state 1
assert_notify_count 1 1
"$SWITCH" on >/dev/null
assert_notify_count 1
"$SWITCH" toggle >/dev/null
assert_state 0
assert_notify_count 2 0
"$SWITCH" off >/dev/null
assert_notify_count 2
"$bin_dir/ai-on" >/dev/null
assert_state 1
"$bin_dir/ai-off" >/dev/null
assert_state 0
"$bin_dir/ai-toggle" >/dev/null
assert_state 1
"$bin_dir/ai-toggle" >/dev/null
assert_state 0

if AI_SHELL_SWITCH_TEST_POWER="Battery Power" "$SWITCH" on >"$temp_dir/battery.out" 2>&1; then
  printf 'battery guard unexpectedly allowed non-interactive ON without --force\n' >&2
  exit 1
else
  battery_exit=$?
fi
if [ "$battery_exit" -ne 2 ]; then
  printf 'battery guard returned %s instead of 2\n' "$battery_exit" >&2
  exit 1
fi
assert_state 0
if ! /usr/bin/grep -q -- '--force' "$temp_dir/battery.out"; then
  printf 'battery guard message must mention --force\n' >&2
  exit 1
fi

AI_SHELL_SWITCH_TEST_POWER="Battery Power" "$SWITCH" on --force >/dev/null
assert_state 1
AI_SHELL_SWITCH_TEST_POWER="Battery Power" "$bin_dir/ai-off" >/dev/null
assert_state 0
AI_SHELL_SWITCH_TEST_POWER="Battery Power" "$bin_dir/ai-on" --force >/dev/null
assert_state 1
AI_SHELL_SWITCH_TEST_POWER="Battery Power" "$bin_dir/ai-toggle" >/dev/null
assert_state 0

printf '0\n' >"$rule_file"
"$SWITCH" setup >/dev/null
if [ "$(/bin/cat "$rule_file")" != "1" ]; then
  printf 'setup did not install the mocked rule\n' >&2
  exit 1
fi
"$SWITCH" setup >/dev/null
"$bin_dir/ai-unsetup" >/dev/null
if [ "$(/bin/cat "$rule_file")" != "0" ]; then
  printf 'unsetup did not remove the mocked rule\n' >&2
  exit 1
fi
"$bin_dir/ai-unsetup" >/dev/null
printf '1\n' >"$rule_file"

doctor_output=$("$bin_dir/ai-doctor")
case "$doctor_output" in
  *"診断結果: OK"*) ;;
  *)
    printf 'doctor output contract failed\n' >&2
    exit 1
    ;;
esac

assert_doctor() {
  local label=$1
  local expectation=$2
  local text=$3
  local output
  output=$("$bin_dir/ai-doctor")
  case "$output" in
    *"診断結果: OK"*) ;;
    *)
      printf 'doctor must stay OK (%s)\n' "$label" >&2
      exit 1
      ;;
  esac
  if printf '%s\n' "$output" | /usr/bin/grep -qF -- "$text"; then
    [ "$expectation" = "has" ] && return 0
  else
    [ "$expectation" = "lacks" ] && return 0
  fi
  printf 'doctor display-keep contract failed (%s): %s "%s"\n' "$label" "$expectation" "$text" >&2
  exit 1
}

# 連動がオフの利用者には、画面ロックの指摘を出さない。
assert_doctor "default" has "ONの間は画面を消さない: オフ"
assert_doctor "default" has "消えない設定"
assert_doctor "default" has "画面ロック: オフ"
assert_doctor "default" lacks "[WARN] 画面ロックがオフ"
assert_doctor "default" lacks "[WARN] 画面が消えない設定"
export AI_SHELL_SWITCH_TEST_DISPLAY_KEEP=1
assert_doctor "keep on, lock off" has "ONの間は画面を消さない: オン"
assert_doctor "keep on, lock off" has "[WARN] 画面ロックがオフ"
export AI_SHELL_SWITCH_TEST_SCREENLOCK=on
assert_doctor "keep on, display never sleeps" has "[WARN] 画面が消えない設定"
assert_doctor "keep on, display never sleeps" lacks "[WARN] 画面ロックがオフ"
export AI_SHELL_SWITCH_TEST_DISPLAYSLEEP_AC=10
export AI_SHELL_SWITCH_TEST_DISPLAYSLEEP_BATTERY=2
assert_doctor "ready" has "画面を消すまでの時間（AC Power）: 10分"
assert_doctor "ready" has "画面ロック: オン"
assert_doctor "ready" lacks "[WARN] 画面ロックがオフ"
assert_doctor "ready" lacks "[WARN] 画面が消えない設定"
assert_doctor "ready" lacks "常駐アプリが動いていません"
export AI_SHELL_SWITCH_TEST_APP_RUNNING=0
assert_doctor "app stopped" has "[WARN] 常駐アプリが動いていません"
on_output=$("$SWITCH" on)
case "$on_output" in
  *"常駐アプリが動いていないため、画面は保たれません"*) ;;
  *)
    printf 'ON without the resident app must say the display is not kept\n' >&2
    exit 1
    ;;
esac
already_on_output=$("$SWITCH" on)
case "$already_on_output" in
  *"すでにONです"*"常駐アプリが動いていないため、画面は保たれません"*) ;;
  *)
    printf 'ON while already ON without the resident app must also say the display is not kept\n' >&2
    exit 1
    ;;
esac
"$SWITCH" off >/dev/null
assert_state 0
export AI_SHELL_SWITCH_TEST_APP_RUNNING=1
export AI_SHELL_SWITCH_TEST_SCREENLOCK=garbage
assert_doctor "unreadable lock state" has "画面ロック: 確認できません"
assert_doctor "unreadable lock state" lacks "[WARN] 画面ロックがオフ"
unset AI_SHELL_SWITCH_TEST_DISPLAY_KEEP AI_SHELL_SWITCH_TEST_SCREENLOCK
unset AI_SHELL_SWITCH_TEST_DISPLAYSLEEP_AC AI_SHELL_SWITCH_TEST_DISPLAYSLEEP_BATTERY

version_output=$("$SWITCH" version)
case "$version_output" in
  *"1.8.0"*) ;;
  *)
    printf 'version output contract failed\n' >&2
    exit 1
    ;;
esac

if "$SWITCH" invalid-command >"$temp_dir/invalid.out" 2>&1; then
  printf 'invalid command unexpectedly succeeded\n' >&2
  exit 1
else
  invalid_exit=$?
fi
if [ "$invalid_exit" -ne 64 ]; then
  printf 'invalid command returned %s instead of 64\n' "$invalid_exit" >&2
  exit 1
fi

for contract_text in \
  "AI ON" \
  "AI OFF" \
  "操作画面を開く…" \
  "通常スリープに戻す（OFF）" \
  "AI稼働モードにする（ON）" \
  "applicationShouldHandleReopen" \
  "showControlWindow" \
  'CommandLine.arguments.contains("--background")' \
  "ショートカット: " \
  "ショートカットを変更…" \
  "バッテリー駆動中にONにしますか？" \
  "presentFront(" \
  "fullScreenAuxiliary" \
  "makeKeyAndOrderFront" \
  "nonactivatingPanel" \
  "orderFrontRegardless" \
  "OFFにしました。いつものスリープに戻ります" \
  "viaHotKey" \
  "GlobalShortcutKeyCode" \
  "ShortcutCaptureView" \
  "performKeyEquivalent" \
  "configureMainMenu" \
  "入力待ち…" \
  "handleGlobalHotKey" \
  "NOPASSWD:" \
  "/usr/bin/pmset -a disablesleep 0" \
  "/usr/bin/pmset -a disablesleep 1" \
  "SettingsWindowController" \
  "設定…" \
  "gearshape" \
  "reassessStatusItemPlacement" \
  "IOPSNotificationCreateRunLoopSource" \
  "didWakeNotification" \
  "menuWillOpen" \
  "tolerance = 15"; do
  if ! /usr/bin/grep -q "$contract_text" "${SOURCE_FILES[@]}"; then
    printf 'menu contract missing: %s\n' "$contract_text" >&2
    exit 1
  fi
done

shortcut_handler=$(/usr/bin/sed -n '/private func handleGlobalHotKey()/,/^    }/p' "$ROOT/Sources/AppDelegate.swift")
case "$shortcut_handler" in
  *"performToggle(enabling: enabling, viaHotKey: true)"*) ;;
  *)
    printf 'global shortcut must toggle between ON and OFF\n' >&2
    exit 1
    ;;
esac
case "$shortcut_handler" in
  *"showControlWindow()"*)
    printf 'global shortcut must not open the control window instead of toggling\n' >&2
    exit 1
    ;;
esac

if ! /usr/bin/grep -q '\["/usr/bin/open", "-gj", Bundle.main.bundlePath, "--args", "--background"\]' "${SOURCE_FILES[@]}"; then
  printf 'login launch must stay in the background while manual app launches show controls\n' >&2
  exit 1
fi

if ! /usr/bin/grep -q 'statusItem?.isVisible = true' "$ROOT/Sources/AppDelegate.swift"; then
  printf 'menu bar status item must restore itself when hidden\n' >&2
  exit 1
fi

for display_recovery_contract in \
  "NSApplication.didChangeScreenParametersNotification" \
  "NSStatusBar.system.removeStatusItem" \
  "applicationShouldHandleReopen" \
  "rebuildStatusItem()" \
  "メニューバーアイコンを復活" \
  "restoreStatusItemAction" \
  "auxiliaryTopRightArea" \
  "enableDockFallbackIfStatusItemIsObscured" \
  "setActivationPolicy(.regular)"; do
  if ! /usr/bin/grep -q "$display_recovery_contract" "${SOURCE_FILES[@]}"; then
    printf 'display recovery contract missing: %s\n' "$display_recovery_contract" >&2
    exit 1
  fi
done

for compact_status_contract in \
  "NSStatusItem.squareLength" \
  "bolt.circle.fill" \
  "moon.zzz" \
  "exclamationmark.triangle.fill" \
  "button.imagePosition = .imageOnly" \
  "button.setAccessibilityLabel"; do
  if ! /usr/bin/grep -q "$compact_status_contract" "$ROOT/Sources/AppDelegate.swift"; then
    printf 'compact status icon contract missing: %s\n' "$compact_status_contract" >&2
    exit 1
  fi
done

if /usr/bin/grep -q 'statusItem.button?.title = currentState' "$ROOT/Sources/AppDelegate.swift"; then
  printf 'status item must not use a variable-width state title\n' >&2
  exit 1
fi

rule_command_count=$(/usr/bin/grep -Eh '^[[:space:]]*"/usr/bin/pmset -a disablesleep [01]"' "${SOURCE_FILES[@]}" | /usr/bin/wc -l | /usr/bin/tr -d ' ')
if [ "$rule_command_count" -ne 2 ]; then
  printf 'sudoers contract must contain exactly two pmset commands\n' >&2
  exit 1
fi

if /usr/bin/grep -Eq 'NOPASSWD:[[:space:]]*(ALL|/bin/|/usr/bin/[^p])' "${SOURCE_FILES[@]}"; then
  printf 'sudoers contract is broader than the two pmset commands\n' >&2
  exit 1
fi

# 画面の連動は、このプロセスの電源アサーションだけで行う。pmsetの
# displaysleepを書かない・画面ロックの設定を変えない・caffeinateを使わない・
# 繰り返しのタイマーを増やさない、の4点を確かめる(sudoersは上の検査)。
for display_keep_contract in \
  "kIOPMAssertionTypePreventUserIdleDisplaySleep" \
  "IOPMAssertionRelease" \
  "UserDefaults.standard.bool(forKey: defaultsKey)" \
  "notify_register_dispatch" \
  "displayKeeper.releaseIfHolding()" \
  "ONの間は画面を消さない"; do
  if ! /usr/bin/grep -q "$display_keep_contract" "${SOURCE_FILES[@]}"; then
    printf 'display keep contract missing: %s\n' "$display_keep_contract" >&2
    exit 1
  fi
done

if /usr/bin/grep -Eq -- '-[abc]"?[ ,]+"?displaysleep|caffeinate' "${SOURCE_FILES[@]}" "$SWITCH"; then
  printf 'display keep must not write pmset displaysleep or spawn caffeinate\n' >&2
  exit 1
fi

# sysadminctl -screenLock は状態の読み取り(status)にしか使わない。
if /usr/bin/grep -h -- '-screenLock' "${SOURCE_FILES[@]}" "$SWITCH" | /usr/bin/grep -qv 'status'; then
  printf 'the screen-lock setting must only be read, never changed\n' >&2
  exit 1
fi

# 連動の本体: 実際の状態を読んだ直後に、その状態へ合わせていること。
state_refresh=$(/usr/bin/sed -n '/private func readAndApplyState()/,/^    }/p' "$ROOT/Sources/AppDelegate.swift")
case "$state_refresh" in
  *"currentState = PowerController.read()"*"displayKeeper.apply(enabled: DisplayKeepSetting.isEnabled, mode: currentState.mode)"*) ;;
  *)
    printf 'the state refresh must apply display keep right after reading the real state\n' >&2
    exit 1
    ;;
esac
if ! /usr/bin/grep -q 'refreshRequestedWhileRefreshing = true' "$ROOT/Sources/AppDelegate.swift"; then
  printf 'nested state refreshes must be deferred, not run inside each other\n' >&2
  exit 1
fi

# アプリとCLIは、同じ知らせの名前と同じ設定キーを使う。
for shared_name in \
  "dev.arisa.ai-shell-switch.state-changed" \
  "KeepDisplayAwakeWhileOn"; do
  if ! /usr/bin/grep -q "\"$shared_name\"" "${SOURCE_FILES[@]}" || ! /usr/bin/grep -q "\"$shared_name\"" "$SWITCH"; then
    printf 'app and CLI must share the name: %s\n' "$shared_name" >&2
    exit 1
  fi
done

timer_count=$(/usr/bin/grep -Eho 'repeats: true|DispatchSource\.makeTimerSource' "${SOURCE_FILES[@]}" | /usr/bin/wc -l | /usr/bin/tr -d ' ')
if [ "$timer_count" -ne 1 ]; then
  printf 'the resident app must keep exactly one repeating safety-net timer, found %s\n' "$timer_count" >&2
  exit 1
fi

if ! /usr/bin/grep -q 'Contents/Resources/ai-shell-switch' "$ROOT/install.sh"; then
  printf 'installer does not expose the bundled CLI\n' >&2
  exit 1
fi

if ! /usr/bin/grep -q '/.build' "$ROOT/build.sh"; then
  printf 'build output is not hidden under .build\n' >&2
  exit 1
fi

test_build_dir="$temp_dir/build"
AI_SHELL_SWITCH_BUILD_DIR="$test_build_dir" "$ROOT/build.sh" >/dev/null
built_app="$test_build_dir/AI Shell Switch.app"
built_icon="$built_app/Contents/Resources/AppIcon.icns"
if [ ! -f "$built_icon" ]; then
  printf 'built app is missing AppIcon.icns\n' >&2
  exit 1
fi
/usr/bin/codesign --verify --deep --strict "$built_app"
/usr/bin/iconutil -c iconset "$built_icon" -o "$temp_dir/verified.iconset"
for icon_file in \
  icon_16x16.png \
  icon_16x16@2x.png \
  icon_32x32.png \
  icon_32x32@2x.png \
  icon_128x128.png \
  icon_128x128@2x.png \
  icon_256x256.png \
  icon_256x256@2x.png \
  icon_512x512.png \
  icon_512x512@2x.png; do
  if [ ! -f "$temp_dir/verified.iconset/$icon_file" ]; then
    printf 'generated icns is missing representation: %s\n' "$icon_file" >&2
    exit 1
  fi
done

printf 'PASS: shell lint, mocked transitions, menu app, icon bundle, plist, and CLI contracts\n'
