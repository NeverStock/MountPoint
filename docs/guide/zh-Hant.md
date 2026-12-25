# MountPoint 1.3.0 — 使用手冊

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / <strong>繁體中文</strong> / [日本語](ja.md) / [한국어](ko.md)

MountPoint 一次只能開啟一個宗卷。請先備份重要檔案，並使用可信任的磁碟。

## 安裝 MountPoint

需要配備 Apple 晶片且執行 macOS 26 或以上版本的 Mac。安裝 [Homebrew](https://brew.sh/) 和 Apple 命令列工具，預留數 GB 空間，然後在「終端機」執行以下指令。

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

請使用日後執行 MountPoint 的帳號完成安裝。執行 `mountpoint-setup path`，將兩個套件存放在 Homebrew 目錄之外。移除時需要同一次建置產生的移除套件。

> Homebrew 在本機建置套件。這些套件沒有 Developer ID 簽章，也未經 Apple 公證。

## 首次啟動

1. 從「應用程式」開啟 MountPoint。若要重新設定，請按一下選單列圖像，選擇<strong>設定 MountPoint</strong>。
2. 請在「登入項目與延伸功能」→「檔案系統延伸功能」中啟用 fuse-t，然後重新檢查。
3. 如果 FUSE-T 開啟，請等待初始化完成。出現提示時，僅選取 `6DY7Z4SVDZ.org.fuset.fskit-srv` 內的 `s` 檔案夾。如果檔案夾不存在，請保留建議的名稱與位置，按一下<strong>建立</strong>。
4. 選擇<strong>每次詢問</strong>可逐次授權，選擇<strong>啟用服務</strong>可免去重複輸入密碼。若要使用服務，請在<strong>登入項目</strong>允許 MountPoint 在背景執行，然後按一下<strong>重新檢查</strong>。

> macOS 可能會將本機 NTFS 宗卷視為網路宗卷。此權限也涵蓋其他網路宗卷。

## 在 Finder 中使用

連接磁碟並選取宗卷。使用 NTFS 時，請關閉磁碟上的檔案，按一下<strong>啟用寫入</strong>並確認。等到狀態顯示為<strong>讀取與寫入</strong>再儲存。按一下<strong>在 Finder 中顯示</strong>或在 Finder 中按 ⇧⌘C。

如果已顯示<strong>讀取與寫入</strong>，請從 Finder 的「位置」開啟宗卷。你可以拷貝檔案，也可以從其他應用程式儲存檔案。macOS 通常以唯讀模式開啟 NTFS。

<strong>ext2 / ext3 / ext4 / Btrfs / XFS / ZFS</strong>

建議先選擇<strong>唯讀</strong>。寫入功能仍在實驗階段。請使用單一資料分割區。Btrfs 僅支援單一裝置，ZFS 需要狀態良好、未加密且只有一個檔案系統的儲存池。不支援 LUKS、LVM 及磁碟陣列。

## 自動掛載

首次安裝後預設為手動模式。自動掛載需要應用程式正在執行且服務可用。僅啟用服務並不會開啟寫入。

若只想為一個可信任的宗卷自動啟用寫入，請使用以下設定。將<strong>讀取與寫入</strong>設為預設值也會影響首次連接的磁碟。

1. <strong>連接時</strong> → <strong>手動</strong>
2. <strong>此宗卷</strong> → <strong>讀取與寫入</strong> → <strong>儲存</strong>

<strong>例外</strong>

這些宗卷有單獨的設定。選擇「使用預設設定」即可移除例外。變更將在下次連接時生效。

關閉視窗後，MountPoint 仍在選單列中。選擇<strong>啟動 MountPoint</strong> → <strong>登入時</strong>可在登入時於背景啟動。選擇<strong>語言</strong> → <strong>跟隨系統</strong>可使用系統語言。

## 安全退出磁碟

關閉所有檔案。在 Finder 中按一下 ⏏，或在 MountPoint 中按一下<strong>退出</strong>。請等待<strong>現在可以安全移除磁碟</strong>提示。如果宗卷以唯讀模式再次出現，請再退出一次。如果仍有其他分割區掛載中，請在「磁碟工具程式」退出整部裝置。

## 檢查更新

MountPoint 執行時每天都會檢查 GitHub 上的穩定版本。可在選單列切換<strong>每天檢查更新</strong>。按一下左下角的版本號碼或選擇<strong>檢查更新…</strong>。藍色箭頭表示有可用更新。選擇<strong>稍後</strong>會隱藏此版本的自動提醒。

如果正在使用磁碟，請先退出再重新檢查。建置期間會暫停新連線。在按一下<strong>繼續</strong>前取消，應用程式和服務會繼續執行。

> 如果 Homebrew 仍提供舊版本，請稍後再試。更新前請保留目前版本的移除套件。

先退出磁碟，選擇<strong>透過 Homebrew 更新</strong>。建置完成後，按一下<strong>繼續</strong>會取消註冊服務並結束應用程式。完成安裝後，重新開啟 MountPoint 並檢查權限。若無 Homebrew 或總和檢查碼，請選擇<strong>在 GitHub 上檢視</strong>手動安裝。

若要透過「終端機」更新，請先在選單列選擇<strong>準備更新</strong>。完成安裝後重新開啟 MountPoint。

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## 疑難排解

- 如果 macOS 阻擋服務，請僅檢查 `local.mountpoint.sdaccess` 的「完整磁碟取用權」。此權限涵蓋範圍很廣，主程式並不需要。若只想授權這次連線，可使用<strong>請求授權</strong>選項（如有）。
- 未能確認服務已回應兩個驅動程式。請檢查安裝帳號和背景活動。更新後可能需要重新註冊服務。
- 無法掛載宗卷。請在「系統設定」的「檔案系統延伸功能」中確認已啟用 fuse-t。
- 磁碟已開啟防寫保護。請檢查 Lock 開關。
- 磁碟正在使用中。請關閉磁碟上開啟的檔案後重試。
- NTFS 檢查失敗。如果 Windows 處於休眠狀態，請徹底關機。在 Windows 中檢查磁碟並安全退出。
- 確認寫入前磁碟連接已中斷。重新連接後，請檢查最近使用的檔案。

## 移除 MountPoint

退出磁碟，在選單列選擇<strong>準備解除安裝</strong>。執行 `mountpoint-setup remove` 或開啟相符的移除套件。先在安裝程式完成移除，再執行下方的 Homebrew 指令。共用的 FUSE-T 元件及設定會保留。

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
