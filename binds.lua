-- Two direction vocabularies, one meaning each — never make the same action
-- reachable from both, because that is how keys start multiplying:
--
--   HJKL = geometry: two dimensions between neighbours.
--          bare = focus · SHIFT = move/swap · CTRL = resize · ALT = into a group.
--          Four layers is the limit. New geometry work belongs inside a layout-aware
--          dispatcher on these keys, never on a fresh letter.
--
--   FBNP = sequence: one dimension, forward/back through an ordered line.
--          A sequence has only two directions, so one modifier layer carries two
--          objects (N/P and F/B). bare = jump · SHIFT = move the object · ALT = container level.
--
-- Neither geometry nor sequence (a plain toggle) gets one bare single key.

local terminal = "kitty"
local workspaces = require("workspaces")

-- A visible special workspace takes precedence over the monitor's regular workspace.
local function activeWorkspace()
  return workspaces.active()
end

-- ══════════════════════════════════════════════════════════════
-- Hyprland 原生快捷键（窗口/工作区/布局管理）
-- ══════════════════════════════════════════════════════════════

-- Launch & window controls
-- T = terminal.
hl.bind("SUPER + T", hl.dsp.exec_cmd(terminal), { description = "Open terminal" })
-- Close mirrors SUPER + Q (the launcher): same key with Shift, like SUPER + Z / SUPER + SHIFT + Z.
-- Keep Ctrl+C and Ctrl+Shift+C available to applications.
hl.bind("SUPER + SHIFT + Q", hl.dsp.window.close(), { description = "Close window" })
hl.bind("SUPER + Space", hl.dsp.window.float({ action = "toggle" }), { description = "Toggle floating" })
-- Fullscreen sits on Z because F now steps through workspaces on the sequence axis.
hl.bind("SUPER + Z", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }), { description = "Toggle fullscreen" })
hl.bind("SUPER + SHIFT + Z", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }), { description = "Toggle maximized" })
hl.bind("SUPER + SHIFT + Space", hl.dsp.window.pseudo({ action = "toggle" }), { description = "Toggle pseudotiling" })
-- Pin toggles visibility across workspaces on this monitor; the window must be floating.
-- Shift keeps the P family together: P = previous window, Alt+P = previous group tab.
hl.bind("SUPER + SHIFT + P", hl.dsp.window.pin(), { description = "Pin floating window" })

-- Set the tiled algorithm on the current workspace only.
local function setLayout(layout)
  return function()
    workspaces.set_layout(activeWorkspace(), layout)
  end
end
-- Move focus
local function layoutAction(actions)
  return function()
    local workspace = activeWorkspace()
    local window = hl.get_active_window()
    if not workspace or not window or window.floating then return end
    local message = actions[workspace.tiled_layout]
    if message then hl.dispatch(hl.dsp.layout(message)) end
  end
end

local function focusDirection(direction, next)
  return function()
    local workspace = activeWorkspace()
    local window = hl.get_active_window()
    if workspace and workspace.tiled_layout == "monocle" and window and not window.floating then
      hl.dispatch(hl.dsp.layout(next and "cyclenext" or "cycleprev"))
    elseif workspace and workspace.tiled_layout == "scrolling" and window and not window.floating
        and (direction == "l" or direction == "r") then
      hl.dispatch(hl.dsp.layout("focus " .. direction))
    else
      hl.dispatch(hl.dsp.focus({ direction = direction }))
    end
  end
end
hl.bind("SUPER + H", focusDirection("l", false), { description = "Focus left" })
hl.bind("SUPER + L", focusDirection("r", true),  { description = "Focus right" })
hl.bind("SUPER + K", focusDirection("u", false), { description = "Focus up" })
hl.bind("SUPER + J", focusDirection("d", true),  { description = "Focus down" })

-- Sequence axis: N/P visit tiled and floating windows, including inactive
-- monocle tiles. Group tabs retain their separate Alt+N/P bindings.
hl.bind("SUPER + N", function() workspaces.cycle_window(true) end,  { description = "Focus next window" })
hl.bind("SUPER + P", function() workspaces.cycle_window(false) end, { description = "Focus previous window" })

-- Tab is deliberately left unbound for window cycling: cyclenext only filters by
-- tiled/floating, so "rotate the windows stacked here" has no native expression
-- and is not worth a geometric side channel. N/P is the universal tour.

-- Sway-style adjustment mode: release Super, then keep both hands on the keyboard.
-- Remember only the address; never keep window userdata after a window closes.
local floatAdjustmentTarget
local function leaveFloatAdjustment()
  floatAdjustmentTarget = nil
  hl.dispatch(hl.dsp.submap("reset"))
