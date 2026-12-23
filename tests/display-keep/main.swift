import Foundation

// 実機の電源設定に触れずに、「持つ/手放す」の決め方だけを確かめる。
var acquired = 0
var released = 0
var nextToken: UInt32 = 1
var failNextAcquire = false

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        FileHandle.standardError.write("display-keep test failed: \(message)\n".data(using: .utf8)!)
        exit(EXIT_FAILURE)
    }
}

let keeper = DisplayKeeper(
    acquire: {
        if failNextAcquire { return nil }
        acquired += 1
        nextToken += 1
        return nextToken
    },
    release: { _ in released += 1 }
)
var holding: Int { acquired - released }

expect(!DisplayKeeper.shouldHold(enabled: false, mode: .on), "disabled setting must never hold")
expect(!DisplayKeeper.shouldHold(enabled: true, mode: .off), "OFF must never hold")
expect(DisplayKeeper.shouldHold(enabled: true, mode: .on), "enabled + ON must hold")

keeper.apply(enabled: false, mode: .on)
expect(holding == 0 && !keeper.isHolding, "setting off + ON must not hold")

for _ in 0..<3 {
    keeper.apply(enabled: true, mode: .on)
    keeper.apply(enabled: true, mode: .on)
    expect(holding == 1 && keeper.isHolding, "repeated ON must hold exactly one")
    keeper.apply(enabled: true, mode: .off)
    keeper.apply(enabled: true, mode: .off)
    expect(holding == 0 && !keeper.isHolding, "OFF must release everything")
}
expect(acquired == 3 && released == 3, "each ON/OFF cycle acquires and releases once")

keeper.apply(enabled: true, mode: .on)
keeper.apply(enabled: false, mode: .on)
expect(holding == 0, "turning the setting off during ON must release at once")

failNextAcquire = true
keeper.apply(enabled: true, mode: .on)
expect(!keeper.isHolding && keeper.lastAcquireFailed, "a failed acquire must be visible and hold nothing")
failNextAcquire = false
keeper.apply(enabled: true, mode: .on)
expect(keeper.isHolding && !keeper.lastAcquireFailed, "the next refresh must retry after a failure")
keeper.releaseIfHolding()
keeper.releaseIfHolding()
expect(holding == 0, "release on quit must be idempotent")

expect(ScreenLockReadiness.displaySleepMinutes(from: "Battery Power:\n displaysleep         2\nAC Power:\n displaysleep         0\n") == [2, 0], "displaysleep parse")
expect(ScreenLockReadiness.screenLockIsOff(from: "2026-01-01 00:00:00.000 sysadminctl[1:1] screenLock is off\n") == true, "lock off parse")
expect(ScreenLockReadiness.screenLockIsOff(from: "sysadminctl[1:1] screenLock delay is immediate\n") == false, "lock on parse")
expect(ScreenLockReadiness.screenLockIsOff(from: "something else") == nil, "unknown lock output must not be a verdict")
expect(ScreenLockReadiness.screenLockIsOff(from: "sysadminctl: -screenLock failed") == nil, "an error that mentions screenLock must not read as on")

print("display-keep: ok")
