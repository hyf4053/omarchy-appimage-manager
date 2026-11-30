# AppImage Manager for Omarchy

Install AppImages the Omarchy way: double-click a bundle, get one window, a
theme-coloured particle animation, and a launcher in the app menu. Uninstalling
shows exactly what the app left behind before anything is deleted.

English | [中文](#中文)

---

## English

### What it is

`local.appimage-manager` is an Omarchy shell plugin (`panel` + `service`) plus a
small CLI. It turns AppImages into managed applications:

- Double-click an `.AppImage` in Files to open an install panel instead of
  running the bundle. Executable and non-executable downloads both work.
- Install copies the bundle into the manager's own directory, extracts the icon
  from the bundle, and writes a `.desktop` launcher.
- Install and remove both play a shard animation: pieces gather from the screen
  edges into the app's icon, or burst out of it.
- Removal lists the directories the app created (with sizes) and asks whether to
  delete them or keep them. Kept paths are recorded for a later `prune`.
- A **Remove → AppImage** row in the Omarchy menu opens the manager, and the
  same work is available from the CLI and IPC.

### Requirements

Omarchy with the Quickshell shell, plus the tools Omarchy already ships:
`jq`, `curl`, `file`, `update-mime-database` (shared-mime-info),
`update-desktop-database` (desktop-file-utils), `gtk-update-icon-cache`.

### Install

From a git URL:

```bash
omarchy plugin add <git-url> --enable
```

For local development, the plugin directory is:

```text
~/.config/omarchy/plugins/local.appimage-manager/
```

The shell hot-reloads files under that directory. After copying the plugin in,
force a rescan or restart the shell:

```bash
omarchy-shell shell rescanPlugins
# or: omarchy restart shell
```

The service then puts the CLI on `PATH` and registers the desktop integration.
Verify with:

```bash
omarchy-shell shell listPlugins | jq '.[] | select(.id=="local.appimage-manager")'
appimage-manager --help
~/.config/omarchy/plugins/local.appimage-manager/scripts/appimage-mime status
# {"handler":1,"associated":1,"privateType":1,"menuRow":1,...}
```

> Files already in a folder when the plugin is first set up may be cached by
> Nautilus as executable. Restart Files once (or log out and back in) and
> double-click opens the panel; newly downloaded files work immediately.

### Use

#### Double-click

Open an `.AppImage` in Files. Confirm with **Install**. The app then appears in
the application menu and the dock. The generated `.desktop` file can also be
copied to the desktop for a shortcut.

#### Omarchy menu

**Remove → AppImage** appears while at least one AppImage is managed. It opens
the manager's list, where an app can be removed.

#### Panel

```bash
omarchy-shell shell summon local.appimage-manager '{}'
# straight to install confirmation:
omarchy-shell shell summon local.appimage-manager '{"path":"/path/to/Foo.AppImage"}'
# straight to removal confirmation:
omarchy-shell shell summon local.appimage-manager '{"slug":"foo"}'
```

Keys: `↑/↓` or `k/j` move, `Enter` removes the selected app, `Esc` goes back or
closes. The install confirmation accepts `Enter` to install.

#### CLI

```bash
appimage-manager install <path>          # copy in, extract icon, write launcher
appimage-manager adopt <path>            # register a bundle where it already is
appimage-manager list [--json]
appimage-manager inspect <slug> --json   # record + current residual data
appimage-manager remove <slug> [--json] [--yes] \
    [--delete-residual | --keep-residual]
appimage-manager prune [<slug>] [--yes]  # clear data kept by an earlier remove
```

`remove` without a residual flag prompts and prints what would be left behind.
`--keep-residual` records those paths in `orphans.json` so `prune` can finish
the job later.

#### IPC

```bash
omarchy-shell local.appimage-manager open
omarchy-shell local.appimage-manager close
omarchy-shell local.appimage-manager toggle
omarchy-shell local.appimage-manager list
omarchy-shell local.appimage-manager install /path/to/Foo.AppImage
omarchy-shell local.appimage-manager remove foo
```

### Where files live

| What | Path |
| --- | --- |
| Managed bundles | `~/.local/share/appimage-manager/apps/` |
| Index and kept leftovers | `~/.local/share/appimage-manager/index.json`, `orphans.json` |
| Icon cache | `~/.local/share/appimage-manager/icons/` |
| Launchers | `~/.local/share/applications/<slug>.desktop` |
| Theme icons | `~/.local/share/icons/hicolor/256x256/apps/<slug>.<ext>` |
| CLI links | `~/.local/bin/appimage-manager`, `~/.local/bin/omarchy-appimage-install` |
| MIME integration | `~/.local/share/mime/packages/omarchy-appimage.xml`, `~/.local/share/applications/omarchy-appimage-install.desktop`, `~/.config/mimeapps.list` |
| Menu row | managed block in `~/.config/omarchy/extensions/omarchy-menu.jsonc` |

### Why the private MIME type

File managers decide whether a double-click launches a file as a program with
`g_content_type_can_be_executable()`. shared-mime-info declares
`application/vnd.appimage` a subclass of `application/x-executable`, so an
executable bundle is run directly and the association is never consulted. The
plugin registers `application/x-omarchy-appimage` with the same filename glob
and magic at a higher priority, but no executable ancestor, so the file manager
opens it with the handler instead. The standard type stays associated for the
non-executable case.

### Uninstall

Remove the plugin only — installed AppImages keep working:

```bash
~/.config/omarchy/plugins/local.appimage-manager/scripts/appimage-mime unregister
omarchy plugin remove local.appimage-manager --yes
rm -f ~/.local/bin/appimage-manager ~/.local/bin/omarchy-appimage-install
```

Installed bundles, their launchers, icons, and the data directory stay in place.
If you want to keep managing them after the plugin is gone, copy the CLI first:

```bash
install -Dm755 ~/.config/omarchy/plugins/local.appimage-manager/lib/appimage-manager \
  ~/.local/bin/appimage-manager
```

Remove everything, including installed apps:

```bash
appimage-manager list
appimage-manager remove <slug> --delete-residual --yes   # repeat per app
appimage-manager prune --yes
rm -rf ~/.local/share/appimage-manager
```

`appimage-mime unregister` also removes the **Remove → AppImage** menu row and
the MIME handler; the row's guard hides it if the plugin directory disappears,
so a forgotten unregister does not leave a dead entry.

### License

MIT. See [LICENSE](LICENSE).

---

## 中文

### 它是什么

`local.appimage-manager` 是一个 Omarchy shell 插件（`panel` + `service`）加
一个小型 CLI，把 AppImage 变成受管理的应用：

- 在文件管理器里双击 `.AppImage`，弹出安装面板，而不是直接运行。
  带不带执行位都可以安装。
- 安装会复制包体到管理器目录、从包内提取图标、生成 `.desktop` 启动器。
- 安装和卸载都有碎片动画：碎片从屏幕边缘聚成应用图标，卸载时图标炸开成碎片。
- 卸载会列出应用自己创建的数据目录（带大小），让你选择删除还是保留；
  保留的路径会记录，之后可以用 `prune` 清理。
- Omarchy 菜单的 **移除 → AppImage** 可以打开管理器；CLI 和 IPC 提供同样的能力。

### 依赖

Omarchy（Quickshell），以及 Omarchy 自带的 `jq`、`curl`、`file`、
`update-mime-database`、`update-desktop-database`、`gtk-update-icon-cache`。

### 安装

从 git 安装：

```bash
omarchy plugin add <git-url> --enable
```

本地开发时插件目录为：

```text
~/.config/omarchy/plugins/local.appimage-manager/
```

该目录下的文件会被 shell 热重载。复制进去后强制重扫或重启 shell：

```bash
omarchy-shell shell rescanPlugins
# 或 omarchy restart shell
```

服务会把 CLI 放到 `PATH`，并注册桌面集成。验证：

```bash
omarchy-shell shell listPlugins | jq '.[] | select(.id=="local.appimage-manager")'
appimage-manager --help
~/.config/omarchy/plugins/local.appimage-manager/scripts/appimage-mime status
# {"handler":1,"associated":1,"privateType":1,"menuRow":1,...}
```

> 首次启用插件时，文件夹里已经存在的 AppImage 可能被 Nautilus 缓存为
> “可执行文件”。重启一次 Files（或重新登录）后双击就会打开安装面板；
> 之后新下载的文件立即生效。

### 使用

#### 双击安装

在 Files 中双击 `.AppImage`，点「安装」。之后应用会出现在应用菜单和 dock。
生成的 `.desktop` 也可以复制到桌面作为快捷方式。

#### Omarchy 菜单

至少安装了一个 AppImage 时，**移除 → AppImage** 会出现；点它打开管理列表，
选中应用即可卸载。

#### 面板

```bash
omarchy-shell shell summon local.appimage-manager '{}'
# 直接进入安装确认：
omarchy-shell shell summon local.appimage-manager '{"path":"/path/to/Foo.AppImage"}'
# 直接进入卸载确认：
omarchy-shell shell summon local.appimage-manager '{"slug":"foo"}'
```

按键：`↑/↓` 或 `k/j` 选择，`Enter` 卸载选中项，`Esc` 返回或关闭；
安装确认页可按 `Enter` 安装。

#### CLI

```bash
appimage-manager install <路径>          # 复制、提取图标、写启动器
appimage-manager adopt <路径>            # 就地纳管，不移动文件
appimage-manager list [--json]
appimage-manager inspect <slug> --json   # 记录 + 当前残留数据
appimage-manager remove <slug> [--json] [--yes] \
    [--delete-residual | --keep-residual]
appimage-manager prune [<slug>] [--yes]  # 清理之前保留的数据
```

不带残留参数时 `remove` 会提示并列出将留下的路径；`--keep-residual` 会把
这些路径写入 `orphans.json`，之后再 `prune`。

#### IPC

```bash
omarchy-shell local.appimage-manager open
omarchy-shell local.appimage-manager close
omarchy-shell local.appimage-manager toggle
omarchy-shell local.appimage-manager list
omarchy-shell local.appimage-manager install /path/to/Foo.AppImage
omarchy-shell local.appimage-manager remove foo
```

### 文件位置

| 内容 | 路径 |
| --- | --- |
| 托管的 AppImage | `~/.local/share/appimage-manager/apps/` |
| 索引与保留的残留 | `~/.local/share/appimage-manager/index.json`、`orphans.json` |
| 图标缓存 | `~/.local/share/appimage-manager/icons/` |
| 启动器 | `~/.local/share/applications/<slug>.desktop` |
| 主题图标 | `~/.local/share/icons/hicolor/256x256/apps/<slug>.<ext>` |
| CLI 软链 | `~/.local/bin/appimage-manager`、`~/.local/bin/omarchy-appimage-install` |
| MIME 集成 | `~/.local/share/mime/packages/omarchy-appimage.xml`、`~/.local/share/applications/omarchy-appimage-install.desktop`、`~/.config/mimeapps.list` |
| 菜单项 | `~/.config/omarchy/extensions/omarchy-menu.jsonc` 中的标记块 |

### 为什么要私有 MIME 类型

文件管理器用 `g_content_type_can_be_executable()` 判断双击是否直接运行程序。
shared-mime-info 把 `application/vnd.appimage` 声明为
`application/x-executable` 的子类，所以带执行位的包体会被直接运行，关联根本
不会被查询。插件注册了 `application/x-omarchy-appimage`：相同的文件名 glob
和 magic，更高的优先级，但不继承可执行类型，于是文件管理器会走关联。标准
类型仍然保留关联，用于不可执行的情况。

### 卸载

只卸载插件，已安装的应用继续可用：

```bash
~/.config/omarchy/plugins/local.appimage-manager/scripts/appimage-mime unregister
omarchy plugin remove local.appimage-manager --yes
rm -f ~/.local/bin/appimage-manager ~/.local/bin/omarchy-appimage-install
```

已安装的包体、启动器、图标和数据目录都会保留。如果希望插件删除后仍能管理
这些应用，先把 CLI 复制出来：

```bash
install -Dm755 ~/.config/omarchy/plugins/local.appimage-manager/lib/appimage-manager \
  ~/.local/bin/appimage-manager
```

连应用一起清理：

```bash
appimage-manager list
appimage-manager remove <slug> --delete-residual --yes   # 每个应用执行一次
appimage-manager prune --yes
rm -rf ~/.local/share/appimage-manager
```

`appimage-mime unregister` 也会移除 **移除 → AppImage** 菜单项和 MIME 处理器；
菜单项的守卫会在插件目录消失时自动隐藏它，所以即使忘记注销也不会留下死入口。

### 许可证

MIT，见 [LICENSE](LICENSE)。
