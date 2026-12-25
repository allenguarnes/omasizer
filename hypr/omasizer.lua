-- OmaSizer for Hyprland: a keyboard shortcut (Super + Alt + Z by default) opens
-- the menu for the focused window, a right-click on a floating window's
-- titlebar (its buttons included) or its resize border opens it at the cursor
-- for that window, and modifiers with an arrow key (Super + Ctrl + Alt by
-- default) move the focused window to the next zone of its layout, and other
-- modifiers with an arrow (Super + Ctrl + Alt + Shift by default) grow it across zones.
--
-- OmaSizer's shell service loads this file with `hyprctl eval` when the shell
-- starts and after every config reload, first setting `omasizer_shortcut` to
-- the shortcut to bind, or "" for none, `omasizer_clicks` to which right-clicks
-- open the menu, `omasizer_move` to the modifiers for the arrows, or "" for
-- none, and `omasizer_grow` to the modifiers that grow, or "" for none. Loaded from
-- bindings.lua instead, the defaults apply. It also sets
-- `omasizer_owner`, a token of the service instance; with `omasizer_unload` set to
-- that token instead, the file removes everything it bound, if that instance still owns it. Loading it again only changes what differs.
-- With `omasizer_snap` true it also watches for a floating window being dragged, for the snap bar.

local M = {}

M.DEFAULT_SHORTCUT = "SUPER + ALT + Z"
-- Marks the binding in `hyprctl binds`, so the service can tell it from others; Presets.js uses the same text.
M.DESCRIPTION = "OmaSizer: open the menu"
M.DEFAULT_MOVE = "SUPER + CTRL + ALT"
M.MOVE_DESCRIPTION = "OmaSizer: move between zones"
M.DEFAULT_GROW = "SUPER + CTRL + ALT + SHIFT"
M.GROW_DESCRIPTION = "OmaSizer: grow across zones"
M.ARROWS = { LEFT = "left", RIGHT = "right", UP = "up", DOWN = "down" }
M.CYCLE_DESCRIPTION = "OmaSizer: cycle windows in a zone"
-- Page Up and Page Down, by the names Hyprland binds them with.
M.CYCLE_KEYS = { Prior = "prev", Next = "next" }

-- Omarchy 4.6 gives every floating window a titlebar, on any workspace, through this tag;
-- before that only windows on a floating workspace had one, and carried the second.
local TITLEBAR_TAG = "omarchy-titlebar"
local WORKSPACE_TAG = "omarchy-floating-workspace"

local function has_tag(window, tag)
  for _, t in ipairs(window.tags or {}) do
    if t == tag or t == tag .. "*" then
      return true
    end
  end
  return false
end

-- The part of a window a point lands on: "content", "titlebar", "border", or nil.
-- The titlebar is drawn above the window's reported position; the border band
-- reaches `grab` past the titlebar and the content.
function M.zone(window, x, y, bar, grab)
  local left, top = window.at.x, window.at.y
  local right, bottom = left + window.size.x, top + window.size.y

  if x >= left and x < right and y >= top and y < bottom then
    return "content"
  elseif x >= left and x < right and y >= top - bar and y < top then
    return "titlebar"
  elseif x >= left - grab and x < right + grab and y >= top - bar - grab and y < bottom + grab then
    return "border"
  end
end

-- How high a window stacks, as Hyprland's own hit test orders them: pinned windows,
-- then the shown special workspace, then fullscreen ones, then floating ones, which
-- Hyprland lists bottom to top, then tiled ones, which it always draws below those. A
-- fullscreen window counts above every floating one, whatever the list order, so a
-- right-click in a fullscreen app is never taken for a titlebar's. On the special
-- workspace too, tiled windows are below the floating ones.
local function stack_tier(window)
  if window.pinned then
    return 3
  elseif window.workspace and window.workspace.special then
    return (window.floating or (window.fullscreen or 0) ~= 0) and 2 or 1.75
  elseif (window.fullscreen or 0) ~= 0 then
    return 1.5
  elseif not window.floating then
    return 0.5
  end
  return 1
end

-- How far the point is from the window, squared; 0 inside it.
local function distance(window, x, y)
  local dx = math.max(window.at.x - x, 0, x - (window.at.x + window.size.x))
  local dy = math.max(window.at.y - y, 0, y - (window.at.y + window.size.y))
  return dx * dx + dy * dy
end

