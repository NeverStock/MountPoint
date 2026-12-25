# MountPoint 1.3.0 — 使用指南

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / <strong>简体中文</strong> / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

MountPoint 一次只能打开一个宗卷。请先备份重要文件，并使用可信的磁盘。

## 安装 MountPoint

需要搭载 Apple 芯片且运行 macOS 26 或更高版本的 Mac。安装 [Homebrew](https://brew.sh/) 和 Apple 命令行工具，预留几 GB 空间，然后在终端中运行以下命令。

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

使用将要运行 MountPoint 的账户完成安装。运行 `mountpoint-setup path`，将两个软件包保存在 Homebrew 目录之外。卸载时需要同一次构建生成的卸载包。

> Homebrew 在本机构建软件包。它们没有 Developer ID 签名，也未经 Apple 公证。

## 首次启动

1. 在“应用程序”中打开 MountPoint。要重新设置，请点按菜单栏图标，选择<strong>设置 MountPoint</strong>。
2. 请在“登录项与扩展”→“文件系统扩展”中启用 fuse-t，然后重新检查。
3. 如果 FUSE-T 打开，请等待初始化完成。出现提示时，只选择 `6DY7Z4SVDZ.org.fuset.fskit-srv` 中的 `s` 文件夹。如果文件夹不存在，请保留建议的名称和位置，点按<strong>创建</strong>。
4. 选择<strong>每次询问</strong>可逐次授权，选择<strong>启用服务</strong>可免去反复输入密码。要使用服务，请在<strong>登录项</strong>中允许 MountPoint 在后台运行，然后点按<strong>重新检查</strong>。

> macOS 可能将本地 NTFS 宗卷视为网络宗卷。此权限也适用于其他网络宗卷。

## 在访达中使用

连接磁盘并选择宗卷。对于 NTFS，请关闭磁盘上的文件，点按<strong>启用写入</strong>并确认。等到状态显示为<strong>读写</strong>后再保存。点按<strong>在访达中显示</strong>或在访达中按 ⇧⌘C。

如果已显示<strong>读写</strong>，请从访达的“位置”打开宗卷。可以复制文件，也可以从其他应用保存文件。macOS 通常以只读模式打开 NTFS。

<strong>ext2 / ext3 / ext4 / Btrfs / XFS / ZFS</strong>

建议先选择<strong>只读</strong>。写入功能仍处于实验阶段。请使用单个数据分区。Btrfs 仅支持单设备，ZFS 需要状态正常、未加密且只有一个文件系统的存储池。不支持 LUKS、LVM 和磁盘阵列。

## 自动挂载

首次安装后默认为手动模式。自动挂载需要应用正在运行且服务可用。仅启用服务不会开启写入。

如需仅为一个可信宗卷自动启用写入，请使用以下设置。将<strong>读写</strong>设为默认值也会影响首次连接的磁盘。

1. <strong>连接时</strong> → <strong>手动</strong>
2. <strong>此宗卷</strong> → <strong>读写</strong> → <strong>保存</strong>

<strong>例外</strong>

这些宗卷有单独的设置。选择“使用默认设置”即可移除例外。更改将在下次连接时生效。

关闭窗口后，MountPoint 仍在菜单栏中。选择<strong>启动 MountPoint</strong> → <strong>登录时</strong>可在登录时后台启动。选择<strong>语言</strong> → <strong>跟随系统</strong>可跟随系统语言。

## 安全推出

关闭所有文件。在访达中点按 ⏏，或在 MountPoint 中点按<strong>推出</strong>。请等待<strong>现在可以安全移除磁盘</strong>提示。如果宗卷以只读模式重新出现，请再次推出。如果还有其他分区处于挂载状态，请在“磁盘工具”中推出整个设备。

## 检查更新

MountPoint 运行时每天检查 GitHub 上的稳定版本。可在菜单栏切换<strong>每天检查更新</strong>。点按左下角的版本号或选择<strong>检查更新…</strong>。蓝色箭头表示有可用更新。选择<strong>稍后</strong>会隐藏此版本的自动提醒。

如果磁盘正在使用，请先推出再重新检查。构建期间会暂停新连接。在点按<strong>继续</strong>前取消，应用和服务会继续运行。

> 如果 Homebrew 仍提供旧版本，请稍后重试。更新前请保存当前版本的卸载包。

先推出磁盘，选择<strong>通过 Homebrew 更新</strong>。构建完成后，点按<strong>继续</strong>会注销服务并退出应用。完成安装，重新打开 MountPoint 并检查权限。没有 Homebrew 或校验和时，选择<strong>在 GitHub 上查看</strong>手动安装。

通过终端更新前，请先在菜单栏选择<strong>准备更新</strong>。完成安装后重新打开 MountPoint。

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## 故障排除

- 如果 macOS 阻止服务访问磁盘，请仅检查 `local.mountpoint.sdaccess` 的完全磁盘访问权限。该权限范围很广，主应用无需此权限。只授权本次连接时，可使用<strong>请求授权</strong>选项（如有）。
- 未能确认服务已响应两个驱动程序。请检查安装账户和后台活动。更新后可能需要重新注册服务。
- 无法挂载宗卷。请在“系统设置”的“文件系统扩展”中确认已启用 fuse-t。
- 磁盘已启用写保护。请检查 Lock 开关。
- 磁盘正在使用中。请关闭磁盘上打开的文件后重试。
- NTFS 检查失败。如果 Windows 处于休眠状态，请彻底关机。在 Windows 中检查磁盘并安全推出。
- 确认写入前磁盘连接已断开。重新连接后，请检查最近使用的文件。

## 卸载 MountPoint

推出磁盘，在菜单栏中选择<strong>准备卸载</strong>。运行 `mountpoint-setup remove` 或打开配套的卸载包。在安装器中完成卸载后，再运行下方的 Homebrew 命令。共享的 FUSE-T 组件和设置将予以保留。

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
