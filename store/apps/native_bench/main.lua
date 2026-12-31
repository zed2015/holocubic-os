-- HoloCubic OS (240x240) native_bench: verifies /sd/modules/native.so acceleration.
-- ClocTeck Lua 5.5 contract: lv_* globals, tmr.create, key.on, app.exiting(), APP.stop().
-- Display ownership is released by APP.stop() -> native.release(), and by
-- app.on("pause") when the app is frozen (re-acquired in app.on("resume")).

local prev = rawget(_G, "NATIVE_BENCH_APP")
if prev and prev.stop then
  pcall(function() prev.stop() end)
end

APP = { VERSION = "1.0.0-native-bench" }
_G.NATIVE_BENCH_APP = APP

local W, H = 240, 240
local METRICS_PATH = "/sd/apps/native_bench/metrics.json"
local MODES = { "PLASMA", "MANDEL", "BENCH" }
local TICK_MS = 40
local METRICS_MS = 1000

local root = lv_scr_act()
local canvas = nil
local ui_labels = {}
local native = nil
local buf = nil
local ticker = nil
local web_routes = {}
local init_error = ""
local native_version = ""

local state = {
  mode = 1,
  frame = 0,
  frames = 0,
  fps = 0.0,
  fps_since_ms = millis(),
  metrics_at_ms = 0,
  plasma_ms = 0.0,
  mandel_ms = 0.0,
  lua_ms = 0.0,
  native_ms = 0.0,
  speedup = 0.0,
  iterations = 120000,
  last_render_ms = 0.0,
  last_error = "",
  stopped = false,
  display_ok = true,
}

local function s(value, fallback)
  if value == nil then return fallback or "" end
  return tostring(value)
end

local function fmt(value, decimals)
  local n = tonumber(value) or 0
  return string.format("%." .. tostring(decimals) .. "f", n)
end

-- 5x7 bitmap font baked into the RGB565 buffer: HUD remains visible with direct push.
local FONT = {
  [" "] = {0,0,0,0,0,0,0},
  ["0"] = {0x0E,0x11,0x13,0x15,0x19,0x11,0x0E},
  ["1"] = {0x04,0x0C,0x04,0x04,0x04,0x04,0x0E},
  ["2"] = {0x0E,0x11,0x01,0x02,0x04,0x08,0x1F},
  ["3"] = {0x1F,0x02,0x04,0x02,0x01,0x11,0x0E},
  ["4"] = {0x02,0x06,0x0A,0x12,0x1F,0x02,0x02},
  ["5"] = {0x1F,0x10,0x1E,0x01,0x01,0x11,0x0E},
  ["6"] = {0x06,0x08,0x10,0x1E,0x11,0x11,0x0E},
  ["7"] = {0x1F,0x01,0x02,0x04,0x08,0x08,0x08},
  ["8"] = {0x0E,0x11,0x11,0x0E,0x11,0x11,0x0E},
  ["9"] = {0x0E,0x11,0x11,0x0F,0x01,0x02,0x0C},
  ["A"] = {0x0E,0x11,0x11,0x1F,0x11,0x11,0x11},
  ["B"] = {0x1E,0x11,0x11,0x1E,0x11,0x11,0x1E},
  ["C"] = {0x0E,0x11,0x10,0x10,0x10,0x11,0x0E},
  ["D"] = {0x1C,0x12,0x11,0x11,0x11,0x12,0x1C},
  ["E"] = {0x1F,0x10,0x10,0x1E,0x10,0x10,0x1F},
  ["F"] = {0x1F,0x10,0x10,0x1E,0x10,0x10,0x10},
  ["G"] = {0x0E,0x11,0x10,0x17,0x11,0x11,0x0F},
  ["H"] = {0x11,0x11,0x11,0x1F,0x11,0x11,0x11},
  ["I"] = {0x0E,0x04,0x04,0x04,0x04,0x04,0x0E},
  ["J"] = {0x07,0x02,0x02,0x02,0x12,0x12,0x0C},
  ["K"] = {0x11,0x12,0x14,0x18,0x14,0x12,0x11},
  ["L"] = {0x10,0x10,0x10,0x10,0x10,0x10,0x1F},
  ["M"] = {0x11,0x1B,0x15,0x15,0x11,0x11,0x11},
  ["N"] = {0x11,0x19,0x15,0x13,0x11,0x11,0x11},
  ["O"] = {0x0E,0x11,0x11,0x11,0x11,0x11,0x0E},
  ["P"] = {0x1E,0x11,0x11,0x1E,0x10,0x10,0x10},
  ["Q"] = {0x0E,0x11,0x11,0x11,0x15,0x12,0x0D},
  ["R"] = {0x1E,0x11,0x11,0x1E,0x14,0x12,0x11},
  ["S"] = {0x0F,0x10,0x10,0x0E,0x01,0x01,0x1E},
  ["T"] = {0x1F,0x04,0x04,0x04,0x04,0x04,0x04},
  ["U"] = {0x11,0x11,0x11,0x11,0x11,0x11,0x0E},
  ["V"] = {0x11,0x11,0x11,0x11,0x11,0x0A,0x04},
  ["W"] = {0x11,0x11,0x11,0x15,0x15,0x15,0x0A},
  ["X"] = {0x11,0x11,0x0A,0x04,0x0A,0x11,0x11},
  ["Y"] = {0x11,0x11,0x0A,0x04,0x04,0x04,0x04},
  ["Z"] = {0x1F,0x01,0x02,0x04,0x08,0x10,0x1F},
  [":"] = {0x00,0x04,0x04,0x00,0x04,0x04,0x00},
  ["."] = {0x00,0x00,0x00,0x00,0x00,0x0C,0x0C},
  [","] = {0x00,0x00,0x00,0x00,0x04,0x04,0x08},
  ["/"] = {0x01,0x02,0x02,0x04,0x08,0x08,0x10},
  ["-"] = {0x00,0x00,0x00,0x1F,0x00,0x00,0x00},
  ["+"] = {0x00,0x04,0x04,0x1F,0x04,0x04,0x00},
  ["="] = {0x00,0x00,0x1F,0x00,0x1F,0x00,0x00},
  ["x"] = {0x00,0x00,0x11,0x0A,0x04,0x0A,0x11},
  ["%"] = {0x19,0x19,0x02,0x04,0x08,0x13,0x13},
  ["!"] = {0x04,0x04,0x04,0x04,0x04,0x00,0x04},
}

