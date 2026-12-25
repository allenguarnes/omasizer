// node test/presets.test.js
const fs = require("fs"), vm = require("vm"), assert = require("assert")
const ctx = {}
vm.runInNewContext(fs.readFileSync(__dirname + "/../Presets.js", "utf8"), ctx)
const plain = value => JSON.parse(JSON.stringify(value))
const read = config => plain(ctx.fromShellConfig(typeof config === "string" ? config : JSON.stringify(config)))

// No entry, a broken file, or an entry without presets: the defaults.
for (const config of ["not json", {}, { plugins: [{ id: "other", presets: [] }] }, { plugins: [{ id: "omasizer" }] }]) {
  const settings = read(config)
  assert.strictEqual(settings.presets.length, 6)
  assert.strictEqual(settings.center, true)
  assert.strictEqual(settings.clamp, true)
  assert.strictEqual(settings.titlebarClick, true)
  assert.strictEqual(settings.borderClick, true)
  assert.strictEqual(settings.swap, true)
  assert.strictEqual(settings.reflow, false)
  assert.strictEqual(settings.overflow, "stack")
  assert.strictEqual(settings.layouts.length, 9)
  assert.strictEqual(settings.outerGap, null)
  assert.strictEqual(settings.innerGap, null)
}

// Gaps are whole pixels from 0 to 200; anything else is unset.
assert.strictEqual(read({ plugins: [{ id: "omasizer", outerGap: 0, innerGap: 24 }] }).outerGap, 0)
assert.strictEqual(read({ plugins: [{ id: "omasizer", outerGap: 0, innerGap: 24 }] }).innerGap, 24)
for (const bad of [-1, 201, 2.5, "x", null, "", true])
  assert.strictEqual(read({ plugins: [{ id: "omasizer", outerGap: bad }] }).outerGap, null, String(bad))

// The default layouts each tile the whole screen with no overlap.
for (const layout of read({}).layouts) {
  const area = layout.zones.reduce((sum, z) => sum + z[2] * z[3], 0)
  assert(Math.abs(area - 1) < 1e-9, layout.name)
  for (const a of layout.zones) for (const b of layout.zones) if (a !== b)
    assert(a[0] + a[2] <= b[0] + 1e-9 || b[0] + b[2] <= a[0] + 1e-9 || a[1] + a[3] <= b[1] + 1e-9 || b[1] + b[3] <= a[1] + 1e-9, layout.name)
}

// Saved layouts win; ones with a zone off the screen, no zones, or a non-number are dropped.
assert.deepStrictEqual(read({ plugins: [{ id: "omasizer", layouts: [
  { name: "Ok", zones: [[0, 0, 1, 1]] }, { name: "Off", zones: [[0.5, 0, 0.6, 1]] }, { name: "Empty", zones: [] },
  { name: "Text", zones: [[0, 0, "1", 1]] }, { zones: [[0, 0, 0, 1]] }
] }] }).layouts, [{ name: "Ok", zones: [[0, 0, 1, 1]], starred: true }])
assert.deepStrictEqual(read({ plugins: [{ id: "omasizer", layouts: [] }] }).layouts, [])

