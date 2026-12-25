-- lua test/hypr.test.lua
local M = dofile((arg[0]:match("^(.*)/test/[^/]+$") or ".") .. "/hypr/omasizer.lua")

local function window(x, y, w, h, extra)
  local win = { at = { x = x, y = y }, size = { x = w, y = h }, visible = true, mapped = true, hidden = false,
    floating = true, fullscreen = 0, tags = { "omarchy-floating-workspace" }, address = "0x" .. x,
    workspace = { id = 1, visible = true, special = false } }
  for k, v in pairs(extra or {}) do win[k] = v end
  return win
end

local a = window(100, 100, 400, 300)
assert(M.zone(a, 200, 200, 30, 10) == "content")
assert(M.zone(a, 200, 85, 30, 10) == "titlebar")
assert(M.zone(a, 495, 75, 30, 10) == "titlebar")   -- the buttons at the bar's right end
assert(M.zone(a, 95, 405, 30, 10) == "border")     -- bottom-left resize corner
assert(M.zone(a, 505, 200, 30, 10) == "border")
assert(M.zone(a, 515, 200, 30, 10) == nil)
assert(M.zone(a, 200, 65, 30, 10) == "border")     -- above the titlebar

assert(M.target({ a }, 200, 85, 30, 10) == a)
assert(select(2, M.target({ a }, 200, 85, 30, 10)) == "titlebar")
assert(select(2, M.target({ a }, 505, 405, 30, 10)) == "border")
assert(M.target({ a }, 200, 200, 30, 10) == nil)   -- right-clicks inside the window are the app's

-- A window above covering the titlebar wins; one below does not.
local b = window(150, 50, 400, 300)
assert(M.target({ a, b }, 200, 85, 30, 10) == nil)
assert(M.target({ b, a }, 200, 85, 30, 10) == a)

-- Tiled windows have no titlebar, but the gap around them is their border.
local tiled = window(100, 100, 400, 300, { floating = false, tags = {} })
assert(M.target({ tiled }, 200, 85, 30, 10) == nil)
assert(select(2, M.target({ tiled }, 200, 95, 30, 10)) == "border")
assert(select(2, M.target({ tiled }, 505, 200, 30, 10)) == "border")
assert(M.target({ tiled }, 200, 200, 30, 10) == nil)   -- inside, the click is the app's
assert(M.target({ a, tiled }, 200, 150, 30, 10) == nil)
-- Floating windows are drawn above tiled ones, whatever the list order.
assert(M.target({ tiled, a }, 200, 85, 30, 10) == a)
assert(M.target({ tiled, a }, 200, 95, 30, 10) == a)
local over = window(505, 100, 300, 300)
assert(M.target({ over, tiled }, 503, 200, 30, 10) == over)   -- both bands, the floating one wins
-- In the gap between two tiled windows, the nearer one takes the click, whatever the list order.
local left = window(100, 100, 400, 300, { floating = false, tags = {} })
local right = window(510, 100, 400, 300, { floating = false, tags = {} })
assert(M.target({ left, right }, 502, 200, 30, 10) == left)
assert(M.target({ right, left }, 502, 200, 30, 10) == left)
assert(M.target({ left, right }, 508, 200, 30, 10) == right)
assert(M.target({ right, left }, 508, 200, 30, 10) == right)
local full = window(0, 0, 1920, 1200, { fullscreen = 2 })
assert(M.target({ a, full }, 200, 85, 30, 10) == nil)
assert(M.target({ full, a }, 200, 85, 30, 10) == nil)  -- a fullscreen window is above floating ones, whatever the order

-- Floating windows without Omarchy's titlebar tag have a border band but no titlebar.
local plain = window(100, 100, 400, 300, { tags = {} })
assert(M.target({ plain }, 200, 85, 30, 10) == nil)
assert(M.target({ plain }, 200, 95, 30, 10) == plain)

