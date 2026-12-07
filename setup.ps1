<#
.SYNOPSIS
    MdViewer のインストール / アンインストール。install.cmd / uninstall.cmd から呼ばれる。
.DESCRIPTION
    インストール（更新も同じ）:
      0. インストール先を聞く。既定は install.cmd のあるフォルダ（コピーせずにそのまま使う）。
         一時フォルダ（ZIP の中から実行した等）・ネットワーク上・書き込み不可の場合は
         %LOCALAPPDATA%\MdViewer にコピーするのを既定にする
      1. インストール先が別の場所なら、そこにファイルをコピーする（上書き）。目印ファイルを置く
      2. ダウンロード由来のブロックを解除する
      3. .md / .markdown を MdViewer に関連付ける（register.ps1）
      4. Edge の有無と既定のアプリを確認し、必要なら「プログラムから開く」の操作を案内する
    アンインストール:
      関連付けを削除し、一時ファイルと、インストール先の MdViewer のファイルを削除する。
      目印ファイル (.mdviewer-installed) があるフォルダだけを対象にし、削除するのは MdViewer の
      ファイルだけ。フォルダは空になった場合だけ削除する（他のファイルと同じ場所に置かれていても消さない）。
    Windows PowerShell 5.1 から実行されるため、このファイルは UTF-8 (BOM 付き) で保存すること。
    終了コード: 0 = 成功、2 = 失敗（メッセージ表示済み）、1 = スクリプト自体が実行できなかった
.PARAMETER Uninstall
    アンインストールする。
.PARAMETER InstallDir
    インストール先。指定した場合は質問しない。
    省略時、インストールでは質問する（-NoPause なら既定値を使う）。アンインストールでは
    関連付け → このスクリプトの場所 → %LOCALAPPDATA%\MdViewer の順に、目印のあるフォルダを探す。
.PARAMETER NoPause
    確認や質問をせず、エクスプローラーも開かない（動作確認用）。
#>
param(
    [switch]$Uninstall,
    [string]$InstallDir,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$progId = 'MdViewer.Markdown'
$installDirGiven = $PSBoundParameters.ContainsKey('InstallDir')
$defaultInstallDir = Join-Path $env:LOCALAPPDATA 'MdViewer'
# install.cmd でインストールしたフォルダに置く目印。アンインストール時はこれがあるフォルダだけ削除する
$markerName = '.mdviewer-installed'
# コピーするファイル（必須 / 任意）
$requiredFiles = @('mdview.ps1', 'mdview.css', 'mdview.ico', 'register.ps1', 'setup.ps1', 'uninstall.cmd')
$optionalFiles = @('install.cmd', 'README.md', 'security-test.md', 'LICENSE')
# アンインストール等で削除するファイル（これ以外のファイルは消さない）
$installedFiles = $requiredFiles + $optionalFiles + @($markerName)

function Write-Title([string]$Text) {
    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host "  $Text" -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
}
function Write-Step([string]$Text) { Write-Host ''; Write-Host $Text -ForegroundColor Cyan }
function Write-Done([string]$Text) { Write-Host "  [OK] $Text" -ForegroundColor Green }
function Write-Info([string]$Text) { Write-Host "  $Text" }
function Write-Warn([string]$Text) { Write-Host "  [注意] $Text" -ForegroundColor Yellow }
function Wait-Enter([string]$Text) {
    if ($NoPause) { return }
    Write-Host ''
    [void](Read-Host "  $Text")
}
# Y / はい の判定。日本語入力オンのまま全角で入力しても受け付ける（ｙ → y）
function Test-Yes([string]$Answer) {
    $a = "$Answer".Trim().Normalize([Text.NormalizationForm]::FormKC)
    return ($a -match '^(y|yes|はい)$')
}

# 失敗時の共通メッセージ
function Write-Failure([string]$What, [string]$Reason, [string[]]$Hints) {
    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Red
    Write-Host "  $What" -ForegroundColor Red
    Write-Host '============================================================' -ForegroundColor Red
    Write-Host ''
    Write-Host "  原因: $Reason" -ForegroundColor Red
    foreach ($h in $Hints) { Write-Host "  $h" }
    Write-Host ''
    Write-Host '  解決しない場合は、このウィンドウのスクリーンショットを添えて' -ForegroundColor Yellow
    Write-Host '  MdViewer の入手元に問い合わせてください。' -ForegroundColor Yellow
}

# .md をダブルクリックしたときに使われる ProgID を返す
#   ユーザーが「常に使う」で選んだもの (UserChoice) があればそれ、無ければ HKCU\Software\Classes\.md の既定値
function Get-MdDefaultProgId {
    $base = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.md'
    foreach ($key in "$base\UserChoiceLatest\ProgId", "$base\UserChoiceLatest", "$base\UserChoice") {
        $value = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).ProgId
        if ($value) { return $value }
    }
    $ext = Get-Item -LiteralPath 'HKCU:\Software\Classes\.md' -ErrorAction SilentlyContinue
    if ($ext) { return $ext.GetValue('') }
    return $null
}

