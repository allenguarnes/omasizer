import QtQuick
import qs.Commons
import qs.Commons as Commons

// On the screen, where the windows of a layout's zones would go: the zone pointed at in the accent
// colour, the others faintly. Boxes are [x, y, width, height] in this item's coordinates.
Item {
  id: root

  property var frames: []
  property int chosen: -1

  Repeater {
    model: root.frames

    Rectangle {
      required property var modelData
      required property int index
      readonly property bool isChosen: index === root.chosen

      z: isChosen ? 1 : 0
      x: modelData[0]
      y: modelData[1]
      width: modelData[2]
      height: modelData[3]
      radius: Style.cornerRadius
      color: isChosen ? Util.alpha(Commons.Color.menu.selectedText, 0.18) : Util.alpha(Commons.Color.menu.background, 0.45)
      border.width: isChosen ? Math.max(2, Style.space(3)) : Math.max(1, Style.space(2))
      border.color: isChosen ? Commons.Color.menu.selectedText : Util.alpha(Commons.Color.menu.text, 0.45)

      Behavior on color { ColorAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }
    }
  }
}