-- The window whose titlebar or border is under the point, and which of the two, if
-- no window above it covers the point. Only windows on a shown workspace (or pinned)
-- count: windows on other workspaces still report themselves visible.
function M.target(windows, x, y, bar, grab)
  local hit, hit_zone, hit_tier, hit_distance = nil, nil, 0, math.huge

  for _, window in ipairs(windows) do
    local shown = window.pinned or (window.workspace and window.workspace.visible)
    if shown and window.visible and window.mapped and not window.hidden then
      local floating = window.floating and window.fullscreen == 0
      local tiled = not window.floating and window.fullscreen == 0
      local titled = floating and (has_tag(window, TITLEBAR_TAG) or has_tag(window, WORKSPACE_TAG))
      -- XWayland popups and tooltips are floating windows too; only titled ones get the grab band.
      -- A tiled window's band is the gap around it, where Hyprland resizes it too.
      local banded = tiled or (floating and (titled or not window.xwayland))
      local zone = M.zone(window, x, y, titled and bar or 0, banded and grab or 0)
      local tier = stack_tier(window)
      -- Tiled windows never overlap, but their bands meet in the gap between them: the
      -- nearer window takes the click there.
      local away = distance(window, x, y)
      if zone and (tier > hit_tier or (tier == hit_tier and (not tiled or away <= hit_distance))) then
        hit, hit_zone, hit_tier, hit_distance = window, zone, tier, away
      end
    end
  end

  if hit and hit_zone ~= "content" then
    return hit, hit_zone
  end
end

-- Whether the point is in the monitor's reserved edge, where the bar sits above any window.
-- shortcut: other layers (dock, notifications) are not checked, since Hyprland only gives their full-size boxes, not where they take clicks.
function M.reserved_at(monitor, x, y)
  local r = monitor.reserved
  if type(r) ~= "table" then
    return false
  end
  local rotated = monitor.transform % 2 == 1
  local width = (rotated and monitor.height or monitor.width) / monitor.scale
  local height = (rotated and monitor.width or monitor.height) / monitor.scale
  return x < monitor.x + (r.left or 0) or x >= monitor.x + width - (r.right or 0)
    or y < monitor.y + (r.top or 0) or y >= monitor.y + height - (r.bottom or 0)
end

-- Whether a layer that takes the keyboard (a launcher, a menu, a panel, OmaSizer's own
-- overlay) covers the point: the click is that layer's, whatever titlebar lies under it.
-- The bar and notifications take no keyboard and span the screen, so they can't be told apart.
function M.overlay_at(layers, x, y)
  for _, l in ipairs(layers) do
    if l.mapped and l.layer >= 2 and (l.interactivity or 0) ~= 0
        and x >= l.x and x < l.x + l.w and y >= l.y and y < l.y + l.h then
      return true
    end
  end
  return false
end

-- How far the pointer may travel between press and release for a right-click to count as one.
M.CLICK_SLOP = 4

function M.is_click(press, release)
  return math.abs(release.x - press.x) <= M.CLICK_SLOP and math.abs(release.y - press.y) <= M.CLICK_SLOP
end

-- The snap bar. Hyprland tells nobody that a window is being dragged: Omarchy's titlebars start
-- their drags themselves, past any bind, and the left button's state can't be read. So a timer
-- looks: a floating window that moves along with the pointer is being dragged, and stays dragged
-- until the pointer moves on and leaves it behind. Hyprland can leave a dragged window a step
-- behind a pointer that has just stopped, so only a pointer clearly away from where it held the
-- window has let go of it. The shell hears of it as Hyprland "custom" events:
--   omasizer_drag:start:<address>,<x>,<y>,<w>,<h>,<workspace> a drag began, of the window that was there
--   omasizer_drag:at:<address>,<x>,<y>,<monitor>  the window went with the pointer, near the top
--   omasizer_drag:away:<address>                  it went down out of there
--   omasizer_drag:drop:<address>,<x>,<y>,<monitor> it was let go near the top, there
--   omasizer_drag:end:<address>                   the drag ended any other way
M.DRAG_IDLE = 120 -- ms between looks while nothing is dragged
M.DRAG_POLL = 33 -- and while something is
M.DRAG_BAND = 240 -- how far below the top of its monitor the pointer is reported
M.DRAG_REACH = 1000 -- and, once it has been, still is: past the longest strip of layouts, at any scale
M.DRAG_SLOP = 12 -- how far apart the window's and the pointer's moves may be, for a drag to start
M.DRAG_DRIFT = 24 -- how far the pointer may get from where it held the window, still holding it
M.DRAG_STILL = 3 -- how far the pointer may move on two looks in a row with the window staying, still holding it