end

local function adjustFloat(x, y, resize)
  return function()
    local window = hl.get_active_window()
    -- Mouse focus changes or closing the target must not move another window.
    if not window or not window.floating or window.address ~= floatAdjustmentTarget then
      leaveFloatAdjustment()
      return
    end
    local options = { x = x, y = y, relative = true }
    hl.dispatch(resize and hl.dsp.window.resize(options) or hl.dsp.window.move(options))
  end
end

hl.define_submap("float-adjust", function()
  for _, direction in ipairs({
    { key = "H", x = -1, y = 0,  move = "Move floating window left",  resize = "Shrink floating window width" },
    { key = "J", x = 0,  y = 1,  move = "Move floating window down",  resize = "Shrink floating window height" },
    { key = "K", x = 0,  y = -1, move = "Move floating window up",    resize = "Grow floating window height" },
    { key = "L", x = 1,  y = 0,  move = "Move floating window right", resize = "Grow floating window width" },
  }) do
    hl.bind(direction.key, adjustFloat(direction.x * 20, direction.y * 20, false),
      { repeating = true, description = direction.move })
    -- Keep the existing Ctrl+HJKL resize semantics: K grows height, J shrinks it.
    hl.bind("CTRL + " .. direction.key, adjustFloat(direction.x * 10, -direction.y * 10, true),
      { repeating = true, description = direction.resize })
  end
  hl.bind("Return", leaveFloatAdjustment, { description = "Exit float adjustment" })
  hl.bind("Escape", leaveFloatAdjustment, { description = "Exit float adjustment" })
  -- Unrelated typing must not reach the application while adjusting its window.
  hl.bind("catchall", function() end, { description = "Ignore unbound keys" })
end)

-- R = reshape: floating adjustment, or change the tiled layout's orientation.
-- Enter focuses the master, Shift+Enter promotes to master.
local reshapeLayout = layoutAction({ dwindle = "togglesplit", master = "orientationnext" })
hl.bind("SUPER + R", function()
  local window = hl.get_active_window()
  if not window or not window.floating then
    reshapeLayout()
    return
  end
  floatAdjustmentTarget = window.address
  hl.dispatch(hl.dsp.submap("float-adjust"))
  hl.notification.create({
    text = "Float: H/J/K/L move | Ctrl resize | Enter/Esc exit",
    timeout = 6000,
  })
end, { description = "Adjust float or reshape layout" })
hl.bind("SUPER + Return", layoutAction({ master = "focusmaster previous" }), { description = "Focus master window" })
hl.bind("SUPER + SHIFT + Return", layoutAction({ master = "swapwithmaster master" }), { description = "Swap with master window" })
-- W = width preset; Shift reverses the cycle. Only scrolling has column presets.
hl.bind("SUPER + W", layoutAction({ scrolling = "colresize +conf" }), { description = "Next scrolling column width" })
hl.bind("SUPER + SHIFT + W", layoutAction({ scrolling = "colresize -conf" }), { description = "Previous scrolling column width" })

-- Direct layout selection.
hl.bind("SUPER + ALT + D", setLayout("dwindle"),   { description = "Select dwindle layout" })
hl.bind("SUPER + ALT + M", setLayout("master"),    { description = "Select master layout" })
hl.bind("SUPER + ALT + S", setLayout("scrolling"), { description = "Select scrolling layout" })
hl.bind("SUPER + ALT + O", setLayout("monocle"),   { description = "Select monocle layout" })

-- D = Down, E = East; Shift reverses the next dwindle split direction.
hl.bind("SUPER + D", layoutAction({ dwindle = "preselect d" }),       { description = "Preselect split down" })
hl.bind("SUPER + SHIFT + D", layoutAction({ dwindle = "preselect u" }), { description = "Preselect split up" })
hl.bind("SUPER + E", layoutAction({ dwindle = "preselect r" }),       { description = "Preselect split right" })
hl.bind("SUPER + SHIFT + E", layoutAction({ dwindle = "preselect l" }), { description = "Preselect split left" })
hl.bind("SUPER + ALT + Space", layoutAction({ dwindle = "preselect none" }), { description = "Clear split preselection" })

