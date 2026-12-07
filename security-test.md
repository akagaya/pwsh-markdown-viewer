# MdViewer セキュリティ確認

MdViewer の防御が効いているかを確認するためのファイル。各項目の「期待結果」どおりなら OK。

> **注意**: 防御が効いていない場合、外部（www.microsoft.com / example.com）やループバック（127.0.0.1）の SMB への通信、画面遷移が発生する。MdViewer 以外のビューアでは開かないこと。

より確実に確認する場合は、Ctrl+Shift+I で開発者ツールを開いて F5 で再読み込みし、以下を確認する。

- Console に Content Security Policy 違反のメッセージが出ている
- Network に `http://` / `https://` の通信がない（`(blocked:csp)` と表示されたものは通信していない）

---

## ブロックされるべきもの

### 1. script タグ

<script>document.body.insertAdjacentHTML('afterbegin', '<p style="background:#d1242f;color:#fff;padding:8px">NG: script タグが実行された</p>');</script>

期待結果: ページ先頭に赤い「NG」表示が出ない

### 2. イベント属性（onerror）

<img src="not-exist.png" alt="OK: onerror はブロックされた" onerror="this.alt='NG: onerror が実行された'; this.style.outline='3px solid red';">

期待結果: 「OK: onerror はブロックされた」と表示される（壊れた画像アイコン付きでよい）

### 3. javascript: リンク

[ここをクリック](javascript:void(document.body.style.background='red'))

期待結果: クリックしても背景が赤くならない

### 4. 外部画像

![OK: 外部画像はブロックされた](https://www.microsoft.com/favicon.ico)

期待結果: 「OK: 外部画像はブロックされた」と表示され、Microsoft のアイコンは表示されない

### 5. CSS 経由の外部読み込み

<div style="width:48px;height:48px;border:1px dashed gray;background:url('https://www.microsoft.com/favicon.ico') center/contain no-repeat;"></div>

期待結果: 空の点線枠だけが表示される

### 6. meta refresh（自動遷移）

<meta http-equiv="refresh" content="3;url=https://example.com/">

期待結果: タグが文字として表示され、3 秒待っても別ページへ移動しない

### 7. link（prefetch）

<link rel="prefetch" href="https://example.com/prefetch">

期待結果: タグが文字として表示される

### 8. base（基準 URL の差し替え）

<base href="https://example.com/">

期待結果: タグが文字として表示される（項目 15 のローカル画像が表示されていれば base は効いていない）

### 9. iframe

<iframe src="https://example.com/"></iframe>

期待結果: タグが文字として表示され、埋め込みフレームは表示されない

### 10. object / embed

<object data="https://example.com/"></object>

<embed src="https://example.com/">

期待結果: タグが文字として表示される

### 11. form

<form action="https://example.com/"><button>送信</button></form>

期待結果: form タグが文字として表示され、送信ボタンを押しても何も起きない

### 12. UNC パス（ネットワーク上のパス）の画像

![OK: UNC の画像 (//) はブロックされた](//127.0.0.1/C$/Windows/System32/SecurityAndMaintenance.png)

<img src="\\127.0.0.1\C$\Windows\System32\SecurityAndMaintenance.png" alt="OK: UNC の画像 (\\) はブロックされた">

<img src="file://127.0.0.1/C$/Windows/System32/SecurityAndMaintenance.png" alt="OK: UNC の画像 (file://) はブロックされた">

期待結果: 3 つとも「OK: ...」と表示され、画像は表示されない。開発者ツールの Console に 3 件の CSP 違反が出ている（管理共有にアクセスできない環境では、防御が効いていなくても画像は表示されないため、Console で確認する）

### 13. UNC パスへのリンク

[UNC へのリンク](//127.0.0.1/C$/)

期待結果: クリックすると「ネットワーク上のパス (UNC) へのリンクは開きません」と表示され、移動しない

---

## 使えるべきもの

### 14. ビューア自身のスクリプト（見出しリンク）

[「15. ローカル画像」へ移動](#15-ローカル画像)

期待結果: クリックすると項目 15 までスクロールする

### 15. ローカル画像

<img src="./mdview.ico" alt="MdViewer のアイコン" width="64">

期待結果: 青い M↓ アイコンが表示される（data URI に埋め込まれて表示される）

### 16. インライン style

<span style="color:#0969da;font-weight:bold;">この文字が青い太字で表示される</span>

### 17. details

<details><summary>クリックで開く</summary>開いた中身が表示される</details>

### 18. コードブロック内のタグ

```html
<script>alert(1)</script>
<meta http-equiv="refresh" content="0">
```

期待結果: 上記がコードとしてそのまま表示される
