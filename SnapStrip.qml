import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Presets.js" as Presets

// The snap bar's card: every layout, in rows of four or five with the last row centred, each drawn
// as its zones in the screen's shape. The zone pointed at fills with the accent colour, and the
// rest of its layout stands out a little.
BorderSurface {
  id: root

  property var layouts: []
  // The zone pointed at, { layout, zone }, or null.
  property var picked: null
  // The screen's width over its height, and the most room the card may take across.
  property real aspect: 16 / 9
  property real maxWidth: 100000

  readonly property int count: Math.max(1, root.layouts.length)
  readonly property int columns: Math.min(root.count, Presets.menuColumns(root.count))
  readonly property int rows: Math.ceil(root.count / root.columns)
  readonly property real spacing: Style.space(12)
  readonly property real inset: Style.space(14)
  readonly property real thumbWidth: {
    var wanted = Math.min(Style.space(170), Math.max(Style.space(80), Style.space(52) * root.aspect))
    var room = (root.maxWidth - root.inset * 2 - root.borderLeft - root.borderRight - root.spacing * (root.columns - 1)) / root.columns
    return Math.max(Style.space(24), Math.min(wanted, room))
  }
  readonly property real thumbHeight: Math.max(Style.space(34), Math.min(Style.space(80), root.thumbWidth / root.aspect))

  // The thumbnail of layout `index`: an item with zoneAt(x, y), or null.
  function thumb(index) {
    return thumbs.itemAt(index)
  }

  implicitWidth: root.borderLeft + root.borderRight + root.inset * 2 + root.columns * root.thumbWidth + (root.columns - 1) * root.spacing
  implicitHeight: root.borderTop + root.borderBottom + root.inset * 2 + root.rows * root.thumbHeight + (root.rows - 1) * root.spacing
  radius: Style.cornerRadius
  color: Commons.Color.menu.background
  borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))

  Repeater {
    id: thumbs
    model: root.layouts

    Item {
      id: thumb
      required property var modelData
      required property int index
      readonly property int row: Math.floor(index / root.columns)
      readonly property int inRow: Math.min(root.columns, root.count - row * root.columns)
      readonly property bool lit: !!root.picked && root.picked.layout === index

      x: root.borderLeft + root.inset + (index % root.columns + (root.columns - inRow) / 2) * (root.thumbWidth + root.spacing)
      y: root.borderTop + root.inset + row * (root.thumbHeight + root.spacing)
      width: root.thumbWidth
      height: root.thumbHeight

      // The topmost zone under a point of the thumbnail, gaps included, or -1.
      function zoneAt(px, py) {
        var zones = thumb.modelData.zones
        for (var i = zones.length - 1; i >= 0; i--) {
          var z = zones[i]
          if (px >= z[0] * width && px < (z[0] + z[2]) * width && py >= z[1] * height && py < (z[1] + z[3]) * height) return i
        }
        return -1
      }

      Repeater {
        model: thumb.modelData.zones

        Rectangle {
          required property var modelData
          required property int index
          readonly property bool chosen: thumb.lit && root.picked.zone === index
          readonly property real gap: Style.spaceReal(2)

          x: modelData[0] * thumb.width + gap
          y: modelData[1] * thumb.height + gap
          width: Math.max(1, modelData[2] * thumb.width - gap * 2)
          height: Math.max(1, modelData[3] * thumb.height - gap * 2)
          radius: Math.max(0, Math.min(Style.cornerRadius / 2, width / 4, height / 4))
          color: chosen ? Commons.Color.menu.selectedText : Util.alpha(Commons.Color.menu.text, thumb.lit ? 0.26 : 0.15)
          border.width: 1
          border.color: chosen ? Commons.Color.menu.selectedText : Util.alpha(Commons.Color.menu.text, thumb.lit ? 0.6 : 0.3)

          Behavior on color { ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
          Behavior on border.color { ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
        }
      }
    }
  }
}