-- Scrolling columns form a one-dimensional line, so column order is a sequence
-- operation: Shift+F/B move the column forward/back. X, O and W stay on their own
-- keys because they are verbs without a direction.
-- Scrolling consume pulls the next column's FIRST window; expel extracts THIS column's
-- LAST window. promote extracts the FOCUSED window.
hl.bind("SUPER + SHIFT + F", layoutAction({ scrolling = "swapcol r" }), { description = "Swap scrolling column right" })
hl.bind("SUPER + SHIFT + B", layoutAction({ scrolling = "swapcol l" }), { description = "Swap scrolling column left" })
hl.bind("SUPER + X", layoutAction({ scrolling = "consume" }),           { description = "Consume window into column" })
hl.bind("SUPER + SHIFT + X", layoutAction({ scrolling = "expel" }),     { description = "Expel window from column" })
hl.bind("SUPER + O", layoutAction({ scrolling = "promote" }),           { description = "Promote window to column" })
hl.bind("SUPER + SHIFT + O", layoutAction({ scrolling = "center" }),    { description = "Center scrolling column" })

-- Repeat pixel movement for floats. Tiled swaps fire once per keypress.
local function bindMove(key, direction, x, y, label)
  local chord = "SUPER + SHIFT + " .. key
  hl.bind(chord, function()
    local window = hl.get_active_window()
    if not window or window.floating then return end
    local workspace = activeWorkspace()
    if workspace and workspace.tiled_layout == "monocle" then return end
    hl.dispatch(hl.dsp.window.swap({ direction = direction }))
  end, { description = "Swap tiled window " .. label })
  hl.bind(chord, function()
    local window = hl.get_active_window()
    if window and window.floating then
      hl.dispatch(hl.dsp.window.move({ x = x, y = y, relative = true }))
    end
  end, { repeating = true, description = "Move floating window " .. label })
end
bindMove("H", "l", -20, 0, "left")
bindMove("L", "r", 20, 0, "right")
bindMove("K", "u", 0, -20, "up")
bindMove("J", "d", 0, 20, "down")

-- Groups: G toggles the whole group; Alt+G takes only the current tab out.
hl.bind("SUPER + G", hl.dsp.group.toggle(), { description = "Toggle window group" })
hl.bind("SUPER + ALT + G", hl.dsp.window.move({ out_of_group = "right" }), { description = "Move window out of group" })
-- Tabs are a sequence too, and Alt is the container level: the same grammar as
-- Alt+HJKL for moving a window into a group. Tabs need their own keys because
-- cycle_next stops at group members instead of walking through them.
hl.bind("SUPER + ALT + N", hl.dsp.group.next(), { description = "Next group tab" })
hl.bind("SUPER + ALT + P", hl.dsp.group.prev(), { description = "Previous group tab" })
for _, direction in ipairs({ { "H", "left" }, { "J", "down" }, { "K", "up" }, { "L", "right" } }) do
  hl.bind("SUPER + ALT + " .. direction[1], hl.dsp.window.move({ into_group = direction[2] }),
    { description = "Move window into group " .. direction[2] })
end

-- Resize (repeat)
local function resizeWidth(direction)
  return function()
    local window = hl.get_active_window()
    if not window then return end
    local workspace = activeWorkspace()
    if not window.floating and workspace and workspace.tiled_layout == "scrolling" then
      -- Column resizing refits the viewport, so the rightmost column can grow too.
      hl.dispatch(hl.dsp.layout(direction > 0 and "colresize +0.05" or "colresize -0.05"))
    else
      hl.dispatch(hl.dsp.window.resize({ x = direction * 10, y = 0, relative = true }))
    end
  end
end
hl.bind("SUPER + CTRL + H", resizeWidth(-1), { repeating = true, description = "Shrink window width" })
hl.bind("SUPER + CTRL + L", resizeWidth(1),  { repeating = true, description = "Grow window width" })
hl.bind("SUPER + CTRL + K", hl.dsp.window.resize({ x = 0,   y = 10,  relative = true }), { repeating = true, description = "Grow window height" })
hl.bind("SUPER + CTRL + J", hl.dsp.window.resize({ x = 0,   y = -10, relative = true }), { repeating = true, description = "Shrink window height" })

-- Numbers: focus; Shift = bring the window with you; Ctrl = send it and stay.
for workspace = 1, 10 do
  local key = tostring(workspace % 10)
  hl.bind("SUPER + " .. key, hl.dsp.focus({ workspace = workspace }),
    { description = "Focus workspace " .. workspace })
  hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ workspace = workspace, follow = true }),
    { description = "Move window to workspace " .. workspace })
  hl.bind("SUPER + CTRL + " .. key, hl.dsp.window.move({ workspace = workspace, follow = false }),
    { description = "Send window to workspace " .. workspace })
