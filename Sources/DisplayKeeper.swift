import Foundation
import IOKit.pwr_mgt

// 「ONの間は画面を消さない」連動。
//
// 画面を保つ手段は、このプロセスが持つ電源アサーションだけにする。
// pmsetの値やsudoersの許可には触れない。プロセスが終了するとmacOSが
// アサーションを外すので、アプリが落ちた時は画面が普通に消える側へ戻る。
enum DisplayKeepSetting {
    static let defaultsKey = "KeepDisplayAwakeWhileOn"

    // 利用者が自分でオンにするまで働かない(未設定はオフ)。
    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: defaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }
}

final class DisplayKeeper {
    typealias Token = UInt32

    private let acquire: () -> Token?
    private let release: (Token) -> Void
    private var token: Token?

    // 直近の取得に失敗したか。設定画面の注意表示に使う。
    private(set) var lastAcquireFailed = false

    var isHolding: Bool { token != nil }

    init(
        acquire: @escaping () -> Token? = DisplayKeeper.acquireSystemAssertion,
        release: @escaping (Token) -> Void = DisplayKeeper.releaseSystemAssertion
    ) {
        self.acquire = acquire
        self.release = release
    }

    static func shouldHold(enabled: Bool, mode: ShellMode) -> Bool {
        enabled && mode == .on
    }

    // 実際に読み取った状態へ合わせる。何度呼んでも、持つ数は0か1だけ。
    func apply(enabled: Bool, mode: ShellMode) {
        if DisplayKeeper.shouldHold(enabled: enabled, mode: mode) {
            guard token == nil else { return }
            token = acquire()
            lastAcquireFailed = token == nil
        } else {
            lastAcquireFailed = false
            releaseIfHolding()
        }
    }

    func releaseIfHolding() {
        guard let held = token else { return }
        release(held)
        token = nil
    }

    private static func acquireSystemAssertion() -> Token? {
        var assertionID = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "AI Shell Switch keeps the display awake while ON" as CFString,
            &assertionID
        )
        return result == kIOReturnSuccess ? assertionID : nil
    }

    private static func releaseSystemAssertion(_ token: Token) {
        IOPMAssertionRelease(token)
    }
}

// 連動が意味を持つのは、macOS側で「画面を消すまでの時間」と「パスワード要求」が
// 設定されている時だけ。ここでは読むだけで、どちらの設定も変えない。
enum ScreenLockReadiness {
    static let acquireFailedNotice = "画面を保つ設定を有効にできませんでした。アプリを開き直してください。"
    static let lockOffNotice = "画面ロックがオフのため、OFFにしても画面はロックされません。システム設定の「ロック画面」でパスワード要求を設定してください。"
    static let neverSleepsNotice = "画面が消えない設定です。OFFにしても自動ではロックされない場合があります。システム設定の「ロック画面」で、画面を消すまでの時間を設定してください。"

    static func warning() -> String? {
        let lockIsOff = screenLockIsOff(from: run("/usr/sbin/sysadminctl", arguments: ["-screenLock", "status"]).error)
        if lockIsOff == true { return lockOffNotice }
        let displayNeverSleeps = displaySleepMinutes(from: run("/usr/bin/pmset", arguments: ["-g", "custom"]).output)
            .contains(0)
        return displayNeverSleeps ? neverSleepsNotice : nil
    }

    // `pmset -g custom` の全電源ぶんの displaysleep を返す。
    static func displaySleepMinutes(from text: String) -> [Int] {
        text.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: { $0.isWhitespace })
            guard fields.count >= 2, fields[0] == "displaysleep" else { return nil }
            return Int(fields[1])
        }
    }

    // sysadminctlは結果を標準エラーへ出す。形が読めない時はnil(分からない)。
    static func screenLockIsOff(from text: String) -> Bool? {
        if text.contains("screenLock is off") { return true }
        if text.contains("screenLock delay is") { return false }
        return nil
    }

    private static func run(_ executable: String, arguments: [String]) -> (output: String, error: String) {
        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
            let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
            let error = errorPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (
                String(data: output, encoding: .utf8) ?? "",
                String(data: error, encoding: .utf8) ?? ""
            )
        } catch {
            return ("", "")
        }
    }
}
