# MdViewer

Markdown を Edge のアプリウィンドウで表示するビューア。.md をダブルクリックするだけで、見やすく表示する。

- Windows 専用
- 追加のライブラリやインストーラーは不要（PowerShell 7 に同梱の Markdig で変換する）
- 表示時に外部通信をしない（詳細は「セキュリティ」の節）

## 必要なもの

- Windows 11（Windows 10 は未確認）
- PowerShell 7 (pwsh)
- Microsoft Edge

動作確認環境: Windows 11、PowerShell 7.7（ストア版）、Microsoft Edge

## インストール / 更新

1. 入手したフォルダを、使い続ける場所に置く（ZIP の場合は「すべて展開」する）。**置いた場所がそのままインストール先になる**
   - 例: `D:\Tools\MdViewer`、`%LOCALAPPDATA%\MdViewer` など。ダウンロード フォルダは整理の際に消しやすいので避ける
2. そのフォルダの `install.cmd` をダブルクリックする
   - 最初にインストール先を聞かれる。通常は何も入力せずに Enter（今のフォルダをそのまま使う）
   - 別の場所にコピーして使う場合はフォルダのパスを入力する。入力したフォルダの中に `MdViewer` フォルダが作られる
   - ZIP を展開せずに中から実行した場合など、今のフォルダが使えない場所のときは `%LOCALAPPDATA%\MdViewer` へのコピーが既定になる
   - 管理者権限は不要
   - 画面の案内に従う。すでに別のアプリ（VS Code 等）で .md を開く設定になっている場合は、最後に「右クリック > プログラムから開く > 別のプログラムを選択 > MdViewer > 常に使う」の操作を案内する
3. .md ファイルをダブルクリックして MdViewer で開けば完了

インストール後にフォルダを移動・削除すると、.md ファイルが開けなくなる。移動した場合は、移動先で `install.cmd` をもう一度実行する。

### 更新

新しい版を、今のフォルダに上書きで展開して `install.cmd` を実行する。別のフォルダに展開して実行した場合は、そちらに切り替わり、以前のフォルダの MdViewer のファイルを削除するか聞かれる。

## アンインストール

インストール先の `uninstall.cmd` をダブルクリックする。登録、一時ファイル、MdViewer のファイルが削除される。フォルダに他のファイルがある場合、それらとフォルダは残る（.md ファイル自体も削除されない）。

## うまくいかない場合

- install.cmd の画面に赤いメッセージが出た場合は、原因と対処が表示される。解決しない場合は、画面のスクリーンショットを添えて入手元に問い合わせる
- .md をダブルクリックしても MdViewer で開かない場合は、install.cmd をもう一度実行する
- 表示時のエラーは、MdViewer のウィンドウ内またはダイアログに表示される

## ファイル構成

| ファイル | 内容 |
|---|---|
| `install.cmd` / `uninstall.cmd` | インストール / アンインストール（ダブルクリック用） |
| `setup.ps1` | install.cmd / uninstall.cmd の本体 |
| `mdview.ps1` | ビューア本体 |
| `mdview.css` | 表示用スタイル（編集すると次に開いた .md から反映。更新時は上書きされる） |
| `mdview.ico` | アイコン（ファイルアイコン / ウィンドウアイコン） |
| `register.ps1` | 関連付けの登録・解除（setup.ps1 から呼ばれる。単体でも使える） |
| `security-test.md` | 防御が効いているかの確認用 |
| `LICENSE` | ライセンス（MIT） |

## 管理者・開発者向けの補足

- `install.cmd` / `uninstall.cmd` は Windows PowerShell 5.1 で `setup.ps1` を `-ExecutionPolicy Bypass` 付きで実行する
  - `.ps1` は UTF-8 (BOM 付き) で保存すること。BOM が無いと 5.1 で日本語が化ける
  - `.cmd` は文字化けを避けるため ASCII のみで書いている。メッセージはすべて `setup.ps1` が出す
- `setup.ps1` のオプション
  - `-InstallDir <パス>`: インストール先を指定してコピーする（質問しない）。フォルダ名が `MdViewer` でなければ、その中に `MdViewer` を作る
  - `-NoPause`: 質問・確認・エクスプローラーの表示をせずに実行する（インストール先は既定値。動作確認用）
- 既定のインストール先は `install.cmd` のあるフォルダ。一時フォルダ・ネットワーク上・書き込み不可のフォルダの場合は `%LOCALAPPDATA%\MdViewer` へのコピーを既定にする
- インストール先は別ファイルに記憶せず、関連付けのコマンド（`HKCU\Software\Classes\MdViewer.Markdown\shell\open\command` の `-File` のパス）から読み取る
- インストール先には隠しファイル `.mdviewer-installed`（目印）を置く。アンインストールは目印のあるフォルダだけを対象にし、削除するのは MdViewer のファイル（`setup.ps1` の `$installedFiles`）だけ。フォルダは空になった場合だけ削除する
  - `register.ps1` を直接実行して使っている開発用フォルダ等は目印が無いので削除しない。ただし開発用フォルダで `install.cmd` を実行すると目印が付き、`uninstall.cmd` でソースが削除されるので注意
