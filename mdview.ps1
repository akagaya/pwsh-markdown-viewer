#Requires -Version 7
<#
.SYNOPSIS
    Markdown ファイルを HTML に変換し、Edge のアプリモードで表示する。
.DESCRIPTION
    ConvertFrom-Markdown (Markdig) で HTML 化し、%TEMP%\MdViewer に書き出して
    msedge --app で開く。外部通信なし・追加 DLL なし。
.PARAMETER Path
    表示する .md ファイル。
.PARAMETER NoLaunch
    Edge を起動せず、生成した HTML のパスを出力する（動作確認用）。
#>
param(
    [Parameter(Mandatory, Position = 0)]
    [string]$Path,
    [switch]$NoLaunch
)

$ErrorActionPreference = 'Stop'

# コンソール非表示 (conhost --headless) で起動されるため、エラーはダイアログで知らせる
function Show-ErrorDialog([string]$Message) {
    if ($NoLaunch) { return }
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show($Message, 'MdViewer', 'OK', 'Error')
    }
    catch { }
}

# 想定外のエラー（一時フォルダに書けない等）。Markdown の変換エラーは下の try/catch で HTML として表示する
trap {
    Show-ErrorDialog ("Markdown を表示できませんでした。`n`n" +
        "ファイル: $Path`n" +
        "原因: $($_.Exception.Message)`n`n" +
        "解決しない場合は、この画面のスクリーンショットを添えて入手元に問い合わせてください。")
    break
}

$outDir = Join-Path ([IO.Path]::GetTempPath()) 'MdViewer'
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

# 1 日以上前の生成物を掃除
Get-ChildItem -LiteralPath $outDir -Filter '*.html' -ErrorAction SilentlyContinue |
    Where-Object LastWriteTime -lt (Get-Date).AddDays(-1) |
    Remove-Item -Force -ErrorAction SilentlyContinue

# スクリプトと同じフォルダの CSS / アイコンを読み込む（無ければ省略）
$cssPath  = Join-Path $PSScriptRoot 'mdview.css'
$icoPath  = Join-Path $PSScriptRoot 'mdview.ico'
$script:Css     = if (Test-Path -LiteralPath $cssPath) { Get-Content -LiteralPath $cssPath -Raw -Encoding utf8 } else { $null }
$script:IconB64 = if (Test-Path -LiteralPath $icoPath) { [Convert]::ToBase64String([IO.File]::ReadAllBytes($icoPath)) } else { $null }