local function draggable(window)
  return window and window.at and window.size and window.floating and (window.fullscreen or 0) == 0
    and not window.pinned and window.workspace and not window.workspace.special
    and (tonumber(window.workspace.id) or 0) ~= 0 -- a named workspace's is negative
end

local function forget_drag(drag, address)
  drag.address, drag.dragging, drag.reported, drag.held = address, false, false, nil
  drag.still, drag.px, drag.py, drag.went = 0, nil, nil, false
  drag.rest_x, drag.rest_y, drag.rest_ws, drag.ws = nil, nil, nil, nil
end

-- The pointer's place as the events give it, near enough to the top of its monitor to be told; or nil.
local function told_at(drag, cursor, monitor)
  if monitor and cursor.y - monitor.y <= (drag.reported and M.DRAG_REACH or M.DRAG_BAND) then
    return string.format("%d,%d,%s", math.floor(cursor.x), math.floor(cursor.y), tostring(monitor.name or ""))
  end
end

-- One look: `drag` keeps what the last one saw. Returns the events to send, if any: at most two.
function M.drag_step(drag, window, cursor, monitor)
  local was = drag.dragging and drag.address or nil
  if not draggable(window) or not cursor then
    forget_drag(drag, nil)
    return was and ("end:" .. was) or nil
  end
  local x, y, w, h = window.at.x, window.at.y, window.size.x, window.size.y
  if drag.address ~= window.address then
    forget_drag(drag, window.address)
    drag.ws = window.workspace.id
    drag.x, drag.y, drag.w, drag.h, drag.cx, drag.cy = x, y, w, h, cursor.x, cursor.y
    return was and ("end:" .. was) or nil
  end
  local dx, dy, mx, my = x - drag.x, y - drag.y, cursor.x - drag.cx, cursor.y - drag.cy
  local resized = math.abs(w - drag.w) > 1 or math.abs(h - drag.h) > 1
  local moved = math.abs(dx) + math.abs(dy) > 0.5
  local pointed = math.abs(mx) + math.abs(my) > 0.5
  drag.x, drag.y, drag.w, drag.h, drag.cx, drag.cy = x, y, w, h, cursor.x, cursor.y
  -- Whether the pointer was moving at the look before this one.
  local went = drag.went
  drag.went = pointed
  local ws = drag.ws or window.workspace.id
  drag.ws = window.workspace.id
  local started = nil
  if not drag.dragging then
    -- Where the window last stood still. Pulled away fast, it can be too far behind the pointer
    -- for the first look or two to tell a drag, and has left its place by the one that does.
    if not (moved and pointed) or resized then
      drag.rest_x, drag.rest_y, drag.rest_ws = x, y, window.workspace.id
    elseif not drag.rest_x then
      drag.rest_x, drag.rest_y, drag.rest_ws = x - dx, y - dy, ws
    end
    if not (moved and pointed and not resized and math.abs(dx - mx) <= M.DRAG_SLOP and math.abs(dy - my) <= M.DRAG_SLOP) then
      return nil
    end
    drag.dragging, drag.reported, drag.held = true, false, nil
    -- Where the window was before the drag: the place it leaves.
    started = string.format("start:%s,%d,%d,%d,%d,%d", drag.address,
      math.floor(drag.rest_x + 0.5), math.floor(drag.rest_y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5),
      math.floor(tonumber(drag.rest_ws) or 0))
  elseif resized or (moved and not pointed and not (went and math.abs(dx) <= M.DRAG_DRIFT and math.abs(dy) <= M.DRAG_DRIFT)) then
    -- Resized, or moved by something else: no drag any more. A little way, just after the pointer
    -- stopped, is the window catching up with it.
    forget_drag(drag, drag.address)
    return "end:" .. was
  else
    -- Let go, once the pointer is clearly away from where it held the window: whether the window
    -- stayed, or took a last step with it before it was let go and went on alone.
    local let_go = pointed and (math.abs(cursor.x - x - drag.gx) > M.DRAG_DRIFT or math.abs(cursor.y - y - drag.gy) > M.DRAG_DRIFT)
    -- Or once the pointer moves on two looks in a row and the window stays. Dragged, the window can
    -- miss the last move before a look, but Hyprland catches it up on the next one, a frame later
    -- at most, so it never stays behind a pointer that goes on moving.
    if not let_go and not moved and pointed and drag.px
      and (math.abs(cursor.x - drag.px) >= M.DRAG_STILL or math.abs(cursor.y - drag.py) >= M.DRAG_STILL) then
      drag.still = (drag.still or 0) + 1
      let_go = drag.still >= 2
    end
    if let_go then
      local held = drag.held
      forget_drag(drag, drag.address)
      return held and ("drop:" .. was .. "," .. held) or ("end:" .. was)
    end
    if not moved then
      return nil
    end
  end
  -- The window went with the pointer: where the pointer holds it now.
  drag.gx, drag.gy = cursor.x - x, cursor.y - y
  drag.still, drag.px, drag.py = 0, cursor.x, cursor.y
  drag.held = told_at(drag, cursor, monitor)
  if drag.held then
    drag.reported = true
    local at = "at:" .. drag.address .. "," .. drag.held
    if started then
      return started, at
    end
    return at
  end
  if drag.reported then
    drag.reported = false
    return "away:" .. drag.address
  end
  return started
