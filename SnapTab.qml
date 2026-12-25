import QtQuick
import qs.Commons
import qs.Commons as Commons

// The snap bar's tab at the top edge of the screen: faint, for pointing at; while a window is
// dragged, an accent bar that widens and brightens as the pointer nears the edge, to take the
// window to.
Item {
  id: root

  property bool dragging: false
  // How near the top edge the dragged window's pointer is: 0 far, 1 there.
  property real nearness: 0

  implicitWidth: Style.space(220)
  implicitHeight: Style.space(8)

  // A soft band around the bar while dragging.
  Rectangle {
    anchors.horizontalCenter: parent.horizontalCenter
    width: line.width + Style.space(28)
    height: line.height + Style.space(4)
    radius: Math.min(Style.cornerRadius, height / 2)
    color: Util.alpha(Commons.Color.menu.selectedText, 0.12 + 0.18 * root.nearness)
    opacity: root.dragging ? 1 : 0

    Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
  }

  Rectangle {
    id: line
    anchors.horizontalCenter: parent.horizontalCenter
    width: root.dragging ? Style.space(96) + Style.space(96) * root.nearness : Style.space(56)
    height: root.dragging ? Style.space(5) : Style.space(3)
    radius: Math.min(Style.cornerRadius, height / 2)
    color: root.dragging ? Util.alpha(Commons.Color.menu.selectedText, 0.7 + 0.3 * root.nearness)
      : Util.alpha(Commons.Color.menu.text, 0.3)

    Behavior on width { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  }
}