- アンインストール時のインストール先は、関連付けの登録 → `uninstall.cmd` の場所 → `%LOCALAPPDATA%\MdViewer` の順に、目印のあるものを探す
- 任意の場所のフォルダをそのまま使う場合は、そのフォルダで `.\register.ps1` を実行する（実行時のフォルダの場所を登録する）
- 関連付けのコマンドには `-ExecutionPolicy Bypass` を付けている。グループポリシーで設定された実行ポリシーは上書きしない
- pwsh の検出
  - PowerShell 7 (pwsh) が見つからない場合は、エラーを表示して登録しない
  - ストア版 pwsh は実体パス（`C:\Program Files\WindowsApps\Microsoft.PowerShell_<バージョン>_...`）が更新のたびに変わるため、アプリ実行エイリアス（`%LOCALAPPDATA%\Microsoft\WindowsApps\` 配下の `pwsh.exe`）を登録する。エイリアスを無効にしている場合は登録しない
  - MSI 版は `C:\Program Files\PowerShell\7\pwsh.exe` で 7.x の更新ではパスが変わらない。メジャーバージョンが上がってパスが変わった場合は install.cmd を再実行する

## テーマ（ライト / ダーク）

- 既定（自動）は OS の設定に従ってライト / ダークを切り替える
  - 正確には Edge の「設定 > 外観 > 全体的な外観」に従う。既定値の「システムの既定」なら OS 設定どおりになる
- ウィンドウ右上のボタンで 自動 → ライト → ダーク の順に切り替わる
  - 選んだテーマは Edge に保存され、以降に開くすべての .md に適用される。開いている他の MdViewer ウィンドウも追従する
  - 「自動」に戻すと保存は消え、OS 設定に従う状態に戻る
- 配色は `mdview.css` の `:root` で `light-dark(ライト時の色, ダーク時の色)` として定義している。色を変える場合はここを編集する

## アイコンを変更したい場合

Windows 標準のアイコンを使う:

```powershell
.\register.ps1 -Icon '%SystemRoot%\System32\imageres.dll,-102'
```

任意の .ico を使う:

```powershell
.\register.ps1 -Icon 'C:\path\to\icon.ico,0'
```

エクスプローラーの表示が変わらない場合は `ie4uinit.exe -show` を実行する。それでも変わらなければサインアウトし直す。

## 登録の解除（register.ps1 を直接使う場合）

```powershell
.\register.ps1 -Uninstall
```

## 動作確認

Edge を起動せず、生成した HTML のパスだけ表示する。

```powershell
.\mdview.ps1 .\README.md -NoLaunch
```

## セキュリティ

表示時に外部通信は発生しない。

- CSP により、外部の画像・スタイル・フォント等の読み込みを禁止
- ローカルの画像（`<img>` / `![]()`）は、変換時に data URI として HTML に埋め込んで表示する
  - 対象はローカルドライブ上の png / jpg / gif / webp / bmp / ico / svg / avif（1 ファイル 20 MB まで）
  - UNC パス（`\\server\share\...`、`//server/...`、`file://server/...`）の画像は読み込まない（SMB 接続で Windows の認証情報が送られるのを防ぐ）
  - CSS の `url()` による画像、動画・音声は表示されない
- UNC パスへのリンクはクリックしても開かない（右クリックメニューから開いた場合は止められない）
- .md 内の `<script>`、`onerror` 等のイベント属性、`javascript:` リンクは実行されない
- `<meta>` `<link>` `<base>` `<iframe>` `<frame>` `<object>` `<embed>` `<form>` は文字として表示（無効化）
- `<details>` `<br>` `<kbd>` 等の無害なタグ、インラインの `style` 属性は使える
- リンクを自分でクリックした場合の遷移は止めない

`security-test.md` を MdViewer で開くと、上記が効いているかを項目ごとに確認できる（各項目の「期待結果」と見比べる）。

## 補足

- 変換後の HTML は `%TEMP%\MdViewer` に生成され、1 日経ったものは次回起動時に削除される
- BOM なしの .md は UTF-8 として読む（Shift_JIS は文字化けする）
- コンソールウィンドウが表示される場合は `conhost --headless` が使えない環境。`register.ps1` の `$command` を `pwsh.exe -WindowStyle Hidden ...` に変更する（一瞬ウィンドウが出る）

## ライセンス

MIT License（`LICENSE` を参照）