-- Omarchy 4.6 gives a floating window on a tiled workspace a titlebar too, by the omarchy-titlebar tag.
local floated = window(100, 100, 400, 300, { tags = { "omarchy-titlebar*" } })
assert(select(2, M.target({ floated }, 200, 85, 30, 10)) == "titlebar")
-- Tiled, the same window has none.
assert(M.target({ window(100, 100, 400, 300, { floating = false, tags = { "omarchy-titlebar*" } }) }, 200, 85, 30, 10) == nil)

-- Windows on a workspace that isn't shown are skipped, though they report themselves visible.
local away = window(100, 100, 400, 300, { workspace = { id = 2, visible = false, special = false } })
assert(M.target({ away }, 200, 85, 30, 10) == nil)
assert(M.target({ window(100, 100, 400, 300, { pinned = true, workspace = { id = 2, visible = false } }) }, 200, 85, 30, 10) ~= nil)

-- Pinned windows and the shown special workspace stack above the rest, wherever they are listed.
local scratch = window(150, 50, 400, 300, { workspace = { id = -98, visible = true, special = true } })
assert(M.target({ scratch, a }, 200, 85, 30, 10) == nil)
-- There too a floating window is above a tiled one, whatever the list order: over its content and its edge.
local special = { id = -98, visible = true, special = true }
local above = window(100, 100, 400, 300, { workspace = special })
local under = window(50, 90, 900, 600, { floating = false, workspace = special })
assert(M.target({ above, under }, 200, 95, 30, 10) == above)
assert(M.target({ above, under }, 200, 85, 30, 10) == above)
assert(M.target({ under, above }, 200, 85, 30, 10) == above)
assert(M.target({ under, a }, 45, 300, 30, 10) == under)     -- and its tiled ones above the workspace behind it
local pip = window(150, 50, 400, 300, { pinned = true })
assert(M.target({ pip, scratch, a }, 200, 85, 30, 10) == nil)

-- An XWayland popup has no titlebar and no grab band; a titled XWayland window keeps both.
local popup = window(100, 100, 400, 300, { xwayland = true, tags = {} })
assert(M.target({ popup }, 200, 95, 30, 10) == nil)
assert(M.target({ window(100, 100, 400, 300, { xwayland = true }) }, 200, 85, 30, 10) ~= nil)

-- Hidden windows are skipped.
assert(M.target({ window(100, 100, 400, 300, { visible = false }) }, 200, 85, 30, 10) == nil)

-- The bar's reserved strip, on a 3200 x 2000 monitor at 5/3 scale (1920 x 1200 logical).
local mon = { x = 0, y = 0, width = 3200, height = 2000, scale = 5 / 3, transform = 0, reserved = { top = 26, left = 0, right = 0, bottom = 0 } }
assert(M.reserved_at(mon, 500, 10))
assert(not M.reserved_at(mon, 500, 26))
assert(not M.reserved_at(mon, 1919, 1199))
assert(M.reserved_at({ x = 1920, y = 0, width = 2000, height = 3200, scale = 5 / 3, transform = 1, reserved = { top = 0, left = 0, right = 30, bottom = 0 } }, 1920 + 1900, 500))

-- A press that turns into a drag (a border resize) is not a click.
assert(M.is_click({ x = 10, y = 10 }, { x = 14, y = 6 }))
assert(not M.is_click({ x = 10, y = 10 }, { x = 15, y = 10 }))
assert(not M.is_click({ x = 10, y = 10 }, { x = 10, y = 40 }))

