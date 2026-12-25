import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import "Presets.js" as Presets

// One screen's snap bar. While a floating window is dragged, a small bar shows at the top of the
// screen; dragging the window up to the top edge drops the layouts down from it, in rows of four
// or five, and letting it go over a zone puts it there. Pointing at the top edge opens them too,
// if the settings say so, and a click on a zone puts the focused window there. The zone pointed
// at is outlined where its window would go.
// While a window is dragged the pointer belongs to Hyprland, so the strip goes by where
// hypr/omasizer.lua says the pointer is, through the service.
Scope {
  id: root

  required property var modelData
  property var service: null

  readonly property var screen: root.modelData
  readonly property string screenName: root.screen ? String(root.screen.name) : ""
  readonly property var settings: root.service ? root.service.settings : null
  readonly property var layouts: root.settings ? root.settings.layouts : []
  readonly property bool hoverWanted: !!root.settings && root.settings.snapBarHover
    && !!Hyprland.focusedMonitor && Hyprland.focusedMonitor.name === root.screenName && !root.covered
  // The fullscreen windows on this screen's workspace.
  readonly property var filling: {
    var monitor = root.screen ? Hyprland.monitorFor(root.screen) : null
    var workspace = monitor ? monitor.activeWorkspace : null
    return workspace ? workspace.toplevels.values.filter(function(t) { return !!t && !!t.wayland && t.wayland.fullscreen }) : []
  }
  // A fullscreen app fills this screen: the top edge is its own. A maximized window leaves the bar be.
  readonly property bool covered: root.filling.length > 0 && root.filling.some(function(t) {
    var monitor = Hyprland.monitorFor(root.screen)
    return Presets.coversMonitor(t.lastIpcObject, monitor ? monitor.lastIpcObject : null)
  })
  // On the scrolling layout such a window is scrolled aside with the focus, and back.
  onFillingChanged: if (root.filling.length) Hyprland.refreshToplevels()
  Connections {
    target: Hyprland
    enabled: root.filling.length > 0
    function onRawEvent(event) {
      if (event && (String(event.name) === "activewindowv2" || String(event.name) === "fullscreen")) Hyprland.refreshToplevels()
    }
  }
  onHoverWantedChanged: if (!root.hoverWanted) root.hoverOpen = false
  // A window is being dragged, anywhere: the bar shows where to take it.
  readonly property bool dragUnderway: !!root.service && root.service.dragging !== "" && !root.covered

  // A window dragged near the top of this screen: its address, the pointer in this screen's
  // coordinates; or null.
  readonly property var dragPoint: {
    var drag = root.service ? root.service.drag : null
    if (!drag || root.covered || drag.monitor !== root.screenName || !root.screen) return null
    return { address: drag.address, x: drag.x - root.screen.x, y: drag.y - root.screen.y }
  }
  property bool hoverOpen: false
  property bool dragOpen: false
  readonly property bool expanded: root.hoverOpen || root.dragOpen
  // The zone pointed at, { layout, zone }, or null.
  property var picked: null

  // How close to the top a dragged window's pointer opens the strip, and how far below the
  // strip it may stray before the strip goes.
  readonly property real edge: Style.space(8)
  readonly property real keep: Style.space(40)
  readonly property real pillHeight: Style.space(6)
  // How far down the hook starts to report a dragged window's pointer (hypr/omasizer.lua's DRAG_BAND).
  readonly property real band: 240
  // How near the top edge the dragged window's pointer is: 0 far, 1 there.
  readonly property real nearness: root.dragPoint ? Math.max(0, Math.min(1, 1 - root.dragPoint.y / root.band)) : 0

  // The usable area of this screen, and how far down it starts: below Omarchy's bar.
  readonly property var area: {
    var monitor = root.screen ? Hyprland.monitorFor(root.screen) : null
    return monitor ? Presets.monitorArea(monitor.lastIpcObject) : null
  }
  readonly property real topInset: root.area && root.screen ? Math.max(0, root.area[1] - root.screen.y) : 0
  // Where the windows of the layout pointed at would go, in this screen's coordinates.
  readonly property var frames: {
    var layout = root.picked ? root.layouts[root.picked.layout] : null
    if (!layout || !root.service || !root.area) return []
    return layout.zones.map(function(zone) {
      var box = Presets.zoneFrame(root.area, zone, root.service.outerGap, root.service.innerHalfGap)
      return [box[0] - root.screen.x, box[1] - root.screen.y, box[2], box[3]]
    })
  }

  onExpandedChanged: {
    if (root.expanded) Hyprland.refreshMonitors()
    else root.picked = null
  }

  onDragPointChanged: {
    var point = root.dragPoint
    if (!point) {
      root.dragOpen = false
      return
    }
    if (!root.dragOpen && point.y <= root.edge) {
      root.dragOpen = true
      root.hoverOpen = false
    } else if (root.dragOpen && point.y > strip.y + strip.height + root.keep) {
      root.dragOpen = false
    }
    if (root.dragOpen) root.picked = root.pick(point.x, point.y)
  }

  // The zone at a point of this screen, { layout, zone }, or null.
  function pick(x, y) {
    if (!root.expanded) return null
    for (var i = 0; i < root.layouts.length; i++) {
      var thumb = strip.thumb(i)
      if (!thumb) continue
      var p = thumb.mapFromItem(null, x, y)
      if (p.x >= 0 && p.y >= 0 && p.x < thumb.width && p.y < thumb.height) {
        var zone = thumb.zoneAt(p.x, p.y)
        return zone >= 0 ? { layout: i, zone: zone } : null
      }
    }
    return null
  }

  Timer {
    id: collapse
    interval: 220
    onTriggered: root.hoverOpen = false
  }

  Connections {
    target: root.service
    ignoreUnknownSignals: true
    function onDropped(address, x, y, monitor) {
      if (monitor !== root.screenName || !root.dragOpen) return
      var hit = root.pick(x - root.screen.x, y - root.screen.y)
      root.dragOpen = false
      root.picked = null
      if (hit) root.service.place(hit.layout, hit.zone, address, root.screenName, true)
    }
  }

  PanelWindow {
    id: bar
    screen: root.screen
    visible: !!root.settings && (root.expanded || root.hoverWanted || root.dragUnderway || strip.opacity > 0.01)
    anchors { top: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omasizer-snap"
    color: "transparent"
    implicitHeight: root.expanded || strip.opacity > 0.01 ? strip.y + strip.height + root.keep : root.pillHeight
    // Only the pill, or the open strip and a margin around it, take the pointer.
    mask: Region { item: root.expanded ? openArea : (root.hoverWanted ? pillArea : null) }

    Item {
      id: pillArea
      x: (bar.width - width) / 2
      width: Style.space(140)
      height: root.pillHeight
    }

    Item {
      id: openArea
      x: strip.x - root.keep
      width: strip.width + root.keep * 2
      height: strip.y + strip.height + root.keep
    }

    // The tab at the top edge: faint for pointing at, an accent bar while a window is dragged.
    SnapTab {
      anchors.horizontalCenter: pillArea.horizontalCenter
      width: implicitWidth
      height: implicitHeight
      visible: !root.expanded && (root.hoverWanted || root.dragUnderway)
      dragging: root.dragUnderway
      nearness: root.nearness
    }

    // The layouts, hanging just below Omarchy's bar.
    SnapStrip {
      id: strip
      readonly property real restY: root.topInset + Style.space(6)
      x: (bar.width - width) / 2
      y: root.expanded ? restY : restY - Style.space(8)
      width: implicitWidth
      height: implicitHeight
      layouts: root.layouts
      picked: root.picked
      aspect: root.screen ? root.screen.width / Math.max(1, root.screen.height) : 16 / 9
      maxWidth: bar.width - Style.space(40)
      opacity: root.expanded ? 1 : 0
      scale: root.expanded ? 1 : 0.97
      transformOrigin: Item.Top
      visible: opacity > 0.01

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.expanded ? 180 : 120); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(root.expanded ? 180 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }
      Behavior on y {
        NumberAnimation { duration: Style.duration(root.expanded ? 180 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }
    }

    // One area over the pill or the open strip: it opens and closes the strip, picks the zone
    // under the pointer, and puts the focused window in the zone clicked.
    MouseArea {
      x: root.expanded ? openArea.x : pillArea.x
      width: root.expanded ? openArea.width : pillArea.width
      height: root.expanded ? openArea.height : pillArea.height
      hoverEnabled: true
      onEntered: {
        collapse.stop()
        if (!root.dragOpen && root.hoverWanted) root.hoverOpen = true
      }
      onExited: if (!root.dragOpen) collapse.restart()
      onPositionChanged: function(mouse) {
        if (root.dragOpen) return
        var p = mapToItem(null, mouse.x, mouse.y)
        root.picked = root.pick(p.x, p.y)
      }
      onClicked: function(mouse) {
        if (root.dragOpen) return
        var p = mapToItem(null, mouse.x, mouse.y)
        var hit = root.pick(p.x, p.y)
        if (!hit || !root.service) return
        root.hoverOpen = false
        root.picked = null
        root.service.place(hit.layout, hit.zone, Presets.focusedAddress(Hyprland.activeToplevel, Hyprland.focusedWorkspace), root.screenName, false)
      }
    }
  }

  // On the screen, where the windows of the layout pointed at would go, the zone pointed at in the
  // accent colour. It never takes the pointer.
  PanelWindow {
    id: outline
    screen: root.screen
    visible: root.frames.length > 0 || zones.opacity > 0.01
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omasizer-snap-outline"
    color: "transparent"
    mask: Region {}

    // What was shown last stays while it fades out.
    property var shownFrames: []
    property int shownChosen: -1
    readonly property var current: root.frames
    onCurrentChanged: if (current.length) {
      shownFrames = current
      shownChosen = root.picked ? root.picked.zone : -1
    }

    SnapZones {
      id: zones
      anchors.fill: parent
      frames: outline.shownFrames
      chosen: root.picked ? root.picked.zone : outline.shownChosen
      opacity: root.frames.length ? 1 : 0

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(root.frames.length ? 140 : 100); easing.type: Easing.OutCubic }
      }
    }
  }
}
