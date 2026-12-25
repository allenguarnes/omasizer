import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "Presets.js" as Presets

// Gives Hyprland OmaSizer's keyboard shortcut, arrow keys and right-click hook at
// runtime, so nobody edits their config: when the shell starts, after every
// Hyprland config reload (which drops runtime binds), and when those settings
// change. Keys that something else already uses are left to it, and the user is told once.
// With the snap bar on, it also hears from the hook where a dragged window is, and shows the bar.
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

  // The snap bar: the address of a window being dragged, as hypr/omasizer.lua tells, or "". Near
  // the top of a screen, where the pointer holds it, in global layout coordinates, the monitor
  // under it, and when it was told; or null. A window let go near the top of a screen goes to
  // that screen's bar, to put in a zone.
  property string dragging: ""
  property var drag: null
  signal dropped(string address, real x, real y, string monitor)
  // The gaps a zone's window keeps, for the bar's outline: the saved ones, or Hyprland's
  // gaps_out and gaps_in, as bin/omasizer uses them.
  property string hyprOuterGap: "0"
  property string hyprInnerGap: "0"
  readonly property string outerGap: root.settings.outerGap !== null ? String(root.settings.outerGap) : root.hyprOuterGap
  readonly property string innerHalfGap: root.settings.innerGap !== null ? String(root.settings.innerGap / 2) : root.hyprInnerGap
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

  // The settings tab last open, to open again next time, while the shell runs.
  property int settingsTab: 0

  // Where the window being dragged was before: { address, box: [x, y, width, height, workspace] }. It stands
  // until the hook says the drag is over, which can be a moment after Hyprland's own event.
  property var dragFrom: null

  // Nothing is dragged any more, as far as is known: the hook that would say so has gone, or the window.
  function forgetDrag() {
    letGoLate.stop()
    root.drag = null
    root.dragFrom = null
    root.dragging = ""
  }

  // Hyprland focused the dragged window again: it was let go. The hook hears of that too, and tells
  // where the pointer was, a moment later; only if it doesn't, the window is dropped where the
  // pointer was last.
  Timer {
    id: letGoLate
    property string address: ""
    interval: 150
    onTriggered: {
      root.letGo(address)
      if (root.dragging === address) root.dragging = ""
    }
  }

  function letGo(address) {
    var drag = root.drag
    if (!drag || drag.address !== address) return
    root.dropped(drag.address, drag.x, drag.y, drag.monitor)
    root.drag = null
    root.dragging = ""
  }

  // Puts a window in a zone of the layout at `layoutIndex`, on the screen whose bar it was picked
  // from; without an address, the focused one. `dragged` says it was dropped there.
  // With "Choose which windows go where" on, bin/omasizer may offer to choose which windows go in
  // the layout's other zones: then the menu opens to ask, the window already in its zone.
  property var asking: null

  function place(layoutIndex, zone, address, monitor, dragged) {
    var layout = root.settings.layouts[layoutIndex]
    if (!layout || !(zone >= 0 && zone < layout.zones.length) || (address && !/^0x[0-9a-f]+$/.test(address))) return
    var ask = root.settings.assist && layout.zones.length > 1
    var command = [root.pluginDir + "bin/omasizer"]
    if (ask) {
      command.push("--assist", root.settings.assistCrowded ? "crowded" : "always")
      if (root.settings.assistMinimized) command.push("--minimized")
    }
    // A window dropped from the bar leaves the place it was dragged from, not the one it was let go at.
    var from = dragged && root.dragFrom && root.dragFrom.address === address ? root.dragFrom.box : null
    if (/^[A-Za-z0-9_.:-]+$/.test(monitor || "")) command.splice(1, 0, "--monitor", monitor)
    if (from) command.splice(1, 0, "--from", from.join(","))
    command = command.concat(["--layout", JSON.stringify(layout.zones), "--span", String(zone), String(zone)])
    if (address) command.push(address)
    if (!ask) {
      Quickshell.execDetached(command)
      return
    }
    var tag = "snap-" + Date.now() + "-" + Math.floor(Math.random() * 1e6)
    root.asking = { tag: tag, zones: layout.zones, first: zone, last: zone }
    root.run(command, tag)
  }

  // The menu opened meanwhile: the answer still to come is for a choice the user has left.
  function forgetAsking() {
    root.asking = null
  }

  onAnswered: function(tag, output) {
    var asking = root.asking
    if (!asking || tag !== asking.tag) return
    root.asking = null
    var plan = null
    try { plan = JSON.parse(String(output || "").trim() || "null") } catch (e) { plan = null }
    if (!plan || typeof plan !== "object" || !root.shell || typeof root.shell.summon !== "function") return
    root.shell.summon((root.manifest && root.manifest.id) || "omasizer", JSON.stringify({ choose: {
      plan: plan, zones: asking.zones, first: asking.first, last: asking.last } }))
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
    var reset = root.reloaded ? "omasizer_state = nil omasizer_mouse = nil if omasizer_drag then "
      + "pcall(function() omasizer_drag.idle:set_enabled(false) end) pcall(function() omasizer_drag.fast:set_enabled(false) end) "
      + "pcall(function() omasizer_drag.focus:remove() end) end "
      + "omasizer_drag = nil " : ""
    root.reloaded = false
    hookLoader.command = ["timeout", "-k", "1", "2", "hyprctl", "eval", reset + "omasizer_unload = nil omasizer_owner = \"" + root.owner + "\" omasizer_shortcut = \"" + shortcut
      + "\" omasizer_clicks = " + clicks + " omasizer_move = \"" + move + "\" omasizer_grow = \"" + grow
      + "\" omasizer_cycle = \"" + cycle + "\" omasizer_snap = " + (root.settings.snapBar === true) + " dofile(\"" + hook + "\")"]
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
        || next.snapBar !== root.settings.snapBar
      root.settings = next
      root.settingsLoaded = true
      if (changed) root.register()
      if (!next.snapBar) root.forgetDrag()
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
    id: gapsReader
    running: true
    command: ["sh", "-c", "for gap in gaps_out gaps_in; do timeout -k 1 2 hyprctl -j getoption general:$gap; done"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var found = String(text).match(/"(?:css|int)"\s*:\s*("[^"]*"|-?[0-9.]+)/g) || []
        var values = found.map(function(pair) { return pair.replace(/^"(?:css|int)"\s*:\s*"?|"$/g, "") })
        if (values.length === 2) {
          root.hyprOuterGap = values[0]
          root.hyprInnerGap = values[1]
        }
      }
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
    runner.placing = next.command.indexOf("--alone") >= 0 && root.minimized[last] ? last : ""
    if (runner.placing) root.placing[last] = true
    runner.tag = next.tag
    runner.ends = 0
    runner.pending = true
    runner.command = next.command
    runner.running = true
  }

  Process {
    id: runner
    property string tag: ""
    // The minimized window it brings back, if any.
    property string placing: ""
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
      // Still in the dock, it never came back: it settles as usual when the dock restores it.
      if (runner.placing) delete root.placing[runner.placing]
      if (runner.tag) root.answered(runner.tag, runnerOutput.text)
      Qt.callLater(root.runNext)
    }
  }

  // Turning OmaSizer off, or the shell going away, takes its keys, right-click hook and drag
  // watch with it; Hyprland would otherwise keep them until its config reloads.
  // It calls the hook already loaded, so it works even when the plugin's files are already gone.
  Component.onDestruction: {
    Quickshell.execDetached(["timeout", "-k", "1", "2", "hyprctl", "eval",
      "if omasizer_unregister then omasizer_unregister(\"" + root.owner + "\") end"])
  }

  // A snap bar on every screen, while the setting is on.
  Variants {
    model: root.settings.snapBar ? Quickshell.screens : []

    SnapBar {
      service: root
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && String(event.name) === "configreloaded") {
        root.reloaded = true
        root.forgetDrag()
        root.register()
        if (!gapsReader.running) gapsReader.running = true
      }
      // The hook's word on a dragged window: "omasizer_drag:away|end:<address>",
      // "omasizer_drag:at|drop:<address>,<x>,<y>,<monitor>", or, with the place the window
      // leaves, "omasizer_drag:start:<address>,<x>,<y>,<width>,<height>,<workspace>".
      if (event && String(event.name) === "custom") {
        var began = /^omasizer_drag:start:(0x[0-9a-f]+),(-?[0-9]+),(-?[0-9]+),([0-9]+),([0-9]+),(-?[0-9]+)$/.exec(String(event.data || ""))
        if (began && root.settings.snapBar) {
          letGoLate.stop()
          root.dragFrom = { address: began[1], box: [Number(began[2]), Number(began[3]), Number(began[4]), Number(began[5]), Number(began[6])] }
          root.dragging = began[1]
        }
        var said = /^omasizer_drag:(at|away|drop|end):(0x[0-9a-f]+)(?:,(-?[0-9]+),(-?[0-9]+),([^,]*))?$/.exec(String(event.data || ""))
        var placed = said && (said[1] === "at" || said[1] === "drop")
        if (said && root.settings.snapBar && placed === (said[3] !== undefined)) {
          var told = placed ? { address: said[2], x: Number(said[3]), y: Number(said[4]), monitor: said[5] } : null
          if (said[1] === "at") {
            root.dragging = said[2]
            root.drag = told
          } else if (said[1] === "away") {
            if (root.drag && root.drag.address === said[2]) root.drag = null
          } else {
            letGoLate.stop()
            if (said[1] === "drop") root.dropped(told.address, told.x, told.y, told.monitor)
            root.drag = null
            root.dragFrom = null
            if (root.dragging === said[2]) root.dragging = ""
          }
        }
      }
      // Hyprland focuses the window it lets go of at the end of a drag, focused or not, and nothing
      // else focuses a window while it is dragged: the dragged window was let go just now.
      if (event && String(event.name) === "activewindowv2" && root.dragging) {
        var focused = "0x" + String(event.data || "").replace(/^0x/, "")
        if (focused === root.dragging) {
          letGoLate.address = focused
          letGoLate.restart()
        }
      }
      // A closed window's address can come back on a new window, so what OmaSizer
      // noted for it goes now. The event gives the address in hex, without its 0x.
      if (event && String(event.name) === "closewindow") {
        var address = String(event.data || "")
        if (/^(0x)?[0-9a-f]+$/.test(address))
          Quickshell.execDetached([root.pluginDir + "bin/omasizer", "--forget", address])
        delete root.minimized[address.replace(/^0x/, "")]
        if (root.dragging === "0x" + address.replace(/^0x/, "")) root.forgetDrag()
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