// A saved entry wins, with invalid presets dropped and an empty list kept empty.
assert.deepStrictEqual(read({ plugins: [{ id: "omasizer", center: false, clamp: false, titlebarClick: false, borderClick: false, swap: false, reflow: true, overflow: "cascade", restore: "both", assist: true, assistCrowded: true, assistMinimized: true, snapBar: true, snapBarHover: false, presets: [
  { width: 800, height: 600 }, { width: "x", height: 1 }, { width: -5, height: 5 }, { width: 1.5, height: 2 },
  { width: 20000, height: 5 }, { label: "Big", width: "1920", height: 1080 }
] }] }), { presets: [{ label: "", width: 800, height: 600 }, { label: "Big", width: 1920, height: 1080 }], center: false, clamp: false, titlebarClick: false, borderClick: false, swap: false, reflow: true, overflow: "cascade", restore: "both", assist: true, assistCrowded: true, assistMinimized: true, snapBar: true, snapBarHover: false, layouts: read({}).layouts, outerGap: null, innerGap: null, shortcut: "SUPER + ALT + Z", moveKeys: "SUPER + CTRL + ALT", growKeys: "SUPER + CTRL + ALT + SHIFT" })
assert.deepStrictEqual(read({ plugins: [{ id: "omasizer", presets: [] }] }).presets, [])
// Restore puts back the window, the workspace or either; anything else is the window.
assert.strictEqual(read({}).restore, "window")
for (const value of ["window", "workspace", "both"]) assert.strictEqual(read({ plugins: [{ id: "omasizer", restore: value }] }).restore, value)
for (const value of ["Workspace", "all", 1, null, true]) assert.strictEqual(read({ plugins: [{ id: "omasizer", restore: value }] }).restore, "window", String(value))
// Overflow is one of three choices; anything else stacks.
for (const value of ["stack", "cascade", "minimize"]) assert.strictEqual(read({ plugins: [{ id: "omasizer", overflow: value }] }).overflow, value)
for (const value of ["Cascade", "tile", 1, null, true]) assert.strictEqual(read({ plugins: [{ id: "omasizer", overflow: value }] }).overflow, "stack", String(value))
// Choosing which windows go where, only when crowded, and with minimized windows, are on only when saved as true.
for (const key of ["assist", "assistCrowded", "assistMinimized"]) {
  assert.strictEqual(read({})[key], false, key)
  for (const value of ["true", 1, null, {}]) assert.strictEqual(read({ plugins: [{ id: "omasizer", [key]: value }] })[key], false, key + " " + String(value))
}
// The snap bar is on only when saved as true; pointing at the top edge opens it unless saved as false.
assert.strictEqual(read({}).snapBar, false)
assert.strictEqual(read({}).snapBarHover, true)
for (const value of ["true", 1, null, {}]) {
  assert.strictEqual(read({ plugins: [{ id: "omasizer", snapBar: value }] }).snapBar, false, String(value))
  assert.strictEqual(read({ plugins: [{ id: "omasizer", snapBarHover: value }] }).snapBarHover, true, String(value))
}
// The snap bar outlines a zone where bin/omasizer would put its window.
assert.deepStrictEqual(plain(ctx.gapSides(5)), [5, 5, 5, 5])
assert.deepStrictEqual(plain(ctx.gapSides("10 20")), [10, 20, 10, 20])
assert.deepStrictEqual(plain(ctx.gapSides("1 2 3 4")), [1, 2, 3, 4])
assert.deepStrictEqual(plain(ctx.gapSides(null)), [0, 0, 0, 0])
const g95 = { x: 0, y: 0, width: 7680, height: 2160, scale: 1.6, transform: 0, reserved: [0, 24, 0, 0] }
assert.deepStrictEqual(plain(ctx.monitorArea(g95)), [0, 24, 4800, 1326])
assert.deepStrictEqual(plain(ctx.monitorArea({ x: 4800, y: 100, width: 1200, height: 1920, scale: 1, transform: 1, reserved: [0, 0, 0, 0] })), [4800, 100, 1920, 1200])
// Quickshell's lastIpcObject holds the reserved space in a list that is no JavaScript array.
assert.deepStrictEqual(plain(ctx.monitorArea({ ...g95, reserved: { 0: 0, 1: 24, 2: 0, 3: 0, length: 4 } })), [0, 24, 4800, 1326])
assert.strictEqual(ctx.monitorArea({ width: 0, height: 0, scale: 1 }), null)
// A fullscreen window covers its monitor, unless the scrolling layout has scrolled it aside; not
// known, it does. A rotated, scaled monitor further along the desktop is measured as it shows.
const side = { x: 4800, y: 100, width: 2400, height: 3840, scale: 2, transform: 1 }
const covers = (x, y, fullscreen = 2, size = [1920, 1200]) => ctx.coversMonitor({ fullscreen, at: [x, y], size }, side)
assert.ok(covers(4800, 100))
assert.ok(!covers(4800 - 960, 100) && !covers(4800 + 1500, 100) && !covers(0, 100))
assert.ok(covers(0, 0, 0) && ctx.coversMonitor(null, side) && ctx.coversMonitor({ fullscreen: 2, at: [0, 0], size: [1, 1] }, null))
assert.strictEqual(ctx.monitorArea(null), null)
const area = [0, 24, 4800, 1326]
assert.deepStrictEqual(plain(ctx.zoneFrame(area, [0, 0, 0.5, 1], 5, 2.5)), [5, 29, 2393, 1316])
assert.deepStrictEqual(plain(ctx.zoneFrame(area, [0.5, 0, 0.5, 1], 5, 2.5)), [2403, 29, 2393, 1316])
assert.deepStrictEqual(plain(ctx.zoneFrame(area, [0, 0, 1, 1], "10 20", 5)), [20, 34, 4760, 1306])
assert.strictEqual(ctx.zoneFrame(null, [0, 0, 1, 1], 0, 0), null)

