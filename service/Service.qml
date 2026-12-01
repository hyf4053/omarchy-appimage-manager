import QtQuick
import Quickshell
import Quickshell.Io

// AppImage Manager service.
//
// The panel owns the UI and does the work on demand; the service exists so the
// plugin can settle itself once per shell: it makes the CLI reachable on PATH
// and registers the desktop integration that turns a double-click into a
// summon instead of running the bundle, and adds the "Remove > AppImage" row
// to the Omarchy menu. It deliberately ships nothing background-polling: the
// plugin security guide asks for periodic work to be disclosed, and none is
// needed here.
QtObject {
  id: service

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  // The shell injects `manifest` after loading and keeps it current on rescan.
  // Fall back to the documented install path when it has not arrived yet, so a
  // shell that mounts the service before the scan finishes still wires the CLI.
  readonly property string pluginId: (service.manifest && service.manifest.id)
    ? String(service.manifest.id) : "io.github.lucec.appimage-manager"
  readonly property string pluginDir: {
    if (service.manifest && service.manifest.__sourceDir)
      return String(service.manifest.__sourceDir)
    return Quickshell.env("HOME") + "/.config/omarchy/plugins/" + service.pluginId
  }
  readonly property string home: Quickshell.env("HOME")
  readonly property string localBin: service.home + "/.local/bin"

  // Re-run the wiring whenever the manifest arrives or the plugin is re-pointed,
  // since Component.onCompleted may fire before `manifest` is assigned.
  onManifestChanged: if (service.manifest) service.linkProcess.running = true

  // Symlink the CLI onto PATH so `appimage-manager` works from a terminal and
  // from the desktop handler, and so the link follows the plugin as it moves.
  property Process linkProcess: Process {
    command: ["bash", "-c",
      "mkdir -p \"$1\" && ln -sfn \"$2\" \"$1/appimage-manager\" && " +
      "ln -sfn \"$3\" \"$1/omarchy-appimage-install\"",
      "appimage-link", service.localBin,
      service.pluginDir + "/lib/appimage-manager",
      service.pluginDir + "/scripts/omarchy-appimage-install"]
    onExited: service.mimeProcess.running = true
  }

  // Registering the handler is a user-level mimeapps.list write, which is safe
  // to repeat; doing it here means a fresh install of the plugin just works.
  property Process mimeProcess: Process {
    command: ["bash", service.pluginDir + "/scripts/appimage-mime", "register"]
    onExited: function(code) {
      if (code !== 0) console.warn("appimage-manager: could not register the MIME handler")
    }
  }

  Component.onCompleted: {
    if (service.pluginDir === "") return
    service.linkProcess.running = true
  }
}
