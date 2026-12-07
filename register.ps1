<#
.SYNOPSIS
    .md / .markdown を MdViewer に関連付ける（現在のユーザーのみ・管理者不要）。
.DESCRIPTION
    HKCU\Software\Classes に ProgID "MdViewer.Markdown" を登録し、
    .md / .markdown の「プログラムから開く」候補に追加する。
    既に既定アプリが選ばれている場合は、Windows の仕様上レジストリだけでは
    切り替わらないため、「プログラムから開く」で選び直す。
    Windows PowerShell 5.1 / PowerShell 7 のどちらから実行してもよいが、
    ビューアの実行には PowerShell 7 以降 (pwsh) が必要。見つからない場合は登録しない。
.PARAMETER Icon
    ファイルアイコン。.ico のパス、または "DLL パス,リソース番号" 形式
    （例: '%SystemRoot%\System32\imageres.dll,-102'）。
    省略時はスクリプトと同じフォルダの mdview.ico を使う。
.PARAMETER Uninstall
    登録を削除する。
.PARAMETER Quiet
    成功時の詳細（登録したコマンド等）を表示しない。setup.ps1 から呼ぶときに使う。
    エラーは常に表示する。
#>
param(
    [string]$Icon,
    [switch]$Uninstall,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

# ストア版 pwsh のパスを、更新で変わらないアプリ実行エイリアスに置き換える。
# ストア版の実体は C:\Program Files\WindowsApps\Microsoft.PowerShell_<バージョン>_... にあり、
# 自動更新でフォルダ名が変わって旧フォルダは削除されるため、実体パスを登録すると更新後に開けなくなる。
# エイリアスが無効化されている等で置き換えられない場合は $null を返す。
function Resolve-StablePwshPath([string]$Path) {
    if ($Path -notmatch '\\WindowsApps\\Microsoft\.PowerShell(Preview)?_\d+\.\d+\.') { return $Path }
    $exe = Split-Path -Leaf $Path
    $alias = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\$exe"
    if (Test-Path -LiteralPath $alias) { return $alias }
    $script:storePwshSkipped = $true
    return $null
}

# PowerShell 7 以降 (pwsh.exe) を探す。見つからなければ登録しない
function Find-Pwsh {
    $candidates = @()
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $candidates += (Join-Path $PSHOME 'pwsh.exe')
    }
    $cmd = Get-Command 'pwsh.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $candidates += $cmd.Source }
    if ($env:ProgramFiles) {
        $candidates += (Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe')
    }

    foreach ($c in $candidates) {
        if ($c) { $c = Resolve-StablePwshPath $c }
        if (-not $c -or -not (Test-Path -LiteralPath $c)) { continue }
        try {
            $major = (Get-Item -LiteralPath $c).VersionInfo.FileMajorPart
        }
        catch {
            $major = $null
        }
        # バージョンが読めない場合（ストア版のエイリアス等）は pwsh.exe であることを信用する
        if ($null -eq $major -or $major -eq 0 -or $major -ge 7) { return $c }
    }
    return $null
}

$pwsh = $null
$storePwshSkipped = $false
if (-not $Uninstall) {
    $pwsh = Find-Pwsh
}
if (-not $Uninstall -and -not $pwsh) {
    Write-Host 'PowerShell 7 以降 (pwsh) が見つかりません。' -ForegroundColor Red
    Write-Host 'MdViewer の実行には PowerShell 7 以降が必要です。インストールしてから再実行してください。' -ForegroundColor Red
    if ($script:storePwshSkipped) {
        Write-Host 'ストア版 pwsh は見つかりましたが、アプリ実行エイリアス (pwsh.exe) が無効です。' -ForegroundColor Red
        Write-Host '設定 > アプリ > アプリの詳細設定 > アプリ実行エイリアス で pwsh.exe を有効にしてください。' -ForegroundColor Red
        Write-Host '（ストア版の実体パスは更新のたびに変わるため登録に使いません）' -ForegroundColor Red
    }
    Write-Host '登録は行っていません。' -ForegroundColor Red
    exit 1
}

$progId     = 'MdViewer.Markdown'
$extensions = @('.md', '.markdown')
$classes    = 'HKCU:\Software\Classes'
$progKey    = Join-Path $classes $progId

if ($Uninstall) {
    foreach ($ext in $extensions) {
        $owp = Join-Path $classes "$ext\OpenWithProgids"
        if (Test-Path $owp) {
            Remove-ItemProperty -Path $owp -Name $progId -ErrorAction SilentlyContinue
        }
        $extKey = Join-Path $classes $ext
        if ((Test-Path $extKey) -and ((Get-Item $extKey).GetValue('') -eq $progId)) {
            Set-ItemProperty -Path $extKey -Name '(default)' -Value ''
        }
    }
    if (Test-Path $progKey) { Remove-Item -Path $progKey -Recurse -Force }
    if (-not $Quiet) { Write-Host '登録を削除しました。' }
    return
}

$viewer = Join-Path $PSScriptRoot 'mdview.ps1'
if (-not (Test-Path -LiteralPath $viewer)) {
    throw "mdview.ps1 が見つかりません: $viewer"
}
$conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'

# conhost --headless でコンソールウィンドウを出さずに pwsh を起動する
# -ExecutionPolicy Bypass: ローカルの実行ポリシーやダウンロード由来のブロックで、画面に何も出ずに
# 失敗するのを防ぐ（グループポリシーで設定された実行ポリシーは上書きしない）
$command = "`"$conhost`" --headless `"$pwsh`" -NoProfile -NoLogo -ExecutionPolicy Bypass -File `"$viewer`" `"%1`""

New-Item -Path "$progKey\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path $progKey -Name '(default)' -Value 'Markdown ドキュメント'
Set-ItemProperty -Path $progKey -Name 'FriendlyTypeName' -Value 'Markdown ドキュメント'
Set-ItemProperty -Path "$progKey\shell\open" -Name 'FriendlyAppName' -Value 'MdViewer'
Set-ItemProperty -Path "$progKey\shell\open\command" -Name '(default)' -Value $command

# ファイルアイコン
if (-not $Icon) {
    $defaultIco = Join-Path $PSScriptRoot 'mdview.ico'
    if (Test-Path -LiteralPath $defaultIco) { $Icon = "$defaultIco,0" }
}
if ($Icon) {
    New-Item -Path "$progKey\DefaultIcon" -Force | Out-Null
    # %SystemRoot% などの環境変数を使えるよう REG_EXPAND_SZ で書く
    New-ItemProperty -Path "$progKey\DefaultIcon" -Name '(default)' -PropertyType ExpandString -Value $Icon -Force | Out-Null
}
elseif (Test-Path "$progKey\DefaultIcon") {
    Remove-Item -Path "$progKey\DefaultIcon" -Recurse -Force
}

foreach ($ext in $extensions) {
    $extKey = Join-Path $classes $ext
    New-Item -Path "$extKey\OpenWithProgids" -Force | Out-Null
    New-ItemProperty -Path "$extKey\OpenWithProgids" -Name $progId -PropertyType None -Value ([byte[]]@()) -Force | Out-Null

    # HKCU 側で既定が未設定なら既定にする（UserChoice がある場合はそちらが優先）
    $current = (Get-Item $extKey).GetValue('')
    if ([string]::IsNullOrEmpty($current)) {
        Set-ItemProperty -Path $extKey -Name '(default)' -Value $progId
    }
}

# エクスプローラーに関連付けの変更を通知（失敗しても登録自体は有効）
try {
    Add-Type -Namespace Win32 -Name Shell -MemberDefinition @'
[DllImport("shell32.dll")]
public static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
'@
    [Win32.Shell]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
}
catch { }

if ($Quiet) { return }
Write-Host '登録しました。'
Write-Host "pwsh: $pwsh"
Write-Host "コマンド: $command"
if ($Icon) { Write-Host "アイコン: $Icon" }
Write-Host 'アイコンが変わらない場合は ie4uinit.exe -show を実行するか、サインアウトし直してください。'
Write-Host '既定にならない場合は、.md を右クリック > プログラムから開く > 別のプログラムを選択 > MdViewer > 常に使う'
