import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Presets.js" as Presets
import "Icons.js" as Icons

// The preset menu. Opened by the keybind it is centered and acts on the focused
// window; opened by a right-click (hypr/omasizer.lua) it sits at the cursor and
// acts on the window clicked, with a payload of { address, zone, x, y, width, height }.
// The arrow keys summon it with { move: direction }: it moves the focused window
// to the next zone of its layout and shows nothing. With Shift they send
// { grow: direction }, which grows the window across zones the same way.
// With "choose which windows go where" on, a layout picked here can turn the overlay into
// a chooser: each of the layout's other zones in turn shows the windows that could go there.
Item {
  id: root

  property var shell: null
  property var manifest: null
  // OmaSizer's service, handed over by the shell; it registers the keyboard shortcut.
  property var service: null

  property bool opened: false
  property string view: "menu"
  property var settings: Presets.fromShellConfig("")
  property int selectedIndex: 0
  // Where a span across zones starts, as a selection index; -1 for no span.
  property int spanAnchor: -1

  // The right-clicked window, and the cursor in global layout coordinates.
  property string address: ""
  property bool atCursor: false
  property real cursorX: 0
  property real cursorY: 0
  property int windowWidth: 0
  property int windowHeight: 0
  // The window Restore acts on, and where it was before OmaSizer moved it, or null.
  property string restoreAddress: ""
  // The window focused when the menu opened, or "": the one placed when none was right-clicked.
  property string focusedAddress: ""
  property var restorePlace: null
  // How many windows on that window's workspace OmaSizer moved and noted, for Restore workspace.
  property int restoreCount: 0

  // Choosing which windows go where, as bin/omasizer offered it: { monitor, window, free,
  // zones, windows }, null until it answers. The layout and span the window was placed in,
  // the zone being filled (an index into free, the zones to fill), the windows still to choose from, and
  // the one selected. The tag tells this choice's answer from an older one's.
  property var assist: null
  property var assistLayout: []
  property var assistSpan: [0, 0]
  property int assistStep: 0
  property var assistWindows: []
  property var assistChosen: []
  property int assistPick: 0
  property string assistTag: ""
  // An offer the snap bar handed over, waiting for the overlay to be on a screen.
  property string pendingOffer: ""

  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "")
  readonly property string placesPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/nonexistent") + "/omasizer-restore.json"
  readonly property string shellConfigPath: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/shell.json"
  // Every zone of every layout, flattened in reading order: each is one stop for the selection.
  readonly property var zoneItems: {
    var items = []
    var layouts = root.settings.layouts
    for (var l = 0; l < layouts.length; l++)
      for (var z = 0; z < layouts[l].zones.length; z++)
        items.push({ layout: l, zone: z, rect: layouts[l].zones[z] })
    return items
  }
  // The selection runs through the zones, then the presets, then Restore and Restore workspace
  // when there is something to restore and the settings offer them, then Settings….
  readonly property int zoneStart: 0
  readonly property int presetStart: root.zoneItems.length
  readonly property bool restoreShown: root.restorePlace !== null && root.settings.restore !== "workspace"
  // With both offered, the workspace row shows only when it would put back more than this window.
  readonly property bool restoreWorkspaceShown: root.settings.restore === "workspace" ? root.restoreCount > 0
    : root.settings.restore === "both" && root.restoreCount > (root.restorePlace ? 1 : 0)
  readonly property int restoreIndex: root.restoreShown ? root.presetStart + root.settings.presets.length : -1
  readonly property int restoreWorkspaceIndex: root.restoreWorkspaceShown
    ? root.presetStart + root.settings.presets.length + (root.restoreShown ? 1 : 0) : -1
  readonly property int settingsIndex: root.presetStart + root.settings.presets.length
    + (root.restoreShown ? 1 : 0) + (root.restoreWorkspaceShown ? 1 : 0)
  readonly property int rowCount: root.settingsIndex + 1
  readonly property var selectedZone: root.selectedIndex < root.presetStart ? root.zoneItems[root.selectedIndex - root.zoneStart] : null
  // The span the selection makes with the anchor: both ends in one layout, or null.
  readonly property var selectedSpan: {
    var anchor = root.spanAnchor >= 0 ? root.zoneItems[root.spanAnchor - root.zoneStart] : null
    var zone = root.selectedZone
    return anchor && zone && anchor.layout === zone.layout && anchor.zone !== zone.zone
      ? { layout: zone.layout, first: anchor.zone, last: zone.zone } : null
  }
  readonly property int rowHeight: Style.font.title + Style.spacing.controlPaddingY * 2
  readonly property int contentMargin: Style.spacing.panelPadding
  readonly property int layoutColumns: Presets.menuColumns(root.settings.layouts.length)
  // A fifth column of layouts widens the menu by one thumbnail, so thumbnails keep their size.
  readonly property real menuWidth: Style.space(400) + (root.layoutColumns - 4)
    * ((Style.space(400) - root.contentMargin * 2 - Style.spacing.lg * 3) / 4 + Style.spacing.lg)
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") || ({}) } catch (e) { payload = ({}) }

    // Page Up and Page Down send { cycle: "prev" | "next" }: the focused window's zone shows its next window.
    if (["next", "prev"].indexOf(payload.cycle) >= 0) {
      if (root.opened) return
      root.dismiss()
      Quickshell.execDetached([root.pluginDir + "bin/omasizer", "--cycle", payload.cycle])
      return
    }

    var arrow = ["left", "right", "up", "down"].indexOf(payload.move) >= 0 ? "move"
      : ["left", "right", "up", "down"].indexOf(payload.grow) >= 0 ? "grow" : ""
    if (arrow) {
      // Pressed while the menu or settings are open (say, to record new keys), it changes nothing.
      if (root.opened) return
      // Read now: the overlay may have loaded for this keypress, before the file's own load arrived.
      var current = Presets.fromShellConfig(settingsFile.text())
      var spec = { layouts: current.layouts.map(function(l) { return l.zones }),
        starred: Math.max(0, Presets.starredIndex(current.layouts)) }
      root.dismiss()
      // Detached, so it outlives the overlay; bin/omasizer runs one at a time and caps each run at 5 s.
      if (spec.layouts.length) Quickshell.execDetached([root.pluginDir + "bin/omasizer", "--" + arrow, payload[arrow], JSON.stringify(spec)])
      return
    }

    // The snap bar sends { choose: { plan, zones, first, last } } once bin/omasizer has put a window
    // in zones first to last of a layout and offers to choose which windows go in its other zones.
    if (payload.choose && typeof payload.choose === "object") {
      var choose = payload.choose
      var valid = Array.isArray(choose.zones) && choose.zones.length > 1 && choose.zones.length <= 16
        && choose.zones.every(function(z) { return Array.isArray(z) && z.length === 4 && z.every(function(n) { return typeof n === "number" && isFinite(n) && n >= 0 && n <= 1 }) })
        && Number.isInteger(choose.first) && Number.isInteger(choose.last)
        && choose.first >= 0 && choose.first < choose.zones.length && choose.last >= 0 && choose.last < choose.zones.length
        && root.validAssist(choose.plan)
      // Settings left open keep their edits.
      if (!valid || !root.service || typeof root.service.run !== "function" || (root.opened && root.view === "settings")) {
        if (!root.opened) root.dismiss()
        return
      }
      root.address = ""
      root.atCursor = false
      root.cursorX = 0
      root.cursorY = 0
      root.windowWidth = 0
      root.windowHeight = 0
      root.restoreAddress = ""
      root.restorePlace = null
      root.restoreCount = 0
      root.selectedIndex = 0
      root.spanAnchor = -1
      hoverGate.reset()
      root.assistLayout = choose.zones
      root.assistSpan = [choose.first, choose.last]
      root.assistTag = ""
      root.assist = null
      root.view = "assist"
      root.opened = true
      // The offer names its screen, so it waits for the overlay to be on one.
      root.pendingOffer = JSON.stringify(choose.plan)
      offerTimeout.restart()
      root.offerWhenReady()
      return
    }

    // hypr/omasizer.lua sends every titlebar and border right-click; the settings decide which open the menu.
    if ((payload.zone === "titlebar" && !root.settings.titlebarClick)
        || (payload.zone === "border" && !root.settings.borderClick)) {
      root.dismiss()
      return
    }

    // Hyprland addresses are hex; anything else is not passed on to the resize command.
    root.address = /^0x[0-9a-f]+$/.test(String(payload.address || "")) ? payload.address : ""
    root.atCursor = root.address !== "" && typeof payload.x === "number" && typeof payload.y === "number"
      && isFinite(payload.x) && isFinite(payload.y)
    root.cursorX = root.atCursor ? payload.x : 0
    root.cursorY = root.atCursor ? payload.y : 0
    root.windowWidth = Presets.validSize(payload.width) ? payload.width : 0
    root.windowHeight = Presets.validSize(payload.height) ? payload.height : 0

    // Restore acts on the right-clicked window, or else on the focused one.
    var active = Hyprland.activeToplevel ? String(Hyprland.activeToplevel.address || "") : ""
    if (active && active.indexOf("0x") !== 0) active = "0x" + active
    root.restoreAddress = root.address || (/^0x[0-9a-f]+$/.test(active) ? active : "")
    root.focusedAddress = Presets.focusedAddress(Hyprland.activeToplevel, Hyprland.focusedWorkspace)
    root.restorePlace = null
    root.restoreCount = 0
    if (root.restoreAddress) {
      placesFile.reload()
      try {
        var notes = JSON.parse(placesFile.text() || "{}") || {}
        root.restoreCount = root.countRestorable(notes, root.restoreAddress)
        var place = notes[root.restoreAddress]
        // The same checks bin/omasizer makes, so Restore never shows for a note it would refuse.
        if (place && Array.isArray(place.box) && place.box.length === 4
            && place.box.every(function(n) { return typeof n === "number" })
            && typeof place.floating === "boolean" && [0, 1, 2, 3].indexOf(place.fullscreen) >= 0
            && typeof place.stableId === "string") root.restorePlace = place
      } catch (e) {}
    }

    root.view = "menu"
    root.pendingOffer = ""
    offerTimeout.stop()
    if (root.service && typeof root.service.forgetAsking === "function") root.service.forgetAsking()
    root.assist = null
    root.assistTag = ""
    root.selectedIndex = 0
    root.spanAnchor = -1
    hoverGate.reset()
    root.opened = true
    if (payload.view === "settings") root.openSettings()
    else Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    root.pendingOffer = ""
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "omasizer")
  }

  function activate(index) {
    if (index === root.settingsIndex) {
      root.openSettings()
      return
    }
    var command = [root.pluginDir + "bin/omasizer"]
    var item = index < root.presetStart ? root.zoneItems[index - root.zoneStart] : null
    var preset = item ? null : root.settings.presets[index - root.presetStart]
    var span = root.selectedSpan
    // The layout goes along, so the window's arrow keys keep to it. A span runs from the anchor
    // to this zone; a zone alone spans just itself.
    if (index === root.restoreIndex) {
      command = command.concat(["--restore", root.restoreAddress])
    } else if (index === root.restoreWorkspaceIndex) {
      command = command.concat(["--restore-workspace", root.restoreAddress])
    } else if (item) {
      var first = span && index === root.selectedIndex && span.layout === item.layout ? span.first : item.zone
      var zones = root.settings.layouts[item.layout].zones
      command = command.concat(["--layout", JSON.stringify(zones), "--span", String(first), String(item.zone)])
      // Choosing which windows go where: the service runs it, and answers with the choice, if any.
      if (root.settings.assist && zones.length > 1 && root.service && typeof root.service.run === "function") {
        root.beginAssist(zones, first, item.zone, root.settings.assistCrowded ? "crowded" : "always", root.settings.assistMinimized)
        return
      }
    } else if (preset) command = command.concat([String(preset.width), String(preset.height)])
    else return
    if (root.address && index !== root.restoreIndex && index !== root.restoreWorkspaceIndex) command.push(root.address)
    root.dismiss()
    // Detached, so it outlives the overlay; bin/omasizer runs one at a time and caps each run at 5 s.
    Quickshell.execDetached(command)
  }

  // Places the window (root.address, or the focused one) in zones first to last of a layout, and
  // asks bin/omasizer which windows could go in the layout's other zones: "always" or "crowded".
  function beginAssist(zones, first, last, mode, minimized) {
    var command = [root.pluginDir + "bin/omasizer", "--assist", mode]
    if (minimized) command.push("--minimized")
    command = command.concat(["--layout", JSON.stringify(zones), "--span", String(first), String(last)])
    if (root.address || root.focusedAddress) command.push(root.address || root.focusedAddress)
    root.assistLayout = zones
    root.assistSpan = [first, last]
    root.assistTag = "assist-" + Date.now() + "-" + Math.floor(Math.random() * 1e6)
    root.assist = null
    root.view = "assist"
    Qt.callLater(function() { assistKeys.forceActiveFocus() })
    root.service.run(command, root.assistTag)
  }

  // The choice bin/omasizer offered, checked as strictly as it was made: boxes of four numbers,
  // the zones to fill among them, and windows by Hyprland address.
  function validAssist(plan) {
    var address = /^0x[0-9a-f]+$/
    var stable = /^[0-9a-f]+$/
    return !!plan && typeof plan === "object" && address.test(String(plan.window))
      && stable.test(String(plan.stableId)) && Number.isInteger(plan.workspace)
      && Array.isArray(plan.zones) && plan.zones.every(function(box) {
        return Array.isArray(box) && box.length === 4 && box.every(function(n) { return typeof n === "number" && isFinite(n) }) && box[2] > 0 && box[3] > 0
      })
      && Array.isArray(plan.free) && plan.free.length > 0 && plan.free.every(function(i) { return Number.isInteger(i) && i >= 0 && i < plan.zones.length })
      && Array.isArray(plan.windows) && plan.windows.length > 0 && plan.windows.every(function(w) {
        return !!w && address.test(String(w.address)) && stable.test(String(w.stableId)) && (w.zone === null || w.zone === undefined || (Number.isInteger(w.zone) && w.zone >= 0 && w.zone < plan.zones.length))
      })
  }

  function offerWhenReady() {
    if (!root.pendingOffer || !panel.targetMonitor) return
    var offer = root.pendingOffer
    // An overlay that has just opened counts as on the first screen until Hyprland puts it on the
    // focused one: on another screen than the offer's, it waits for that.
    var wanted = JSON.parse(offer).monitor
    if (wanted && panel.targetMonitor.name !== wanted) return
    root.pendingOffer = ""
    offerTimeout.stop()
    if (root.opened && root.view === "assist" && !root.assist) root.startAssist(offer)
  }

  // An overlay that never reaches the offer's screen gives up on it.
  Timer {
    id: offerTimeout
    interval: 1500
    onTriggered: if (root.pendingOffer) {
      root.pendingOffer = ""
      root.dismiss()
    }
  }

  // Nothing to choose, or a choice for another screen than the one showing the overlay: the window
  // is already in its zone, and the overlay goes.
  function startAssist(output) {
    var plan = null
    try { plan = JSON.parse(String(output || "").trim() || "null") } catch (e) { plan = null }
    var monitor = panel.targetMonitor
    if (!root.validAssist(plan) || (plan.monitor && (!monitor || monitor.name !== plan.monitor))) {
      root.dismiss()
      return
    }
    root.assistStep = 0
    root.assistWindows = plan.windows
    root.assistChosen = []
    root.assist = plan
    root.assistPick = root.assistDefault()
    hoverGate.reset()
    Qt.callLater(function() { assistKeys.forceActiveFocus() })
  }

  // The chosen window goes into the zone being filled, and the next zone to fill comes up. Once
  // every zone is filled, the windows not chosen go where "When zones run out" says.
  function assistPlace(index) {
    var chosen = root.assistWindows[index]
    if (!root.assist || !chosen || !root.service) return
    var script = root.pluginDir + "bin/omasizer"
    var zone = String(root.assist.free[root.assistStep])
    root.service.run([script].concat(root.assistExpect(chosen), ["--alone", "--layout", JSON.stringify(root.assistLayout), "--span", zone, zone, chosen.address]))
    root.assistChosen = root.assistChosen.concat([chosen.address])
    root.assistWindows = root.assistWindows.filter(function(w, i) { return i !== index })
    root.assistStep++
    root.assistPick = root.assistDefault()
    // The previews move under a pointer that stays put: only moving it picks again.
    hoverGate.reset()
    if (root.assistStep < root.assist.free.length && root.assistWindows.length) return
    if (root.assistWindows.length)
      root.service.run([script].concat(root.assistExpect(root.assist), ["--reflow", "--chosen", JSON.stringify(root.assistChosen),
        "--offered", JSON.stringify(root.assist.windows.map(function(w) { return [w.address, String(w.stableId)] })), "--layout", JSON.stringify(root.assistLayout), "--span",
        String(root.assistSpan[0]), String(root.assistSpan[1]), root.assist.window]))
    root.dismiss()
  }

  // What the script checks before it moves a window of the plan: that it is still the same one, on
  // the same workspace.
  function assistExpect(window) {
    return ["--expect", window.stableId + "," + root.assist.workspace]
  }

  // A window that closes while the user chooses is no longer there to choose; with none left, or
  // the placed window gone, there is nothing to ask.
  function assistClosed(address) {
    // An offer still waiting for its screen loses it too.
    if (root.pendingOffer) {
      var offer = JSON.parse(root.pendingOffer)
      offer.windows = offer.windows.filter(function(w) { return w.address !== address })
      if (address === offer.window || !offer.windows.length) {
        root.pendingOffer = ""
        offerTimeout.stop()
        root.dismiss()
      } else root.pendingOffer = JSON.stringify(offer)
      return
    }
    if (!root.assist) return
    var at = root.assistWindows.findIndex(function(w) { return w.address === address })
    if (at >= 0) root.assistWindows = root.assistWindows.filter(function(w, i) { return i !== at })
    if (address === root.assist.window || !root.assistWindows.length) root.dismiss()
    else if (at >= 0 && (at < root.assistPick || root.assistPick >= root.assistWindows.length)) root.assistPick--
  }

  Connections {
    target: Hyprland
    enabled: !!root.assist || root.pendingOffer !== ""
    function onRawEvent(event) {
      if (event && String(event.name) === "closewindow") root.assistClosed("0x" + String(event.data || "").replace(/^0x/, ""))
    }
  }

  // The window already in the zone to fill comes selected, so Enter keeps it there.
  function assistDefault() {
    if (!root.assist) return 0
    var zone = root.assist.free[root.assistStep]
    for (var i = 0; i < root.assistWindows.length; i++)
      if (root.assistWindows[i].zone === zone) return i
    return 0
  }

  function assistMove(delta) {
    var count = root.assistWindows.length
    if (count) root.assistPick = (root.assistPick + delta + count) % count
  }

  // Backspace restores the window, Shift + Backspace the workspace when the menu offers both;
  // with one of them, Backspace is that one.
  function backspaceIndex(shift) {
    if (root.restoreIndex >= 0 && root.restoreWorkspaceIndex >= 0) return shift ? root.restoreWorkspaceIndex : root.restoreIndex
    return root.restoreIndex >= 0 ? root.restoreIndex : root.restoreWorkspaceIndex
  }

  // The windows on the same workspace as this one that have a note of where they were.
  // bin/omasizer checks each note's stableId when it restores them.
  function countRestorable(notes, address) {
    var key = function(a) { return String(a || "").replace(/^0x/i, "").toLowerCase() }
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    var workspace = null
    for (var i = 0; i < list.length; i++)
      if (list[i] && key(list[i].address) === key(address)) workspace = list[i].workspace
    if (!workspace || typeof notes !== "object") return 0
    var count = 0
    for (var j = 0; j < list.length; j++) {
      var note = list[j] && list[j].workspace === workspace ? notes["0x" + key(list[j].address)] : null
      if (note && typeof note === "object" && Array.isArray(note.box) && typeof note.stableId === "string") count++
    }
    return count
  }

  // A live preview needs the window's Wayland handle; Hyprland's addresses may come without 0x.
  function toplevelFor(address) {
    var key = String(address || "").replace(/^0x/i, "").toLowerCase()
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < list.length; i++)
      if (list[i] && String(list[i].address || "").replace(/^0x/i, "").toLowerCase() === key) return list[i].wayland || null
    return null
  }

  function iconFor(windowClass) {
    var entry = windowClass ? DesktopEntries.heuristicLookup(String(windowClass)) : null
    return entry && entry.icon ? Quickshell.iconPath(entry.icon, true) : ""
  }

  function openSettings() {
    root.view = "settings"
    var settingsView = settingsLoader.item
    settingsView.newWidth = root.windowWidth || 1280
    settingsView.newHeight = root.windowHeight || 720
    settingsView.load(root.settings)
    Qt.callLater(function() { if (settingsLoader.item) settingsLoader.item.focusFirst() })
  }

  function save(next) {
    if (!root.shell || typeof root.shell.updateEntryInline !== "function") return
    // It returns false when nothing changed, which is still a save.
    root.shell.updateEntryInline("omasizer", next)
    root.settings = next
    root.view = "menu"
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  // Run from here, not from Settings: leaving settings destroys it before a later call would run.
  function backToMenu() {
    root.view = "menu"
    Qt.callLater(function() { if (root.view === "menu") keyCatcher.forceActiveFocus() })
  }

  function move(delta) {
    root.spanAnchor = -1
    root.selectedIndex = (root.selectedIndex + delta + root.rowCount) % root.rowCount
  }

  // With Shift, the selection stretches a span from where it started, within one layout.
  function extend(delta) {
    var zone = root.selectedZone
    if (!zone) return root.move(delta)
    if (root.spanAnchor < 0) root.spanAnchor = root.selectedIndex
    var next = root.selectedIndex - zone.zone + Math.max(0, Math.min(root.settings.layouts[zone.layout].zones.length - 1, zone.zone + delta))
    root.selectedIndex = next
  }

  FileView {
    id: settingsFile
    path: root.shellConfigPath
    // A move can arrive the moment the overlay loads, before the file would load on its own.
    blockLoading: true
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.settings = Presets.fromShellConfig(text())
    onLoadFailed: root.settings = Presets.fromShellConfig("")
  }

  FileView {
    id: placesFile
    path: root.placesPath
    // A small file in memory, read when the menu opens: a reload must be done before text() returns.
    blockAllReads: true
    printErrors: false
  }

  PointerMoveGate { id: hoverGate; referenceItem: card }

  // The service runs the choice's command and answers here; an answer for an older choice,
  // or one that arrives after the overlay was told to go, is not this one's.
  Connections {
    target: root.service
    ignoreUnknownSignals: true
    function onAnswered(tag, output) {
      if (tag === root.assistTag && root.opened && root.view === "assist" && !root.assist) root.startAssist(output)
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    onTargetMonitorChanged: root.offerWhenReady()
    WlrLayershell.namespace: "omasizer"

    // A right-click menu reads as part of the window it came from, so it skips the scrim.
    // So does the chooser: the windows it places must show around it.
    Rectangle {
      anchors.fill: parent
      color: (root.atCursor && root.view === "menu") || root.view === "assist" ? "transparent" : Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      visible: root.view !== "assist"
      readonly property var monitor: panel.targetMonitor
      readonly property bool placeAtCursor: root.atCursor && root.view === "menu" && !!monitor

      width: Math.min(root.view === "settings" ? Style.space(580) : root.menuWidth, panel.width - Style.gapsOut * 2)
      height: root.contentMargin * 2 + (root.view === "settings" ? (settingsLoader.item ? settingsLoader.item.implicitHeight : 0) : menuColumn.implicitHeight)
      x: placeAtCursor
        ? Math.max(Style.gapsOut, Math.min(root.cursorX - monitor.x, panel.width - width - Style.gapsOut))
        : (panel.width - width) / 2
      y: placeAtCursor
        ? Math.max(Style.gapsOut, Math.min(root.cursorY - monitor.y, panel.height - height - Style.gapsOut))
        : (panel.height - height) / 2
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: root.view === "menu"

        Keys.onPressed: function(event) {
          var digit = event.key - Qt.Key_1
          var shift = (event.modifiers & Qt.ShiftModifier) && event.key !== Qt.Key_Backtab
          // Left and Right as they are in every language: the zones of a layout show places on the screen.
          var back = event.key === Qt.Key_Up || event.key === Qt.Key_K || event.key === Qt.Key_Left || event.key === Qt.Key_H || event.key === Qt.Key_Backtab
          var forward = event.key === Qt.Key_Down || event.key === Qt.Key_J || event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab
          if (event.key === Qt.Key_Escape) root.dismiss()
          else if (back) shift ? root.extend(-1) : root.move(-1)
          else if (forward) shift ? root.extend(1) : root.move(1)
          else if (event.key === Qt.Key_Backspace && root.backspaceIndex(shift) >= 0) root.activate(root.backspaceIndex(shift))
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.activate(root.selectedIndex)
          else if (event.key === Qt.Key_S) root.openSettings()
          else if (digit >= 0 && digit <= 8 && digit < root.settings.presets.length) root.activate(root.presetStart + digit)
          else return
          event.accepted = true
        }
      }

      // One selectable line: a keycap, an icon or the outline of a size, a label, and a detail at the end.
      component Row_: Rectangle {
        id: menuRow
        property int rowIndex: 0
        property string key: ""
        property string icon: ""
        // A size preset, drawn as a small outline of its shape.
        property real shapeWidth: 0
        property real shapeHeight: 0
        property string label: ""
        property string detail: ""
        readonly property bool selected: rowIndex === root.selectedIndex
        readonly property color tint: selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text

        width: parent.width
        height: root.rowHeight
        radius: Style.cornerRadius
        color: selected ? Commons.Color.menu.selectedBackground : "transparent"

        Row {
          id: lead
          anchors.left: parent.left
          anchors.leftMargin: Style.spacing.controlPaddingX
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)

          Keycap {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(implicitWidth, Style.space(20))
            text: menuRow.key
            lit: menuRow.selected
            opacity: menuRow.key !== "" ? 1 : 0
          }

          Item {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.font.iconLarge
            height: Style.font.iconLarge

            Text {
              anchors.centerIn: parent
              visible: menuRow.icon !== ""
              textFormat: Text.PlainText
              text: menuRow.icon
              color: menuRow.tint
              font.family: Style.font.family
              font.pixelSize: Style.font.icon
            }

            Rectangle {
              readonly property real fit: menuRow.shapeWidth > 0
                ? Math.min(parent.width / menuRow.shapeWidth, parent.height * 0.7 / menuRow.shapeHeight) : 0
              anchors.centerIn: parent
              visible: menuRow.shapeWidth > 0
              width: Math.round(menuRow.shapeWidth * fit)
              height: Math.max(3, Math.round(menuRow.shapeHeight * fit))
              radius: 2
              color: "transparent"
              border.width: 1.5
              border.color: menuRow.tint
              opacity: menuRow.selected ? 1 : 0.7
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: menuRow.label
            color: menuRow.tint
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.title
          }
        }

        Text {
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.controlPaddingX
          anchors.left: lead.right
          anchors.leftMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          horizontalAlignment: Text.AlignRight
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: menuRow.detail
          color: menuRow.tint
          opacity: menuRow.selected ? 1 : 0.6
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.title
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          onPositionChanged: function(mouse) { if (hoverGate.moved(menuRow, mouse)) { root.spanAnchor = -1; root.selectedIndex = menuRow.rowIndex } }
          onClicked: root.activate(menuRow.rowIndex)
        }
      }

      Column {
        id: menuColumn
        visible: root.view === "menu"
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: Style.spacing.sm

        Header {
          icon: Icons.app
          title: "OmaSizer"
          hint: "Esc"
        }

        SectionTitle {
          visible: root.zoneItems.length > 0
          topPadding: Style.space(6)
          text: strings.t("zones")
          trailing: root.selectedZone ? root.settings.layouts[root.selectedZone.layout].name : strings.t("spanHint")
          trailingAccent: true
        }

        // Each layout is drawn as a small screen; picking one of its zones places the window there.
        Flow {
          id: layoutFlow
          visible: root.zoneItems.length > 0
          readonly property int columns: root.layoutColumns
          readonly property real thumbWidth: Math.floor((width - spacing * (columns - 1)) / columns)
          width: parent.width
          spacing: Style.spacing.lg

          Repeater {
            model: root.settings.layouts

            LayoutThumb {
              required property var modelData
              required property int index
              // Zones before this layout's, to map its zones onto the flat selection.
              readonly property int firstItem: {
                var count = 0
                for (var l = 0; l < index; l++) count += root.settings.layouts[l].zones.length
                return root.zoneStart + count
              }

              width: layoutFlow.thumbWidth
              height: Math.round(width * panel.height / Math.max(1, panel.width))
              zones: modelData.zones
              selectedZone: root.selectedIndex - firstItem
              active: selectedZone >= 0 && selectedZone < modelData.zones.length
              spanFirst: root.selectedSpan && root.selectedSpan.layout === index ? root.selectedSpan.first : -1
              spanLast: root.selectedSpan && root.selectedSpan.layout === index ? root.selectedSpan.last : -1
              zonesInteractive: true
              // Hovering picks a zone; while a button is down it stretches the span from the zone pressed.
              onZoneHovered: function(zone, item, mouse) {
                if (!hoverGate.moved(item, mouse)) return
                if (!mouse.buttons) root.spanAnchor = -1
                root.selectedIndex = firstItem + zone
              }
              onZonePressed: function(zone) {
                root.selectedIndex = firstItem + zone
                root.spanAnchor = root.selectedIndex
              }
              // Let go over a zone of this layout, the window takes the span; anywhere else, nothing happens.
              onZoneReleased: function(zone) {
                if (zone >= 0 && root.spanAnchor >= 0) {
                  root.selectedIndex = firstItem + zone
                  root.activate(root.selectedIndex)
                } else root.spanAnchor = -1
              }
            }
          }
        }

        SectionTitle {
          topPadding: Style.space(10)
          text: strings.t("sizes")
          trailing: root.settings.presets.length ? "" : strings.t("empty")
        }

        Repeater {
          model: root.settings.presets

          Row_ {
            required property var modelData
            required property int index
            rowIndex: root.presetStart + index
            key: index < 9 ? String(index + 1) : ""
            shapeWidth: modelData.width
            shapeHeight: modelData.height
            label: modelData.label
            detail: modelData.width + " × " + modelData.height
          }
        }

        Item { width: 1; height: Style.space(4) }

        // Shown only when OmaSizer has moved this window and noted where it was.
        Row_ {
          visible: root.restoreIndex >= 0
          rowIndex: root.restoreIndex
          key: "⌫"
          icon: Icons.restore
          label: strings.t("restore")
          detail: root.restorePlace && root.restorePlace.floating !== false
            ? Math.round(root.restorePlace.box[2]) + " × " + Math.round(root.restorePlace.box[3]) : ""
        }

        // Shown when OmaSizer has moved windows on this workspace and the settings offer it.
        Row_ {
          visible: root.restoreWorkspaceIndex >= 0
          rowIndex: root.restoreWorkspaceIndex
          key: root.restoreIndex >= 0 ? "⇧⌫" : "⌫"
          icon: Icons.restore
          label: strings.t("restoreWorkspace")
        }

        Row_ {
          rowIndex: root.settingsIndex
          key: "S"
          icon: Icons.settings
          label: strings.t("openSettings")
        }
      }

      // Created only while open: a hidden text field still reads the clipboard on every
      // change made in another app, and a slow transfer would stall the shell.
      Loader {
        id: settingsLoader
        // Inside the component, `strings` would name Settings' own property.
        readonly property var translations: strings
        active: root.view === "settings"
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        sourceComponent: Settings {
          strings: settingsLoader.translations
          aspect: panel.height / Math.max(1, panel.width)
          maxHeight: panel.height - Style.gapsOut * 2 - root.contentMargin * 2
          service: root.service
          onSaved: function(next) { root.save(next) }
          onCancelled: root.backToMenu()
          Keys.onEscapePressed: cancelled()
        }
      }
    }

    // Choosing which windows go where: the zones still to fill outlined where they are on
    // the screen, and in the one to fill now, the windows to choose from as live previews.
    // Enter or a click places the selected one, a digit places that one, Esc stops and leaves
    // the rest where they are.
    Item {
      id: assistView
      anchors.fill: parent
      visible: root.view === "assist" && !!root.assist && !!monitor
      readonly property var monitor: panel.targetMonitor
      readonly property var box: root.assist && root.assistStep < root.assist.free.length
        ? root.assist.zones[root.assist.free[root.assistStep]] : null
      // Where the card goes: the zone, or more of the screen when the previews don't fit it.
      readonly property var area: {
        if (!assistView.box || !assistView.monitor) return null
        var usable = Presets.monitorArea(assistView.monitor.lastIpcObject)
        var gap = Style.gapsOut
        return Presets.chooserBox(assistView.box, usable ? [usable[0] + gap, usable[1] + gap, usable[2] - gap * 2, usable[3] - gap * 2] : null,
          root.assistWindows.length, Presets.previewAspect(root.assistWindows),
          assistCard.contentLeftInset + assistCard.contentRightInset,
          assistCard.contentTopInset + assistCard.contentBottomInset + assistHeader.height + assistColumn.spacing,
          assistGrid.pad * 2, assistGrid.labelHeight + assistGrid.pad * 2, assistGrid.spacing, Style.space(420), Style.space(48), Style.space(160))
      }

      Item {
        id: assistKeys
        focus: root.view === "assist"
        Keys.onPressed: function(event) {
          var digit = event.key - Qt.Key_1
          var up = event.key === Qt.Key_Up || event.key === Qt.Key_K
          var down = event.key === Qt.Key_Down || event.key === Qt.Key_J
          // The previews run from right to left in a right-to-left language.
          var along = Util.readingKey(event, true)
          var back = along === Qt.Key_Left || event.key === Qt.Key_Backtab
          var forward = along === Qt.Key_Right || event.key === Qt.Key_Tab
          if (event.key === Qt.Key_Escape) root.dismiss()
          else if (!root.assist) return
          else if (up || down) root.assistPick = Presets.previewRow(root.assistPick, down, assistGrid.grid.columns, root.assistWindows.length)
          else if (back) root.assistMove(-1)
          else if (forward) root.assistMove(1)
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.assistPlace(root.assistPick)
          else if (digit >= 0 && digit <= 8 && digit < root.assistWindows.length) root.assistPlace(digit)
          else return
          event.accepted = true
        }
      }

      // The zones after this one, waiting their turn.
      Repeater {
        model: root.assist ? root.assist.free : []

        Rectangle {
          required property int modelData
          required property int index
          readonly property var zoneBox: root.assist.zones[modelData]
          visible: index > root.assistStep && !!assistView.monitor
          x: zoneBox[0] - (assistView.monitor ? assistView.monitor.x : 0)
          y: zoneBox[1] - (assistView.monitor ? assistView.monitor.y : 0)
          width: Math.max(1, zoneBox[2])
          height: Math.max(1, zoneBox[3])
          radius: Style.cornerRadius
          // Dark enough to quiet the windows behind, whatever their colour, with a little of the accent.
          color: Util.alpha(Qt.tint(Commons.Color.menu.background, Util.alpha(Commons.Color.menu.selectedText, 0.14)), 0.7)
          border.width: Math.max(1, Style.space(2))
          border.color: Util.alpha(Commons.Color.menu.selectedText, 0.45)
        }
      }

      BorderSurface {
        id: assistCard
        visible: !!assistView.area
        x: assistView.area ? assistView.area[0] - assistView.monitor.x : 0
        y: assistView.area ? assistView.area[1] - assistView.monitor.y : 0
        width: assistView.area ? Math.max(1, assistView.area[2]) : 1
        height: assistView.area ? Math.max(1, assistView.area[3]) : 1
        radius: Style.cornerRadius
        // The windows behind show through, to keep in sight what is being arranged.
        color: Util.alpha(Commons.Color.menu.background, 0.7)
        borderSpec: root.borderSpec
        padding: root.contentMargin

        // Clicks between the previews stay here, rather than stopping the choice.
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: {} }

        // The zone being filled, behind the previews, when the card had to be larger than it.
        Rectangle {
          visible: !!assistView.area && (assistView.area[2] !== assistView.box[2] || assistView.area[3] !== assistView.box[3])
          x: visible ? assistView.box[0] - assistView.area[0] : 0
          y: visible ? assistView.box[1] - assistView.area[1] : 0
          width: visible ? assistView.box[2] : 1
          height: visible ? assistView.box[3] : 1
          radius: Style.cornerRadius
          color: Util.alpha(Commons.Color.menu.selectedText, 0.14)
          border.width: Math.max(1, Style.space(2))
          border.color: Commons.Color.menu.selectedText
        }

        Column {
          id: assistColumn
          anchors.fill: parent
          anchors.topMargin: assistCard.contentTopInset
          anchors.rightMargin: assistCard.contentRightInset
          anchors.bottomMargin: assistCard.contentBottomInset
          anchors.leftMargin: assistCard.contentLeftInset
          spacing: Style.spacing.lg

          Header {
            id: assistHeader
            width: parent.width
            icon: Icons.app
            title: strings.t("assist.title")
            hint: "Esc"
          }

          // The previews share one shape, near the windows' own, as large as all of them fit the zone.
          Flow {
            id: assistGrid
            anchors.horizontalCenter: parent.horizontalCenter
            width: grid.columns * tileWidth + (grid.columns - 1) * spacing
            spacing: Style.spacing.lg
            readonly property real pad: Style.space(6)
            readonly property real labelHeight: Style.font.title + Style.spacing.controlPaddingY * 2
            readonly property var grid: Presets.previewGrid(root.assistWindows.length, Presets.previewAspect(root.assistWindows),
              assistColumn.width, Math.max(1, assistColumn.height - assistHeader.height - assistColumn.spacing),
              pad * 2, labelHeight + pad * 2, spacing, Style.space(420))
            readonly property real tileWidth: grid.width + pad * 2

            Repeater {
              model: root.assistWindows

              Rectangle {
                id: assistTile
                required property var modelData
                required property int index
                readonly property bool selected: index === root.assistPick
                readonly property color tint: selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text

                width: assistGrid.tileWidth
                height: assistGrid.grid.height + assistGrid.labelHeight + assistGrid.pad * 2
                radius: Style.cornerRadius
                // Less see-through than the card, so its name reads over any window.
                color: Util.alpha(selected ? Qt.tint(Commons.Color.menu.background, Commons.Color.menu.selectedBackground) : Commons.Color.menu.background, 0.9)
                border.width: Math.max(1, Style.space(1))
                border.color: selected ? Commons.Color.menu.selectedText : Commons.Color.menu.border

                Item {
                  id: previewArea
                  anchors.top: parent.top
                  anchors.topMargin: assistGrid.pad
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: assistGrid.grid.width
                  height: assistGrid.grid.height

                  ScreencopyView {
                    id: preview
                    anchors.centerIn: parent
                    captureSource: root.view === "assist" ? root.toplevelFor(assistTile.modelData.address) : null
                    live: root.view === "assist"
                    paintCursor: false
                    constraintSize: Qt.size(Math.max(1, previewArea.width), Math.max(1, previewArea.height))
                    width: implicitWidth > 0 ? implicitWidth : previewArea.width
                    height: implicitHeight > 0 ? implicitHeight : previewArea.height
                    visible: hasContent
                  }

                  // A window waiting in the dock comes back from there when chosen.
                  Rectangle {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: Style.space(6)
                    visible: assistTile.modelData.minimized === true
                    z: 1
                    width: minimizedLabel.implicitWidth + Style.space(16)
                    height: minimizedLabel.implicitHeight + Style.space(8)
                    radius: height / 2
                    color: Commons.Color.menu.background
                    border.width: Math.max(1, Style.space(1))
                    border.color: Commons.Color.menu.border

                    Text {
                      id: minimizedLabel
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: strings.t("assist.minimized")
                      color: Commons.Color.menu.text
                      font.family: Style.font.menuFamily
                      font.pixelSize: Style.font.bodySmall
                    }
                  }

                  // Until a frame arrives, or for a window that can't be captured: its app's icon.
                  Image {
                    anchors.centerIn: parent
                    visible: !preview.hasContent && source != ""
                    width: Math.min(parent.width, parent.height) * 0.4
                    height: width
                    sourceSize: Qt.size(width, height)
                    fillMode: Image.PreserveAspectFit
                    source: root.iconFor(assistTile.modelData["class"])
                  }
                }

                Row {
                  anchors.top: previewArea.bottom
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.margins: Style.space(6)
                  height: assistGrid.labelHeight
                  spacing: Style.space(8)

                  Keycap {
                    id: assistKey
                    anchors.verticalCenter: parent.verticalCenter
                    visible: assistTile.index < 9
                    text: String(assistTile.index + 1)
                    lit: assistTile.selected
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (assistKey.visible ? assistKey.width + parent.spacing : 0)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: assistTile.modelData.title || assistTile.modelData["class"] || ""
                    color: assistTile.tint
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.title
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  onPositionChanged: function(mouse) { if (hoverGate.moved(assistTile, mouse)) root.assistPick = assistTile.index }
                  onClicked: root.assistPlace(assistTile.index)
                }
              }
            }
          }
        }
      }
    }
  }
}