end
-- Sequence axis, container level: F/B step through existing workspaces.
-- History is a stack rather than a sequence, so going back keeps its own key.
hl.bind("SUPER + F", hl.dsp.focus({ workspace = "e+1" }),     { description = "Focus next workspace" })
hl.bind("SUPER + B", hl.dsp.focus({ workspace = "e-1" }),     { description = "Focus previous workspace" })
hl.bind("SUPER + grave", hl.dsp.focus({ workspace = "previous" }), { description = "Focus last workspace" })

-- Special workspace (scratchpad)
hl.bind("SUPER + S", hl.dsp.workspace.toggle_special("magic"),       { description = "Toggle scratchpad workspace" })
hl.bind("SUPER + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }), { description = "Move window to scratchpad" })

-- Scroll workspaces
hl.bind("SUPER + mouse_down", hl.dsp.focus({ workspace = "e+1" }), { description = "Focus next workspace" })
hl.bind("SUPER + mouse_up",   hl.dsp.focus({ workspace = "e-1" }), { description = "Focus previous workspace" })

-- Mouse window management
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(),   { mouse = true, description = "Drag window" })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize window" })

-- Monitors by index: focus; Shift sends the window; Ctrl carries the workspace.
for _, monitor in ipairs({ { "comma", "-1", "previous" }, { "period", "+1", "next" } }) do
  local key, target, label = monitor[1], monitor[2], monitor[3]
  hl.bind("SUPER + " .. key, hl.dsp.focus({ monitor = target }),
    { description = "Focus " .. label .. " monitor" })
  hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ monitor = target, follow = false }),
    { description = "Send window to " .. label .. " monitor" })
  hl.bind("SUPER + CTRL + " .. key, hl.dsp.workspace.move({ monitor = target }),
    { description = "Move workspace to " .. label .. " monitor" })
end

-- ══════════════════════════════════════════════════════════════
-- 外部程序命令（启动器 / 工具）
-- ══════════════════════════════════════════════════════════════

-- Application launcher (Q); Super+T launches the terminal.
hl.bind("SUPER + Q", hl.dsp.exec_cmd("quickshell ipc -c nullshell call launcher toggle"), { description = "Toggle launcher" })

-- Screenshot (region select → annotate with satty → copy or save)
local screenshotArea = [[sh -c 'geometry=$(slurp) || exit 0; [ -n "$geometry" ] || exit 0; umask 077; pictures=$(xdg-user-dir PICTURES 2>/dev/null) || pictures=; dir=${pictures:-"$HOME/Pictures"}/Screenshots; mkdir -p -- "$dir"; escaped=$(printf "%s" "$dir" | sed "s/%/%%/g"); grim -t png -g "$geometry" - | satty -f - --output-filename "$escaped/Screenshot-$(date +%Y%m%d-%H%M%S-%N)-$$.png" --copy-command "wl-copy --type image/png"']]
local screenshotAll = "sh -c 'grim -t png - | wl-copy --type image/png'"
-- A = area; Shift+A = all.
hl.bind("SUPER + A", hl.dsp.exec_cmd(screenshotArea), { description = "Capture and annotate region" })
hl.bind("SUPER + SHIFT + A", hl.dsp.exec_cmd(screenshotAll), { description = "Copy full-screen screenshot" })

-- Clipboard history
-- Use a compact font and explicit terminal dimensions for the floating picker.
hl.bind("SUPER + V", hl.dsp.exec_cmd(terminal .. " --class clipse -o font_size=11 -o initial_window_width=100c -o initial_window_height=30c -e clipse"),
  { description = "Open clipboard history" })

-- Lock and end the UWSM-managed session
hl.bind("SUPER + M",         hl.dsp.exec_cmd("nullshell lock"), { description = "Lock screen" })
hl.bind("SUPER + SHIFT + M", hl.dsp.exec_cmd("uwsm stop"),      { description = "Log out of session" })

-- ══════════════════════════════════════════════════════════════
-- 媒体 / 硬件控制键
-- ══════════════════════════════════════════════════════════════

-- Volume (repeat; speaker controls work while locked, mic mute stays unlocked-only)
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true, description = "Raise volume" })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true, description = "Lower volume" })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, description = "Toggle speaker mute" })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { description = "Toggle microphone mute" })

-- Brightness (repeat; allowed while locked)
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -e3 -n2 set 3%+"), { locked = true, repeating = true, description = "Increase brightness" })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e3 -n2 set 3%-"), { locked = true, repeating = true, description = "Decrease brightness" })

-- Media controls (locked)
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true, description = "Next track" })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Play or pause media" })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Play or pause media" })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true, description = "Previous track" })