// Page Up and Page Down with the move modifiers: free, or held by another bind under either name.
const page = (key, modmask, description) => ({ key, modmask, description })
assert.strictEqual(ctx.cycleConflict([page("Prior", 76, "OmaSizer: cycle windows in a zone"), page("Page_Down", 72, "Other mods")], "SUPER + CTRL + ALT"), null)
assert.strictEqual(ctx.cycleConflict([page("Page_Down", 76, "Scroll")], "SUPER + CTRL + ALT"), "Scroll")
assert.strictEqual(ctx.cycleConflict([page("Prior", 76, "Back")], "ctrl+super+alt"), "Back")
assert.strictEqual(ctx.cycleConflict([page("Prior", 76, "Back")], ""), null)
// Reflow is on only when saved as true.
for (const value of [1, "true", null, false]) assert.strictEqual(read({ plugins: [{ id: "omasizer", reflow: value }] }).reflow, false, String(value))
assert.strictEqual(plain(ctx.sanitize(Array(80).fill({ width: 1, height: 1 }))).length, 50)

// Editing: moves and edges snap to 24ths and stay on screen; zones keep a minimum size.
const near = (got, want) => assert(got.every((v, i) => Math.abs(v - want[i]) < 1e-6), JSON.stringify(got) + " != " + JSON.stringify(want))
const none = {}
near(plain(ctx.dragZone([0, 0, 0.5, 1], none, 0.26, 0)), [0.25, 0, 0.5, 1])
near(plain(ctx.dragZone([0, 0, 0.5, 1], none, 0.9, 0.3)), [0.5, 0, 0.5, 1])
near(plain(ctx.dragZone([0, 0, 0.5, 1], none, -0.3, -0.3)), [0, 0, 0.5, 1])
near(plain(ctx.dragZone([0, 0, 0.5, 1], { right: true }, -0.17, 0)), [0, 0, 1 / 3, 1])
near(plain(ctx.dragZone([0, 0, 0.5, 1], { right: true }, -0.9, 0)), [0, 0, 1 / 24, 1])
near(plain(ctx.dragZone([0.5, 0.5, 0.5, 0.5], { left: true, top: true }, -0.5, -0.5)), [0, 0, 1, 1])
near(plain(ctx.dragZone([0.5, 0, 0.5, 1], { left: true }, 0.9, 0)), [23 / 24, 0, 1 / 24, 1])

const split = plain(ctx.splitZone([[0, 0, 1, 1], [0, 0, 0.5, 0.5]], 0, "columns"))
assert.strictEqual(split.length, 3)
near(split[0], [0, 0, 0.5, 1]); near(split[1], [0.5, 0, 0.5, 1]); near(split[2], [0, 0, 0.5, 0.5])
near(plain(ctx.splitZone([[0, 0, 1, 1]], 0, "rows"))[1], [0, 0.5, 1, 0.5])
assert.strictEqual(ctx.splitZone([[0, 0, 1 / 24, 1]], 0, "columns"), null)
assert.strictEqual(ctx.splitZone(Array(16).fill([0, 0, 1, 1]), 0, "rows"), null)

near(plain(ctx.zoneFromPercent("25", "0", "50", "100")), [0.25, 0, 0.5, 1])
assert.strictEqual(ctx.zoneFromPercent(60, 0, 50, 100), null)
assert.strictEqual(ctx.zoneFromPercent(0, 0, 1, 100), null)
assert.strictEqual(ctx.zoneFromPercent("x", 0, 50, 100), null)
assert.strictEqual(ctx.percent(1 / 3), "33.33")

// Reordering moves one item and keeps the rest in order; out-of-range moves change nothing.
assert.deepStrictEqual(plain(ctx.moveItem(["a", "b", "c", "d"], 0, 2)), ["b", "c", "a", "d"])
assert.deepStrictEqual(plain(ctx.moveItem(["a", "b", "c", "d"], 3, 0)), ["d", "a", "b", "c"])
assert.deepStrictEqual(plain(ctx.moveItem(["a", "b"], 1, 2)), ["a", "b"])
assert.deepStrictEqual(plain(ctx.moveItem(["a", "b"], -1, 0)), ["a", "b"])
assert.deepStrictEqual(plain(ctx.defaultLayouts()), read({}).layouts)