function Get-HtmlPage {
    param([string]$Title, [string]$BaseHref, [string]$Body)

    $titleEnc = [Net.WebUtility]::HtmlEncode($Title)
    $baseTag  = if ($BaseHref) { "<base href=`"$BaseHref`">" } else { '' }
    $styleTag = if ($script:Css) { "<style>`n$($script:Css)`n</style>" } else { '' }
    # CSP: 外部通信を全面禁止し、スクリプトはビューア自身のもの（nonce 付き）だけ実行可能にする
    #   画像は data: のみ許可する。file: を許可すると file://ホスト/... (UNC) も通り、
    #   SMB 接続が発生するため。ローカル画像は ConvertTo-InlineImage で data: に埋め込む
    $nonce = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(16))
    $csp   = "default-src 'none'; img-src data:; style-src 'unsafe-inline'; " +
             "script-src 'nonce-$nonce'; form-action 'none'; base-uri file:"
    $iconTag  = if ($script:IconB64) { "<link rel=`"icon`" href=`"data:image/x-icon;base64,$($script:IconB64)`">" } else { '' }

    return @"
<!DOCTYPE html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="$csp">
<meta http-equiv="x-dns-prefetch-control" content="off">
<meta name="viewport" content="width=device-width, initial-scale=1">
$baseTag
<title>$titleEnc</title>
<script nonce="$nonce">
// 保存済みのテーマを描画前に反映する（ちらつき防止）。未保存なら OS / Edge の設定に従う
try {
  var t = localStorage.getItem('mdview-theme');
  if (t === 'light' || t === 'dark') document.documentElement.dataset.theme = t;
} catch (_) {}
</script>
$styleTag
$iconTag
</head>
<body>
$Body
<script nonce="$nonce">
// 見出し ID を GitHub 互換に付け直す（Markdig は日本語見出しを "section" にしてしまうため）
(function () {
  var used = {};
  document.querySelectorAll('h1,h2,h3,h4,h5,h6').forEach(function (h) {
    var s = h.textContent.trim().toLowerCase()
      .replace(/[^\p{L}\p{N}\s_-]/gu, '').replace(/\s/g, '-');
    var id = s;
    if (used[s] !== undefined) { used[s]++; id = s + '-' + used[s]; } else { used[s] = 0; }
    h.id = id;
  });
})();
// リンクのクリック処理
//   - file://ホスト/... (UNC) へのリンクは開かない（SMB 接続で認証情報が送られるのを防ぐ）
//   - <base> を入れているため "#xxx" のページ内リンクがフォルダへの遷移になるのを防ぐ
function onLinkClick(e) {
  var a = e.target.closest ? e.target.closest('a, area') : null;
  if (!a) return;
  var href = a.getAttribute('href') || a.getAttributeNS('http://www.w3.org/1999/xlink', 'href');
  if (!href) return;
  var url;
  try { url = new URL(href, document.baseURI); } catch (_) { return; }
  if (url.protocol === 'file:' && url.hostname) {
    e.preventDefault();
    alert('ネットワーク上のパス (UNC) へのリンクは開きません:\n' + url.href);
    return;
  }
  if (e.type !== 'click' || href.charAt(0) !== '#') return;
  e.preventDefault();
  var id;
  try { id = decodeURIComponent(href.slice(1)); } catch (_) { id = href.slice(1); }
  var el = document.getElementById(id);
  if (el) el.scrollIntoView();
}
document.addEventListener('click', onLinkClick);
document.addEventListener('auxclick', onLinkClick);
// テーマ切り替えボタン（自動 → ライト → ダーク）。選択は localStorage に保存し、全ファイル共通
(function () {
  var KEY = 'mdview-theme';
  var root = document.documentElement;
  var modes = ['auto', 'light', 'dark'];
  var labels = { auto: '◐ 自動', light: '☀ ライト', dark: '☾ ダーク' };
  var btn = document.createElement('button');
  btn.type = 'button';
  btn.className = 'mdview-theme-toggle';
  function current() { return root.dataset.theme || 'auto'; }
  function apply(mode) {
    if (mode === 'light' || mode === 'dark') root.dataset.theme = mode; else delete root.dataset.theme;
    btn.textContent = labels[current()];
    btn.title = 'テーマ: ' + labels[current()].slice(2) + '（クリックで切り替え）';
  }
  btn.addEventListener('click', function () {
    var next = modes[(modes.indexOf(current()) + 1) % modes.length];
    apply(next);
    try { if (next === 'auto') localStorage.removeItem(KEY); else localStorage.setItem(KEY, next); } catch (_) {}
  });
  // 他のウィンドウで切り替えた場合も追従する
  window.addEventListener('storage', function (e) { if (e.key === KEY || e.key === null) apply(e.newValue); });
  apply(current());
  document.body.insertBefore(btn, document.body.firstChild);
})();
</script>
</body>
</html>
"@
}

# 埋め込みを許可する画像の拡張子と MIME タイプ
$script:ImageMime = @{
    '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.gif' = 'image/gif'
    '.webp' = 'image/webp'; '.bmp' = 'image/bmp'; '.ico' = 'image/x-icon'; '.svg' = 'image/svg+xml'
    '.avif' = 'image/avif'
}
$script:MaxImageBytes = 20MB

# 画像の src 値をローカルファイルとして解決し、data URI を返す。対象外なら $null。
# ローカルドライブ上のファイルだけを読む（UNC やネットワーク上のパスには触れない）。
# 埋め込めなかった画像は CSP (img-src data:) によりブラウザ側でブロックされる。
function ConvertTo-DataUri {
    param([string]$Value, [Uri]$BaseUri, [hashtable]$Cache)

    $raw = [Net.WebUtility]::HtmlDecode($Value).Trim()
    if (-not $raw -or $raw -match '^(?i)data:') { return $null }
    try { $u = [Uri]::new($BaseUri, $raw) } catch { return $null }
    if (-not $u.IsFile -or $u.IsUnc -or $u.Host) { return $null }

    $local = $u.LocalPath
    if ($local -notmatch '^[A-Za-z]:\\') { return $null }
    try { $local = [IO.Path]::GetFullPath($local) } catch { return $null }
    if ($local -notmatch '^[A-Za-z]:\\') { return $null }

    if ($Cache.ContainsKey($local)) { return $Cache[$local] }
    $result = $null
    $mime = $script:ImageMime[[IO.Path]::GetExtension($local).ToLowerInvariant()]
    if ($mime -and (Test-Path -LiteralPath $local -PathType Leaf)) {
        $file = Get-Item -LiteralPath $local
        if ($file.Length -le $script:MaxImageBytes) {
            $result = "data:$mime;base64," + [Convert]::ToBase64String([IO.File]::ReadAllBytes($local))
        }
    }
    $Cache[$local] = $result
    return $result
}