end

-- Hyprland runs this from its timers, as long as the config lasts. It reads only globals, and
-- the timers call whichever look the latest load of this file left, so a new one takes over.
local function drag_look()
  local drag, state = _G.omasizer_drag, _G.omasizer_state
  if not drag then
    return
  end
  local ok, first, second = pcall(function()
    if not (state and state.snap) then
      return M.drag_step(drag, nil, nil, nil)
    end
    local cursor = hl.get_cursor_pos()
    local monitor = cursor and hl.get_monitor_at(cursor.x, cursor.y)
    return M.drag_step(drag, hl.get_active_window(), cursor, monitor)
  end)
  for _, message in ipairs(ok and { first, second } or {}) do
    pcall(hl.dispatch, hl.dsp.event("omasizer_drag:" .. message))
  end
  -- Looking often only while something is dragged, and then with that timer alone: two looks a
  -- moment apart, with no frame between them, would take a window held for one let go.
  local fast = drag.dragging == true
  if drag.fast and drag.fast_on ~= fast then
    drag.fast_on = fast
    if pcall(function() drag.fast:set_enabled(fast) end) or not fast then
      pcall(function() drag.idle:set_enabled(not fast) end)
    end
  end
end

local function drag_tick()
  local look = _G.omasizer_drag_look
  if look then
    look()
  end
end

-- A look when a window gets the focus. The one already watched is left to the timers, unless it is
-- dragged: Hyprland focuses the window it lets go of, and nothing else focuses one meanwhile. That
-- drag is over then, and the next look sees the window afresh: grabbed again before the pointer
-- moves off it, it leaves the place it was let go at. The pointer is where it was let go right
-- now, and can have gone into another zone since the last look.
local function drag_focus()
  local drag = _G.omasizer_drag
  local ok, window = pcall(hl.get_active_window)
  if not (drag and ok and window) then
    return
  end
  if window.address ~= drag.address then
    drag_tick()
  elseif drag.dragging then
    local held = drag.held
    pcall(function()
      local cursor = hl.get_cursor_pos()
      held = told_at(drag, cursor, hl.get_monitor_at(cursor.x, cursor.y))
    end)
    local over = (held and "drop:" or "end:") .. drag.address .. (held and "," .. held or "")
    forget_drag(drag, nil)
    pcall(hl.dispatch, hl.dsp.event("omasizer_drag:" .. over))
    drag_tick()
  end
end

-- The timers start once, and stop while the snap bar is off.
function M.watch_drags(on)
  _G.omasizer_drag_look, _G.omasizer_drag_focus = drag_look, drag_focus
  local drag = _G.omasizer_drag
  if on and not drag then
    drag = { dragging = false, fast_on = false }
    _G.omasizer_drag = drag
    drag.idle = hl.timer(drag_tick, { timeout = M.DRAG_IDLE, type = "repeat" })
    drag.fast = hl.timer(drag_tick, { timeout = M.DRAG_POLL, type = "repeat" })
    drag.fast:set_enabled(false)
    -- And a look as soon as a window gets the focus: pressing the titlebar of one without it gives
    -- it that, and by the timer's next look the window may have left its place.
    pcall(function()
      drag.focus = hl.on("window.active", function()
        -- The one the latest load of this file left, as for the timers.
        if _G.omasizer_drag_focus then
          _G.omasizer_drag_focus()
        end
      end)
    end)
  elseif drag then
    if not on then
      forget_drag(drag, nil)
    end
    drag.fast_on = on == true and drag.dragging == true
    pcall(function() drag.idle:set_enabled(on == true and not drag.fast_on) end)
    pcall(function() drag.fast:set_enabled(drag.fast_on) end)
  end