// Shortcuts: canonical form, a strict whitelist, and conflicts read from `hyprctl -j binds`.
assert.strictEqual(read({}).shortcut, "SUPER + ALT + Z")
assert.strictEqual(read({ plugins: [{ id: "omasizer", shortcut: "" }] }).shortcut, "")
assert.strictEqual(read({ plugins: [{ id: "omasizer", shortcut: "ctrl+super+F5" }] }).shortcut, "SUPER + CTRL + F5")
assert.strictEqual(read({ plugins: [{ id: "omasizer", shortcut: "Z" }] }).shortcut, "SUPER + ALT + Z")
for (const bad of ["Z", "SUPER", "SUPER + SUPER + Z", "HYPER + Z", "SUPER + ALT + Z + X", 'SUPER + "); os.exit() --', "SUPER + mouse:272", 42, null])
  assert.strictEqual(ctx.normalizeShortcut(bad), null, String(bad))
const binds = [
  { modmask: 72, key: "Z", description: "OmaSizer: open the menu" },
  { modmask: 64, key: "Return", description: "Terminal" },
  { modmask: 0, key: "mouse:273", mouse: true },
  { modmask: 76, key: "Z", description: "", dispatcher: "exec", arg: "zoom" },
  { modmask: 64, key: "T", submap: "resize", description: "In a submap" }
]
assert.strictEqual(ctx.bindConflict(binds, "SUPER + ALT + Z"), null)
assert.strictEqual(ctx.bindConflict(binds, "SUPER + RETURN"), "Terminal")
assert.strictEqual(ctx.bindConflict(binds, "SUPER + CTRL + ALT + Z"), "exec zoom")
assert.strictEqual(ctx.bindConflict(binds, "SUPER + T"), null)
assert.strictEqual(ctx.bindConflict(binds, ""), null)

// The menu fills its last row of layouts as well as four or five to a row can.
assert.deepStrictEqual([1, 4, 5, 6, 7, 8, 9, 10, 11, 13, 20].map(ctx.menuColumns), [4, 4, 5, 4, 4, 4, 5, 5, 4, 5, 4])

// Exactly one layout is starred: the first marked, or the first; it follows the layout when reordered.
assert.strictEqual(ctx.starredIndex(read({}).layouts), 0)
const two = [{ name: "A", zones: [[0, 0, 1, 1]] }, { name: "B", zones: [[0, 0, 1, 1]], starred: true }, { name: "C", zones: [[0, 0, 1, 1]], starred: true }]
assert.deepStrictEqual(plain(ctx.sanitizeLayouts(two)).map(l => !!l.starred), [false, true, false])
assert.deepStrictEqual(plain(ctx.starLayout(two, 2)).map(l => !!l.starred), [false, false, true])
assert.strictEqual(ctx.starredIndex(plain(ctx.moveItem(ctx.sanitizeLayouts(two), 1, 0))), 0)
assert.strictEqual(ctx.starredIndex([]), -1)

// Move keys: modifiers only, and every arrow must be free.
assert.strictEqual(read({}).moveKeys, "SUPER + CTRL + ALT")
assert.strictEqual(read({ plugins: [{ id: "omasizer", moveKeys: "" }] }).moveKeys, "")
assert.strictEqual(read({ plugins: [{ id: "omasizer", moveKeys: "alt+super" }] }).moveKeys, "SUPER + ALT")
for (const bad of ["SUPER + LEFT", "", "HYPER", "SUPER + SUPER", 42])
  assert.strictEqual(ctx.normalizeModifiers(bad), null, String(bad))
const arrows = [
  { modmask: 77, key: "LEFT", description: "OmaSizer: move between zones" },
  { modmask: 73, key: "UP", description: "Move workspace to up monitor" }
]
assert.strictEqual(ctx.moveConflict(arrows, "SUPER + CTRL + ALT + SHIFT"), null)
assert.strictEqual(ctx.moveConflict(arrows, "SUPER + ALT + SHIFT"), "Move workspace to up monitor")
assert.strictEqual(ctx.moveConflict(arrows, ""), null)

// The menu shortcut can't be one of OmaSizer's own arrows.
assert.strictEqual(ctx.ownConflict("super+ctrl+alt+left", "SUPER + CTRL + ALT") !== null, true)
assert.strictEqual(ctx.ownConflict("SUPER + CTRL + ALT + Z", "SUPER + CTRL + ALT") !== null, false)
assert.strictEqual(ctx.ownConflict("SUPER + ALT + LEFT", "SUPER + CTRL + ALT") !== null, false)
assert.strictEqual(ctx.ownConflict("SUPER + CTRL + ALT + LEFT", "") !== null, false)

