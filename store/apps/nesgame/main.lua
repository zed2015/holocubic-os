-- HoloCubic OS (240x240) nesgame: ClocTeck flat nes.so API frontend.
-- ClocTeck Lua 5.5 contract: lv_* globals, tmr.create, key.on, file.listdir, APP.stop().
-- No physical keys: hc_event.c synthesizes key.LEFT/RIGHT/UP/DOWN/HOME from tilt.
-- HOME LONG_START (2.5s forward tilt) is firmware-forced exit; ignored here.

local prev = rawget(_G, "NES_GAME_APP")
if prev and prev.stop then
  pcall(function() prev.stop() end)
end

APP = { VERSION = "1.0.0-nesgame" }
_G.NES_GAME_APP = APP

local W, H = 240, 240
local ROM_DIR = "/sd/nes"
local METRICS_PATH = "/sd/apps/nesgame/metrics.json"
local TICK_MS = 40
local METRICS_MS = 500
local A_PULSE_MS = 140
local DOUBLE_HOME_MS = 550

local root = lv_scr_act()

-- Required flat API: pcall(require, "nes"); show explicit error on failure, never crash.
local ok, nes = pcall(require, "nes")
local load_error = ""
if not ok or type(nes) ~= "table" then
  local global_nes = rawget(_G, "nes")
  if type(global_nes) == "table" then
    nes = global_nes
    ok = true
  else
    nes = nil
    load_error = "nes.so missing: /sd/modules/nes.so (require: " .. tostring(nes) .. ")"
  end
end

local roms = {}
local selected = 1
local started = false
local running = false
local current_rom = ""
local frames = 0
local fps = 0.0
local target_fps = 60
local last_frames = 0
local last_fps_ms = millis()
local last_metrics_ms = 0
local last_home_short_ms = 0
local a_pulse_until_ms = 0
local last_mask = -1
local last_error = load_error
local stopped = false
local ticker = nil
local hud_label = nil
local tick_count = 0        -- 便于诊断：tick 是否仍在被主循环调度
local emu_paused = false   -- nes.state().paused 镜像，供 metrics 观测冻结/恢复
local diag = { task_exited = false, task_generation = 0, push_errors = 0,
  last_push_rc = 0, last_frame_ms = 0, now_ms = 0 }

local held = { LEFT = false, RIGHT = false, UP = false, DOWN = false }

local DEFAULT_BTN = {
  A = 1 << 0, B = 1 << 1, SELECT = 1 << 2, START = 1 << 3,
  UP = 1 << 4, DOWN = 1 << 5, LEFT = 1 << 6, RIGHT = 1 << 7,
}

local function s(value, fallback)
  if value == nil then return fallback or "" end
  return tostring(value)
end

local function fmt(value, decimals)
  local n = tonumber(value) or 0
  return string.format("%." .. tostring(decimals) .. "f", n)
end

local function btn(name)
  if nes then
    local v = nes["BTN_" .. name]
    if type(v) == "number" then return v end
  end
  return DEFAULT_BTN[name] or 0
end

local function player_one()
  if nes and nes.PLAYER_1 ~= nil then return nes.PLAYER_1 end
  return 0
end

local function json_quote(text)
  return '"' .. tostring(text or ""):gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", " ") .. '"'
end