# Microsoft Edge がインストールされているか（App Paths の登録で判定）
function Test-Edge {
    $keys = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe'
    )
    foreach ($key in $keys) {
        $exe = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).'(default)'
        if ($exe -and (Test-Path -LiteralPath $exe.Trim('"'))) { return $true }
    }
    return $false
}

# install.cmd でインストールしたフォルダか（mdview.ps1 と目印ファイルがあるものだけ true）
function Test-SafeInstallDir([string]$Dir) {
    if (-not $Dir) { return $false }
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
    $full = [IO.Path]::GetFullPath($Dir).TrimEnd('\')
    if (-not (Test-Path -LiteralPath (Join-Path $full 'mdview.ps1'))) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $full $markerName))) { return $false }
    return $true
}

# MdViewer のファイルを削除し、フォルダが空になればフォルダも削除する。フォルダが消えたら $true
function Remove-MdViewerFiles([string]$Dir) {
    foreach ($f in $installedFiles) {
        Remove-Item -LiteralPath (Join-Path $Dir $f) -Force -ErrorAction SilentlyContinue
    }
    if (-not (Get-ChildItem -LiteralPath $Dir -Force -ErrorAction SilentlyContinue | Select-Object -First 1)) {
        Remove-Item -LiteralPath $Dir -Force -ErrorAction SilentlyContinue
    }
    return (-not (Test-Path -LiteralPath $Dir))
}