end

local function config_number(name, fallback)
  local ok, value = pcall(hl.get_config, name)
  value = ok and tonumber(value) or nil
  return value or fallback
end

-- A right-press OmaSizer claims is kept from the app under it (which would open
-- its own context menu) and from Hyprland's border resize; any other right-press
-- passes through. The menu opens on the release, so the release is swallowed too.
local pressed

local function claim_press()
  -- Unregistered, the hook stays bound but claims nothing (see M.unregister).
  if not _G.omasizer_state then
    return nil
  end
  local cursor = hl.get_cursor_pos()
  if not cursor or M.overlay_at(hl.get_layers(), cursor.x, cursor.y) then
    return nil
  end
  local bar = config_number("plugin.hyprbars.bar_height", 30)
  local grab = config_number("general.border_size", 0)

  local ok, resize_on_border = pcall(hl.get_config, "general.resize_on_border")
  if ok and resize_on_border then
    grab = grab + config_number("general.extend_border_grab_area", 0)
  end

  local monitor = hl.get_monitor_at(cursor.x, cursor.y)
  local window, zone
  if not (monitor and M.reserved_at(monitor, cursor.x, cursor.y)) then
    window, zone = M.target(hl.get_windows(), cursor.x, cursor.y, bar, grab)
  end
  local clicks = (_G.omasizer_state or {}).clicks or {}
  if window and clicks[zone] ~= false then
    return { window = window, zone = zone, x = cursor.x, y = cursor.y }
  end
end

-- This bind consumes the press unless told to pass it, and a callback that fails tells
-- Hyprland nothing, which would swallow every right-click. So any error passes it on.
local function on_right_press()
  local ok, press = pcall(claim_press)
  pressed = ok and press or nil
  return { pass_event = pressed == nil }
end

local function open_menu(press)
  local cursor = hl.get_cursor_pos()
  if not cursor or not M.is_click(press, cursor) then
    return
  end

  -- Every value is a number, a fixed word, or Hyprland's hex address, so the JSON needs no escaping.
  local window = press.window
  local payload = string.format('{"address":"%s","zone":"%s","x":%d,"y":%d,"width":%d,"height":%d}',
    window.address, press.zone, math.floor(press.x), math.floor(press.y), math.floor(window.size.x), math.floor(window.size.y))
  hl.exec_cmd("omarchy-shell shell summon omasizer '" .. payload .. "'")
end

-- The window may have closed since the press; whatever fails, the menu just doesn't open.
local function on_right_release()
  local press = pressed
  pressed = nil
  if press then
    pcall(open_menu, press)
  end
end

-- Hyprland keeps this table until its config reloads, which also drops these binds.
-- `clicks` maps "titlebar" and "border" to false to leave those right-clicks alone.
local function bind_arrows(modifiers, action, description)
  for key, direction in pairs(M.ARROWS) do
    hl.bind(modifiers .. " + " .. key, hl.dsp.exec_cmd("omarchy-shell shell summon omasizer '{\"" .. action .. "\":\"" .. direction .. "\"}'"),
      { description = description })
  end
end

local function bind_cycle(modifiers)
  for key, direction in pairs(M.CYCLE_KEYS) do
    hl.bind(modifiers .. " + " .. key, hl.dsp.exec_cmd("omarchy-shell shell summon omasizer '{\"cycle\":\"" .. direction .. "\"}'"),
      { description = M.CYCLE_DESCRIPTION })
  end
end

local function unbind_cycle(modifiers)
  if modifiers and modifiers ~= "" then
    for key in pairs(M.CYCLE_KEYS) do
      hl.unbind(modifiers .. " + " .. key)
    end
  end
end

local function unbind_arrows(modifiers)
  if modifiers and modifiers ~= "" then
    for key in pairs(M.ARROWS) do
      hl.unbind(modifiers .. " + " .. key)
    end
  end
end

