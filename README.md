# AI Shell Switch

<p align="center">
  <img src="Assets/AppIcon.png" alt="AI Shell Switch app icon" width="160">
</p>

MacBookの蓋を閉じている間もローカルAI処理を継続させるための、macOSメニューバーアプリとCLIです。

**配布ページ:** [AI Shell Switchをダウンロード](https://trustdrivensystem.com/labs/ai-shell-switch/)

**ソースコード:** [sheer-jp/ai-shell-switch](https://github.com/sheer-jp/ai-shell-switch)

> [!CAUTION]
> ONはmacOSのスリープを無効化します。必ず電源アダプタを接続し、Macをバッグや布の中に入れず、作業後はOFFへ戻してください。

## 必要環境

- macOS 13以降
- Xcode Command Line Tools（`swiftc`）
- 電源アダプタ（ON時）

## インストール

配布ページの「ソースZIPをダウンロード」から取得するか、Gitでcloneします。

```sh
git clone https://github.com/sheer-jp/ai-shell-switch.git
cd ai-shell-switch
./install.sh
```

`~/Applications/AI Shell Switch.app` をインストールして起動し、同じCLI本体への短縮コマンドを `~/.local/bin` に作成します。アプリアイコンを開くと、現在状態とON/OFFボタンを持つ操作画面が表示されます。`~/.local/bin` がPATHにない環境では、追加方法をインストーラーが表示します。

ビルド用アプリは通常表示されない `.build/` に置かれ、インストール完了後に削除されます。FinderやLaunchpadで利用するアプリは `~/Applications` の1個だけです。

## 最初に1回だけ行う設定

切り替えのたびにパスワードを入力したくない場合は、次を1回実行します。

```sh
ai-setup
```

macOSの管理者確認はこの時だけ表示されます。許可される管理者操作は次の2コマンドだけです。

```text
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

解除する場合は `ai-unsetup` を実行します。設定しない場合も、ON/OFF時にmacOSの管理者確認を使う方式で動作します。

## コマンド

```sh
ai-on       # AI稼働モードをON（バッテリー駆動中は確認あり。--force で省略）
ai-off      # 普通のmacOSスリープへ戻す
ai-toggle   # ON/OFFを切り替える
ai-status   # 現在の状態と電源を表示
ai-doctor   # 設定を変更せず診断
```

すべての操作は統合コマンドでも利用できます。

```sh
ai-shell-switch on
ai-shell-switch off
ai-shell-switch toggle
ai-shell-switch status
ai-shell-switch setup
ai-shell-switch unsetup
ai-shell-switch doctor
```

コマンドが見つからない場合は、新しいターミナルを開いて `ai-doctor` を実行してください。それでも見つからない場合は `./install.sh` を再実行します。

## メニューバーとショートカット

画面上部の表示をクリックして切り替えます。

- `AI ON`: 蓋を閉じてもスリープしない設定
- `AI OFF`: 普通のmacOSスリープ設定
- `AI ON ⚠︎`: ONのままバッテリー駆動になっている警告

全体ショートカットの既定は `Option + Command + X`（`⌥⌘X`）です。カット（`⌘X`）などのシステム標準操作や、主要アプリの既定とぶつかりにくい組み合わせを選んでいます。押すたびにONとOFFがその場で切り替わり、結果は毎回、画面上部に一瞬だけ表示されます（どの画面・フルスクリーン中でも埋もれずに表示されます）。バッテリー駆動中にONへ切り替えた場合は、発熱と電池残量への注意もあわせて表示します。OFFはいつでも確認なしで、その場で通常のスリープに戻ります。ショートカットはメニューバーの `ショートカットを変更…` から、好きなキーの組み合わせに変更できます。Caps LockはmacOSで通常の修飾キーとして扱われず、文字入力中の誤操作も起きやすいため使用していません。

初回起動時にユーザー用のログイン起動へ登録します。メニューの `ログイン時にも起動` からいつでも解除できます。

設定はメニューバーの「設定…」（⌘,）か、操作画面右上の歯車から。ショートカットの変更・ログイン時の起動・パスワード省略・画面の連動をまとめてあります。

## ONの間は画面を消さない（任意）

設定の「ONの間は画面を消さない」をオンにすると、AI稼働モードがONの間だけ、画面が消えずスクリーンセーバーも始まりません。OFFに戻すと、macOSの設定どおりに画面が消えます。最初はオフです。

AIを動かす間だけ画面を保ち、ふだんはmacOSの画面ロックをそのまま使うための機能です。macOS側の「システム設定 > ロック画面」で、画面を消すまでの時間とパスワード要求を設定しておくと、OFFの間は自動でロックがかかります。

- 画面を保つのは常駐アプリです。アプリを終了した時や落ちた時は、画面は通常どおり消えます。
- `ai-on` などCLIで切り替えた時も、常駐アプリが動いていれば連動します。アプリが動いていない時は、CLIでONにしても画面は保たれません。
- この機能はmacOSの電源設定（`pmset`の値）と画面ロックの設定を書き換えません。パスワード省略で許可するコマンドも増えません。
- 蓋を閉じた時に画面がロックされるかどうかは、macOSの設定と機種によります。ロック中も処理は続きますが、画面を操作する作業は進みません。

## アプリアイコンから開く

FinderまたはLaunchpadで `AI Shell Switch` のアイコンをクリックすると、操作画面が前面に開きます。

- 常駐中で画面を閉じている場合: 同じ操作画面をもう一度開きます。
- 常駐が終了している場合: アプリを起動し直して操作画面を開きます。
- ログイン時の自動起動: 画面を勝手に出さず、メニューバーへ静かに常駐します。

操作画面を閉じてもメニューバー常駐は続きます。完全に止める場合は、メニューバーの `終了` を選びます。

## 診断

```sh
ai-doctor
```

次を変更せずに確認します。

- `pmset` と実際のON/OFF状態
- AC／バッテリー電源
- インストール済みアプリとバージョン
- パスワード省略設定
- 「ONの間は画面を消さない」のオン／オフ
- 画面を消すまでの時間（`pmset -g custom` の `displaysleep`）
- 画面ロックのオン／オフ（`sysadminctl -screenLock status`）
- CLIのPATH

## 開発とテスト

```sh
./test.sh
./build.sh
```

`build.sh` は `Assets/AppIcon.png` からmacOS標準の `sips` と `iconutil` で `AppIcon.icns` を生成し、`.build/AI Shell Switch.app` を構築します。アプリ内の `Contents/Resources/ai-shell-switch` にはCLIも同梱します。`test.sh` はShellCheck、shfmt、Swift typecheck、モック化したON/OFF・ACガード・権限設定・画面の連動、アイコンの全サイズ、plist、署名、sudoers契約を検証します。テストは実機の電源設定を変更しません。

テストを実行する開発環境では `shellcheck`、`shfmt`、`jq` も必要です。

## 技術的な境界

- このスイッチはAIタスク自体を起動・停止・再開するものではありません。
- `pmset disablesleep` の挙動はMacの機種、macOS、電源、外部ディスプレイ、温度条件に左右されます。
- OFF時は `SleepDisabled=0` に戻し、通常のmacOSスリープ動作を使います。
- バッテリー駆動中のONは、アプリでは確認ダイアログ、CLIでは対話確認または `--force` を通します。OFFはいつでも実行できます。
- 通気を確保し、バッグや布の中ではONにしないでください。

## License

[MIT License](LICENSE)