# <img> の src をローカル画像の data URI に置き換える
function ConvertTo-InlineImage {
    param([string]$Html, [Uri]$BaseUri)

    $cache = @{}
    $attrValue = '("[^"]*"|''[^'']*''|[^\s"''=<>`]+)'
    $Html -replace '(?i)<img\b[^>]*>', {
        $state = @{ Inlined = $false }  # 子スコープから書き換えるためハッシュテーブルで持つ
        $tag = $_.Value -replace "(?i)(\ssrc\s*=\s*)$attrValue", {
            $attr = $_.Groups[2].Value
            if ($attr -match '^["'']') { $attr = $attr.Substring(1, $attr.Length - 2) }
            $data = ConvertTo-DataUri -Value $attr -BaseUri $BaseUri -Cache $cache
            if ($data) { $state.Inlined = $true; "$($_.Groups[1].Value)`"$data`"" } else { $_.Value }
        }
        # srcset があるとブラウザはそちらを優先し、CSP でブロックされて src の埋め込みが使われないため外す
        if ($state.Inlined) { $tag = $tag -replace "(?i)\s(srcset|sizes)\s*=\s*$attrValue", '' }
        $tag
    }
}

try {
    $src = (Resolve-Path -LiteralPath $Path).ProviderPath

    # ファイルの文字コード: BOM なしは UTF-8 として読む
    $md   = Get-Content -LiteralPath $src -Raw -Encoding utf8
    if ($null -eq $md) { $md = '' }
    $body = (ConvertFrom-Markdown -InputObject $md).Html
    # CSP では防げない / CSP 判定前に接続が発生するタグを文字として無効化する
    #   meta: refresh による遷移、link: prefetch 等、base: 基準 URL の差し替え、
    #   iframe/frame/object/embed/form: CSP でブロックされる前に接続が始まる
    $body = $body -replace '(?i)<(?=/?\s*(meta|link|base|iframe|frame|frameset|object|embed|portal|form)\b)', '&lt;'

    # 相対パスの画像・リンクを元ファイルの場所基準で解決させる
    $dir     = Split-Path -Parent $src
    $baseUri = ([Uri]::new($dir.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar)).AbsoluteUri

    # ローカル画像を data URI に埋め込む（CSP で file: を許可しないため）
    $body = ConvertTo-InlineImage -Html $body -BaseUri ([Uri]$baseUri)

    $html  =Get-HtmlPage -Title (Split-Path -Leaf $src) -BaseHref $baseUri -Body $body
    $title = Split-Path -Leaf $src
}
catch {
    # 非表示で起動されるため、エラーも画面に出す
    $msg   = [Net.WebUtility]::HtmlEncode("$Path`n`n$($_.Exception.Message)")
    $html  = Get-HtmlPage -Title 'MdViewer エラー' -BaseHref '' -Body "<h1>表示できませんでした</h1><p class=`"error`">$msg</p>"
    $src   = $Path
    $title = 'error'
}

# 同じファイルは同じ HTML を上書きする（パスのハッシュで命名）
$hash = [Convert]::ToHexString(
    [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($src.ToLowerInvariant()))
).Substring(0, 16)
$outFile = Join-Path $outDir "$hash.html"
[IO.File]::WriteAllText($outFile, $html, [Text.UTF8Encoding]::new($false))

if ($NoLaunch) {
    return $outFile
}

$uri = ([Uri]::new($outFile)).AbsoluteUri
try {
    Start-Process -FilePath 'msedge' -ArgumentList "--app=$uri"
}
catch {
    Show-ErrorDialog ("Microsoft Edge を起動できませんでした。`n`n" +
        "MdViewer は表示に Microsoft Edge を使います。Edge がインストールされているか確認してください。`n`n" +
        "原因: $($_.Exception.Message)")
    exit 1
}
