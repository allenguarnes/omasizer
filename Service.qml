import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "Presets.js" as Presets

// Gives Hyprland OmaSizer's keyboard shortcut, arrow keys and right-click hook at
// runtime, so nobody edits their config: when the shell starts, after every
// Hyprland config reload (which drops runtime binds), and when those settings
// change. Keys that something else already uses are left to it, and the user is told once.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property var settings: Presets.fromShellConfig("")
  property bool settingsLoaded: false
  // `hyprctl -j binds` as last read, for the conflict check here and in settings.
  property var binds: []
  // The shortcut the user chose but OmaSizer left unbound, and what holds it.
  property string blockedShortcut: ""
  property string blockedBy: ""
  property string notifiedShortcut: ""
  // The same for the arrow keys' modifiers.
  property string blockedMove: ""
  property string blockedMoveBy: ""
  property string notifiedMove: ""
  // The same for the modifiers that grow a window across zones with the arrows.
  property string blockedGrow: ""
  property string blockedGrowBy: ""
  property string notifiedGrow: ""
  property bool registerAgain: false
  // A config reload dropped every bind, so the hook's record of them is cleared on the next load.
  property bool reloaded: false
  // The windows waiting minimized in the dock, by address without its 0x: one leaving for a
  // numbered workspace has been brought back, and settles into that workspace's layout.
  property var minimized: ({})
  // Marks the binds this instance makes, so its teardown never removes a newer instance's.
  readonly property string owner: String(Date.now()) + String(Math.floor(Math.random() * 1e6))
  readonly property string hookPath: root.pluginDir + "hypr/omasizer.lua"

  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "")
  readonly property string shellConfigPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/shell.json"

  function conflictFor(shortcut) {
    return Presets.bindConflict(root.binds, shortcut)
  }

  function moveConflictFor(modifiers) {
    return Presets.moveConflict(root.binds, modifiers)
  }

  // What already uses an arrow with the grow modifiers, or null. The move keys count:
  // with the same modifiers, moving keeps them.
  function growConflictFor(growKeys, moveKeys) {
    if (growKeys && growKeys === moveKeys) return Presets.MOVE_DESCRIPTION
    return Presets.moveConflict(root.binds, growKeys)
  }

  function refreshBinds() {
    if (!bindsReader.running) bindsReader.running = true
  }

  // Read the binds, then hand Hyprland the hook with the shortcut to use. Calls that
  // arrive while one is running are folded into one more run afterwards.
  function register() {
    if (!root.settingsLoaded) return
    if (bindsReader.running || hookLoader.running) {
      root.registerAgain = true
      return
    }
    root.registerAgain = false
    bindsReader.registering = true
    bindsReader.running = true
  }

  function loadHook() {
    var wanted = root.settings.shortcut
    var holder = wanted ? root.conflictFor(wanted)
      || Presets.ownConflict(wanted, root.settings.moveKeys, root.settings.growKeys) : null
    root.blockedShortcut = holder ? wanted : ""
    root.blockedBy = holder || ""

    if (holder && root.notifiedShortcut !== wanted) {
      root.notifiedShortcut = wanted
      Quickshell.execDetached(["omarchy-notification-send", "-g", "\u{F030C}",
        "OmaSizer shortcut not set",
        wanted + " is already used by “" + holder + "”. Choose another in OmaSizer's settings."])
    }

    var wantedMove = root.settings.moveKeys
    var moveHolder = wantedMove ? root.moveConflictFor(wantedMove) : null
    root.blockedMove = moveHolder ? wantedMove : ""
    root.blockedMoveBy = moveHolder || ""

    if (moveHolder && root.notifiedMove !== wantedMove) {
      root.notifiedMove = wantedMove
      Quickshell.execDetached(["omarchy-notification-send", "-g", "\u{F030C}",
        "OmaSizer arrow keys not set",
        wantedMove + " + arrows are already used by “" + moveHolder + "”. Choose other keys in OmaSizer's settings."])
    }

    var wantedGrow = root.settings.growKeys
    var growHolder = wantedGrow ? root.growConflictFor(wantedGrow, wantedMove) : null
    root.blockedGrow = growHolder ? wantedGrow : ""
    root.blockedGrowBy = growHolder || ""

    if (growHolder && root.notifiedGrow !== wantedGrow) {
      root.notifiedGrow = wantedGrow
      Quickshell.execDetached(["omarchy-notification-send", "-g", "\u{F030C}",
        "OmaSizer grow keys not set",
        wantedGrow + " + arrows are already used by “" + growHolder + "”. Choose other keys in OmaSizer's settings."])
    }

    // These values go into Lua source, so each must be exactly the safe form checked here.
    var hook = root.hookPath
    var shortcut = holder ? "" : wanted
    var move = moveHolder ? "" : wantedMove
    var grow = growHolder ? "" : wantedGrow
    // Page Up and Page Down go with the move modifiers, unless something else has them.
    var cycle = move && !Presets.cycleConflict(root.binds, move) ? move : ""
    if (!/^[A-Za-z0-9_\/.\-]+$/.test(hook) || (shortcut !== "" && Presets.normalizeShortcut(shortcut) !== shortcut)
        || (move !== "" && Presets.normalizeModifiers(move) !== move)
        || (grow !== "" && Presets.normalizeModifiers(grow) !== grow)
        || (cycle !== "" && Presets.normalizeModifiers(cycle) !== cycle)) {
      console.warn("omasizer: refusing to load the Hyprland hook from", hook)
      return
    }
    var clicks = "{ titlebar = " + (root.settings.titlebarClick !== false) + ", border = " + (root.settings.borderClick !== false) + " }"
    var reset = root.reloaded ? "omasizer_state = nil omasizer_mouse = nil " : ""
    root.reloaded = false
    hookLoader.command = ["timeout", "-k", "1", "2", "hyprctl", "eval", reset + "omasizer_unload = nil omasizer_owner = \"" + root.owner + "\" omasizer_shortcut = \"" + shortcut
      + "\" omasizer_clicks = " + clicks + " omasizer_move = \"" + move + "\" omasizer_grow = \"" + grow
      + "\" omasizer_cycle = \"" + cycle + "\" dofile(\"" + hook + "\")"]
    hookLoader.running = true
  }

  FileView {
    path: root.shellConfigPath
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var next = Presets.fromShellConfig(text())
      var changed = !root.settingsLoaded || next.shortcut !== root.settings.shortcut || next.moveKeys !== root.settings.moveKeys
        || next.growKeys !== root.settings.growKeys
        || next.titlebarClick !== root.settings.titlebarClick || next.borderClick !== root.settings.borderClick
      root.settings = next
      root.settingsLoaded = true
      if (changed) root.register()
    }
    onLoadFailed: {
      root.settingsLoaded = true
      root.register()
    }
  }

  Process {
    id: bindsReader
    property bool registering: false
    command: ["timeout", "-k", "1", "2", "hyprctl", "-j", "binds"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var list = JSON.parse(text)
          if (Array.isArray(list)) root.binds = list
        } catch (e) {}
      }
    }
    onExited: function(exitCode) {
      if (registering) {
        registering = false
        // A failed or timed-out read leaves the conflict check without a list; a queued register retries it.
        if (exitCode === 0) root.loadHook()
      }
      // A register that arrived meanwhile runs now, unless a hook load just started; its exit runs it.
      if (root.registerAgain && !hookLoader.running) root.register()
    }
  }

  Process {
    id: hookLoader
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (text.trim() !== "ok") console.warn("omasizer: hyprctl eval said:", text.trim())
    }
    onExited: if (root.registerAgain) root.register()
  }

  // Windows minimized before the shell started are known from the start.
  Process {
    running: true
    command: ["timeout", "-k", "1", "2", "hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var list = JSON.parse(text)
          for (var i = 0; Array.isArray(list) && i < list.length; i++) {
            var window = list[i] || {}
            var address = String(window.address || "").replace(/^0x/, "")
            if (window.workspace && window.workspace.name === "special:minimized" && /^[0-9a-f]+$/.test(address))
              root.minimized[address] = true
          }
        } catch (e) {}
      }
    }
  }

  // Commands the menu hands over, run one after another here: the menu is unloaded when it
  // closes, and choosing which windows go where places them one at a time, the last
  // often after the menu has gone. A command given a tag answers with its output.
  property var queue: []
  // Minimized windows those commands bring back, by address without its 0x.
  property var placing: ({})
  signal answered(string tag, string output)

  function run(command, tag) {
    root.queue = root.queue.concat([{ command: command, tag: tag || "" }])
    root.runNext()
  }

  function runNext() {
    if (runner.running || runner.pending || !root.queue.length) return
    var next = root.queue[0]
    root.queue = root.queue.slice(1)
    // A minimized window chosen for a zone comes back from the dock in its own zone: it must
    // not settle into another one, as a window the dock brings back would.
    var last = String(next.command[next.command.length - 1] || "").replace(/^0x/, "")
    if (next.command.indexOf("--alone") >= 0 && root.minimized[last]) root.placing[last] = true
    runner.tag = next.tag
    runner.ends = 0
    runner.pending = true
    runner.command = next.command
    runner.running = true
  }

  Process {
    id: runner
    property string tag: ""
    // A run is over once it has exited and its output has ended, in either order.
    property int ends: 0
    property bool pending: false
    stdout: StdioCollector {
      id: runnerOutput
      waitForEnd: true
      onStreamFinished: runner.ended()
    }
    onExited: runner.ended()
    function ended() {
      if (++runner.ends < 2) return
      runner.pending = false
      if (runner.tag) root.answered(runner.tag, runnerOutput.text)
      Qt.callLater(root.runNext)
    }
  }

  // Turning OmaSizer off, or the shell going away, takes its keys and right-click hook
  // with it; Hyprland would otherwise keep them until its config reloads.
  // It calls the hook already loaded, so it works even when the plugin's files are already gone.
  Component.onDestruction: {
    Quickshell.execDetached(["timeout", "-k", "1", "2", "hyprctl", "eval",
      "if omasizer_unregister then omasizer_unregister(\"" + root.owner + "\") end"])
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && String(event.name) === "configreloaded") {
        root.reloaded = true
        root.register()
      }
      // A closed window's address can come back on a new window, so what OmaSizer
      // noted for it goes now. The event gives the address in hex, without its 0x.
      if (event && String(event.name) === "closewindow") {
        var address = String(event.data || "")
        if (/^(0x)?[0-9a-f]+$/.test(address))
          Quickshell.execDetached([root.pluginDir + "bin/omasizer", "--forget", address])
        delete root.minimized[address.replace(/^0x/, "")]
      }
      // A window that has just opened fills a free zone of its workspace's layout, once Omarchy's
      // floating mode has floated and tagged it. openwindow gives the address without its 0x first.
      if (event && String(event.name) === "openwindow" && root.settings.reflow) {
        var opened = String(event.data || "").split(",")[0].replace(/^0x/, "")
        if (/^[0-9a-f]+$/.test(opened))
          Quickshell.execDetached(["sh", "-c", "sleep 0.15; exec \"$0\" --fill \"$1\"", root.pluginDir + "bin/omasizer", opened])
      }
      // movewindowv2 gives the address without its 0x, the workspace id and its name.
      // A window back from the dock settles into its workspace's layout once Omarchy's
      // floating mode and the dock have finished with it: they float, focus and raise it.
      if (event && String(event.name) === "movewindowv2") {
        var parts = String(event.data || "").split(",")
        var moved = String(parts[0] || "").replace(/^0x/, "")
        if (!/^[0-9a-f]+$/.test(moved)) return
        if (parts.slice(2).join(",") === "special:minimized") {
          root.minimized[moved] = true
        } else if (root.minimized[moved]) {
          delete root.minimized[moved]
          if (root.placing[moved]) delete root.placing[moved]
          else if (Number(parts[1]) >= 1 && root.settings.reflow)
            Quickshell.execDetached(["sh", "-c", "sleep 0.3; exec \"$0\" --settle \"$1\"", root.pluginDir + "bin/omasizer", moved])
        }
      }
    }
  }
}
