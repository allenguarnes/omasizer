import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The settings' tabs, side by side in equal widths, the open one marked by the accent and a line
// under it. The row is a single Tab stop: Left and Right (in reading order), Home and End open
// the tab beside, first or last; a click opens one. A dot marks a tab with something to fix.
Item {
  id: root

  // Each tab: { icon, text, problem }.
  property var tabs: []
  property int current: 0
  signal picked(int index)

  readonly property real tabWidth: root.tabs.length ? root.width / root.tabs.length : 0
  readonly property bool mirrored: Commons.I18n.rightToLeft
  // Where a tab sits from the left: the first is on the right in a right-to-left language.
  function tabX(index) {
    return (root.mirrored ? root.tabs.length - 1 - index : index) * root.tabWidth
  }

  width: parent ? parent.width : implicitWidth
  implicitHeight: row.height + rule.height
  activeFocusOnTab: true

  Keys.onPressed: function(event) {
    var key = Util.readingKey(event)
    var next = key === Qt.Key_Left ? root.current - 1
      : key === Qt.Key_Right ? root.current + 1
      : key === Qt.Key_Home ? 0
      : key === Qt.Key_End ? root.tabs.length - 1
      : -2
    if (next === -2) return
    event.accepted = true
    if (next >= 0 && next < root.tabs.length && next !== root.current) root.picked(next)
  }

  Item {
    id: row
    width: parent.width
    height: tabRepeater.count ? tabRepeater.itemAt(0).height : 0

    Repeater {
      id: tabRepeater
      model: root.tabs

      Button {
        id: tab
        required property var modelData
        required property int index
        x: root.tabX(index)
        width: root.tabWidth
        iconText: modelData.icon
        text: modelData.text
        tooltipText: implicitWidth > width + 1 ? modelData.text : ""
        fontFamily: Style.font.menuFamily
        foreground: Commons.Color.menu.text
        accent: Commons.Color.menu.selectedText
        selected: index === root.current
        // The row takes the keyboard as one; the open tab shows where it is.
        hasCursor: root.activeFocus && index === root.current
        opacity: selected || pointed ? 1 : 0.75
        property bool pointed: false
        onHovered: function(isHovered) { tab.pointed = isHovered }
        onClicked: if (index !== root.current) root.picked(index)

        Rectangle {
          visible: tab.modelData.problem === true
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.margins: Style.space(5)
          width: Style.space(7)
          height: width
          radius: width / 2
          color: Commons.Color.urgent
        }
      }
    }
  }

  // The line along the tabs, and the open tab's mark on it.
  Rectangle {
    id: rule
    anchors.top: row.bottom
    width: parent.width
    height: Math.max(1, Style.space(2))
    color: Util.alpha(Commons.Color.menu.text, 0.15)

    Rectangle {
      height: Math.max(2, Style.space(3))
      anchors.bottom: parent.bottom
      x: root.tabX(root.current)
      width: root.tabWidth
      color: Commons.Color.menu.selectedText
      // It slides to the tab that opens, so the eye follows.
      Behavior on x { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    }
  }
}
