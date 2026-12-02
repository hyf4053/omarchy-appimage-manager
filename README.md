# AppImage Manager for Omarchy

An Omarchy shell plugin (`panel` + `service`) with a small CLI attached. It
installs AppImages so they behave like normal applications: copied into a
managed directory, with an icon and a `.desktop` launcher, and removable later
without leaving stray files behind.

Double-clicking an `.AppImage` in Files opens an install window instead of
running the file. Installing copies the bundle in, pulls out the icon and writes
the launcher. Removing shows what the app has created (sizes included) and lets
you either delete it or keep it for a later `prune`.

Install and remove also play a little shard animation: pieces gather from the
edges of the screen into the icon, or burst out of it.

English | [中文](#中文)

## Screenshots

![Install confirmation](docs/preview/01-install-confirm.png)

The install confirmation that opens when you double-click a bundle or hand one
to the panel.

![Install complete](docs/preview/02-install-done.png)

Once the shards settle, the done page names the app and confirms it is in the
app menu.

![Managed apps list](docs/preview/03-app-list.png)

The list every managed bundle appears in, with its name and comment.

![Remove confirmation](docs/preview/04-remove-confirm.png)

Removal shows the data the app left behind, sizes included, and offers to keep
it or delete it.

![Omarchy menu entry](docs/preview/05-menu-entry.png)

The **Remove → AppImage** row the plugin adds to the Omarchy menu.

## Install

You need Omarchy with Quickshell, plus `unsquashfs` from `squashfs-tools`. The
manager reads a bundle's metadata straight out of its squashfs image instead of
running it, and `unsquashfs` is the only thing trusted with that untrusted
input:

```bash
sudo pacman -S squashfs-tools
```

`jq`, `curl`, `file`, `update-mime-database`, `update-desktop-database` and
`gtk-update-icon-cache` all ship with Omarchy already.

```bash
omarchy plugin add <git-url> --enable
```

For local development, put the directory at
`~/.config/omarchy/plugins/io.github.lucec.appimage-manager/` and reload the shell. Files
there hot-reload, but a forced rescan doesn't hurt:

```bash
omarchy-shell shell rescanPlugins
# or: omarchy restart shell
```

Check that it came up:

```bash
omarchy-shell shell listPlugins | jq '.[] | select(.id=="io.github.lucec.appimage-manager")'
appimage-manager --help
~/.config/omarchy/plugins/io.github.lucec.appimage-manager/scripts/appimage-mime status
# {"handler":1,"associated":1,"privateType":1,"menuRow":1,...}
```

One quirk: AppImages that were already in a folder when you first set the plugin
up can be cached by Nautilus as executable, and double-click will just run them.
Restart Files once (or log out and back in) and the panel opens instead. Files
downloaded after setup work straight away.

## Usage

Open an `.AppImage` in Files, confirm with Install, and the app appears in the
menu and the dock. You can copy the generated `.desktop` file to the desktop if
you want a shortcut there.

Once at least one AppImage is managed, the Omarchy menu grows a
**Remove → AppImage** entry that opens the list. The panel and IPC can also be
driven directly, which is handy for jumping past the list:

```bash
omarchy-shell shell summon io.github.lucec.appimage-manager '{}'
# straight to install confirmation:
omarchy-shell shell summon io.github.lucec.appimage-manager '{"path":"/path/to/Foo.AppImage"}'
# straight to removal confirmation:
omarchy-shell shell summon io.github.lucec.appimage-manager '{"slug":"foo"}'
```

`↑/↓` or `k/j` moves, `Enter` removes the selected app, `Esc` goes back or
closes. On the install confirmation, `Enter` installs.

The CLI does the same work without the window:

```bash
appimage-manager install <path>          # copy in, extract icon, write launcher
appimage-manager adopt <path>            # register a bundle where it already is
appimage-manager list [--json]
appimage-manager inspect <slug> --json   # record + current residual data
appimage-manager remove <slug> [--json] [--yes] [--keep-residual]
appimage-manager delete-data <path>      # delete one path you recognise
appimage-manager prune [<slug>]          # reprint what an earlier remove recorded
```

`remove` deletes the launcher, the icon and the bundle — the things the manager
wrote itself. Data the app created is **listed, never deleted**: a directory
whose name matches the app is not proof that it belongs to it, and only you can
tell whether `/home/you/.config/krita` is worth removing. Read the listing and,
if you recognise a path, remove it explicitly:

```bash
appimage-manager delete-data ~/.config/krita
```

`--keep-residual` writes the listing to `orphans.json` so `prune` can show it
again later; `prune` never deletes either.

IPC: `open`, `close`, `toggle`, `list`, `install <path>`, `remove <slug>`, e.g.
`omarchy-shell io.github.lucec.appimage-manager remove foo`.

## Where things go

- Bundles: `~/.local/share/appimage-manager/apps/`
- Index and kept leftovers: `~/.local/share/appimage-manager/index.json`, `orphans.json`
- Icon cache: `~/.local/share/appimage-manager/icons/`
- Launchers: `~/.local/share/applications/<slug>.desktop`
- Theme icons: `~/.local/share/icons/hicolor/256x256/apps/<slug>.<ext>`
- CLI links: `~/.local/bin/appimage-manager`, `~/.local/bin/omarchy-appimage-install`
- MIME files: `~/.local/share/mime/packages/omarchy-appimage.xml`, `~/.local/share/applications/omarchy-appimage-install.desktop`, `~/.config/mimeapps.list`
- Menu entry: a managed block in `~/.config/omarchy/extensions/omarchy-menu.jsonc`

## Trust boundaries

An AppImage is an ELF stub with a squashfs image appended, and the stub is
arbitrary executable code. Installing a bundle must never run it, so the
manager reads everything it needs — the `.desktop` entry, the icon — out of the
squashfs image with `unsquashfs`. The bundle only runs when you launch it from
the menu, which is the point at which you have asked for it to run.

Everything embedded in a bundle is treated as hostile:

- `StartupWMClass` is accepted only as a single safe path component. A value
  with `/`, `\`, `..`, a leading `-`, whitespace or control characters is
  discarded rather than used as a directory name.
- Residual data is never deleted automatically. The manager cannot prove that a
  directory belongs to an app: a bundle can call itself `nvim`, and any
  unrelated program can create a matching directory after the install, so name
  plus creation time is a guess, not proof. `remove` therefore deletes only the
  files it wrote itself (launcher, icon, bundle) and prints everything else as
  a listing. You read that listing and remove what you recognise with
  `delete-data`; `prune` only reprints it. Paths are still validated for safety
  before anything is removed.
- `unsquashfs` runs under a 512 MB memory budget (its own default), a
  wall-clock limit, and a byte cap on its output (16 MiB for a listing,
  256 KiB for an entry, 8 MiB for an icon). Over-limit output is refused
  rather than truncated, so a crafted image cannot make the manager buffer or
  write an unbounded amount. The byte limits are not from any spec — they are
  sized with headroom over real bundles (Krita's listing is about 1 MB and its
  entry about 5 KB) and can be changed with the `APPIMAGE_MANAGER_SQUASHFS_*`
  environment variables.
- An extracted icon is checked against its claimed type before it reaches the
  icon cache.

## Why a private MIME type

File managers use `g_content_type_can_be_executable()` to decide whether a
double-click runs a file. shared-mime-info makes `application/vnd.appimage` a
subclass of `application/x-executable`, so an executable bundle gets run
directly and the association is never consulted. The plugin registers
`application/x-omarchy-appimage` with the same glob and magic but at a higher
priority and no executable ancestor, so Files goes through the handler. The
standard type stays associated for bundles that aren't executable.

Registering writes one association into `~/.config/mimeapps.list`. It always
points its own `application/x-omarchy-appimage` type at the handler, and it
fills in `application/vnd.appimage` and `application/x-iso9660-appimage` only
when those keys are absent. If you already chose another tool for a standard
AppImage type, that choice is left alone.

## Uninstall

Removing just the plugin leaves installed AppImages working:

```bash
~/.config/omarchy/plugins/io.github.lucec.appimage-manager/scripts/appimage-mime unregister
omarchy plugin remove io.github.lucec.appimage-manager --yes
rm -f ~/.local/bin/appimage-manager ~/.local/bin/omarchy-appimage-install
```

Bundles, launchers, icons and the data directory all stay where they are. If you
want to keep managing them afterwards, copy the CLI somewhere first:

```bash
install -Dm755 ~/.config/omarchy/plugins/io.github.lucec.appimage-manager/lib/appimage-manager \
  ~/.local/bin/appimage-manager
```

To clear out the installed apps too:

```bash
appimage-manager list
appimage-manager remove <slug> --yes        # once per app
rm -rf ~/.local/share/appimage-manager
```

Removal deletes the launcher, icon and bundle. Any app data it reports is left
alone by design; delete what you recognise with `appimage-manager delete-data
<path>` before dropping the data directory.

`appimage-mime unregister` also drops the menu row and the MIME handler. The row
has a guard that hides it if the plugin directory is gone, so forgetting to
unregister won't leave a dead entry in the menu.

## License

MIT, see [LICENSE](LICENSE).

---

## 中文

一个 Omarchy shell 插件（`panel` + `service`）加一个小 CLI，用来把 AppImage
当成普通应用来管：装进自己的目录，配上图标和 `.desktop` 启动器，卸载时不会留
一堆垃圾文件。

在文件管理器里双击 `.AppImage` 不会直接运行，而是弹出安装窗口。装的时候会把
包体复制进来、从里面提取图标、写好启动器；卸载时会列出应用创建了哪些东西
（连带大小），让你决定删掉还是先留着，留着的路径之后可以用 `prune` 清理。

安装和卸载还有一个碎片动画：碎片从屏幕边缘聚成图标，卸载时再炸开。

## 安装

需要 Omarchy + Quickshell，另外需要 `squashfs-tools` 提供的 `unsquashfs`。
插件直接从 squashfs 镜像里读取包体元数据，不会执行包体，`unsquashfs` 是唯一
被用来处理这份不可信输入的工具：

```bash
sudo pacman -S squashfs-tools
```

`jq`、`curl`、`file`、`update-mime-database`、`update-desktop-database`、
`gtk-update-icon-cache` 都是 Omarchy 自带的，不用另外装。

```bash
omarchy plugin add <git-url> --enable
```

本地开发就把目录放到 `~/.config/omarchy/plugins/io.github.lucec.appimage-manager/`，然后
重载 shell。目录里的文件会热重载，不过强制重扫一下更保险：

```bash
omarchy-shell shell rescanPlugins
# 或 omarchy restart shell
```

确认加载成功：

```bash
omarchy-shell shell listPlugins | jq '.[] | select(.id=="io.github.lucec.appimage-manager")'
appimage-manager --help
~/.config/omarchy/plugins/io.github.lucec.appimage-manager/scripts/appimage-mime status
# {"handler":1,"associated":1,"privateType":1,"menuRow":1,...}
```

有个小坑：启用插件之前就已经在文件夹里的 AppImage，可能被 Nautilus 缓存成
可执行文件，双击会直接运行。重启一次 Files（或者重新登录）就正常了；之后新下载
的文件不受影响。

## 使用

在 Files 里双击 `.AppImage`，点「安装」，应用就会出现在菜单和 dock 里。想要
桌面快捷方式的话，把生成的 `.desktop` 复制到桌面即可。

只要装过至少一个 AppImage，Omarchy 菜单里就会多出 **移除 → AppImage**，点开
就是列表。面板和 IPC 也能直接调用，想跳过列表直接到确认页时比较方便：

```bash
omarchy-shell shell summon io.github.lucec.appimage-manager '{}'
# 直接进入安装确认：
omarchy-shell shell summon io.github.lucec.appimage-manager '{"path":"/path/to/Foo.AppImage"}'
# 直接进入卸载确认：
omarchy-shell shell summon io.github.lucec.appimage-manager '{"slug":"foo"}'
```

`↑/↓` 或 `k/j` 移动，`Enter` 卸载选中项，`Esc` 返回或关闭；安装确认页按
`Enter` 安装。

不想开窗口的话，CLI 做的是同一件事：

```bash
appimage-manager install <路径>          # 复制、提取图标、写启动器
appimage-manager adopt <路径>            # 就地纳管，不移动文件
appimage-manager list [--json]
appimage-manager inspect <slug> --json   # 记录 + 当前残留数据
appimage-manager remove <slug> [--json] [--yes] [--keep-residual]
appimage-manager delete-data <路径>      # 删除你确认过的一个路径
appimage-manager prune [<slug>]          # 重新列出之前卸载时记录的数据
```

`remove` 只删管理器自己写的东西：启动器、图标、包体。应用自己创建的数据只会
**列出，不会删除**——目录名和应用同名并不能证明它就属于这个应用，只有你能判断
`/home/you/.config/krita` 到底该不该删。看完列表后，确认哪个就删哪个：

```bash
appimage-manager delete-data ~/.config/krita
```

`--keep-residual` 会把列表写进 `orphans.json`，之后 `prune` 可以再列一遍，
`prune` 同样不删除任何东西。

IPC 支持 `open`、`close`、`toggle`、`list`、`install <路径>`、`remove <slug>`，
比如 `omarchy-shell io.github.lucec.appimage-manager remove foo`。

## 文件都放哪

- 包体：`~/.local/share/appimage-manager/apps/`
- 索引和保留的残留：`~/.local/share/appimage-manager/index.json`、`orphans.json`
- 图标缓存：`~/.local/share/appimage-manager/icons/`
- 启动器：`~/.local/share/applications/<slug>.desktop`
- 主题图标：`~/.local/share/icons/hicolor/256x256/apps/<slug>.<ext>`
- CLI 软链：`~/.local/bin/appimage-manager`、`~/.local/bin/omarchy-appimage-install`
- MIME 文件：`~/.local/share/mime/packages/omarchy-appimage.xml`、`~/.local/share/applications/omarchy-appimage-install.desktop`、`~/.config/mimeapps.list`
- 菜单项：`~/.config/omarchy/extensions/omarchy-menu.jsonc` 里的标记块

## 信任边界

AppImage 是一段 ELF 桩程序后面拼一个 squashfs 镜像，桩程序就是任意可执行代码。
安装过程绝不能执行它，所以插件需要的信息——`.desktop` 条目、图标——全部用
`unsquashfs` 直接从 squashfs 镜像里读。包体只在你从菜单点击启动时才会运行，
那时才是你主动要求它跑。

包体里的一切都按不可信处理：

- `StartupWMClass` 只在它是单个安全路径分量时才接受。含 `/`、`\`、`..`、
  以 `-` 开头、含空白或控制字符的值直接丢弃，不会当作目录名使用。
- 残留数据永远不会被自动删除。插件无法证明某个目录属于某个应用：包体可以自称
  `nvim`，任何无关程序也能在安装之后创建同名目录，所以"名字 + 创建时间"只是猜测，
  不是证明。因此 `remove` 只删自己写的东西（启动器、图标、包体），其余一律以列表
  形式打印出来。你看完列表，确认哪个就自己用 `delete-data` 删；`prune` 只重新
  打印，不删除。删除前仍然会做路径安全校验。
- `unsquashfs` 运行在 512 MB 内存预算（它自己的默认值）、超时限制和输出字节
  上限之下（列表 16 MiB、条目 256 KiB、图标 8 MiB）。超限的输出会被拒绝而不是
  截断，构造出来的镜像无法让插件缓冲或写出无上限的数据。字节上限不来自任何规范，
  是按真实包体留出余量定的（Krita 的列表约 1 MB、条目约 5 KB），可以通过
  `APPIMAGE_MANAGER_SQUASHFS_*` 环境变量调整。
- 提取出来的图标在进入图标缓存前会按声称的类型校验。

## 为什么要自建一个 MIME 类型

文件管理器靠 `g_content_type_can_be_executable()` 判断双击是不是直接运行。
shared-mime-info 把 `application/vnd.appimage` 声明成
`application/x-executable` 的子类，所以带执行位的包体会被直接跑起来，关联根本
不会被查询。插件用同样的 glob 和 magic，但优先级更高、且不继承可执行类型的
`application/x-omarchy-appimage`，这样文件管理器就会走关联。不可执行的包体仍然
沿用标准类型。

注册时只往 `~/.config/mimeapps.list` 写一条关联。它总是把自有的
`application/x-omarchy-appimage` 指向处理器，而
`application/vnd.appimage`、`application/x-iso9660-appimage` 这两个标准类型
只在原本没有设置时才补上；你之前为它们选了别的工具，那个选择不会被改掉。

## 卸载

只卸插件的话，已经装好的 AppImage 照常可用：

```bash
~/.config/omarchy/plugins/io.github.lucec.appimage-manager/scripts/appimage-mime unregister
omarchy plugin remove io.github.lucec.appimage-manager --yes
rm -f ~/.local/bin/appimage-manager ~/.local/bin/omarchy-appimage-install
```

包体、启动器、图标和数据目录都会留着。如果插件删了之后还想继续管理它们，先把
CLI 复制出来：

```bash
install -Dm755 ~/.config/omarchy/plugins/io.github.lucec.appimage-manager/lib/appimage-manager \
  ~/.local/bin/appimage-manager
```

连装好的应用一起清掉：

```bash
appimage-manager list
appimage-manager remove <slug> --yes        # 每个应用执行一次
rm -rf ~/.local/share/appimage-manager
```

卸载只删启动器、图标和包体。它列出的应用数据按设计不会动；要清哪些，先确认再
用 `appimage-manager delete-data <路径>` 删除，最后再删数据目录。

`appimage-mime unregister` 会一并移除菜单项和 MIME 处理器。菜单项带守卫，插件
目录没了会自动隐藏，所以忘了注销也不会在菜单里留个死入口。

## 许可证

MIT，见 [LICENSE](LICENSE)。