local function buf_text(target, x, y, text, color, shadow)
  local str = s(text, "")
  local cx = x
  for i = 1, #str do
    local glyph = FONT[str:sub(i, i)] or FONT[" "]
    for row = 1, 7 do
      local bits = glyph[row]
      for col = 0, 4 do
        if (bits & (1 << (4 - col))) ~= 0 then
          if shadow then
            target:set(cx + col + 1, y + row, 0x0000)
          end
          target:set(cx + col, y + row - 1, color)
        end
      end
    end
    cx = cx + 6
  end
end

local function buf_bar(target, x, y, width, height, color)
  local w = width
  if w < 0 then w = 0 end
  if w > 222 then w = 222 end
  for yy = y, y + height - 1 do
    for xx = x, x + w - 1 do
      target:set(xx, yy, color)
    end
  end
end

local function metrics_json()
  local obj = {
    id = "native_bench",
    native_version = native_version,
    native_loaded = (native ~= nil and init_error == ""),
    mode = MODES[state.mode],
    mode_index = state.mode,
    fps = fmt(state.fps, 2),
    frames = state.frames,
    frame = state.frame,
    plasma_ms = fmt(state.plasma_ms, 3),
    mandel_ms = fmt(state.mandel_ms, 3),
    lua_ms = fmt(state.lua_ms, 3),
    native_ms = fmt(state.native_ms, 3),
    speedup = fmt(state.speedup, 2),
    iterations = state.iterations,
    last_render_ms = fmt(state.last_render_ms, 3),
    error = state.last_error,
    updated_ms = millis(),
  }
  if sjson and sjson.encode then
    local ok, encoded = pcall(sjson.encode, obj)
    if ok and type(encoded) == "string" then
      return encoded
    end
  end
  return '{"id":"native_bench","mode":"' .. obj.mode .. '","fps":' .. obj.fps ..
    ',"frames":' .. tostring(obj.frames) .. ',"lua_ms":' .. obj.lua_ms ..
    ',"native_ms":' .. obj.native_ms .. ',"speedup":' .. obj.speedup ..
    ',"error":"' .. tostring(obj.error):gsub('"', "'") .. '"}'
end

local function write_metrics()
  if file and file.putcontents then
    pcall(function() file.putcontents(METRICS_PATH, metrics_json()) end)
  end
end