// The grow keys are their own setting: Super + Ctrl + Alt + Shift unless saved otherwise, "" for none.
assert.strictEqual(read({}).growKeys, "SUPER + CTRL + ALT + SHIFT")
assert.strictEqual(read({ plugins: [{ id: "omasizer", growKeys: "shift+super" }] }).growKeys, "SUPER + SHIFT")
assert.strictEqual(read({ plugins: [{ id: "omasizer", growKeys: "" }] }).growKeys, "")
assert.strictEqual(read({ plugins: [{ id: "omasizer", growKeys: "SUPER + Q" }] }).growKeys, "SUPER + CTRL + ALT + SHIFT")
// Changing the move keys leaves the grow keys alone.
assert.strictEqual(read({ plugins: [{ id: "omasizer", moveKeys: "SUPER + SHIFT" }] }).growKeys, "SUPER + CTRL + ALT + SHIFT")
// The menu shortcut can't be one of OmaSizer's arrows, and says which.
assert.strictEqual(ctx.ownConflict("SUPER + CTRL + ALT + LEFT", "SUPER + CTRL + ALT", "SUPER + SHIFT"), "OmaSizer: move between zones")
assert.strictEqual(ctx.ownConflict("SUPER + SHIFT + UP", "SUPER + CTRL + ALT", "SUPER + SHIFT"), "OmaSizer: grow across zones")
assert.strictEqual(ctx.ownConflict("SUPER + SHIFT + UP", "SUPER + CTRL + ALT", ""), null)
assert.strictEqual(ctx.ownConflict("SUPER + ALT + Z", "SUPER + CTRL + ALT", "SUPER + CTRL + ALT + SHIFT"), null)
// OmaSizer's own grow binds never count as taken.
const growBinds = [{ modmask: 77, key: "LEFT", description: "OmaSizer: grow across zones" }, { modmask: 77, key: "UP", description: "Something" }]
assert.strictEqual(ctx.moveConflict(growBinds, "SUPER + CTRL + ALT + SHIFT"), "Something")
assert.strictEqual(ctx.moveConflict(growBinds.slice(0, 1), "SUPER + CTRL + ALT + SHIFT"), null)

// A span fills the smallest box holding its first and last zone, in either order.
const quads = [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]]
assert.deepStrictEqual(plain(ctx.spanZone(quads, 0, 1)), [0, 0, 1, 0.5])
assert.deepStrictEqual(plain(ctx.spanZone(quads, 3, 0)), [0, 0, 1, 1])
assert.deepStrictEqual(plain(ctx.spanZone(quads, 2, 2)), [0, 0.5, 0.5, 0.5])
assert.strictEqual(ctx.spanZone(quads, 0, 4), null)
assert.strictEqual(ctx.zoneInside(quads[1], ctx.spanZone(quads, 0, 1)), true)
assert.strictEqual(ctx.zoneInside(quads[2], ctx.spanZone(quads, 0, 1)), false)