function M.register(shortcut, clicks, move, owner, grow, cycle, snap)
  local state = _G.omasizer_state or {}
  _G.omasizer_state = state
  state.clicks = clicks
  state.owner = owner
  state.snap = snap == true
  if state.snap or _G.omasizer_drag then
    M.watch_drags(state.snap)
  end

  -- Bound once per Hyprland config (a reload drops it); unregistering leaves it bound but inert.
  -- state.mouse marks a hook bound by OmaSizer 1.2.0 or earlier, still loaded after an update.
  if not _G.omasizer_mouse and not state.mouse then
    -- The press handler decides per click whether the app gets it.
    hl.bind("mouse:273", on_right_press)
    hl.bind("mouse:273", on_right_release, { non_consuming = true, release = true, transparent = true, ignore_mods = true })
    _G.omasizer_mouse = true
  end
  -- The service unloads through this, so unloading works even once the plugin's files are gone.
  _G.omasizer_unregister = M.unregister

  -- Every old key is unbound before any new one is bound, so a new shortcut that was an old arrow key survives.
  -- Only keys this file bound are ever unbound; the service never passes one that is in use.
  move = move or ""
  grow = grow or ""
  -- The modifiers for Page Up and Page Down: the move modifiers, or "" when something else has those keys.
  cycle = cycle or ""
  -- The same modifiers can't do both: moving keeps them.
  if grow == move then
    grow = ""
  end
  local new_shortcut, new_move, new_grow = state.shortcut ~= shortcut, state.move ~= move, state.grow ~= grow
  local new_cycle = state.cycle ~= cycle
  if new_shortcut and state.shortcut and state.shortcut ~= "" then
    hl.unbind(state.shortcut)
  end
  if new_move then
    unbind_arrows(state.move)
  end
  if new_grow then
    unbind_arrows(state.grow)
  end
  if new_cycle then
    unbind_cycle(state.cycle)
  end
  if new_shortcut then
    if shortcut ~= "" then
      hl.bind(shortcut, hl.dsp.exec_cmd("omarchy-shell shell toggle omasizer"), { description = M.DESCRIPTION })
    end
    state.shortcut = shortcut
  end
  -- The overlay runs moves and grows: it holds the layouts, and opens nothing for them.
  if new_move then
    if move ~= "" then
      bind_arrows(move, "move", M.MOVE_DESCRIPTION)
    end
    state.move = move
  end
  if new_grow then
    if grow ~= "" then
      bind_arrows(grow, "grow", M.GROW_DESCRIPTION)
    end
    state.grow = grow
  end
  if new_cycle then
    if cycle ~= "" then
      bind_cycle(cycle)
    end
    state.cycle = cycle
  end
end

-- Remove every bind this file made. A service that is going away calls it with its own
-- token; if a newer service has registered since, the binds are that one's and stay.
function M.unregister(owner)
  local state = _G.omasizer_state
  if not state or state.owner ~= owner then
    return
  end
  -- Never Keybind:remove(): it removes every bind on the same keys, and calling it on the
  -- second, already removed one crashes Hyprland 0.56 (a null dereference in keybindRemove).
  -- The right-click hook is not unbound: that would also remove a plain right-click bind of
  -- the user's own. With no state it claims nothing, and the next config reload drops it.
  -- An earlier version's hook can't go inert, so that one is unbound as it always was.
  if state.mouse then
    hl.unbind("mouse:273")
  end
  if state.shortcut and state.shortcut ~= "" then
    hl.unbind(state.shortcut)
  end
  unbind_arrows(state.move)
  unbind_arrows(state.grow)
  unbind_cycle(state.cycle)
  _G.omasizer_state = nil
  if _G.omasizer_drag then
    M.watch_drags(false)
  end
end

if hl and hl.bind and _G.omasizer_unload then
  M.unregister(_G.omasizer_unload)
  -- Cleared, so a later load of this file without the service registers again.
  _G.omasizer_unload = nil
elseif hl and hl.bind then
  local shortcut = _G.omasizer_shortcut
  if shortcut == nil then
    shortcut = M.DEFAULT_SHORTCUT
  end
  local move = _G.omasizer_move
  if move == nil then
    move = M.DEFAULT_MOVE
  end
  local grow = _G.omasizer_grow
  if grow == nil then
    grow = M.DEFAULT_GROW
  end
  local cycle = _G.omasizer_cycle
  if cycle == nil then
    cycle = move
  end
  M.register(shortcut, _G.omasizer_clicks, move, _G.omasizer_owner, grow, cycle, _G.omasizer_snap == true)
end

return M
