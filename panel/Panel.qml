import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// AppImage Manager, as an Omarchy panel plugin.
//
//   omarchy-shell shell toggle io.github.lucec.appimage-manager '{"path":"/x/Foo.AppImage"}'
//   omarchy-shell io.github.lucec.appimage-manager open
//   omarchy-shell io.github.lucec.appimage-manager remove Foo
//
// The panel is the whole UI of the plugin: it lists managed bundles, installs
// one a double-click handed it, and removes one with an explicit choice about
// the data the app left behind. All filesystem work goes through the bundled
// CLI (lib/appimage-manager) so the same rules apply from a terminal.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  readonly property string pluginId: (root.manifest && root.manifest.id) || "io.github.lucec.appimage-manager"
  readonly property string pluginDir: root.manifest ? String(root.manifest.__sourceDir || "") : ""
  readonly property string cliPath: root.pluginDir + "/lib/appimage-manager"

  property bool opened: false
  property string view: "list"   // list | confirm-install | installing | done | confirm-remove | removing

  property var apps: []
  property string pendingPath: ""
  property string pendingSlug: ""
  property string pendingName: ""
  property var pendingResidual: []
  property var lastResult: ({})
  // What the last completed action was, so the done view can say the right
  // thing: "install" shows the assembled mark, "remove" shows the removal
  // summary. Without this, an install result and a removal result were both
  // just `view === "done"` and the wrong branch rendered nothing.
  property string lastAction: ""
  property string errorText: ""
  property int selectedIndex: 0
  property bool cursorActive: false

  // Animation state for the icon-shard effect.
  property bool effectActive: false
  property bool effectForward: true    // true = shards fly in; false = burst out
  property string effectIconSource: ""

  // Where the shards assemble, in the effect layer's coordinates. An install
  // targets the exact rect the done page will draw its icon in, so the effect
  // and the page hand the icon over without it changing size or jumping. A
  // removal has no destination and leaves this empty for the centred stage.
  property rect effectTarget: Qt.rect(0, 0, 0, 0)
  // Kept a multiple of the shard grid so every tile is a whole number of
  // pixels wide; fractional tiles are what left seams in the assembled icon.
  readonly property int doneIconSize: Math.max(10, Math.round(Style.spaceReal(200) / 10) * 10)
  // The same rule for the removal page's icon: a whole number of shard tiles.
  readonly property int removeIconSize: Math.max(10, Math.round(Style.spaceReal(120) / 10) * 10)

  readonly property int cardWidth: Math.min(Style.space(560), panel.width - Style.gapsOut * 2)
  readonly property int cardHeight: Math.min(Style.space(460), panel.height - Style.gapsOut * 2)
  readonly property color surface: Commons.Color.menu.background
  readonly property color foreground: Commons.Color.menu.text
  readonly property color accent: Commons.Color.accent
  readonly property color muted: Util.alpha(Commons.Color.menu.text, 0.62)
  readonly property color danger: Commons.Color.urgent

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  // ---------------------------------------------------------------- lifecycle

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") || ({}) } catch (e) { payload = ({}) }
    root.errorText = ""
    root.effectActive = false
    root.effectIconSource = ""
    root.effectTarget = Qt.rect(0, 0, 0, 0)
    if (payload.slug) {
      // Load the list first so the removal page has the display name by the
      // time it renders, instead of showing an empty placeholder.
      root.refresh()
      root.requestRemove(String(payload.slug))
      return
    }
    if (payload.path) {
      root.requestInstall(String(payload.path))
      return
    }
    root.view = "list"
    root.opened = true
    root.refresh()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide(root.pluginId)
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function requestInstall(path) {
    root.pendingPath = path
    root.pendingName = String(path).split("/").pop() || path
    root.view = "confirm-install"
    root.opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function requestRemove(slug) {
    root.pendingSlug = slug
    // Fill the name from the current list straight away so the page never
    // renders with an empty %1 while inspect is still running.
    var name = ""
    for (var i = 0; i < root.apps.length; i++) {
      if (String(root.apps[i].slug) === String(slug)) { name = String(root.apps[i].name || ""); break }
    }
    root.pendingName = name !== "" ? name : String(slug)
    root.view = "confirm-remove"
    root.opened = true
    root.refreshResidual(slug)
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  // ---------------------------------------------------------------- data flow

  function refresh() {
    listProcess.running = false
    listProcess.running = true
  }

  function refreshResidual(slug) {
    root.pendingResidual = []
    inspectProcess.command = [root.cliPath, "inspect", slug, "--json"]
    inspectProcess.running = false
    inspectProcess.running = true
  }

  function parseList(text) {
    try {
      var parsed = JSON.parse(String(text || "").trim() || "{}")
      var out = parsed.apps
      root.apps = Array.isArray(out) ? out : []
      if (root.selectedIndex >= root.apps.length) root.selectedIndex = Math.max(0, root.apps.length - 1)
      // A removal page opened straight from a slug has no name until here.
      if (root.pendingSlug !== "") {
        for (var i = 0; i < root.apps.length; i++) {
          if (String(root.apps[i].slug) === String(root.pendingSlug)) {
            if (root.apps[i].name) root.pendingName = String(root.apps[i].name)
            break
          }
        }
      }
    } catch (e) {
      root.apps = []
    }
  }

  function parseInspect(text) {
    try {
      var parsed = JSON.parse(String(text || "").trim() || "{}")
      root.pendingResidual = Array.isArray(parsed.residual) ? parsed.residual : []
      if (parsed.app && parsed.app.displayName) root.pendingName = String(parsed.app.displayName)
      if (parsed.app && parsed.app.icon) root.pendingIcon = String(parsed.app.icon)
    } catch (e) {
      root.pendingResidual = []
    }
  }

  // The icon of an installed app, for the removal burst. Filled by inspect.
  property string pendingIcon: ""

  // The icon's path, read from the index rather than guessed: the manager keeps
  // whatever extension the bundle shipped (png, svg or xpm). The list carries
  // it so a removal opened straight from a slug still has it before inspect
  // returns; inspect then fills pendingIcon for the burst.
  function iconForSlug(slug) {
    for (var i = 0; i < root.apps.length; i++) {
      if (String(root.apps[i].slug) === String(slug) && root.apps[i].icon)
        return "file://" + String(root.apps[i].icon)
    }
    return ""
  }

  function beginInstall() {
    if (root.pendingPath === "") return
    root.view = "installing"
    root.errorText = ""
    // A stale destination from the previous install would let the shards take
    // off before the new one is known; clear it and let the success handler
    // pick the done page's icon up once that page exists.
    root.effectTarget = Qt.rect(0, 0, 0, 0)
    installProcess.command = [root.cliPath, "install", root.pendingPath, "--json"]
    installProcess.running = false
    installProcess.running = true
  }

  // Runs one event-loop turn after the done view appears, so the icon it lays
  // out already has its final geometry. The shards then land exactly on that
  // icon and the page takes over from the identical rect and size.
  function startInstallEffect() {
    if (doneIconSlot.width > 0 && doneIconSlot.height > 0) {
      var p = doneIconSlot.mapToItem(shards, 0, 0)
      root.effectTarget = Qt.rect(Math.round(p.x), Math.round(p.y),
        doneIconSlot.width, doneIconSlot.height)
    } else {
      // No laid-out stage (for example a language with an empty label): fall
      // back to the centred stage the removal effect uses.
      var side = Math.round(Math.min(shards.width, shards.height) * 0.26)
      root.effectTarget = Qt.rect(Math.round((shards.width - side) / 2),
        Math.round((shards.height - side) / 2), side, side)
    }
    if (root.effectActive) shards.play()
  }

  function removalIconUrl() {
    if (root.pendingIcon !== "") return "file://" + root.pendingIcon
    if (root.pendingSlug !== "") return root.iconForSlug(root.pendingSlug)
    return ""
  }

  function beginRemove(recordResidual) {
    if (root.pendingSlug === "") return
    root.errorText = ""
    // The icon is still on disk until the CLI finishes. Read where the
    // confirmation page is showing it now — before that page is replaced by
    // the "removing" line — so the burst starts from the very same icon
    // instead of a slab appearing out of nowhere.
    var p = removeIconSlot.mapToItem(shards, 0, 0)
    if (removeIconSlot.width > 0 && removeIconSlot.height > 0) {
      root.effectTarget = Qt.rect(Math.round(p.x), Math.round(p.y),
        removeIconSlot.width, removeIconSlot.height)
    } else {
      root.effectTarget = Qt.rect(0, 0, 0, 0)
    }
    root.effectIconSource = root.removalIconUrl()
    root.effectForward = false
    root.view = "removing"
    root.effectActive = true
    shards.play()
    // The app's own files are always removed; data it created is only ever
    // listed. --keep-residual additionally records that listing so `prune`
    // can reprint it later.
    var cmd = [root.cliPath, "remove", root.pendingSlug, "--json", "--yes"]
    if (recordResidual) cmd.splice(3, 0, "--keep-residual")
    removeProcess.command = cmd
    removeProcess.running = false
    removeProcess.running = true
  }

  function parseResult(text) {
    try { return JSON.parse(String(text || "").trim() || "{}") } catch (e) { return ({}) }
  }

  function humanBytes(bytes) {
    var value = Number(bytes) || 0
    if (value < 1024) return value + " B"
    if (value < 1024 * 1024) return (value / 1024).toFixed(1) + " KB"
    if (value < 1024 * 1024 * 1024) return (value / (1024 * 1024)).toFixed(1) + " MB"
    return (value / (1024 * 1024 * 1024)).toFixed(2) + " GB"
  }

  function moveSelection(delta) {
    if (root.apps.length === 0) return
    if (!root.cursorActive) { root.cursorActive = true; root.selectedIndex = 0; return }
    root.selectedIndex = (root.selectedIndex + delta + root.apps.length) % root.apps.length
  }

  // ------------------------------------------------------------------ process

  property Process listProcess: Process {
    command: [root.cliPath, "list", "--json"]
    stdout: StdioCollector { id: listOut; waitForEnd: true }
    onExited: root.parseList(listOut.text)
  }

  property Process inspectProcess: Process {
    stdout: StdioCollector { id: inspectOut; waitForEnd: true }
    onExited: root.parseInspect(inspectOut.text)
  }

  property Process installProcess: Process {
    stdout: StdioCollector { id: installOut; waitForEnd: true }
    stderr: StdioCollector { id: installErr; waitForEnd: true }
    onExited: function(code) {
      if (code === 0) {
        root.lastResult = root.parseResult(installOut.text)
        root.lastAction = "install"
        root.view = "done"
        root.refresh()
        // The CLI has written the icon; animate its shards gathering in. The
        // done page is switched on first (the effect layer covers it) so the
        // shards can be aimed at the icon that page has just laid out.
        var icon = (root.lastResult && root.lastResult.icon) ? String(root.lastResult.icon) : ""
        root.effectIconSource = icon !== "" ? "file://" + icon : ""
        root.effectForward = true
        root.effectActive = root.effectIconSource !== ""
        Qt.callLater(root.startInstallEffect)
      } else {
        root.errorText = String(installErr.text || "").trim() || strings.t("error.installFailed")
        root.effectActive = false
        root.view = "confirm-install"
      }
    }
  }

  property Process removeProcess: Process {
    stdout: StdioCollector { id: removeOut; waitForEnd: true }
    stderr: StdioCollector { id: removeErr; waitForEnd: true }
    onExited: function(code) {
      if (code === 0) {
        root.lastResult = root.parseResult(removeOut.text)
        root.lastAction = "remove"
        root.refresh()
        root.view = "done"
      } else {
        root.errorText = String(removeErr.text || "").trim() || strings.t("error.removeFailed")
        root.view = "confirm-remove"
      }
    }
  }

  // ------------------------------------------------------------------- window

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "appimage-manager"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.background, 0.72)
      MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    // The icon-shard effect covers the whole surface above the scrim and the
    // card, so the shards can leave from and arrive at the screen edges. The
    // explicit high z keeps it above the card, which is declared after it.
    IconShards {
      id: shards
      anchors.fill: parent
      z: 100
      visible: root.effectActive
      iconSource: root.effectIconSource
      forward: root.effectForward
      targetX: root.effectTarget.x
      targetY: root.effectTarget.y
      targetSide: root.effectTarget.width
      onFinished: {
        // The panel stays up: the shards settle into the icon and the card
        // beneath reports the outcome. Only the effect layer goes away.
        root.effectActive = false
        root.view = "done"
      }
    }

    FocusScope {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.onPressed: function(event) {
        if (root.effectActive) { event.accepted = true; return }
        if (event.key === Qt.Key_Escape) {
          if (root.view === "done") root.dismiss()
          else if (root.view === "confirm-install" || root.view === "confirm-remove") root.view = "list"
          else root.dismiss()
          event.accepted = true
          return
        }
        if (root.view === "list") {
          if (event.key === Qt.Key_Down || event.key === Qt.Key_J) { root.moveSelection(1); event.accepted = true }
          else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) { root.moveSelection(-1); event.accepted = true }
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.apps.length > 0) root.requestRemove(String(root.apps[root.selectedIndex].slug))
            event.accepted = true
          }
        } else if (root.view === "confirm-install") {
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.beginInstall(); event.accepted = true }
        }
      }

      Rectangle {
        id: card
        anchors.centerIn: parent
        width: root.cardWidth
        height: root.cardHeight
        radius: Style.cornerRadius
        color: root.surface
        border.width: Math.max(1, Style.space(1))
        border.color: Util.alpha(root.foreground, 0.18)

        MouseArea { anchors.fill: parent }

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          spacing: Style.spacing.lg

          // -------------------------------------------------------- header
          Item {
            id: headerRow
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(titleText.implicitHeight, countText.implicitHeight)

            Text {
              id: titleText
              textFormat: Text.PlainText
              text: {
                if (root.view === "confirm-install" || root.view === "installing") return strings.t("install.title")
                if (root.view === "confirm-remove" || root.view === "removing") return strings.t("remove.title")
                if (root.view === "done") return strings.t("done.title")
                return strings.t("list.title")
              }
              color: root.foreground
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.heading
              font.weight: Font.Medium
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              id: countText
              textFormat: Text.PlainText
              text: root.apps.length > 0 && root.view === "list"
                ? strings.tn("list.count", root.apps.length).arg(Commons.I18n.formatNumber(root.apps.length))
                : ""
              color: root.muted
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.bodySmall
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(1, Style.space(1))
            color: Util.alpha(root.foreground, 0.12)
          }

          // -------------------------------------------------------- content
          Item {
            id: contentArea
            Layout.fillWidth: true
            Layout.fillHeight: true

            // List of managed bundles.
            ColumnLayout {
              anchors.fill: parent
              visible: root.view === "list"
              spacing: Style.spacing.sm

              Text {
                Layout.fillWidth: true
                visible: root.apps.length === 0
                textFormat: Text.PlainText
                text: strings.t("list.empty")
                color: root.muted
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                wrapMode: Text.WordWrap
              }

              ListView {
                id: appList
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.apps.length > 0
                clip: true
                model: root.apps
                spacing: Style.spacing.xs

                delegate: Rectangle {
                  required property var modelData
                  required property int index

                  width: appList.width
                  height: Math.max(Style.space(38), rowContent.implicitHeight + Style.spacing.controlPaddingY * 2)
                  radius: Style.cornerRadius > 0 ? Math.max(2, Style.cornerRadius - Style.space(2)) : 0
                  color: (root.cursorActive ? root.selectedIndex === index : rowMouse.containsMouse)
                    ? Util.alpha(root.foreground, 0.08) : "transparent"

                  Row {
                    id: rowContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.spacing.controlPaddingX
                    anchors.rightMargin: Style.spacing.controlPaddingX
                    spacing: Style.spacing.md

                    Column {
                      width: parent.width - removeButton.width - Style.spacing.md * 2
                      spacing: Style.spacing.xxs

                      Text {
                        textFormat: Text.PlainText
                        text: String(modelData.name || modelData.slug || "")
                        color: root.foreground
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.body
                        elide: Text.ElideRight
                        width: parent.width
                      }

                      Text {
                        textFormat: Text.PlainText
                        text: String(modelData.comment || "")
                        visible: String(modelData.comment || "") !== ""
                        color: root.muted
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                        width: parent.width
                      }
                    }

                    PanelActionButton {
                      id: removeButton
                      iconText: ""
                      tooltipText: strings.t("list.remove")
                      anchors.verticalCenter: parent.verticalCenter
                      onClicked: root.requestRemove(String(modelData.slug || ""))
                    }
                  }

                  MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: { root.cursorActive = true; root.selectedIndex = index }
                    onDoubleClicked: root.requestRemove(String(modelData.slug || ""))
                  }
                }
              }
            }

            // Install confirmation.
            Column {
              visible: root.view === "confirm-install"
              width: parent.width
              spacing: Style.spacing.lg

              Text {
                textFormat: Text.PlainText
                text: strings.t("install.body").arg(root.pendingName)
                color: root.foreground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                width: parent.width
                wrapMode: Text.WordWrap
              }

              Text {
                textFormat: Text.PlainText
                text: strings.t("install.hint")
                color: root.muted
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                width: parent.width
                wrapMode: Text.WordWrap
              }

              Text {
                visible: root.errorText !== ""
                textFormat: Text.PlainText
                text: root.errorText
                color: root.danger
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
                width: parent.width
                wrapMode: Text.WordWrap
              }
            }

            // Installing and removing play over the card; the card keeps a
            // quiet line of text so it never reads as an empty panel.
            Column {
              visible: root.view === "installing" || root.view === "removing"
              width: parent.width
              spacing: Style.spacing.md

              Text {
                textFormat: Text.PlainText
                text: root.view === "installing" ? strings.t("install.working") : strings.t("remove.working")
                color: root.muted
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                width: parent.width
                wrapMode: Text.WordWrap
              }
            }

            // Removal confirmation, with the data choice up front. Hidden once
            // the removal starts, so it does not overlap the working line.
            Column {
              visible: root.view === "confirm-remove"
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width
              spacing: Style.spacing.md

              // The app being removed, shown from the start. The burst reads
              // from this same rect, so the icon the user is looking at is the
              // one that comes apart.
              Item {
                id: removeIconSlot
                width: root.removeIconSize
                height: width
                anchors.horizontalCenter: parent.horizontalCenter

                Image {
                  anchors.fill: parent
                  source: root.removalIconUrl()
                  fillMode: Image.Stretch
                  smooth: true
                  asynchronous: false
                }
              }

              Text {
                textFormat: Text.PlainText
                text: strings.t("remove.body").arg(root.pendingName)
                color: root.foreground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                width: parent.width
                wrapMode: Text.WordWrap
              }

              Text {
                textFormat: Text.PlainText
                visible: root.pendingResidual.length > 0
                text: strings.t("remove.residualIntro").replace("%1", Commons.I18n.formatNumber(root.pendingResidual.length))
                color: root.muted
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
                width: parent.width
                wrapMode: Text.WordWrap
              }

              Text {
                textFormat: Text.PlainText
                visible: root.pendingResidual.length > 0
                text: strings.t("remove.residualNote")
                color: root.muted
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                width: parent.width
                wrapMode: Text.WordWrap
              }

              Column {
                visible: root.pendingResidual.length > 0
                width: parent.width
                spacing: Style.spacing.xxs
                Repeater {
                  model: root.pendingResidual
                  delegate: Text {
                    required property var modelData
                    textFormat: Text.PlainText
                    text: "  " + String(modelData.path || "") + "  ·  " + root.humanBytes(modelData.bytes)
                    color: root.muted
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideMiddle
                    width: parent.width
                  }
                }
              }

              Text {
                visible: root.errorText !== ""
                textFormat: Text.PlainText
                text: root.errorText
                color: root.danger
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
                width: parent.width
                wrapMode: Text.WordWrap
              }
            }

            // Removal result.
            Column {
              visible: root.view === "done" && root.lastAction === "remove"
              width: parent.width
              spacing: Style.spacing.md

              Text {
                textFormat: Text.PlainText
                text: strings.t("remove.success").arg(root.lastResult && root.lastResult.name ? root.lastResult.name : root.pendingName)
                color: root.foreground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                width: parent.width
                wrapMode: Text.WordWrap
              }

              Text {
                textFormat: Text.PlainText
                visible: root.lastResult && Array.isArray(root.lastResult.residualKept) && root.lastResult.residualKept.length > 0
                text: strings.t("remove.keptNotice")
                color: root.muted
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
                width: parent.width
                wrapMode: Text.WordWrap
              }
            }

            // The icon stage. The shards are aimed at this exact item, so when
            // the effect layer is dismissed this image appears in the same
            // place at the same size and the icon never jumps or resizes. The
            // stage stays laid out while the effect runs (the shards draw it),
            // which is also what gives the effect a target to read.
            Column {
              visible: root.view === "done" && root.lastAction === "install"
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width
              spacing: Style.spacing.md

              Item {
                id: doneIconSlot
                width: root.doneIconSize
                height: width
                anchors.horizontalCenter: parent.horizontalCenter
                // Kept in the layout (opacity, not visibility) while the effect
                // runs, so the column never reflows between the mapped target
                // and the page it hands the icon to.
                opacity: root.effectActive ? 0 : 1

                Image {
                  anchors.fill: parent
                  source: root.effectIconSource
                  fillMode: Image.Stretch
                  smooth: true
                  asynchronous: false
                }
              }

              Text {
                textFormat: Text.PlainText
                text: strings.t("install.success").arg(root.lastResult && root.lastResult.name ? root.lastResult.name : root.pendingName)
                color: root.foreground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                // The component text eases in after the icon has settled; the
                // icon itself is already there, so nothing shifts.
                opacity: root.effectActive ? 0 : 1
                Behavior on opacity {
                  NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
                }
              }
            }
          }

          // ---------------------------------------------------------- footer
          Item {
            id: footerRow
            Layout.fillWidth: true
            Layout.preferredHeight: buttons.implicitHeight

            Row {
              id: buttons
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.sm

              Button {
                visible: root.view === "confirm-install"
                text: strings.t("common.cancel")
                onClicked: root.view = "list"
              }

              Button {
                visible: root.view === "confirm-install"
                text: strings.t("install.confirm")
                bordered: true
                onClicked: root.beginInstall()
              }

              Button {
                visible: root.view === "confirm-remove"
                text: strings.t("common.cancel")
                onClicked: root.view = "list"
              }

              Button {
                visible: root.view === "confirm-remove"
                text: strings.t("remove.confirm")
                bordered: true
                onClicked: root.beginRemove(true)
              }

              Button {
                visible: root.view === "done"
                text: strings.t("common.close")
                onClicked: root.dismiss()
              }
            }
          }
        }
      }
    }
  }

  IpcHandler {
    target: "io.github.lucec.appimage-manager"

    function open(): string {
      if (root.opened && root.view === "list") return "ok"
      if (root.shell && typeof root.shell.summon === "function")
        return root.shell.summon(root.pluginId, "{}") ? "ok" : "unknown"
      return "no-shell"
    }

    function close(): string {
      if (root.shell && typeof root.shell.hide === "function")
        return root.shell.hide(root.pluginId) ? "ok" : "unknown"
      return "no-shell"
    }

    function toggle(): string {
      if (root.shell && typeof root.shell.toggle === "function") {
        root.shell.toggle(root.pluginId, "{}")
        return "ok"
      }
      return "no-shell"
    }

    function list(): string {
      root.requestList()
      return "ok"
    }

    function install(path: string): string {
      if (!path) return "usage: install <path>"
      if (root.shell && typeof root.shell.summon === "function")
        return root.shell.summon(root.pluginId, JSON.stringify({ path: path })) ? "ok" : "unknown"
      return "no-shell"
    }

    function remove(slug: string): string {
      if (!slug) return "usage: remove <slug>"
      if (root.shell && typeof root.shell.summon === "function")
        return root.shell.summon(root.pluginId, JSON.stringify({ slug: slug })) ? "ok" : "unknown"
      return "no-shell"
    }

    // Debug-only: run the confirm→install transition without a pointer, so the
    // shard animation can be exercised from a terminal. Harmless in normal use;
    // the install still goes through the same CLI call the button makes.
    function confirm(): string {
      if (root.view !== "confirm-install") return "not-confirming"
      root.beginInstall()
      return "ok"
    }

    // Counterpart for removal. The flag now only says whether to record the
    // residual listing in orphans.json; the data itself is never deleted here.
    function confirmRemove(recordResidual: string): string {
      if (root.view !== "confirm-remove") return "not-confirming"
      root.beginRemove(recordResidual === "true" || recordResidual === "1")
      return "ok"
    }
  }

  function requestList() {
    if (root.shell && typeof root.shell.summon === "function")
      root.shell.summon(root.pluginId, "{}")
  }

  // The icon, cut into shards.
  //
  // The bundle's own icon is sliced into a grid of tiles. Each tile is a real
  // piece of that artwork: a clipped window onto a full-size copy of the icon,
  // offset so the tile shows exactly its own rectangle. On install the tiles
  // start out past the screen edges and fly in to their places, assembling the
  // icon; on removal they fly back out and it comes apart. Because every tile
  // carries its own pixels, what gathers or scatters reads as that app's icon
  // breaking up and reforming, rather than a generic particle cloud.
  //
  // Slicing through a clip plus an offset copy — rather than sourceClipRect —
  // is what makes the assembled icon seamless: every tile draws the same
  // full-resolution image, so the pieces line up exactly.
  component IconShards: Item {
    id: shardsRoot

    property string iconSource: ""
    property bool forward: true
    property color tint: Commons.Color.accent
    property real progress: 0

    // Destination rect of the assembled icon, in this surface's coordinates.
    // The install flow sets it to the done page's icon so the page and the
    // effect hand over at the same pixels; zero means "use the centred stage".
    property real targetX: 0
    property real targetY: 0
    property real targetSide: 0
    readonly property bool hasTarget: targetSide > 0

    signal finished()

    // Grid resolution. More tiles is a finer break-up but a heavier scene
    // graph; 10x10 shatters convincingly and stays smooth.
    readonly property int columns: 10
    readonly property int rows: 10
    readonly property int tileCount: columns * rows

    // The square the icon assembles into. When a target is supplied it is the
    // done page's icon rect; otherwise a centred stage about a quarter of the
    // short edge, modest enough to read as an icon rather than a slab.
    readonly property real side: hasTarget
      ? targetSide
      : Math.max(columns, Math.round(Math.min(width, height) * 0.26 / columns) * columns)
    readonly property real tileW: side / columns
    readonly property real tileH: side / rows
    readonly property real originX: hasTarget ? targetX : Math.round((width - side) / 2)
    readonly property real originY: hasTarget ? targetY : Math.round((height - side) / 2)

    NumberAnimation on progress {
      id: progressAnim
      running: false
      from: 0
      to: 1
      duration: 1150
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
      onFinished: shardsRoot.finished()
    }

    // The caller starts an effect once the surface has been laid out and, for
    // a gather, once the destination rect is known. Resetting the progress
    // first is what lets the same instance play a second effect: after a
    // previous run it sits at 1 and starting the animation from there would
    // finish without animating.
    function play() {
      progressAnim.stop()
      progress = 0
      progressAnim.start()
    }

    Repeater {
      model: shardsRoot.tileCount

      Item {
        id: tile
        required property int index

        readonly property int col: index % shardsRoot.columns
        readonly property int row: Math.floor(index / shardsRoot.columns)

        width: shardsRoot.tileW
        height: shardsRoot.tileH
        clip: true

        // Where this tile sits when the icon is whole.
        readonly property real homeX: shardsRoot.originX + col * shardsRoot.tileW
        readonly property real homeY: shardsRoot.originY + row * shardsRoot.tileH

        // A radial exit direction from the icon's centre, so the break-up looks
        // like broken glass rather than random drift.
        readonly property real cx: homeX + width / 2
        readonly property real cy: homeY + height / 2
        readonly property real dx: cx - shardsRoot.width / 2
        readonly property real dy: cy - shardsRoot.height / 2
        readonly property real dist: Math.max(1, Math.sqrt(dx * dx + dy * dy))
        readonly property real edgeX: cx + (dx / dist) * shardsRoot.width * 0.85
        readonly property real edgeY: cy + (dy / dist) * shardsRoot.height * 0.85

        readonly property real eased: shardsRoot.progress * shardsRoot.progress * (3 - 2 * shardsRoot.progress)
        // away = how far toward the screen edge this tile currently is.
        readonly property real away: shardsRoot.forward ? (1 - eased) : eased

        // A slight lateral drift on the way, so the break-up is not a clean
        // sliding grid. It fades out over the last quarter of the approach so
        // the pieces settle dead-on their grid positions rather than a pixel
        // to the side of them.
        readonly property real wobble: Math.sin((index + 1) * 1.7) * shardsRoot.tileW * 0.6
        readonly property real wobbleFade: Math.max(0, Math.min(1, (away - 0.2) / 0.3))

        x: homeX * (1 - away) + edgeX * away + wobble * wobbleFade
        y: homeY * (1 - away) + edgeY * away

        // Tiles shrink a little as they travel, but only while they are still
        // visibly apart: full size from the moment they are nearly home. A
        // shrinking tile leaves a hairline gap against its neighbour, which
        // reads as a seam on the assembled icon.
        readonly property real travel: Math.max(0, away - 0.25) / 0.75
        scale: 1 - travel * 0.3
        opacity: shardsRoot.forward ? Math.min(1, eased * 1.8) : Math.min(1, (1 - eased) * 1.8)
        transformOrigin: Item.Center

        // The tile's own rectangle of the icon: a full-size copy shifted so the
        // part inside this clipped tile is exactly tile (col,row). The stage is
        // a multiple of the grid, so the size is whole pixels and the pieces
        // line up without a seam or an overlap.
        Image {
          x: -tile.col * shardsRoot.tileW
          y: -tile.row * shardsRoot.tileH
          width: shardsRoot.side
          height: shardsRoot.side
          source: shardsRoot.iconSource
          fillMode: Image.Stretch
          smooth: true
          asynchronous: false
        }
      }
    }
  }
}