// The chooser's previews: near the shape of the windows, and as large as the zone lets all of them be.
const nearly = (got, want) => assert.ok(Math.abs(got - want) < 0.01, got + " is not " + want)
nearly(ctx.previewAspect([{ width: 600, height: 1000 }, { width: 600, height: 1000 }]), 0.6)
nearly(ctx.previewAspect([{ width: 500, height: 1000 }, { width: 1000, height: 500 }]), 1)
nearly(ctx.previewAspect([{ width: 100, height: 1000 }]), 0.5)
nearly(ctx.previewAspect([{ width: 3000, height: 100 }]), 2)
for (const none of [[], null, [{}], [{ width: 0, height: 5 }]]) nearly(ctx.previewAspect(none), 1.6)
const grid = (count, aspect, w, h) => plain(ctx.previewGrid(count, aspect, w, h, 12, 40, 10, 420))
assert.deepStrictEqual(grid(4, 0.55, 480, 880), { columns: 2, width: 217, height: 394 })   // tall windows, tall zone: two by two
assert.deepStrictEqual(grid(1, 1.6, 1500, 900), { columns: 1, width: 420, height: 262 })    // never longer than 420
assert.deepStrictEqual(grid(1, 0.5, 1500, 900), { columns: 1, width: 210, height: 420 })    // either way
assert.strictEqual(grid(4, 1.6, 1500, 400).columns, 4)                                      // a wide zone: one row
assert.strictEqual(grid(3, 1.6, 350, 900).columns, 1)                                       // wide windows, narrow zone: one column
for (const [count, aspect, w, h] of [[7, 0.55, 480, 880], [5, 1.6, 700, 380], [9, 1, 340, 880], [2, 2, 1500, 260]]) {
  const g = grid(count, aspect, w, h), rows = Math.ceil(count / g.columns)
  assert.ok(g.columns * (g.width + 12) + (g.columns - 1) * 10 <= w && rows * (g.height + 40) + (rows - 1) * 10 <= h, JSON.stringify(g))
}
assert.strictEqual(grid(3, 1, 20, 20).width, 1)
// Many tall windows on a small screen: smaller previews, rather than past its edge.
{ const g = grid(26, 0.5, 780, 434), rows = Math.ceil(26 / g.columns); assert.ok(g.width > 20 && rows * (g.height + 40) + (rows - 1) * 10 <= 434, JSON.stringify(g)) }
// The chooser fills its zone while the previews fit there, and grows into the screen, never past it, when not.
const chooser = (zone, count, aspect) => plain(ctx.chooserBox(zone, [10, 36, 1580, 954], count, aspect, 40, 70, 12, 40, 10, 420, 48, 160))
assert.deepStrictEqual(chooser([10, 36, 785, 954], 4, 1.6), [10, 36, 785, 954])
for (const zone of [[10, 950, 1580, 40], [10, 36, 1580, 40], [10, 36, 66, 954], [700, 500, 66, 40]])
  for (const count of [1, 4, 12, 40]) {
    const [x, y, w, h] = chooser(zone, count, 1.6), g = grid(count, 1.6, w - 40, h - 70), rows = Math.ceil(count / g.columns)
    assert.ok(x >= 10 && y >= 36 && x + w <= 1591 && y + h <= 991, JSON.stringify([zone, count, x, y, w, h]))
    assert.ok(x <= zone[0] && y <= zone[1] && x + w >= zone[0] + zone[2] - 1 && y + h >= zone[1] + zone[3] - 1)
    assert.ok(g.columns * (g.width + 12) + (g.columns - 1) * 10 <= w - 40 && rows * (g.height + 40) + (rows - 1) * 10 <= h - 70, JSON.stringify([zone, count, g]))
  }
assert.deepStrictEqual(plain(ctx.chooserBox([0, 0, 50, 40], null, 4, 1.6, 40, 70, 12, 40, 10, 420, 48, 160)), [0, 0, 50, 40])
// Up and Down go by row, in the same column, and round past the ends.
const rowMoves = (columns, count, down) => [...Array(count).keys()].map(i => ctx.previewRow(i, down, columns, count))
assert.deepStrictEqual(rowMoves(2, 4, true), [2, 3, 0, 1])
assert.deepStrictEqual(rowMoves(2, 4, false), [2, 3, 0, 1])
assert.deepStrictEqual(rowMoves(3, 5, true), [3, 4, 4, 0, 1])     // a shorter last row: its last one
assert.deepStrictEqual(rowMoves(3, 5, false), [3, 4, 4, 0, 1])
assert.deepStrictEqual(rowMoves(1, 3, true), [1, 2, 0])           // one column: one by one
assert.deepStrictEqual(rowMoves(1, 3, false), [2, 0, 1])
assert.deepStrictEqual(rowMoves(3, 3, true), [0, 1, 2])           // one row: stays
assert.strictEqual(ctx.previewRow(0, true, 2, 0), 0)

// The focused window counts only on the workspace shown; its address may come with or without 0x.
const shownWorkspace = {}
assert.strictEqual(ctx.focusedAddress({ address: "5a0", workspace: shownWorkspace }, shownWorkspace), "0x5a0")
assert.strictEqual(ctx.focusedAddress({ address: "0x5a0", workspace: shownWorkspace }, shownWorkspace), "0x5a0")
assert.strictEqual(ctx.focusedAddress({ address: "5a0", workspace: {} }, shownWorkspace), "")
assert.strictEqual(ctx.focusedAddress({ address: "5a0", workspace: null }, null), "")
assert.strictEqual(ctx.focusedAddress(null, shownWorkspace), "")

console.log("ok")
