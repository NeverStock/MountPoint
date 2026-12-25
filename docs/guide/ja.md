# MountPoint 1.3.0 — ユーザガイド

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / <strong>日本語</strong> / [한국어](ko.md)

MountPoint で一度に開けるボリュームは 1 つです。重要なファイルをバックアップし、信頼できるドライブを使ってください。

## インストール

Apple シリコン搭載の Mac と macOS 26 以降が必要です。[Homebrew](https://brew.sh/) と Apple のコマンドラインツールをインストールし、数 GB の空き容量を確保してから、ターミナルで以下を実行します。

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

MountPoint を使うアカウントでインストールを完了します。`mountpoint-setup path` を実行し、両方のパッケージを Homebrew の外に保存します。削除には同じビルドのアンインストーラが必要です。

> Homebrew がこの Mac でパッケージを作成します。Developer ID の署名と Apple の公証はありません。

## 初回設定

1. 「アプリケーション」から MountPoint を開きます。設定をやり直すには、メニューバーのアイコンから<strong>MountPoint の設定</strong>を選びます。
2. 「ログイン項目と機能拡張」→「ファイルシステム機能拡張」で fuse-t を有効にして再確認してください。
3. FUSE-T が開いたら初期化を待ちます。選択を求められたら、`6DY7Z4SVDZ.org.fuset.fskit-srv` 内の `s` フォルダだけを選びます。存在しない場合は名前と場所を変えずに<strong>作成</strong>をクリックします。
4. 毎回承認する場合は<strong>毎回確認</strong>、パスワード入力を省く場合は<strong>サービスを有効にする</strong>を選びます。サービスを使うには<strong>ログイン項目</strong>で MountPoint のバックグラウンド実行を許可し、<strong>再確認</strong>をクリックします。

> macOS がローカルの NTFS ボリュームをネットワークボリュームとして扱うことがあります。この許可はほかのネットワークボリュームにも適用されます。

## Finder で使う

ドライブを接続してボリュームを選びます。NTFS の場合はドライブ上のファイルを閉じ、<strong>書き込みを有効にする</strong>をクリックして確認します。<strong>読み書き</strong>と表示されてから保存します。<strong>Finder に表示</strong>をクリックするか Finder で ⇧⌘C を押します。

すでに<strong>読み書き</strong>と表示されていれば、Finder の「場所」からボリュームを開きます。ファイルをコピーしたり、ほかのアプリから保存したりできます。通常、macOS では NTFS は読み取り専用です。

<strong>ext2 / ext3 / ext4 / Btrfs / XFS / ZFS</strong>

まず<strong>読み出しのみ</strong>を選びます。書き込みは実験的な機能です。データパーティションは 1 つにしてください。Btrfs は単一デバイス、ZFS はファイルシステムが 1 つの正常で暗号化されていないプールに対応します。LUKS、LVM、ディスクアレイには対応していません。

## 自動マウント

初期設定は手動です。自動マウントにはアプリが起動中でサービスが利用可能なことが必要です。サービスだけでは書き込みは有効になりません。

信頼できる 1 つのボリュームだけで自動的に書き込みを有効にするには、次のように設定します。<strong>読み書き</strong>をデフォルトにすると初めて接続するドライブにも適用されます。

1. <strong>接続時</strong> → <strong>手動</strong>
2. <strong>このボリューム</strong> → <strong>読み書き</strong> → <strong>保存</strong>

<strong>例外</strong>

個別に設定したボリュームです。例外を削除するには「デフォルトを使用」を選びます。変更は次回の接続から有効です。

ウインドウを閉じても MountPoint はメニューバーに残ります。バックグラウンドで起動するには<strong>MountPoint の起動</strong> → <strong>ログイン時</strong>、システム言語を使うには<strong>言語</strong> → <strong>システムに従う</strong>を選びます。

## 安全に取り出す

ファイルを閉じ、Finder で ⏏ または MountPoint で<strong>取り出す</strong>をクリックします。<strong>ディスクを取り外せます</strong>と表示されるまで待ちます。読み取り専用で再表示されたらもう一度取り出します。ほかのパーティションが残っている場合はディスクユーティリティでデバイス全体を取り出します。

## アップデートの確認

MountPoint は起動中に毎日 GitHub で安定版を確認します。メニューバーの<strong>毎日アップデートを確認</strong>で切り替えられます。左下のバージョンをクリックするか<strong>アップデートを確認…</strong>を選びます。青い矢印は更新があることを示します。<strong>あとで</strong>を選ぶと、そのバージョンの自動通知が止まります。

ドライブを使用中だった場合は取り出して再確認します。ビルド中は新しい接続が一時停止します。<strong>続ける</strong>を押す前にキャンセルするとアプリとサービスは動作を続けます。

> Homebrew がまだ旧版を提供している場合は後でやり直します。更新前に現在の削除パッケージを保管してください。

ドライブを取り出し、<strong>Homebrew で更新</strong>を選びます。ビルド後に<strong>続ける</strong>をクリックするとサービスの登録が解除され、アプリが終了します。インストールを終えたら MountPoint を開き、権限を確認します。Homebrew またはチェックサムがない場合は<strong>GitHub で表示</strong>から手動でインストールします。

ターミナルで更新する場合は、先にメニューバーで<strong>更新の準備</strong>を選びます。インストール後に MountPoint を開き直します。

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## トラブルシューティング

- macOS がサービスをブロックした場合、`local.mountpoint.sdaccess` のみフルディスクアクセスを確認します。アプリ本体にこの広範な権限は不要です。今回だけ許可するには、表示されていれば<strong>許可を求める</strong>を使います。
- 両方のドライバでサービスの応答を確認できませんでした。インストール時のアカウントとバックグラウンド動作を確認してください。更新後はサービスの再登録が必要な場合があります。
- マウントできません。システム設定の「ファイルシステム機能拡張」で fuse-t が有効か確認してください。
- ディスクへの書き込みが禁止されています。Lock スイッチを確認してください。
- ディスクが使用中です。ディスク上のファイルを閉じてやり直してください。
- NTFS の検証に失敗しました。Windows が休止状態なら完全にシャットダウンしてください。Windows でディスクを検証して安全に取り出してください。
- 書き込みを確認する前に接続が切れました。再接続後、最近のファイルを確認してください。

## アンインストール

ドライブを取り出し、メニューバーから<strong>削除の準備</strong>を選びます。`mountpoint-setup remove` を実行するか、対応する削除パッケージを開きます。インストーラで削除を完了してから以下の Homebrew コマンドを実行します。FUSE-T の共有コンポーネントと設定は残ります。

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