# フォルダの中か（大文字小文字を区別しない）
function Test-UnderDir([string]$Path, [string]$Dir) {
    if (-not $Dir) { return $false }
    $d = [IO.Path]::GetFullPath($Dir).TrimEnd('\') + '\'
    return ($Path.TrimEnd('\') + '\').StartsWith($d, [StringComparison]::OrdinalIgnoreCase)
}

# このフォルダをそのままインストール先にできない理由を返す（使えるなら $null）
function Get-InPlaceProblem([string]$Dir) {
    if ($Dir -notmatch '^[A-Za-z]:\\') {
        return 'ネットワーク上のフォルダにあります。'
    }
    if ((Test-UnderDir $Dir ([IO.Path]::GetTempPath())) -or (Test-UnderDir $Dir (Join-Path $env:LOCALAPPDATA 'Temp'))) {
        return '一時フォルダにあります（ZIP ファイルを展開せずに中から実行した場合など）。'
    }
    if (-not (Test-Writable $Dir)) {
        return '書き込めないフォルダにあります。'
    }
    return $null
}

# ダウンロード フォルダの中か（そのまま使うと、整理の際に消してしまいやすい）
function Test-InDownloads([string]$Dir) {
    $dirs = @(Join-Path $env:USERPROFILE 'Downloads')
    $shell = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $custom = (Get-ItemProperty -LiteralPath $shell -ErrorAction SilentlyContinue).'{374DE290-123F-4565-9164-39C4925E467B}'
    if ($custom) { $dirs += [Environment]::ExpandEnvironmentVariables($custom) }
    foreach ($d in $dirs) { if (Test-UnderDir $Dir $d) { return $true } }
    return $false
}

# 現在のインストール先（install.cmd でインストールしたもの）を関連付けの登録から探す
function Get-ExistingInstallDir {
    $key = "HKCU:\Software\Classes\$progId\shell\open\command"
    $cmd = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).'(default)'
    if ($cmd -match '-File "([^"]+)\\mdview\.ps1"') {
        $dir = $Matches[1]
        if (Test-SafeInstallDir $dir) { return [IO.Path]::GetFullPath($dir).TrimEnd('\') }
    }
    return $null
}

# 入力されたインストール先を正規化する。使えない場合はメッセージ付きで例外を投げる
#   - 前後の空白と "" を除く（エクスプローラーの「パスのコピー」は "" 付きになるため）
#   - 円マーク（半角 ¥ / 全角 ￥）と全角＼は \ として扱う。日本語環境では \ が ¥ で表示され、
#     日本語入力オンのまま ¥ キーを押すと全角 ￥ になるため
#   - 先頭の全角ドライブ名・コロン（Ｄ：）は半角にする。パス全体は変換しない（全角を含むフォルダ名を変えないため）
#   - %USERPROFILE% などの環境変数を展開する
#   - フォルダ名が MdViewer でなければ、その中に MdViewer フォルダを作る
function Resolve-InstallDirInput([string]$Text) {
    $t = $Text.Trim().Trim('"', [char]0x201C, [char]0x201D).Trim()
    $t = $t.Replace([char]0x00A5, '\').Replace([char]0xFFE5, '\').Replace([char]0xFF3C, '\')
    if ($t.Length -ge 2) {
        $t = $t.Substring(0, 2).Normalize([Text.NormalizationForm]::FormKC) + $t.Substring(2)
    }
    $t = [Environment]::ExpandEnvironmentVariables($t)
    if ($t -notmatch '^[A-Za-z]:\\') {
        throw 'ドライブ名から始まるフォルダを入力してください（例: D:\Tools）。ネットワーク上のフォルダ (\\サーバー名\...) は使えません。'
    }
    try { $full = [IO.Path]::GetFullPath($t) }
    catch { throw "フォルダのパスとして正しくありません: $t" }
    if ((Split-Path -Leaf $full.TrimEnd('\')) -ne 'MdViewer') { $full = Join-Path $full 'MdViewer' }
    return $full.TrimEnd('\')
}

# フォルダを作成でき、書き込めるか
function Test-Writable([string]$Dir) {
    try {
        New-Item -ItemType Directory -Path $Dir -Force | Out-Null
        $probe = Join-Path $Dir ".write-test-$PID"
        [IO.File]::WriteAllText($probe, 'x')
        Remove-Item -LiteralPath $probe -Force
        return $true
    }
    catch { return $false }
}

# インストール先を質問する。Enter のみなら既定値
function Select-InstallDir([string]$Default, [string]$Here, [string]$HereProblem) {
    Write-Step 'インストール先を決めてください'
    if ($Default -ieq $Here) {
        Write-Info "インストール先: $Here"
        Write-Info '（今このファイルがあるフォルダを、そのまま MdViewer の置き場所として使います）'
        Write-Info 'このままでよければ、何も入力せずに Enter キーを押してください。'
    }
    else {
        Write-Warn "今このファイルがあるフォルダは、インストール先に使えません。$HereProblem"
        Write-Info "代わりに、次の場所にコピーしてインストールします: $Default"
        Write-Info 'このままでよければ、何も入力せずに Enter キーを押してください。'
    }
    Write-Info ''
    Write-Info '別の場所にコピーしてインストールする場合は、フォルダのパスを入力して Enter キーを押してください（例: D:\Tools）。'
    Write-Info 'エクスプローラーのアドレス欄からコピーして貼り付けても構いません。'
    Write-Info '入力したフォルダの中に「MdViewer」フォルダを作って、そこに入れます。'

    while ($true) {
        Write-Host ''
        $answer = Read-Host '  インストール先'
        if ([string]::IsNullOrWhiteSpace($answer)) {
            $dir = $Default
        }
        else {
            try { $dir = Resolve-InstallDirInput $answer }
            catch { Write-Warn $_.Exception.Message; continue }
            Write-Info "インストール先: $dir"
            if (-not (Test-Yes (Read-Host '  ここにインストールしますか？ (Y = はい / N = 入力し直す)'))) { continue }
        }
        if (-not (Test-Writable $dir)) {
            Write-Warn "このフォルダには書き込めません: $dir"
            Write-Warn '別の場所を入力してください（既定の場所やドキュメント フォルダの中なら、通常は書き込めます）。'
            continue
        }
        return $dir
    }
}

function Invoke-Install {
    $source = [IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')
    $existing = Get-ExistingInstallDir
    # 既定のインストール先: このフォルダ（使えない場所なら %LOCALAPPDATA%\MdViewer にコピー）
    $hereProblem = Get-InPlaceProblem $source
    $default = if ($hereProblem) { $defaultInstallDir } else { $source }

    Write-Title 'MdViewer のインストール'
    Write-Info 'Markdown (.md) ファイルをダブルクリックで見やすく表示できるようにします。'
    Write-Info '管理者権限は不要です。すでにインストール済みの場合は、新しい版に更新します。'

    if ($installDirGiven) {
        try { $target = Resolve-InstallDirInput $InstallDir }
        catch {
            Write-Failure 'インストールできませんでした' $_.Exception.Message @()
            return $false
        }
    }
    elseif ($NoPause) {
        $target = $default
    }
    else {
        $target = Select-InstallDir $default $source $hereProblem
    }
    Write-Host ''
    Write-Info "インストール先: $target"
    if (Test-InDownloads $target) {
        Write-Warn 'ダウンロード フォルダの中にインストールしようとしています。'
        Write-Warn 'ダウンロード フォルダを整理した際に消してしまうと、.md ファイルが開けなくなります。'
        Write-Warn '心配な場合は、ここで中止 (Ctrl+C またはウィンドウを閉じる) し、フォルダを別の場所に移してから install.cmd を実行し直してください。'
        Wait-Enter 'このまま続ける場合は Enter キーを押してください'
    }

    # 1. コピー
    Write-Step '[1/4] ファイルをコピーしています...'
    $missing = @($requiredFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $source $_)) })
    if ($missing.Count -gt 0) {
        Write-Failure 'インストールできませんでした' "必要なファイルが見つかりません: $($missing -join ', ')" @(
            '入手したフォルダの中身をすべて、同じフォルダに置いてから実行してください。',
            'ZIP ファイルの場合は、ダブルクリックで中を開くのではなく「すべて展開」してから実行してください。'
        )
        return $false
    }
    if ($source -ieq $target) {
        Write-Done 'このフォルダをそのまま使うため、コピーは不要です。'
    }
    else {
        try {
            New-Item -ItemType Directory -Path $target -Force | Out-Null
            foreach ($f in $requiredFiles + $optionalFiles) {
                $src = Join-Path $source $f
                if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $target -Force }
            }
        }
        catch {
            Write-Failure 'インストールできませんでした' "ファイルをコピーできません: $($_.Exception.Message)" @(
                'MdViewer で .md ファイルを表示中の場合も、通常はそのままで問題ありません。',
                'しばらく待ってからもう一度 install.cmd を実行してください。'
            )
            return $false
        }
        Write-Done 'コピーしました。'
    }
    # 目印ファイル（uninstall.cmd がこのフォルダを削除してよいかの判定に使う）
    try {
        $marker = Join-Path $target $markerName
        if (Test-Path -LiteralPath $marker) { (Get-Item -LiteralPath $marker -Force).Attributes = 'Normal' }
        Set-Content -LiteralPath $marker -Encoding UTF8 -Value @(
            'このフォルダは MdViewer の install.cmd でインストールしたものです。',
            'uninstall.cmd を実行すると、このフォルダの MdViewer のファイルが削除されます。'
        )
        (Get-Item -LiteralPath $marker -Force).Attributes = 'Hidden'
    }
    catch {
        Write-Warn "目印ファイルを作成できませんでした。アンインストール時、MdViewer のファイルは自動では削除されません: $target"
    }

    # 2. ブロック解除（メールやダウンロードで受け取ったファイルに付く印を外す）
    Write-Step '[2/4] ファイルのブロックを解除しています...'
    Get-ChildItem -LiteralPath $target -File | Unblock-File -ErrorAction SilentlyContinue
    Write-Done '解除しました。'

    # 3. 関連付け
    Write-Step '[3/4] .md ファイルを MdViewer で開けるように登録しています...'
    $global:LASTEXITCODE = 0
    try {
        & (Join-Path $target 'register.ps1') -Quiet
    }
    catch {
        Write-Failure 'インストールできませんでした' "登録に失敗しました: $($_.Exception.Message)" @()
        return $false
    }
    if ($LASTEXITCODE -ne 0) {
        # register.ps1 が理由を表示済み（主に PowerShell 7 が見つからない場合）
        Write-Failure 'インストールできませんでした' 'PowerShell 7 が見つかりません（上の赤いメッセージを参照）。' @(
            'PowerShell 7 をインストールしてから、もう一度 install.cmd を実行してください。'
        )
        return $false
    }
    Write-Done '登録しました。'

    # 以前のインストール先が別の場所にある場合は、古いファイルの削除を提案する
    #   残しておくと、古い方の uninstall.cmd を実行したときに今回の登録まで消えてしまうため
    $oldRemains = $false
    if ($existing -and ($existing -ine $target)) {
        Write-Host ''
        Write-Info "以前は別の場所にインストールされていました: $existing"
        if ($existing -ieq $source) {
            # 古い場所から実行中のため、ここでは消せない
            $oldRemains = $true
        }
        elseif ($NoPause) {
            $oldRemains = $true
        }
        elseif (Test-Yes (Read-Host '  以前の場所の MdViewer のファイルを削除しますか？ (Y = はい / N = 残す)')) {
            $removed = Remove-MdViewerFiles $existing
            if ($removed) { Write-Done "削除しました: $existing" }
            else { Write-Done "MdViewer のファイルを削除しました（他のファイルがあるため、フォルダは残しています）: $existing" }
        }
        else {
            $oldRemains = $true
        }
    }

    # 4. 確認
    Write-Step '[4/4] 動作環境を確認しています...'
    if (Test-Edge) {
        Write-Done 'Microsoft Edge があります（表示に使います）。'
    }
    else {
        Write-Warn 'Microsoft Edge が見つかりません。MdViewer は表示に Edge を使うため、このままでは開けません。'
        Write-Warn 'Edge をインストールしてください（インストールし直す必要はありません）。'
    }

    $alreadyDefault = ((Get-MdDefaultProgId) -eq $progId)
    if ($alreadyDefault) {
        Write-Done '.md ファイルは MdViewer で開く設定になっています。'
    }

    Write-Title 'インストールが完了しました'
    Write-Info '使い方:'
    Write-Info '  - .md ファイルをダブルクリックすると、MdViewer で表示されます。'
    Write-Info '  - 右上のボタンで 自動 / ライト / ダーク の表示を切り替えられます。'
    Write-Info '  - .md ファイルの中身は変更されません（表示するだけです）。'
    Write-Info ''
    Write-Info 'MdViewer の置き場所:'
    Write-Info "  $target"
    Write-Info '  このフォルダを移動・削除すると .md ファイルが開けなくなります。'
    Write-Info '  移動した場合は、移動先で install.cmd をもう一度実行してください。'
    Write-Info ''
    Write-Info 'アンインストールするには:'
    Write-Info '  上のフォルダの uninstall.cmd をダブルクリックしてください。'
    if ($oldRemains) {
        Write-Info ''
        Write-Warn "以前のインストール先が残っています: $existing"
        Write-Warn '不要であれば、エクスプローラーでそのフォルダの MdViewer のファイルを削除してください。'
        Write-Warn '（そのフォルダの uninstall.cmd は実行しないでください。今回の登録まで削除されます）'
    }

    if (-not $alreadyDefault) {
        Write-Host ''
        Write-Host '------------------------------------------------------------' -ForegroundColor Yellow
        Write-Host '  最後に 1 つだけ操作が必要です' -ForegroundColor Yellow
        Write-Host '------------------------------------------------------------' -ForegroundColor Yellow
        Write-Info '今は .md ファイルが別のアプリで開く設定になっています。'
        Write-Info 'Windows の仕様で、MdViewer への切り替えはご自身で操作する必要があります。'
        Write-Info ''
        Write-Info '  1. このあとエクスプローラーが開き、README.md が選ばれた状態になります'
        Write-Info '  2. README.md を右クリックし、「プログラムから開く」→「別のプログラムを選択」を押します'
        Write-Info '  3. 一覧から「MdViewer」を選びます'
        Write-Info '     （見当たらない場合は、一覧の下の方や「その他のアプリ」を確認してください）'
        Write-Info '  4. 「常に使う」を押します'
        Write-Info ''
        Write-Info 'README.md が MdViewer で開けば、設定は完了です。'
        Write-Info '（後から設定する場合も、どの .md ファイルで同じ操作をしても構いません）'
        if ($NoPause) {
            Write-Info '（-NoPause のため、エクスプローラーは開きません）'
        }
        else {
            Wait-Enter 'Enter キーを押すとエクスプローラーが開きます'
            $readme = Join-Path $target 'README.md'
            Start-Process -FilePath "$env:SystemRoot\explorer.exe" -ArgumentList "/select,`"$readme`""
        }
    }
    return $true
}

function Invoke-Uninstall {
    # 削除するインストール先: 指定 > 関連付けの登録 > このスクリプトの場所 > 既定の場所（目印のあるもの）
    if ($installDirGiven) {
        $target = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
    }
    else {
        $target = @((Get-ExistingInstallDir), $PSScriptRoot, $defaultInstallDir) |
            Where-Object { Test-SafeInstallDir $_ } | Select-Object -First 1
        if ($target) { $target = [IO.Path]::GetFullPath($target).TrimEnd('\') }
    }

    Write-Title 'MdViewer のアンインストール'
    Write-Info '.md ファイルを MdViewer で開く設定を削除し、MdViewer のファイルを削除します。'
    Write-Info '.md ファイル自体は削除されません。'
    if ($target -and (Test-SafeInstallDir $target)) {
        Write-Info "MdViewer の置き場所: $target"
        Write-Info '（この中の MdViewer のファイルだけを削除します。他のファイルは削除しません）'
    }
    if (-not $NoPause) {
        Write-Host ''
        if (-not (Test-Yes (Read-Host '  アンインストールしますか？ (Y = はい / N = いいえ)'))) {
            Write-Info '中止しました。何も変更していません。'
            return $true
        }
    }

    Write-Step '[1/3] 登録を削除しています...'
    try {
        & (Join-Path $PSScriptRoot 'register.ps1') -Uninstall -Quiet
    }
    catch {
        Write-Failure 'アンインストールできませんでした' "登録を削除できません: $($_.Exception.Message)" @()
        return $false
    }
    Write-Done '削除しました。'

    Write-Step '[2/3] 一時ファイルを削除しています...'
    $temp = Join-Path ([IO.Path]::GetTempPath()) 'MdViewer'
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Done '削除しました。'

    Write-Step '[3/3] MdViewer のファイルを削除します...'
    $deleteFiles = Test-SafeInstallDir $target
    if ($deleteFiles) {
        Write-Done "このウィンドウを閉じた後に削除します: $target"
        Write-Info '（MdViewer のファイルだけを削除します。フォルダは空になった場合だけ削除します）'
    }
    elseif ($target -and (Test-Path -LiteralPath $target)) {
        Write-Info "install.cmd でインストールしたフォルダではないため、ファイルは削除しません: $target"
    }
    else {
        Write-Info 'MdViewer のファイルは見つかりませんでした（削除不要）。'
    }

    Write-Title 'アンインストールが完了しました'
    Write-Info '.md ファイルは、Windows が選ぶ別のアプリ（メモ帳など）で開くようになります。'
    Wait-Enter 'Enter キーを押すと終了します'

    if ($deleteFiles) {
        # 実行中の uninstall.cmd / このスクリプト自身がフォルダ内にあるため、終了後に削除する
        #   del /a: 隠しファイル（目印）も対象にする。rd は空のときだけ成功する（他のファイルがあれば残る）
        $files = ($installedFiles | ForEach-Object { "`"$(Join-Path $target $_)`"" }) -join ' '
        $cmd = "timeout /t 3 /nobreak >nul & del /f /q /a $files 2>nul & rd `"$target`" 2>nul"
        Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/c', $cmd `
            -WorkingDirectory ([IO.Path]::GetTempPath()) -WindowStyle Hidden
    }
    return $true
}

try {
    $ok = if ($Uninstall) { Invoke-Uninstall } else { Invoke-Install }
}
catch {
    Write-Failure '予期しないエラーが発生しました' $_.Exception.Message @("場所: $($_.InvocationInfo.PositionMessage)")
    $ok = $false
}

if (-not $ok) {
    Wait-Enter 'Enter キーを押すと終了します'
    exit 2
}
if (-not $Uninstall) { Wait-Enter 'Enter キーを押すと終了します' }
exit 0