local function write_metrics()
  local obj = {
    id = "nesgame",
    rom = current_rom,
    selected_rom = (roms[selected] and roms[selected].path) or "",
    started = started,
    running = running,
    frames = frames,
    fps = fmt(fps, 2),
    target_fps = target_fps,
    rom_count = #roms,
    last_error = last_error,
    updated_ms = millis(),
    ticks = tick_count,
    emu_paused = emu_paused and true or false,
    emu_task_exited = diag.task_exited and true or false,
    emu_task_gen = diag.task_generation,
    emu_push_errors = diag.push_errors,
    emu_last_push_rc = diag.last_push_rc,
    emu_last_frame_ms = diag.last_frame_ms,
    emu_now_ms = diag.now_ms,
  }
  local body
  if sjson and sjson.encode then
    local ok_enc, encoded = pcall(sjson.encode, obj)
    if ok_enc and type(encoded) == "string" then body = encoded end
  end
  if not body then
    -- 拆成表 + table.concat，避免超长 '..' 拼接链抬高解析器嵌套深度
    -- （Lua 解析器 enterlevel 上限 LUAI_MAXCCALLS，设备上为 100）。
    local parts = {
      '{"id":"nesgame"',
      ',"rom":' .. json_quote(obj.rom),
      ',"selected_rom":' .. json_quote(obj.selected_rom),
      ',"started":' .. (started and "true" or "false"),
      ',"running":' .. (running and "true" or "false"),
      ',"frames":' .. tostring(frames),
      ',"fps":' .. obj.fps,
      ',"target_fps":' .. tostring(target_fps),
      ',"rom_count":' .. tostring(#roms),
      ',"last_error":' .. json_quote(last_error),
      ',"updated_ms":' .. tostring(obj.updated_ms),
      ',"ticks":' .. tostring(tick_count),
      ',"emu_paused":' .. (emu_paused and "true" or "false"),
      ',"emu_task_exited":' .. (diag.task_exited and "true" or "false"),
      ',"emu_task_gen":' .. tostring(diag.task_generation),
      ',"emu_push_errors":' .. tostring(diag.push_errors),
      ',"emu_last_push_rc":' .. tostring(diag.last_push_rc),
      ',"emu_last_frame_ms":' .. tostring(diag.last_frame_ms),
      ',"emu_now_ms":' .. tostring(diag.now_ms) .. "}",
    }
    body = table.concat(parts)
  end
  if file and file.putcontents then
    pcall(function() file.putcontents(METRICS_PATH, body) end)
  end
end

local function scan_roms()
  roms = {}
  if not file or not file.listdir then
    last_error = "file.listdir unavailable"
    return 0
  end
  local ok_list, entries = pcall(function() return file.listdir(ROM_DIR) end)
  if not ok_list or type(entries) ~= "table" then
    last_error = "cannot list " .. ROM_DIR .. ": " .. s(entries, "unknown")
    return 0
  end
  for i = 1, #entries do
    local e = entries[i]
    local name = nil
    local path = nil
    local is_dir = false
    if type(e) == "table" then
      name = s(e.name or e.filename, "")
      path = s(e.path, "")
      is_dir = e.is_dir == true
    elseif type(e) == "string" then
      name = e
    end
    if name:lower():match("%.nes$") and not is_dir then
      if path == "" then path = ROM_DIR .. "/" .. name end
      roms[#roms + 1] = { name = name:gsub("%.[nN][eE][sS]$", ""), path = path }
    end
  end
  table.sort(roms, function(a, b) return a.name:lower() < b.name:lower() end)
  if #roms > 0 then
    if selected < 1 then selected = 1 end
    if selected > #roms then selected = #roms end
  else
    selected = 1
  end
  return #roms
end

-- LVGL 8 的 lv_obj_create() 默认带主题内边距且 SCROLLABLE：子 label 会被挤出/裁剪，
-- 只显示一条横向滚动条。所有纯布局容器统一清掉这两项，坐标按绝对像素走。
local function make_box(parent, x, y, w, h, bg, border_w, border_color, radius)
  local box = lv_obj_create(parent)
  if lv_obj_clear_flag and rawget(_G, "LV_OBJ_FLAG_SCROLLABLE") then
    lv_obj_clear_flag(box, LV_OBJ_FLAG_SCROLLABLE)
  end
  if lv_obj_clear_flag and rawget(_G, "LV_OBJ_FLAG_CLICKABLE") then
    lv_obj_clear_flag(box, LV_OBJ_FLAG_CLICKABLE)
  end
  if lv_obj_set_style_pad_all then lv_obj_set_style_pad_all(box, 0, 0) end
  lv_obj_set_pos(box, x, y)
  lv_obj_set_size(box, w, h)
  lv_obj_set_style_bg_color(box, bg or 0x102030, 0)
  lv_obj_set_style_border_width(box, border_w or 0, 0)
  if border_color then lv_obj_set_style_border_color(box, border_color, 0) end
  lv_obj_set_style_radius(box, radius or 0, 0)
  return box
end

local function add_label(parent, x, y, w, h, text, color, font)
  local lbl = lv_label_create(parent)
  lv_obj_set_pos(lbl, x, y)
  lv_obj_set_size(lbl, w, h)
  lv_label_set_text(lbl, text)
  lv_obj_set_style_text_color(lbl, color, 0)
  lv_obj_set_style_text_font(lbl, font or LV_FONT_MONTSERRAT_12, 0)
  return lbl
end

local function build_selector_ui(status_text)
  hud_label = nil
  pcall(function() lv_obj_clean(root) end)

  local header = make_box(root, 0, 0, W, 32, 0x102030)
  add_label(header, 10, 6, 220, 22, "NES GAME  /  240x240", 0x3DDC97, LV_FONT_MONTSERRAT_14)

  if load_error ~= "" then
    local box = make_box(root, 8, 48, 224, 128, 0x2A1218, 2, 0xFF6B6B, 8)
    add_label(box, 10, 12, 204, 24, "NES MODULE ERROR", 0xFF6B6B, LV_FONT_MONTSERRAT_16)
    add_label(box, 10, 46, 204, 20, "nes.so missing:", 0xFFD166, LV_FONT_MONTSERRAT_12)
    add_label(box, 10, 68, 204, 20, "/sd/modules/nes.so", 0xEAF2FA, LV_FONT_MONTSERRAT_12)
    add_label(root, 12, 194, 216, 20, load_error, 0xFF9F9F, LV_FONT_MONTSERRAT_10)
    add_label(root, 12, 216, 216, 20, "HOME SHORT: EXIT", 0x3DA9FC, LV_FONT_MONTSERRAT_12)
    write_metrics()
    return
  end

  local count = #roms
  local visible = 7
  local row_h = 24
  local list_top = 40
  local first = 1
  if count > visible then
    first = selected - math.floor(visible / 2)
    if first < 1 then first = 1 end
    if first + visible - 1 > count then first = count - visible + 1 end
  end

  if count == 0 then
    add_label(root, 12, 70, 216, 24, "NO ROM FOUND", 0xFFD166, LV_FONT_MONTSERRAT_16)
    add_label(root, 12, 100, 216, 20, "Put *.nes into /sd/nes", 0x9FB3C8, LV_FONT_MONTSERRAT_12)
  else
    for i = 0, visible - 1 do
      local idx = first + i
      if idx > count then break end
      local is_sel = (idx == selected)
      local row = make_box(root, 8, list_top + i * row_h, 224, row_h - 2,
        is_sel and 0x1F4A5E or 0x15212C, is_sel and 2 or 0, 0x3DDC97, 4)
      local prefix = is_sel and ">" or " "
      local label = (prefix .. idx .. ". " .. roms[idx].name)
      if #label > 28 then label = label:sub(1, 27) .. "." end
      add_label(row, 6, 3, 212, 18, label, is_sel and 0xFFFFFF or 0x9FB3C8,
        LV_FONT_MONTSERRAT_12)
    end
  end

  local footer = make_box(root, 0, 212, W, 28, 0x102030)
  local hint = "TILT:ROM  HOME:START"
  if status_text and status_text ~= "" then
    hint = status_text
  elseif last_error ~= "" then
    hint = last_error:sub(1, 32)
  end
  add_label(footer, 8, 6, 224, 18, hint, 0x9FB3C8, LV_FONT_MONTSERRAT_10)
  write_metrics()
end

local function build_running_hud()
  pcall(function() lv_obj_clean(root) end)
  hud_label = lv_label_create(root)
  lv_obj_set_pos(hud_label, 6, 3)
  lv_obj_set_size(hud_label, 228, 16)
  lv_label_set_text(hud_label, "NES RUNNING")
  lv_obj_set_style_text_color(hud_label, 0xEAF2FA, 0)
  lv_obj_set_style_text_font(hud_label, LV_FONT_MONTSERRAT_12, 0)
end

-- Combine tilt-held keys, HOME short A-pulse and optional gamepad.state().
local function input_mask(now_ms)
  local mask = 0
  if held.UP then mask = mask | btn("UP") end
  if held.DOWN then mask = mask | btn("DOWN") end
  if held.LEFT then mask = mask | btn("LEFT") end
  if held.RIGHT then mask = mask | btn("RIGHT") end
  if now_ms < a_pulse_until_ms then mask = mask | btn("A") end
  if gamepad and gamepad.state then
    local ok_gp, st = pcall(function() return gamepad.state() end)
    if ok_gp and st ~= nil then
      if type(st) == "number" then
        mask = mask | math.floor(st)
      elseif type(st) == "table" then
        local aliases = {
          a = "A", b = "B", x = "A", y = "B", select = "SELECT",
          start = "START", up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT",
          dpad_up = "UP", dpad_down = "DOWN", dpad_left = "LEFT", dpad_right = "RIGHT",
        }
        for k, v in pairs(st) do
          local bn = aliases[tostring(k):lower()]
          if bn and v then mask = mask | btn(bn) end
        end
        if st.mask ~= nil then mask = mask | math.floor(tonumber(st.mask) or 0) end
      end
    end
  end
  return mask
end

local function apply_mask(now_ms)
  if not running or not nes or not nes.input or not nes.input.set_mask then return end
  local mask = input_mask(now_ms or millis())
  if mask == last_mask then return end
  local ok_set, res = pcall(function()
    return nes.input.set_mask(player_one(), mask)
  end)
  if not ok_set or res == false then
    last_error = "nes.input.set_mask failed: " .. s(res, "unknown")
    print("[nesgame]", last_error)
    return
  end
  last_mask = mask
end

local function stop_rom(status_text)
  if started or running then
    pcall(function() if nes and nes.stop then nes.stop() end end)
    if nes and nes.input and nes.input.clear then
      pcall(function() nes.input.clear(player_one()) end)
    end
  end
  started = false
  running = false
  current_rom = ""
  frames = 0
  fps = 0.0
  last_frames = 0
  last_mask = -1
  last_home_short_ms = 0
  a_pulse_until_ms = 0
  held = { LEFT = false, RIGHT = false, UP = false, DOWN = false }
  build_selector_ui(status_text or "STOPPED  /  HOME:START")
  print("[nesgame] rom stopped")
end

local function start_rom()
  if load_error ~= "" then
    build_selector_ui("nes.so MISSING")
    return false
  end
  local rom = roms[selected]
  if not rom then
    last_error = "NO ROM in " .. ROM_DIR
    build_selector_ui("NO ROM FOUND")
    return false
  end
  local opts = {
    direct_render = true,
    target_fps = 60,
    frame_width = 256,
    frame_height = 240,
    transfer_rows = 48,
    center_on_screen = true,
    audio_enabled = false,
  }
  local ok_call, ok_start, err = pcall(function() return nes.start(rom.path, opts) end)
  if not ok_call or not ok_start then
    last_error = "nes.start failed: " .. s(err, s(ok_start, "unknown"))
    print("[nesgame]", last_error)
    build_selector_ui("START FAILED")
    return false
  end
  started = true
  running = true
  current_rom = rom.path
  last_error = ""
  frames = 0
  fps = 0.0
  last_frames = 0
  last_fps_ms = millis()
  last_metrics_ms = 0
  last_mask = -1
  last_home_short_ms = 0
  build_running_hud()
  apply_mask()
  write_metrics()
  print("[nesgame] started:", current_rom)
  return true
end

local function tick()
  if stopped then return end
  tick_count = tick_count + 1
  local now = millis()
  if not running then return end
  local ok_state, st = pcall(function() return nes.state() end)
  if ok_state and type(st) == "table" then
    if st.paused ~= nil then emu_paused = st.paused == true end
    diag.task_exited = st.task_exited == true
    diag.task_generation = tonumber(st.task_generation) or 0
    diag.push_errors = tonumber(st.push_errors) or 0
    diag.last_push_rc = tonumber(st.last_push_rc) or 0
    diag.last_frame_ms = tonumber(st.last_frame_ms) or 0
    diag.now_ms = tonumber(st.now_ms) or 0
    local f = tonumber(st.frames or st.rendered_frames) or frames
    local delta = f - last_frames
    if delta < 0 then delta = 0 end
    local elapsed = now - last_fps_ms
    if elapsed >= 400 then
      fps = (delta * 1000.0) / math.max(elapsed, 1)
      last_frames = f
      last_fps_ms = now
    end
    frames = f
    target_fps = tonumber(st.fps or st.target_fps) or target_fps
    if type(st.last_error) == "string" and st.last_error ~= "" and last_error == "" then
      last_error = st.last_error
    end
    if st.running == false then
      stop_rom("EMU STOPPED  /  HOME:START")
      return
    end
  end
  apply_mask(now)
  if hud_label then
    lv_label_set_text(hud_label, "FPS " .. fmt(fps, 1) .. "  FRAMES " .. tostring(frames))
  end
  if now - last_metrics_ms >= METRICS_MS then
    last_metrics_ms = now
    write_metrics()
  end
end

function APP.stop(reason)
  if stopped then return end
  stopped = true
  if ticker then
    pcall(function() ticker:unregister() end)
    ticker = nil
  end
  pcall(function() key.off() end)
  if started or running then
    pcall(function() if nes and nes.stop then nes.stop() end end)
    if nes and nes.input and nes.input.clear then
      pcall(function() nes.input.clear(player_one()) end)
    end
  end
  started = false
  running = false
  current_rom = ""
  held = { LEFT = false, RIGHT = false, UP = false, DOWN = false }
  _G.NES_GAME_APP = nil
  print("[nesgame] stopped:", s(reason, "exit"))
end

local DIR_KEYS = { "LEFT", "RIGHT", "UP", "DOWN" }
for _, dir in ipairs(DIR_KEYS) do
  key.on(key[dir], function(evt_type)
    if evt_type == key.START then
      held[dir] = true
      if not running then
        local step = 0
        if dir == "LEFT" or dir == "UP" then step = -1
        elseif dir == "RIGHT" or dir == "DOWN" then step = 1 end
        local count = #roms
        if count > 0 then
          selected = ((selected - 1 + step + count) % count) + 1
          build_selector_ui()
        end
      end
    elseif evt_type == key.SHORT or evt_type == key.LONG_END then
      held[dir] = false
    elseif evt_type == key.LONG_START then
      held[dir] = true
    end
  end)
end

key.on(key.HOME, function(evt_type)
  -- Ignore START and all LONG_* (firmware handles 2.5s HOME long-press exit).
  if evt_type ~= key.SHORT then return end
  local now = millis()
  if running then
    if (now - last_home_short_ms) <= DOUBLE_HOME_MS then
      stop_rom("STOPPED  /  HOME:START")
      return
    end
    -- Single HOME short = NES A; rapid double short returns to ROM selector.
    a_pulse_until_ms = now + A_PULSE_MS
    last_home_short_ms = now
    apply_mask(now)
  else
    last_home_short_ms = now
    start_rom()
  end
end)

app.on("pause", function()
  -- 冻结前由系统调用：停止渲染任务并释放显示，模拟器状态保留；resume 时续跑。
  if stopped or not running then return end
  if nes and nes.pause then
    local ok_p, err_p = pcall(function() nes.pause() end)
    if not ok_p then
      last_error = "pause failed: " .. s(err_p, "unknown")
    else
      emu_paused = true
    end
  end
end)

app.on("resume", function()
  if stopped or not running then return end
  if not (nes and nes.resume) then return end
  local ok_r, res, err_r = pcall(function() return nes.resume() end)
  if not ok_r then
    last_error = "resume error: " .. s(res, "unknown")
    print("[nesgame]", last_error)
    stop_rom("RESUME ERROR  /  HOME:START")
  elseif res == false then
    last_error = "resume failed: " .. s(err_r, "unknown")
    print("[nesgame]", last_error)
    stop_rom("RESUME FAILED  /  HOME:START")
  else
    emu_paused = false
    last_fps_ms = millis()
    last_frames = frames
    last_metrics_ms = 0
    apply_mask(millis())
    print("[nesgame] resumed ok, frames=" .. tostring(frames))
  end
end)

scan_roms()
build_selector_ui()

ticker = tmr.create()
ticker:alarm(TICK_MS, tmr.ALARM_AUTO, function()
  local ok_t, err = pcall(tick)
  if not ok_t then
    last_error = "tick error: " .. s(err, "unknown")
    print("[nesgame]", last_error)
    write_metrics()
  end
end)

while not app.exiting() and not stopped do
  sleep(20)
end
APP.stop("exit")