local function build_error_ui(title, detail)
  local fmt_true = rawget(_G, "LV_IMG_CF_TRUE_COLOR") or 2
  canvas = lv_canvas_create(root, W, H, fmt_true)
  if canvas then
    lv_obj_set_pos(canvas, 0, 0)
    lv_canvas_fill_bg(canvas, 0x120B10, 255)
  end
  local function add_label(y, text, color, font)
    local lbl = lv_label_create(root)
    lv_obj_set_pos(lbl, 14, y)
    lv_obj_set_size(lbl, 212, 26)
    lv_label_set_text(lbl, text)
    lv_obj_set_style_text_color(lbl, color, 0)
    lv_obj_set_style_text_font(lbl, font or LV_FONT_MONTSERRAT_14, 0)
    ui_labels[#ui_labels + 1] = lbl
    return lbl
  end
  add_label(26, "NATIVE ACCEL ERROR", 0xFF6B6B, LV_FONT_MONTSERRAT_20)
  add_label(72, title, 0xFFD166, LV_FONT_MONTSERRAT_14)
  add_label(104, detail, 0xEAF2FA, LV_FONT_MONTSERRAT_12)
  add_label(142, "Place native.so in", 0x9FB3C8, LV_FONT_MONTSERRAT_12)
  add_label(162, "/sd/modules/native.so", 0x9FB3C8, LV_FONT_MONTSERRAT_12)
  add_label(204, "HOME SHORT: EXIT", 0x3DA9FC, LV_FONT_MONTSERRAT_14)
  write_metrics()
end

local function register_webui()
  if not httpd or not httpd.dynamic then return end
  local base = "/native_bench"
  if app and app.route_base then
    local ok, b = pcall(function() return app.route_base() end)
    if ok and type(b) == "string" and b ~= "" then base = b end
  end
  local get = httpd.GET or "GET"
  local html = [[<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Native Bench</title>
<style>body{margin:0;padding:24px;font:15px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#f5f7fb;color:#1f2937}
main{max-width:680px;margin:auto;background:#fff;border:1px solid #e5e7eb;border-radius:16px;padding:24px}
h1{margin:0 0 6px;font-size:24px}pre{background:#0f172a;color:#7dd3fc;padding:16px;border-radius:10px;overflow:auto}
small{color:#6b7280}</style></head><body><main><h1>Native Bench</h1>
<small>/sd/apps/native_bench/metrics.json · 1s auto refresh</small><pre id="m">loading...</pre>
<script>async function tick(){try{const r=await fetch('/native_bench/metrics.json',{cache:'no-store'});
const txt=await r.text();let j;try{j=JSON.parse(txt);}catch(_){document.getElementById('m').textContent='HTTP '+r.status+' (non-JSON)\n'+txt;return;}
document.getElementById('m').textContent=JSON.stringify(j,null,2);}catch(e){document.getElementById('m').textContent=String(e);}}
tick();setInterval(tick,1000);</script></main></body></html>]]
  local routes = {
    { base .. "/", function()
        return { status = "200 OK", type = "text/html; charset=utf-8",
                 headers = { ["Cache-Control"] = "no-store" }, body = html }
      end },
    { base .. "/metrics.json", function()
        return { status = "200 OK", type = "application/json; charset=utf-8",
                 headers = { ["Cache-Control"] = "no-store" }, body = metrics_json() }
      end },
  }
  for _, item in ipairs(routes) do
    local ok, err = pcall(httpd.dynamic, get, item[1], item[2])
    if ok and not err then
      web_routes[#web_routes + 1] = { get, item[1] }
    else
      print("[native_bench] webui route skipped", item[1], s(err, "unknown"))
    end
  end
  if #web_routes > 0 and app and app.set_webui then
    pcall(function() app.set_webui(true) end)
  end
end

local function unregister_webui()
  if not httpd or not httpd.unregister then return end
  for i = #web_routes, 1, -1 do
    local r = web_routes[i]
    pcall(function() httpd.unregister(r[1], r[2]) end)
  end
  web_routes = {}
end

-- Pure Lua hotspot vs native.bench(iterations): update cached speedup numbers.
local function run_bench()
  local iters = state.iterations
  local acc = 0.0
  local t0 = millis()
  for i = 1, iters do
    acc = acc + math.sqrt(i * 0.5)
  end
  local lua_ms = millis() - t0
  if lua_ms < 15 and iters < 360000 then
    iters = 360000
    acc = 0.0
    t0 = millis()
    for i = 1, iters do
      acc = acc + math.sqrt(i * 0.5)
    end
    lua_ms = millis() - t0
  end
  local n_ms = 0.0
  local ok, ret = pcall(function() return native.bench(iters) end)
  if ok and type(ret) == "number" then
    n_ms = ret
  else
    state.last_error = "native.bench failed: " .. s(ret, "unknown")
  end
  state.iterations = iters
  state.lua_ms = lua_ms
  state.native_ms = n_ms
  state.speedup = lua_ms / math.max(n_ms, 0.001)
  state.bench_checksum = acc
  print(string.format("[native_bench] bench iters=%d lua=%.2fms native=%.3fms speedup=%.1fx",
    iters, lua_ms, n_ms, state.speedup))
  write_metrics()
end

local function render_hud(target, render_ms)
  local top = MODES[state.mode] .. " " .. fmt(state.fps, 1) .. "FPS"
  buf_text(target, 6, 5, top, 0xFFFFFF, true)
  buf_text(target, 6, 17, "NAT " .. native_version, 0x8CE8FF, true)
  if state.mode == 1 then
    buf_text(target, 6, 29, "PLASMA " .. fmt(render_ms, 1) .. "MS", 0xFFE082, true)
    buf_text(target, 6, 215, "L/R: MODE  HOME: EXIT", 0xB9D4EA, true)
  elseif state.mode == 2 then
    buf_text(target, 6, 29, "MANDEL " .. fmt(render_ms, 1) .. "MS", 0xFFE082, true)
    buf_text(target, 6, 215, "L/R: MODE  HOME: EXIT", 0xB9D4EA, true)
  else
    buf_text(target, 6, 29, fmt(state.iterations, 0) .. " ITER", 0xFFE082, true)
    buf_text(target, 6, 215, "UP: RERUN  HOME: EXIT", 0xB9D4EA, true)
  end
end

local function render_bench_mode(target)
  pcall(function() target:fill(0x07131E) end)
  local lua_w = math.floor((state.lua_ms / 200.0) * 210.0)
  local nat_w = math.floor((state.native_ms / 200.0) * 210.0)
  if nat_w < 2 then nat_w = 2 end
  buf_text(target, 8, 52, "LUA " .. fmt(state.lua_ms, 1) .. "MS", 0xFF8A80, true)
  buf_bar(target, 8, 66, lua_w, 14, 0xE85D75)
  buf_text(target, 8, 92, "NATIVE " .. fmt(state.native_ms, 2) .. "MS", 0x7CF5C8, true)
  buf_bar(target, 8, 106, nat_w, 14, 0x3DDC97)
  buf_text(target, 8, 140, "SPEEDUP " .. fmt(state.speedup, 1) .. "X", 0xFFE082, true)
  buf_text(target, 8, 168, "PURE LUA / NATIVE.BENCH", 0x9FB3C8, true)
end

local function render_frame()
  if state.stopped or not buf or not native or not state.display_ok then return end
  local t0 = millis()
  local ok, err
  if state.mode == 1 then
    state.frame = state.frame + 1
    ok, err = pcall(function()
      state.plasma_ms = native.plasma(buf, state.frame)
      render_hud(buf, state.plasma_ms or 0)
      buf:push()
    end)
  elseif state.mode == 2 then
    ok, err = pcall(function()
      state.mandel_ms = native.mandel(buf, 48)
      render_hud(buf, state.mandel_ms or 0)
      buf:push()
    end)
  else
    ok, err = pcall(function()
      render_bench_mode(buf)
      render_hud(buf, state.native_ms or 0)
      buf:push()
    end)
  end
  if not ok then
    state.last_error = "render failed: " .. s(err, "unknown")
    print("[native_bench]", state.last_error)
  end
  state.last_render_ms = millis() - t0
  state.frames = state.frames + 1
  local now = millis()
  local elapsed = now - state.fps_since_ms
  if elapsed >= 500 then
    state.fps = (state.frames * 1000.0) / math.max(elapsed, 1)
    state.frames = 0
    state.fps_since_ms = now
  end
  if now - state.metrics_at_ms >= METRICS_MS then
    state.metrics_at_ms = now
    write_metrics()
  end
end

local function set_mode(next_mode)
  if next_mode < 1 then next_mode = #MODES end
  if next_mode > #MODES then next_mode = 1 end
  state.mode = next_mode
  state.frame = 0
  if next_mode == 3 then
    pcall(run_bench)
  end
  write_metrics()
end

function APP.stop(reason)
  if state.stopped then return end
  state.stopped = true
  if ticker then
    pcall(function() ticker:unregister() end)
    ticker = nil
  end
  pcall(function() key.off() end)
  unregister_webui()
  if buf and buf.release then
    pcall(function() buf:release() end)
  end
  if native and native.release then
    pcall(function() native.release("native_bench") end)
  end
  buf = nil
  _G.NATIVE_BENCH_APP = nil
  print("[native_bench] stopped:", s(reason, "exit"))
end

local function init()
  local loaded, mod = pcall(require, "native")
  if not loaded or type(mod) ~= "table" then
    -- hc_native_lua_register() exposes native as a Lua global; accept both loaders.
    local g = rawget(_G, "native")
    if type(g) == "table" then
      mod = g
      loaded = true
    end
  end
  if not loaded or type(mod) ~= "table" then
    init_error = "require('native') failed: " .. s(mod, "native.so missing")
    state.last_error = init_error
    print("[native_bench]", init_error)
    build_error_ui("native.so NOT LOADED", "require('native') failed")
    return
  end
  native = mod
  local ok_ver, ver = pcall(function()
    if native.version then return native.version() end
    return "unknown"
  end)
  native_version = ok_ver and s(ver, "unknown") or "unknown"

  local ok_buf, b = pcall(function() return native.buf(W, H) end)
  if not ok_buf or not b then
    init_error = "native.buf(240,240) failed: " .. s(b, "unknown")
    state.last_error = init_error
    native = nil
    print("[native_bench]", init_error)
    build_error_ui("PSRAM BUF FAILED", init_error)
    return
  end
  buf = b
  -- Direct PSRAM RGB565 push owns the panel; claim display ownership and drop LVGL objects.
  if native.acquire then
    local ok_acq, acq_res = pcall(function() return native.acquire("native_bench", W, H) end)
    if not ok_acq or acq_res == false then
      state.display_ok = false
      state.last_error = "native.acquire failed: " .. s(ok_acq and "busy" or acq_res, "unknown")
    end
  end
  pcall(function() lv_obj_clean(root) end)
  canvas = nil
  ui_labels = {}
  register_webui()
  pcall(run_bench)
  render_frame()
  write_metrics()
  print("[native_bench] ready, native=" .. native_version)
end

key.on(key.LEFT, function(evt_type)
  if evt_type == key.SHORT then
    set_mode(state.mode - 1)
  end
end)
key.on(key.RIGHT, function(evt_type)
  if evt_type == key.SHORT then
    set_mode(state.mode + 1)
  end
end)
key.on(key.UP, function(evt_type)
  if evt_type == key.SHORT and state.mode == 3 then
    pcall(run_bench)
    write_metrics()
  end
end)
key.on(key.HOME, function(evt_type)
  -- HOME LONG_START(2.5s) is handled by firmware to force-exit; only SHORT exits here.
  if evt_type == key.SHORT then
    app.exit()
  end
end)

app.on("pause", function()
  -- 冻结前由系统调用：交出原生显示独占，避免冻结期间占用面板阻塞其他 App / 覆盖主界面。
  if state.stopped then return end
  state.display_ok = false
  if native and native.release then
    pcall(function() native.release("native_bench") end)
  end
end)

app.on("resume", function()
  -- 恢复时重新申请原生显示并立即重绘；失败则停在错误状态等待下次切换。
  if state.stopped or not buf or not native then return end
  if native.acquire then
    local ok_acq, acq_res = pcall(function() return native.acquire("native_bench", W, H) end)
    state.display_ok = ok_acq and acq_res ~= false
    if not state.display_ok then
      state.last_error = "resume acquire failed"
      write_metrics()
      return
    end
  else
    state.display_ok = true
  end
  pcall(render_frame)
  write_metrics()
end)

ticker = tmr.create()
ticker:alarm(TICK_MS, tmr.ALARM_AUTO, function()
  if state.stopped then return end
  local ok, err = pcall(render_frame)
  if not ok then
    state.last_error = "tick error: " .. s(err, "unknown")
    print("[native_bench]", state.last_error)
    APP.stop("error")
  end
end)

init()

while not app.exiting() and not state.stopped do
  sleep(20)
end
APP.stop("exit")