-- Registering again changes only what differs, and unbinds only OmaSizer's own shortcut.
local calls = {}
hl = {
  bind = function(keys)
    calls[#calls + 1] = "bind " .. keys
    return { remove = function() calls[#calls + 1] = "remove " .. keys end }
  end,
  unbind = function(keys) calls[#calls + 1] = "unbind " .. keys end,
  dsp = { exec_cmd = function(command) return command end },
}
local function register(shortcut, move)
  calls = {}
  M.register(shortcut, nil, move)
  table.sort(calls)
  return table.concat(calls, ", ")
end
_G.omasizer_state, _G.omasizer_mouse = nil, nil
assert(register("SUPER + ALT + Z") == "bind SUPER + ALT + Z, bind mouse:273, bind mouse:273")
assert(register("SUPER + ALT + Z") == "")
assert(register("SUPER + CTRL + F5") == "bind SUPER + CTRL + F5, unbind SUPER + ALT + Z")
assert(register("") == "unbind SUPER + CTRL + F5")
assert(register("") == "")
assert(register("SUPER + O") == "bind SUPER + O")
-- The arrows: all four with the modifiers, swapped together.
assert(register("SUPER + O", "SUPER + CTRL + ALT") == "bind SUPER + CTRL + ALT + DOWN, bind SUPER + CTRL + ALT + LEFT, bind SUPER + CTRL + ALT + RIGHT, bind SUPER + CTRL + ALT + UP")
assert(register("SUPER + O", "SUPER + CTRL + ALT") == "")
assert(register("SUPER + O", "SUPER + SHIFT") == "bind SUPER + SHIFT + DOWN, bind SUPER + SHIFT + LEFT, bind SUPER + SHIFT + RIGHT, bind SUPER + SHIFT + UP, unbind SUPER + CTRL + ALT + DOWN, unbind SUPER + CTRL + ALT + LEFT, unbind SUPER + CTRL + ALT + RIGHT, unbind SUPER + CTRL + ALT + UP")
assert(register("SUPER + O", "") == "unbind SUPER + SHIFT + DOWN, unbind SUPER + SHIFT + LEFT, unbind SUPER + SHIFT + RIGHT, unbind SUPER + SHIFT + UP")
-- The grow arrows: bound and swapped on their own.
local function register_grow(move, grow)
  calls = {}
  M.register("SUPER + O", nil, move, nil, grow)
  table.sort(calls)
  return table.concat(calls, ", ")
end
assert(register_grow("SUPER + CTRL", "SUPER + CTRL + SHIFT") == "bind SUPER + CTRL + DOWN, bind SUPER + CTRL + LEFT, bind SUPER + CTRL + RIGHT, bind SUPER + CTRL + SHIFT + DOWN, bind SUPER + CTRL + SHIFT + LEFT, bind SUPER + CTRL + SHIFT + RIGHT, bind SUPER + CTRL + SHIFT + UP, bind SUPER + CTRL + UP")
assert(register_grow("SUPER + CTRL", "SUPER + CTRL + SHIFT") == "")
assert(register_grow("SUPER + CTRL", "") == "unbind SUPER + CTRL + SHIFT + DOWN, unbind SUPER + CTRL + SHIFT + LEFT, unbind SUPER + CTRL + SHIFT + RIGHT, unbind SUPER + CTRL + SHIFT + UP")
-- Old grow keys that become the new move keys are unbound before they are bound again.
register_grow("SUPER + CTRL", "SUPER + CTRL + SHIFT")
calls = {}
M.register("SUPER + O", nil, "SUPER + CTRL + SHIFT", nil, "")
assert(calls[#calls]:find("^bind SUPER %+ CTRL %+ SHIFT %+ ") and not table.concat(calls, ","):find("unbind[^,]*, bind[^,]*, unbind"))
register_grow("", "")
-- Grow keys that are the move keys are left unbound; moving keeps them.
assert(register_grow("SUPER + CTRL", "SUPER + CTRL") == "bind SUPER + CTRL + DOWN, bind SUPER + CTRL + LEFT, bind SUPER + CTRL + RIGHT, bind SUPER + CTRL + UP")
register_grow("", "")

-- Page Up and Page Down cycle a zone's windows: bound with the modifiers given, swapped and
-- dropped on their own, and taken away on unregistering.
local function register_cycle(cycle)
  calls = {}
  M.register("SUPER + O", nil, "", nil, "", cycle)
  table.sort(calls)
  return table.concat(calls, ", ")
end
assert(register_cycle("SUPER + CTRL + ALT") == "bind SUPER + CTRL + ALT + Next, bind SUPER + CTRL + ALT + Prior")
assert(register_cycle("SUPER + CTRL + ALT") == "")
assert(register_cycle("SUPER + ALT") == "bind SUPER + ALT + Next, bind SUPER + ALT + Prior, unbind SUPER + CTRL + ALT + Next, unbind SUPER + CTRL + ALT + Prior")
assert(register_cycle("") == "unbind SUPER + ALT + Next, unbind SUPER + ALT + Prior")
register_cycle("SUPER + ALT")
_G.omasizer_state.owner = "cycler"
calls = {}
M.unregister("cycler")
assert(table.concat(calls, ","):find("unbind SUPER %+ ALT %+ Prior") and table.concat(calls, ","):find("unbind SUPER %+ ALT %+ Next"))
_G.omasizer_state, _G.omasizer_mouse = nil, nil
M.register("SUPER + O", nil, "")

-- Old keys go before new ones are bound, so a shortcut that was an old arrow key survives the change.
register("SUPER + O", "SUPER + SHIFT")
calls = {}
M.register("SUPER + SHIFT + LEFT", nil, "")
assert(calls[#calls] == "bind SUPER + SHIFT + LEFT")

-- Unregistering removes its keys, but only for the service instance that owns the binds.
-- The right-click hook stays bound (unbinding it would take the user's own right-click binds too) but goes inert.
_G.omasizer_state = nil
calls = {}
M.register("SUPER + O", nil, "SUPER + SHIFT", "old")
M.register("SUPER + O", nil, "SUPER + SHIFT", "new", "SUPER + CTRL")
calls = {}
M.unregister("old")
assert(#calls == 0 and _G.omasizer_state ~= nil)
M.unregister("new")
table.sort(calls)
assert(table.concat(calls, ", ") == "unbind SUPER + CTRL + DOWN, unbind SUPER + CTRL + LEFT, unbind SUPER + CTRL + RIGHT, unbind SUPER + CTRL + UP, unbind SUPER + O, unbind SUPER + SHIFT + DOWN, unbind SUPER + SHIFT + LEFT, unbind SUPER + SHIFT + RIGHT, unbind SUPER + SHIFT + UP")
assert(_G.omasizer_state == nil)
M.unregister("new")                                  -- twice is harmless
calls = {}
M.register("", nil, "", "again")
assert(#calls == 0)                                  -- registering again doesn't bind the right-click twice
assert(_G.omasizer_unregister == M.unregister)       -- the service unloads through it, with no file needed

-- After an update, a hook an earlier version bound is neither bound twice nor left behind.
_G.omasizer_state, _G.omasizer_mouse = { mouse = true, owner = "v120", shortcut = "", move = "" }, nil
calls = {}
M.register("", nil, "", "v120")
assert(#calls == 0)
M.unregister("v120")
assert(table.concat(calls, ", ") == "unbind mouse:273")
calls = {}
M.register("", nil, "", "v121")
assert(table.concat(calls, ", ") == "bind mouse:273, bind mouse:273")

-- A right-press OmaSizer claims is kept from the app; any other passes through.
local press
local cursor = { x = 200, y = 85 }
hl = {
  bind = function(keys, fn, opts) if keys == "mouse:273" and not (opts and opts.release) then press = fn end end,
  get_cursor_pos = function() return cursor end,
  get_config = function(name) return name == "plugin.hyprbars.bar_height" and 30 or 0 end,
  get_windows = function() return { a } end,
  get_monitor_at = function() return mon end,
  get_layers = function() return {} end,
}
_G.omasizer_state, _G.omasizer_mouse = nil, nil
M.register("", nil)
assert(press().pass_event == false)                  -- titlebar
cursor = { x = 200, y = 200 }
assert(press().pass_event == true)                   -- inside the window: the app's
cursor = { x = 200, y = 85 }
M.register("", { titlebar = false, border = true })
assert(press().pass_event == true)                   -- titlebar right-clicks turned off
M.register("", nil)
local high = window(100, 40, 400, 300)              -- its titlebar runs under the bar (10..40)
hl.get_windows = function() return { high } end
cursor = { x = 200, y = 20 }
assert(press().pass_event == true)                   -- on the bar: the bar's
cursor = { x = 200, y = 30 }
assert(press().pass_event == false)                  -- below the bar: still OmaSizer's

-- An overlay that takes the keyboard over the titlebar gets the click.
hl.get_layers = function() return { { mapped = true, layer = 3, interactivity = 1, x = 0, y = 0, w = 1920, h = 1200 } } end
assert(press().pass_event == true)
hl.get_layers = function() return { { mapped = true, layer = 2, interactivity = 0, x = 0, y = 0, w = 1920, h = 1200 } } end
assert(press().pass_event == false)                  -- the bar's full-screen layer takes no keyboard
-- Whatever fails inside, the click is passed on, never swallowed.
hl.get_cursor_pos = function() return nil end
assert(press().pass_event == true)
hl.get_cursor_pos = function() error("boom") end
assert(press().pass_event == true)
hl.get_cursor_pos = function() return cursor end
hl.get_windows = function() error("boom") end
assert(press().pass_event == true)
hl.get_windows = function() return { high } end
assert(press().pass_event == false)
M.unregister(nil)
assert(press().pass_event == true)                   -- unregistered: the hook claims nothing

-- The release opens the menu, and a window that closed in between makes it do nothing, without an error.
local release, summoned
hl.bind = function(keys, fn, opts) if keys == "mouse:273" and opts and opts.release then release = fn end end
hl.exec_cmd = function(cmd) summoned = cmd end
hl.get_windows = function() return { a } end
cursor = { x = 200, y = 85 }
_G.omasizer_state, _G.omasizer_mouse = nil, nil
M.register("", nil)
assert(press().pass_event == false)
release()
assert(summoned and summoned:find('"zone":"titlebar"'))
-- A window between sizes (an animation, fractional scaling) still opens the menu.
summoned = nil
a.size = { x = 400.5, y = 300.25 }
assert(press().pass_event == false)
release()
assert(summoned and summoned:find('"width":400,"height":300'))
summoned = nil
assert(press().pass_event == false)
a.size = nil
release()
assert(summoned == nil)
hl = nil

-- Dragging: a floating window that moves along with the pointer is being dragged, until the
-- pointer moves on and leaves it clearly behind. Near the top of its monitor the pointer is
-- reported, "away" once it leaves there, and "drop" where the window was let go there.
local top = { x = 0, y = 0, name = "DP-1" }
local drag, dragged = {}, window(500, 500, 400, 300)
local function look(wx, wy, cx, cy, size)
  dragged.at, dragged.size = { x = wx, y = wy }, size or { x = 400, y = 300 }
  return M.drag_step(drag, dragged, { x = cx, y = cy }, top)
end
assert(look(500, 500, 600, 480) == nil)              -- the first look has nothing to compare
assert(look(500, 500, 650, 480) == nil and not drag.dragging)  -- the pointer moves alone
assert(look(550, 400, 700, 380) == "start:0x500,500,500,400,300,1" and drag.dragging)  -- together, far from the top, from where it was
local first, second = look(550, 100, 700, 80)
assert(first == "at:0x500,700,80,DP-1" and second == nil)
assert(look(550, 100, 700, 80) == nil and drag.dragging)       -- held still: nothing new, still dragging
assert(look(551, 101, 701.6, 81.2) == "at:0x500,701,81,DP-1")  -- fractions of a pixel are rounded down
-- Hyprland can leave the window a step behind a pointer that has just stopped: still dragging.
assert(look(551, 101, 706, 84) == nil and drag.dragging)
assert(look(551, 101, 706, 84) == nil and drag.dragging)
assert(look(563, 112, 713, 91) == "at:0x500,713,91,DP-1")     -- and it catches up with the next move
assert(look(600, 1100, 750, 1079) == "away:0x500")   -- back down, far from the top
assert(look(640, 100, 790, 79) == "at:0x500,790,79,DP-1")
-- Let go: the pointer moves on alone, and once clearly away, the window is dropped where it was held.
assert(look(640, 100, 800, 90) == nil and drag.dragging)
assert(look(640, 100, 900, 300) == "drop:0x500,790,79,DP-1" and not drag.dragging)
assert(look(640, 100, 950, 300) == nil)
-- Let go, and the pointer moves on a little on two looks in a row while the window stays: dropped
-- where it was held, long before the pointer is clearly away.
drag = {}
look(500, 500, 600, 480)
assert(look(550, 400, 650, 380) == "start:0x500,500,500,400,300,1")
assert(look(640, 100, 740, 80) == "at:0x500,740,80,DP-1")
assert(look(640, 100, 741, 81) == nil and drag.dragging)       -- a pixel or two: still holding it
assert(look(640, 100, 743, 82) == nil and drag.dragging)       -- three: once is not enough
assert(look(640, 100, 743, 82) == nil and drag.dragging)       -- stopped: no news
assert(look(640, 100, 744, 84) == "drop:0x500,740,80,DP-1" and not drag.dragging)
-- Let go just after a last step together, and away within one look: dropped where it was held.
drag = {}
look(500, 500, 600, 480)
look(550, 100, 650, 80)
assert(look(560, 100, 660, 80) == "at:0x500,660,80,DP-1")
assert(look(563, 102, 760, 300) == "drop:0x500,660,80,DP-1" and not drag.dragging)
dragged = window(500, 500, 400, 300)
drag = {}
look(500, 500, 600, 480)
look(550, 400, 700, 380)
look(640, 100, 790, 79)
look(640, 100, 800, 90)
assert(look(640, 100, 900, 300) == "drop:0x500,790,79,DP-1")
assert(look(640, 100, 950, 300) == nil)
-- Pulled away fast, the window lags too far behind the pointer to tell at first: the drag still
-- starts from the place it left. Moved by something else meanwhile, it starts from there.
do
  local fast, w = {}, window(12, 68, 400, 300)
  local function see(wx, wy, cx, cy)
    w.at = { x = wx, y = wy }
    return M.drag_step(fast, w, { x = cx, y = cy }, top)
  end
  assert(see(12, 68, 262, 353) == nil)
  assert(see(12, 68, 262, 353) == nil)
  assert(see(48, 392, 330, 700) == nil and not fast.dragging)
  assert(see(148, 492, 430, 800) == "start:0x12,12,68,400,300,1" and fast.dragging)
  fast = {}
  see(12, 68, 262, 353)
  assert(see(300, 400, 262, 353) == nil)                      -- placed, the pointer still
  assert(see(340, 440, 302, 393) == "start:0x12,300,400,400,300,1")
end
-- Down a long strip of layouts, past the band it opened in, it is still told; far below it, not.
drag = {}
dragged = window(500, 500, 400, 300)
look(500, 500, 600, 480)
look(500, 100, 600, 80)
assert(look(500, 420, 600, 400) == "at:0x500,600,400,DP-1")
assert(look(500, 720, 600, 700) == "at:0x500,600,700,DP-1")
assert(look(500, 1120, 600, 1100) == "away:0x500")
drag = {}
dragged = window(500, 500, 400, 300)
look(640, 100, 950, 300)
-- Let go out of the band: the drag just ends.
assert(look(690, 400, 1000, 600) == "start:0x500,640,100,400,300,1")
assert(look(690, 400, 1100, 700) == "end:0x500" and not drag.dragging)
-- A drag that starts in the band says so first, then where it is.
assert(look(740, 400, 1150, 380) == nil and not drag.dragging)
assert(look(740, 400, 1150, 380) == nil and not drag.dragging)  -- at rest there
first, second = look(790, 50, 1200, 30)
assert(first == "start:0x500,740,400,400,300,1" and second == "at:0x500,1200,30,DP-1")
-- After a drop OmaSizer moves the window, the pointer staying put: that ends a drag too.
assert(look(12, 68, 1200, 30) == "end:0x500" and not drag.dragging)
-- The window catching up a little with a pointer that has just stopped is still held.
drag = {}
look(500, 500, 600, 480)
look(500, 180, 600, 160)
look(500, 29, 600, 0)
assert(look(500, 20, 600, 0) == "at:0x500,600,0,DP-1" and drag.dragging)
assert(look(500, 90, 600, 70) == "at:0x500,600,70,DP-1")
assert(look(500, 90, 600, 70) == nil)
assert(look(500, 99, 600, 70) == "end:0x500")                  -- long stopped: something else moved it
-- A resize moving the window's corner with the pointer is no drag, and resizing ends one.
drag = {}
look(500, 500, 500, 500)
assert(look(450, 450, 450, 450, { x = 450, y = 350 }) == nil and not drag.dragging)
drag = {}
look(500, 500, 600, 480)
look(550, 100, 650, 80)
assert(look(560, 100, 660, 80, { x = 390, y = 300 }) == "end:0x500" and not drag.dragging)
-- Nor is a tiled window, one on a special workspace, or a pinned or fullscreen one.
for _, extra in ipairs({ { floating = false }, { workspace = { id = -98, special = true, visible = true } }, { pinned = true }, { fullscreen = 1 } }) do
  drag = {}
  dragged = window(500, 500, 400, 300, extra)
  look(500, 500, 600, 480)
  assert(look(550, 100, 650, 80) == nil and not drag.dragging)
end
-- One on a named workspace, whose id is negative, is dragged like any other.
drag = {}
dragged = window(500, 500, 400, 300, { workspace = { id = -1337, special = false, visible = true } })
look(500, 500, 600, 480)
first, second = look(550, 100, 650, 80)
assert(first == "start:0x500,500,500,400,300,-1337" and second == "at:0x500,650,80,DP-1")
-- Another window taking focus mid-drag ends it.
drag = {}
dragged = window(500, 500, 400, 300)
look(500, 500, 600, 480)
look(550, 100, 650, 80)
assert(drag.dragging)
assert(M.drag_step(drag, window(10, 10, 100, 100), { x = 650, y = 80 }, top) == "end:0x500")
assert(M.drag_step(drag, nil, nil, nil) == nil)
-- The pointer's monitor goes with it; the band is measured from that monitor's top.
drag = {}
dragged = window(5000, 500, 400, 300)
local right = { x = 4800, y = 300, name = "eDP-1" }
M.drag_step(drag, dragged, { x = 5100, y = 480 }, right)
dragged.at = { x = 5050, y = 340 }
first, second = M.drag_step(drag, dragged, { x = 5150, y = 320 }, right)
assert(first == "start:0x5000,5000,500,400,300,1" and second == "at:0x5000,5150,320,eDP-1")

-- The watch starts with the snap bar, stops without it, and is never started twice.
local timers, focused = {}, {}
hl = {
  on = function(event, fn)
    assert(event == "window.active")
    focused[#focused + 1] = fn
    return { remove = function() end }
  end,
  bind = function() end,
  unbind = function() end,
  dsp = { exec_cmd = function(command) return command end },
  timer = function(fn, opts)
    local t = { fn = fn, timeout = opts.timeout, enabled = true }
    function t:set_enabled(on) self.enabled = on end
    timers[#timers + 1] = t
    return t
  end,
}
_G.omasizer_state, _G.omasizer_mouse, _G.omasizer_drag = nil, nil, nil
M.register("", nil, "", "snap", "", "")
assert(#timers == 0 and _G.omasizer_drag == nil)    -- off: nothing runs
M.register("", nil, "", "snap", "", "", true)
assert(#timers == 2 and timers[1].enabled and not timers[2].enabled)
M.register("", nil, "", "snap", "", "", true)
assert(#timers == 2 and #focused == 1)
-- The timers call whichever look the latest load left, and it looks only with the snap bar on.
assert(type(_G.omasizer_drag_look) == "function")
do
  local called, real = 0, _G.omasizer_drag_focus
  _G.omasizer_drag_focus = function() called = called + 1 end
  focused[1]()
  assert(called == 1)
  _G.omasizer_drag_focus = real
end
local events = {}
hl.get_cursor_pos = function() return { x = 10, y = 10 } end
hl.get_monitor_at = function() return top end
hl.get_active_window = function() return nil end
hl.dispatch = function(event) events[#events + 1] = event end
hl.dsp.event = function(text) return text end
timers[1].fn()
assert(#events == 0 and not timers[2].enabled)
-- A window without the focus gets it as its titlebar is pressed, and is looked at right then: by
-- the next look it has left its place.
do
  local active = window(10, 10, 100, 100)
  local at = { x = 700, y = 480 }
  hl.get_cursor_pos = function() return at end
  hl.get_active_window = function() return active end
  timers[1].fn()
  active = window(500, 500, 400, 300)
  focused[1]()
  active.at, at = { x = 500, y = 420 }, { x = 700, y = 400 }
  timers[1].fn()
  assert(events[1] == "omasizer_drag:start:0x500,500,500,400,300,1", events[1])
  -- Dragged, only the fast timer looks, also when the settings change meanwhile: two looks with no
  -- frame between them would take the window for let go.
  assert(timers[2].enabled and not timers[1].enabled)
  M.register("", nil, "", "snap", "", "", true)
  assert(timers[2].enabled and not timers[1].enabled)
  -- Hyprland focuses the window it lets go of: the drag is over. Grabbed again before the pointer
  -- moves off it, it leaves the place it was let go at.
  events = {}
  focused[1]()
  assert(#events == 1 and events[1] == "omasizer_drag:end:0x500" and timers[1].enabled and not timers[2].enabled, events[1])
  focused[1]()
  assert(#events == 1)                               -- focused at rest: no news
  timers[1].fn()
  active.at, at = { x = 500, y = 120 }, { x = 700, y = 100 }
  timers[1].fn()
  assert(events[2] == "omasizer_drag:start:0x500,500,420,400,300,1" and events[3] == "omasizer_drag:at:0x500,700,100,DP-1", events[2])
  at = { x = 712, y = 90 }
  focused[1]()                                       -- let go near the top: dropped where the pointer is by now
  assert(events[4] == "omasizer_drag:drop:0x500,712,90,DP-1" and #events == 4, events[4])
  active.at, at = { x = 500, y = 420 }, { x = 700, y = 400 }
  timers[1].fn()
  events = {}
  -- Another window getting it ends the drag.
  local held = active
  active = window(10, 10, 100, 100)
  focused[1]()
  assert(events[1] == "omasizer_drag:end:" .. held.address and timers[1].enabled and not timers[2].enabled)
  hl.get_active_window = function() return nil end
  timers[1].fn()
  events = {}
end
M.register("", nil, "", "snap", "", "", false)
assert(not timers[1].enabled and not timers[2].enabled)
M.register("", nil, "", "snap", "", "", true)
assert(#timers == 2 and #focused == 1 and timers[1].enabled)
M.unregister("snap")
assert(not timers[1].enabled)
_G.omasizer_drag, _G.omasizer_drag_look, _G.omasizer_drag_focus = nil, nil, nil
hl = nil

print("ok")
