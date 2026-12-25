# OmaSizer

**An essential companion for [Omarchy](https://omarchy.org)'s floating layout.**

Omarchy 4.5's floating workspaces give every window a titlebar and the freedom to go anywhere, but no quick way to give a window an exact size or a tidy spot. OmaSizer fills that gap with what Windows and KDE users have long relied on: zones like PowerToys [FancyZones](https://learn.microsoft.com/en-us/windows/powertoys/fancyzones), and exact sizes like [Sizer](https://www.brianapps.net/sizer4/) and [KSizer](https://github.com/allenguarnes/KSizer). Right-click a window's titlebar, pick a zone or a size, and the window lands exactly there.

<p align="center">
  <img src="docs/screenshots/rightclick.png" alt="The OmaSizer menu open over a window after right-clicking its titlebar" width="704">
</p>

## Features

- **Snap to zones.** Move a window into half, a third, a quadrant or any zone you draw. It fills the zone with the same gaps tiled windows get, titlebar included.
- **Resize to preset sizes.** Set exact sizes such as 1280 × 720 or 1920 × 1080, centered on the screen and shrunk to fit if they're too big.
- **Open it with the mouse.** Right-click a floating window's titlebar, any of its buttons, or its resize border, or the border of a tiled window, and the menu opens right at the cursor.
- **Or with the keyboard.** <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>Z</kbd> opens it for the focused window. Number keys pick sizes, and arrows walk through the zones.
- **Move between zones with the arrows.** <kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + an arrow moves the focused window to the next zone of its layout, no menu needed.
- **Span several zones.** Drag across zones in the menu, or grow the window with <kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Shift</kbd> + an arrow, and it covers them all, so a 25:50:25 layout also gives you 75:25 and 25:75.
- **Switch layouts together.** Turn on reflow and the other windows follow a window into a new layout: go from 50:50 to 33:33:33 with one window and the rest fit into the free thirds.
- **Choose which windows go where.** Turn it on and picking a layout asks, one zone at a time, which window goes there, showing live previews of the windows on the workspace (and, if you like, the ones you minimized from it). Always, or only when there are more windows than zones.
- **Snap bar.** Drag a floating window to the top edge of the screen and your layouts drop down, like Windows' snap layouts: let go over a zone and the window goes there, with the zone outlined on the screen while you aim. Pointing at the top edge opens it too, and a click on a zone puts the focused window there.
- **When zones run out.** A window left without a zone stacks in the nearest one, cascades down it with every titlebar showing, or goes to the dock. <kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Page Up</kbd>/<kbd>Page Down</kbd> cycles through the windows sharing a zone.
- **Restore.** Put a window back where it was before OmaSizer moved it: maximized again if it was, and in its old place in the tiling if it was tiled. Or put back every window OmaSizer moved on the workspace at once.
- **Visual zone editor.** Drag zones, resize them by their edges, split and name them. Everything snaps to a grid, so halves, thirds and quarters line up exactly.
- **Settings in the overlay.** Presets, layouts, gaps and behavior can all be changed with the mouse or entirely from the keyboard.
- **Feels native.** It follows your Omarchy theme and uses Omarchy's own UI components.
- **Speaks your language.** Every language Omarchy offers under Setup > Language, 50 in all, right-to-left ones included. It switches along with the shell, no restart needed.

## Requirements

- Omarchy 4.5 or later.
- The right-click menu works on floating windows, and on the border of a tiled window. The titlebar right-click needs Omarchy's titlebars: since Omarchy 4.6 floating windows have one on any workspace, except apps that draw their own frame. OmaSizer can't tell those apart, so it leaves room for a titlebar above them too.
- The keyboard shortcut works on any window. A tiled window is floated before it's resized or moved into a zone.
- Uses `bash`, `jq`, `timeout`, `flock` and Hyprland's `hyprctl`, which come with Omarchy. Nothing else needs to be installed, and nothing runs with elevated privileges.

## Install

```bash
omarchy plugin add https://github.com/allenguarnes/omasizer.git --enable
```

That's all. OmaSizer registers its keyboard shortcuts and right-click hook with Hyprland itself, at runtime, every time the shell starts and after every Hyprland config reload. It never edits your config files.

If <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>Z</kbd>, or an arrow with <kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>Alt</kbd> (with or without <kbd>Shift</kbd>), is already bound to something else, OmaSizer leaves your binding alone, tells you with a notification, and lets you pick other keys in its settings.

## Updating

```bash
omarchy plugin update omasizer
omarchy restart shell
hyprctl reload
```

The restart loads the new version, and the reload gives Hyprland its new right-click hook. Your settings are kept.

## Usage

<p align="center">
  <img src="docs/screenshots/menu.png" alt="The OmaSizer menu: nine zone layouts drawn as small screens in two rows, then size presets" width="411">
</p>

| To open the menu | It acts on |
| --- | --- |
| Right-click a floating window's titlebar, or one of its buttons | that window |
| Right-click a window's resize border or corner, floating or tiled | that window |
| <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>Z</kbd> | the focused window |

A right-click that opens the menu stays with OmaSizer, so the app in the window doesn't open its own context menu too. Right-clicks inside a window still reach the app, and so do right-clicks on the bar or inside a bar panel, launcher or menu that covers a titlebar. While the resize-border right-click is on, a right-drag on a border no longer resizes the window; drag with the left button, or turn that right-click off in settings. In the gap between two tiled windows, the one nearer the pointer opens the menu; a floating window over a tiled one always comes first.

**Zones** are the layouts drawn as small screens. Click a zone to move the window into it. If the window is in another zone of that layout and a window on the same layout fills the one you pick, the two swap zones.

To **span zones**, press on one zone and drag to another of the same layout before letting go: the window fills the smallest rectangle holding both. From the keyboard, hold <kbd>Shift</kbd> while moving through a layout's zones, then press <kbd>Enter</kbd>. Out of the box you get 50:50, 33:33:33 (each as columns or rows), 75:25, 25:75, 25:50:25, quadrants, and one zone filling the screen within the gaps.

**Sizes** are the presets. Picking one leaves fullscreen or maximized first, floats a tiled window, resizes it and centers it.

**Restore** appears once OmaSizer has moved or resized the window. It puts the window back where it was before OmaSizer first touched it, however many zones or sizes you have tried since, and maximized or fullscreen again if it was. A window that was tiled goes back to its old place in the tiling: on the scrolling layout, the same column, the same place in it and the column's width; on dwindle, split off again from the window that took its space, on the same side and with the same share. If you move the window by hand in between, the next zone or size remembers that new place instead. A window on another screen since goes back to its own screen, and to the workspace it was on there. Windows forget their place when they close or you log out.

**Restore workspace** puts back every window on the workspace that OmaSizer moved, the last one moved first, so each tiled window finds its old neighbours in place. Which of the two the menu offers is up to the **Restore** setting: the window (the default), the workspace, or both.

| Key | Action |
| --- | --- |
| <kbd>1</kbd>–<kbd>9</kbd> | Apply that size preset |
| <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd>, <kbd>H</kbd> <kbd>J</kbd> <kbd>K</kbd> <kbd>L</kbd>, <kbd>Tab</kbd> | Move through zones, then sizes |
| <kbd>Shift</kbd> + an arrow, or <kbd>H</kbd> <kbd>J</kbd> <kbd>K</kbd> <kbd>L</kbd> | Stretch a span across the layout's zones |
| <kbd>Enter</kbd> | Apply the selected zone, span or size |
| <kbd>Backspace</kbd> | Restore the window, or the workspace when that's the only Restore shown |
| <kbd>Shift</kbd> + <kbd>Backspace</kbd> | Restore the workspace, when the menu shows both |
| <kbd>S</kbd> | Open settings |
| <kbd>Esc</kbd> | Close |

### Choosing windows and the snap bar

Two more ways to arrange a workspace, both off until you turn them on in [settings](#settings).

**Choose which windows go where** asks, one zone at a time, which window fills the rest of the layout you picked:

<p align="center">
  <img src="docs/screenshots/chooser.png" alt="Choosing windows for a layout of quadrants: the first window is in its zone, the next zone asks which window goes there with three numbered live previews, and the two zones after it are shaded" width="704">
</p>

The **snap bar** drops down when you drag a floating window to the top edge of the screen. Let go over a zone and the window goes there:

<p align="center">
  <img src="docs/screenshots/snapbar.png" alt="Dragging a window over the snap bar at the top of the screen: the middle zone of three columns is highlighted in the strip and outlined on the screen" width="704">
</p>

### Moving between zones

<kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + an arrow moves the focused window to the next zone in that direction, without opening the menu.

- A window keeps to the layout you last placed it from. Put it in the first zone of 25:50:25 and <kbd>→</kbd> takes it to the middle zone, then the right one.
- A window you haven't placed from a layout yet uses the **starred** layout (the first one until you star another in settings). The first press puts it in the nearest zone in that direction.
- If another window on the same layout already fills that zone, the two swap zones (turn this off in settings). A window in a different layout, or one not in a zone, is left where it is.
- At the last zone in a direction, the window stays put. <kbd>↑</kbd> and <kbd>↓</kbd> do nothing in layouts that are only columns.
- Windows forget their layout when you resize them to a preset, close them or log out.

<kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Page Down</kbd> brings the next window sharing the focused window's zone to the front, and <kbd>Page Up</kbd> the previous one, always in the same order. With **Cascade** the zone restacks so every title still shows, the front window lowest. The keys use the move modifiers, and are left alone if something else has them.

<kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Shift</kbd> + an arrow **grows** the window across zones instead. The zone it started in stays put and the far edge moves to the next zone in that direction, so the opposite arrow shrinks it back. Put a window in the left zone of 33:33:33 and <kbd>Shift</kbd> + <kbd>→</kbd> twice makes it fill all three; <kbd>Shift</kbd> + <kbd>←</kbd> takes it back to two. A plain arrow then moves the window to the next zone past its span. Spans never swap with other windows.

## Settings

Choose **Settings** at the bottom of the menu, or press <kbd>S</kbd>. Settings are grouped in five tabs, and open on the tab you used last. A red dot on a tab marks something to fix: an invalid size or gap, which keeps you from saving, or keys that are already in use.

<p align="center">
  <img src="docs/screenshots/settings.png" alt="OmaSizer settings on the Behavior tab: the swap switch under The window you place, then the switches for the other windows, the choose-which-windows-go-where options indented under their switch, the When zones run out choice, and the Restore choice" width="532">
</p>

**Layouts**

- **Zone layouts:** click a layout to edit it, or use **New layout**. To reorder, drag one layout onto another or press <kbd>Alt</kbd> + <kbd>←</kbd>/<kbd>→</kbd>. Click a layout's star, or press <kbd>S</kbd> on it, to star it for the arrow keys. **Restore defaults** brings back the built-in layouts.
- **Zone gaps:** set the space at the screen edges and between windows. These start from Omarchy's own spacing; once you save, OmaSizer keeps your values.

**Sizes**

- **Size presets:** add, edit, reorder and remove sizes. A new preset starts at the size of the window you right-clicked.
- **Center the window after resizing** and **Shrink presets that don't fit the screen** apply to the size presets.

**Behavior**

- **Swap with a window already in the zone:** turns zone swapping on or off for the menu, the arrow keys and the snap bar.
- **Fit other windows into the new layout** (off by default): makes the other windows on the workspace follow a window you place from the menu, or move with the arrow keys into a layout it wasn't on: every window in a zone of another layout, and every window the floating layout manages, takes the free zone nearest it, and when there are more of them than free zones, the rest share the nearest zone. Windows already in a zone of that layout keep it; dialogs and apps that float on their own stay put, and so does everything when the placed window covers the whole layout. Picking a layout from the menu always re-applies it, so a window you dragged out of its zone comes back; the arrow keys, moving a window within the layout it is on, reflow nothing. With the switch on, a window you bring back from the dock after minimizing it also drops into the free zone nearest where it reappears, in the layout most windows on that workspace are in (or, with none free, shares the nearest zone). A window that opens on such a workspace fills the free zone nearest it too; with none free, it stays where it opens.
- **Choose which windows go where** (off by default): picking a layout from the menu puts the window in its zone, then shows each of the layout's other zones in turn, outlined where it is on the screen, with live previews of the other windows on the workspace that could go there, most recently used first, whether they are in a zone already or not. The window already in the zone comes selected, so <kbd>Enter</kbd> keeps it there. Click one, or pick it with the arrows (<kbd>Up</kbd> and <kbd>Down</kbd> go by row; <kbd>Tab</kbd> goes one by one) and <kbd>Enter</kbd>, or press its number. The windows behind show through while you choose. <kbd>Esc</kbd> stops and leaves the rest where they are. If the zone you pick from the menu already had a window and **Swap with a window already in the zone** is on, the two swap before it asks, and stay swapped. Once every zone has a window, the windows left over, including any that were in a zone and weren't chosen, do what **When zones run out** says, whether or not **Fit other windows into the new layout** is on. With **Only when there are more windows than zones**, it asks only when they wouldn't all fit; otherwise the menu does what it always does. **Include minimized windows from this workspace** offers the windows you minimized from it too, after the others, and counts them; one you choose comes back from the dock into its zone, and those left over stay in the dock. It asks only on the screen showing the menu, and not for a layout with a single zone.
- **When zones run out:** decides what happens to a window that a layout switch or the dock leaves without a free zone: **Stack** puts it in the nearest zone over the window there; **Cascade** puts it there one titlebar (and its borders) lower with the same bottom edge, so the title of every window in the zone shows; **Minimize** sends it to the dock, or, for a window coming back from the dock, sends the window in its zone there instead. On a named workspace, which the dock takes no windows from, **Minimize** stacks.
- **Restore:** decides what Restore in the menu puts back: **Window** (the default), **Workspace**, every window OmaSizer moved on the window's workspace, or **Both**, as two rows, with <kbd>Shift</kbd> + <kbd>Backspace</kbd> for the workspace; the workspace row shows when there is more to put back than the window itself.

**Mouse**

- **Right-click a window's titlebar** and **Right-click a window's resize border** turn those ways of opening the menu on or off.
- **Snap bar at the top of the screen** (off by default): drag a floating window by its titlebar to the top edge of the screen and a strip of every layout, in menu order, drops down below the bar. Moving over a zone of one outlines that zone on the screen; let go there and the window goes in it, swapping with a window already there when **Swap with a window already in the zone** is on, and the other windows follow as **Fit other windows into the new layout** says. With **Choose which windows go where** on, you then choose the windows for the layout's other zones, as from the menu. Drag back down, or let go anywhere else, and nothing happens. **Also open it by pointing at the top edge** (on by default) shows a thin line at the top of the screen: point at it and the strip opens, and a click on a zone puts the focused window there. It stays away while a fullscreen window fills the screen.

**Keyboard**

- **Keyboard shortcut:** record a different shortcut for opening the menu (click the field and press the keys; <kbd>Backspace</kbd> turns it off). If the shortcut you pick is already in use, settings say by what, and OmaSizer won't take it over.
- **Modifiers + arrow keys:** record different modifiers for the arrow keys (click the field, hold the modifiers together and let go; <kbd>Backspace</kbd> turns them off). They're checked against your other bindings the same way.
- **Grow across zones:** record the modifiers for growing with the arrow keys the same way. They're checked against your other bindings too, and can't be the same as the ones that move.

Changes take effect when you press **Save**. **Cancel** or <kbd>Esc</kbd> discards them.

Every control can be reached from the keyboard: <kbd>Tab</kbd> and <kbd>Shift</kbd> + <kbd>Tab</kbd> move between them, <kbd>Space</kbd> or <kbd>Enter</kbd> presses a button or flips a switch, and <kbd>Enter</kbd> in a text field saves. <kbd>Ctrl</kbd> + <kbd>Tab</kbd> and <kbd>Ctrl</kbd> + <kbd>Shift</kbd> + <kbd>Tab</kbd>, or <kbd>Ctrl</kbd> + <kbd>Page Down</kbd>/<kbd>Page Up</kbd>, go to the next or previous tab; on the tabs themselves, <kbd>←</kbd>/<kbd>→</kbd>, <kbd>Home</kbd> and <kbd>End</kbd> pick one.

### Zone editor

<p align="center">
  <img src="docs/screenshots/editor.png" alt="The zone editor with three zones, percentage fields and editing buttons" width="483">
</p>

- Drag a zone to move it, or drag its edges and corners to resize it. Edges snap to 24ths of the screen.
- **Split side by side**, **Split stacked**, **Add zone** and **Remove zone** act on the selected zone.
- To place a zone exactly, type its X, Y, width and height in percent.
- From the keyboard: <kbd>Tab</kbd> moves through zones and controls, the arrow keys move the focused zone one grid step, <kbd>Shift</kbd> + arrows resize it, <kbd>Delete</kbd> removes it, <kbd>Enter</kbd> finishes and <kbd>Esc</kbd> cancels.

## Scripting

The resize command works without the menu, so you can bind a key to a specific size or zone:

```lua
-- in ~/.config/hypr/bindings.lua
o.bind("SUPER + CTRL + ALT + 1", "Window 1280×720", "~/.config/omarchy/plugins/omasizer/bin/omasizer 1280 720")
o.bind("SUPER + CTRL + ALT + 2", "Window to left half", "~/.config/omarchy/plugins/omasizer/bin/omasizer --zone 0 0 0.5 1")
```

```lua
o.bind("SUPER + CTRL + ALT + BACKSPACE", "Restore window", "~/.config/omarchy/plugins/omasizer/bin/omasizer --restore")
```

```text
omasizer <width> <height> [window-address]
omasizer --zone <x> <y> <width> <height> [window-address]
omasizer --restore [window-address]
omasizer --restore-workspace [window-address]
omasizer --settle <window-address>
omasizer --fill <window-address>
omasizer --cycle <next|prev> [window-address]
omasizer [--from <x,y,width,height[,workspace]>] [--monitor <name>] [--expect <stable-id>,<workspace>] [--assist <always|crowded> [--minimized] | --alone | --reflow [--chosen <addresses-json> [--offered <windows-json>]]] --layout <zones-json> --span <first> <last> [window-address]
```

Sizes are in logical pixels. A zone is given as fractions (0 to 1) of the monitor's usable area. Each acts on the focused window unless a Hyprland window address is given. `--restore-workspace` restores every window OmaSizer moved on that window's workspace, the last one moved first. `--settle` drops a window into the free zone of its workspace's layout nearest it, as when it comes back from the dock; `--fill` does the same for a window that has just opened, but only into a free zone. Both do nothing while reflow is off. The menu uses `--assist` to choose which windows go where: it places the window, moving no other but the one it swaps zones with, and prints the choice as one line of JSON (the screen, the zones, the free ones in order and the windows to choose from), or, with nothing to choose, does what it would without it. `--alone` then places each chosen window without moving any other, and `--reflow --chosen '<addresses>'` sends every window that wasn't chosen where `overflow` says, even with reflow off; `--offered '<windows>'` limits that to the windows there were to choose from, each given as `[address, stableId]`. Both take `--expect` with the `stableId` and workspace the choice was offered with, and leave a window alone that has since closed or moved to another workspace. The snap bar passes `--from` with the place a window was dragged from, in logical pixels, and its workspace, so the window swaps with the one in its new zone, and restores to that place, rather than to where it was let go. It also passes `--monitor` with the name of the screen it is on, and a window still on another screen goes to that one first.

## Configuration

Settings are stored in OmaSizer's entry in `~/.config/omarchy/shell.json`. Anything left out uses its default.

```json
{
  "id": "omasizer",
  "presets": [{ "label": "16:9", "width": 1280, "height": 720 }],
  "layouts": [{ "name": "50:50 columns", "zones": [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]], "starred": true }],
  "outerGap": 10,
  "innerGap": 10,
  "center": true,
  "clamp": true,
  "titlebarClick": true,
  "borderClick": true,
  "swap": true,
  "reflow": false,
  "overflow": "stack",
  "restore": "window",
  "assist": false,
  "assistCrowded": false,
  "assistMinimized": false,
  "snapBar": false,
  "snapBarHover": true,
  "shortcut": "SUPER + ALT + Z",
  "moveKeys": "SUPER + CTRL + ALT",
  "growKeys": "SUPER + CTRL + ALT + SHIFT"
}
```

| Key | Meaning |
| --- | --- |
| `presets` | Sizes in logical pixels, from 1 to 16384. Without it, the six default presets (800 × 600 to 2560 × 1080) are used. |
| `layouts` | Zones as `[x, y, width, height]` fractions of the usable screen. Up to 20 layouts of 16 zones each. One is `starred`; without a star, the first is. |
| `outerGap`, `innerGap` | Zone gaps in pixels, at the screen edges and between windows. Unset, they follow Hyprland's `gaps_out` and twice its `gaps_in`. |
| `center`, `clamp` | Center a resized window; shrink presets larger than the screen. |
| `titlebarClick`, `borderClick` | Whether a right-click on a titlebar or a resize border opens the menu. |
| `swap` | Whether a window moved into a zone swaps with a window on the same layout already there. |
| `reflow` | Whether the other windows on the workspace follow a window into a layout it wasn't on. Off unless `true`. |
| `overflow` | What happens to a window with no zone left: `"stack"` (the default), `"cascade"` or `"minimize"`. |
| `restore` | What Restore in the menu puts back: `"window"` (the default), `"workspace"` or `"both"`. |
| `assist` | Whether picking a layout from the menu asks which window goes in each free zone. Off unless `true`. |
| `assistCrowded` | Ask only when there are more windows than zones to fill. Off unless `true`. |
| `assistMinimized` | Offer the windows minimized from the workspace too. Off unless `true`. |
| `snapBar` | Whether dragging a floating window to the top edge of the screen opens the snap bar. Off unless `true`. |
| `snapBarHover` | Whether pointing at the top edge opens the snap bar too. On unless `false`; only with `snapBar`. |
| `shortcut` | The keyboard shortcut, as modifiers and one key (`"SUPER + ALT + Z"`), or `""` for none. |
| `moveKeys` | The modifiers that move a window between zones with the arrow keys (`"SUPER + CTRL + ALT"`), or `""` for none. |
| `growKeys` | The modifiers that grow a window across zones with the arrow keys (`"SUPER + CTRL + ALT + SHIFT"`), or `""` for none. |

## Known limitations

- **Drag snapping only at the top edge.** Hyprland doesn't report when a drag starts or ends, and Omarchy's titlebars handle the drag themselves, so with the snap bar on OmaSizer watches the focused window instead: a few times a second, and every frame or two while it is dragged. A drag counts when a floating window moves along with the pointer, and ends when Hyprland focuses the window again as it lets go of it. There is no FancyZones-style Shift + drag over zones anywhere on the screen, and no snapping at the side edges or corners.
- **Notifications over a titlebar.** A right-click on a notification that happens to sit over a floating window's titlebar opens OmaSizer instead. Notifications share one screen-tall surface that doesn't take the keyboard, so Hyprland can't say where they take clicks. Bar panels, launchers, menus and other overlays that take the keyboard are recognized and keep their right-clicks.
- **Tiled restore is exact on scrolling and dwindle only.** On the scrolling layout it needs the columns to run left to right, as Omarchy sets them; on dwindle, when a tiled window's space went to a group of windows rather than one, it is split off from the nearest of them only, so it may not land in the same split. On other layouts, on a named workspace, or once the workspace's layout has changed, the window is only tiled again, where Hyprland puts it.
- **Multiple monitors are untested.** Zones and sizes use the monitor the window is on, but this hasn't been tested on a multi-monitor setup.

## Uninstall

```bash
omarchy plugin remove omasizer
```

Nothing is left in your config. Removing or turning off OmaSizer takes its shortcuts out of Hyprland right away. Its right-click hook stops acting at once and passes every right-click through, and the next Hyprland config reload removes it; it isn't unbound directly, since Hyprland can only unbind by key, which would take any right-click binding of your own with it.

If you installed OmaSizer 1.0 and added its `dofile(...)` line to `~/.config/hypr/bindings.lua`, you can remove that line now. Leaving it in place is harmless, though turning OmaSizer off then only lasts until the next config reload, which loads the line again.

## Development

```bash
node test/presets.test.js      # settings, layouts and zone editing
lua test/hypr.test.lua         # right-click hit-testing, key registration and drag watching
bash test/omasizer.test.sh     # resize and move command, against a stubbed hyprctl
omarchy plugin validate .
```

After editing the QML files, run `omarchy restart shell`: the running shell doesn't always pick up code changes.

| Path | What it holds |
| --- | --- |
| `OmaSizer.qml` | The overlay: the menu and its placement |
| `Settings.qml`, `SettingsTabs.qml`, `LayoutEditor.qml` | The settings screen, its tab strip and the zone editor |
| `Presets.js` | Settings parsing, defaults, validation and zone math |
| `bin/omasizer` | Resizes, places and moves windows through `hyprctl` |
| `Service.qml` | Registers the shortcuts and right-click hook with Hyprland, and checks for conflicts |
| `hypr/omasizer.lua` | The keybindings, the right-click hook and the drag watch for the snap bar, as loaded into Hyprland |
| `SnapBar.qml` | The snap bar on each screen: opening it, aiming and dropping |
| `SnapStrip.qml`, `SnapTab.qml`, `SnapZones.qml` | The strip of layouts, the line at the top edge, and the zones outlined on the screen |

## Credits

OmaSizer is made by [Allen Guarnes](https://github.com/allenguarnes), with major contributions from [Marco Mansi (olandese)](https://github.com/olandese):

- **1.6.0** ([#2](https://github.com/allenguarnes/omasizer/pull/2)): the window chooser, the snap bar, the settings tabs, restoring tiled windows to their exact place, and restoring a whole workspace.
- **1.5.0** ([#1](https://github.com/allenguarnes/omasizer/pull/1)): fitting other windows into a new layout, filling free zones with windows that open or come back from the dock, stacking, cascading or minimizing when zones run out, and cycling through the windows in a zone.

Inspired by [Sizer](https://www.brianapps.net/sizer4/) by Brian Apps, [KSizer](https://github.com/allenguarnes/KSizer) for KDE Plasma, and Microsoft PowerToys [FancyZones](https://learn.microsoft.com/en-us/windows/powertoys/fancyzones).

## License

[MIT](LICENSE)
