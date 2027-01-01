if _G.BTC_TREND_APP and _G.BTC_TREND_APP.stop then
  pcall(function() _G.BTC_TREND_APP.stop() end)
end

BTC_TREND_APP = {}
BTC_TREND_APP.VERSION = "2026-04-25-btc-trend-v8-240x240"

-- =====================================
-- config
-- =====================================
BTC_TREND_APP.SCREEN_W = 240
BTC_TREND_APP.SCREEN_H = 240

BTC_TREND_APP.TOP_GAP = 8

BTC_TREND_APP.BASE_URL = "https://data-api.binance.vision"
BTC_TREND_APP.ROUTE_BASE = (_G.app and _G.app.route_base and _G.app.route_base()) or "/BTC"

BTC_TREND_APP.TICKER_REFRESH_MS = 3000
BTC_TREND_APP.KLINE_REFRESH_MS = 15000
BTC_TREND_APP.TIMER_TICK_MS = 500

BTC_TREND_APP.KLINE_LIMIT = 60
BTC_TREND_APP.CANDLE_VISIBLE_LIMIT = 32

BTC_TREND_APP.INTERVALS = {
  { label = "1m",    api = "1m" },
  { label = "1h",    api = "1h" },
  { label = "1day",  api = "1d" },
  { label = "1week", api = "1w" },
}

BTC_TREND_APP.SYMBOLS = {
  { code = "BTCUSDT", text = "BTC / USDT" },
  { code = "ETHUSDT", text = "ETH / USDT" },
  { code = "SOLUSDT", text = "SOL / USDT" },
}

BTC_TREND_APP.MODES = { "candle", "line" }

BTC_TREND_APP.DEFAULT_SYMBOL = "BTCUSDT"
BTC_TREND_APP.DEFAULT_INTERVAL = "1m"
BTC_TREND_APP.DEFAULT_MODE = "candle"
BTC_TREND_APP.DEFAULT_MA_PERIOD = 10
BTC_TREND_APP.DEFAULT_MA_ENABLED = true

BTC_TREND_APP.KEY_DEBOUNCE_MS = 80
BTC_TREND_APP.KEY_LOCK_MS = 500

BTC_TREND_APP.INFO_X = 8
BTC_TREND_APP.INFO_Y = 8
BTC_TREND_APP.INFO_W = 224
BTC_TREND_APP.INFO_H = 66

BTC_TREND_APP.CHART_PANEL_X = 8
BTC_TREND_APP.CHART_PANEL_Y = 96
BTC_TREND_APP.CHART_PANEL_W = 224
BTC_TREND_APP.CHART_PANEL_H = 116

BTC_TREND_APP.CHART_X = 2
BTC_TREND_APP.CHART_Y = 2
BTC_TREND_APP.CHART_W = 220
BTC_TREND_APP.CHART_H = 112

BTC_TREND_APP.FOOTER_X = 8
BTC_TREND_APP.FOOTER_Y = 216
BTC_TREND_APP.FOOTER_W = 224
BTC_TREND_APP.FOOTER_H = 18

BTC_TREND_APP.CHART_PAD_L = 6
BTC_TREND_APP.CHART_PAD_R = 6
BTC_TREND_APP.CHART_PAD_T = 6
BTC_TREND_APP.CHART_PAD_B = 6

BTC_TREND_APP.COLORS = {
  bg = 0x000000,
  bg_alt = 0x000000,
  panel = 0x080D12,
  panel_hi = 0x0D151F,
  panel_soft = 0x0A1118,
  grid = 0x1B2A36,
  border = 0x243445,
  shadow = 0x02060B,
  glass = 0x0A1118,
  glass_hi = 0x0D151F,
  glass_border = 0x26384A,
  glass_shadow = 0x000000,

  text_main = 0xFFFFFF,
  text_sub = 0xA9BED8,
  text_dim = 0x70849A,

  up = 0x16D39A,
  down = 0xFF7A59,
  ma = 0xF7D154,
  wick = 0xC7D4E5,
  live = 0x7EC8FF,
  warn = 0xFFB347,
}

BTC_TREND_APP.settings = {
  symbol = BTC_TREND_APP.DEFAULT_SYMBOL,
  interval = BTC_TREND_APP.DEFAULT_INTERVAL,
  mode = BTC_TREND_APP.DEFAULT_MODE,
  ma_period = BTC_TREND_APP.DEFAULT_MA_PERIOD,
  ma_enabled = BTC_TREND_APP.DEFAULT_MA_ENABLED,
}

BTC_TREND_APP.state = {
  running = true,
  valid = false,
  chart_dirty = true,

  http_busy = false,
  http_job = nil,
  ticker_loading = false,
  kline_loading = false,

  last_error = nil,
  last_http_code = nil,

  candles = {},
  closes = {},
  ma = {},

  first_price = nil,
  prev_price = nil,
  kline_last_close = nil,
  live_price = nil,
  current_price = nil,

  min_price = nil,
  max_price = nil,
  change = nil,
  change_pct = nil,

  last_update_ms = 0,
  last_update_text = "--:--:--",
  clock_text = "--:--:--",

  next_ticker_at = 0,
  next_kline_at = 0,
}

BTC_TREND_APP.input = {
  last_key_ms = 0,
  lock_until_ms = 0,
}

BTC_TREND_APP.ui = {
  root = nil,
  bg = nil,
  info_card = nil,
  chart_card = nil,
  footer_card = nil,

  title = nil,
  status = nil,

  price = nil,
  subinfo = nil,
  detail = nil,
  updated = nil,

  chart = nil,
  maxv = nil,
  minv = nil,

  footer_left = nil,
  footer_right = nil,
}

BTC_TREND_APP.timers = {
  tick = nil,
}

BTC_TREND_APP.routes = {}
BTC_TREND_APP.font_handles = {}

BTC_TREND_APP.clock = {
  last_raw_us = nil,
  mono_us = 0,
}

local app = BTC_TREND_APP
local json = rawget(_G, "sjson") or rawget(_G, "json")
local function clear_root()
  if not lv_scr_act or not lv_obj_clean then
    return
  end
  local ok, root = pcall(function()
    return lv_scr_act()
  end)
  if not ok or not root then
    return
  end
  pcall(function()
    lv_obj_clean(root)
  end)
end
local C = app.COLORS
local CFG = app.settings
local S = app.state
local UI = app.ui
local INP = app.input
local MAIN_STYLE = (rawget(_G, "LV_PART_MAIN") or 0) | (rawget(_G, "LV_STATE_DEFAULT") or 0)
local ALIGN_LEFT = rawget(_G, "LV_TEXT_ALIGN_LEFT") or 0
local ALIGN_CENTER = rawget(_G, "LV_TEXT_ALIGN_CENTER") or 1
local ALIGN_RIGHT = rawget(_G, "LV_TEXT_ALIGN_RIGHT") or 2
local CANVAS_FMT = rawget(_G, "LV_IMG_CF_TRUE_COLOR") or rawget(_G, "CANVAS_FMT_TRUE_COLOR") or 4
local FONT_PRICE = rawget(_G, "LV_FONT_MONTSERRAT_28") or 28

print("[btc_trend]", app.VERSION)

-- =====================================
-- forward decl
-- =====================================
local refresh_ui
local process_http_queue

-- =====================================
-- helpers
-- =====================================
local function now_ms()
  local ok, raw_us
  if tmr and tmr.now then
    ok, raw_us = pcall(function() return tmr.now() end)
    if ok and type(raw_us) == "number" then
      if app.clock.last_raw_us == nil then
        app.clock.last_raw_us = raw_us
      else
        local delta_us
        if raw_us >= app.clock.last_raw_us then
          delta_us = raw_us - app.clock.last_raw_us
        else
          delta_us = (0x100000000 - app.clock.last_raw_us) + raw_us
        end

        app.clock.last_raw_us = raw_us
        if delta_us > 0 then
          app.clock.mono_us = app.clock.mono_us + delta_us
        end
      end

      return math.floor(app.clock.mono_us / 1000)
    end
  end

  if tmr and tmr.time then
    ok, raw_us = pcall(function() return tmr.time() end)
    if ok and type(raw_us) == "number" then
      return raw_us * 1000
    end
  end
  return 0
end

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function abs(v)
  if v < 0 then return -v end
  return v
end

local function fmt_price(v)
  if type(v) ~= "number" then return "--" end
  if v >= 1000 then
    return string.format("%.1f", v)
  elseif v >= 100 then
    return string.format("%.2f", v)
  else
    return string.format("%.3f", v)
  end
end

local function fmt_signed(v)
  if type(v) ~= "number" then return "--" end
  local av = abs(v)
  if av >= 100 then
    return string.format("%+.1f", v)
  elseif av >= 1 then
    return string.format("%+.2f", v)
  else
    return string.format("%+.3f", v)
  end
end

local function fmt_pct(v)
  if type(v) ~= "number" then return "--%" end
  return string.format("%+.2f%%", v)
end

local function short_text(text, max_len)
  text = tostring(text or "")
  max_len = math.floor(tonumber(max_len) or 0)
  if max_len <= 0 or #text <= max_len then
    return text
  end
  if max_len <= 3 then
    return string.sub(text, 1, max_len)
  end
  return string.sub(text, 1, max_len - 3) .. "..."
end

local function set_label_text(id, text)
  if id then
    pcall(function() lv_label_set_text(id, text or "") end)
  end
end

local function set_label_color(id, color, opa)
  if id then
    pcall(function()
      lv_obj_set_style_text_color(id, color, MAIN_STYLE)
      lv_obj_set_style_text_opa(id, opa or 255, MAIN_STYLE)
    end)
  end
end

local function set_label_font(id, size)
  if id then
    pcall(function() lv_obj_set_style_text_font(id, size, MAIN_STYLE) end)
  end
end

local function set_label_text_align(id, align)
  if id then
    pcall(function() lv_obj_set_style_text_align(id, align, MAIN_STYLE) end)
  end
end

local function set_label_width(id, width)
  if id then
    pcall(function() lv_obj_set_width(id, width) end)
  end
end

local function set_label_long_mode(id, mode)
  if id and lv_label_set_long_mode then
    pcall(function() lv_label_set_long_mode(id, mode) end)
  end
end

local function apply_price_font()
  if not UI.price then
    return
  end

  set_label_width(UI.price, app.SCREEN_W - 20)
  set_label_long_mode(UI.price, rawget(_G, "LV_LABEL_LONG_CLIP") or 2)
  set_label_text_align(UI.price, ALIGN_LEFT)
  set_label_font(UI.price, FONT_PRICE)
end

local function init_fonts()
  FONT_PRICE = rawget(_G, "LV_FONT_MONTSERRAT_28") or 28
end

local function release_fonts()
  if lv_font_free then
    for _, handle in ipairs(app.font_handles) do
      pcall(function()
        lv_font_free(handle)
      end)
    end
  end
  app.font_handles = {}
end

local function style_card(id, bg0, bg1, radius, shadow_width)
  if not id then
    return
  end

  local card_bg = bg0 or C.panel_soft
  local card_bg_hi = bg1 or C.panel_hi
  local sw = shadow_width or 0

  pcall(function()
    lv_obj_set_style_bg_color(id, card_bg, MAIN_STYLE)
    lv_obj_set_style_bg_opa(id, 255, MAIN_STYLE)

    if lv_obj_set_style_bg_grad_color and lv_obj_set_style_bg_grad_dir then
      lv_obj_set_style_bg_grad_color(id, card_bg_hi, MAIN_STYLE)
      lv_obj_set_style_bg_grad_dir(id, rawget(_G, "LV_GRAD_DIR_VER") or 1, MAIN_STYLE)
    end

    lv_obj_set_style_border_width(id, 1, MAIN_STYLE)
    lv_obj_set_style_border_color(id, C.border, MAIN_STYLE)
    lv_obj_set_style_border_opa(id, 132, MAIN_STYLE)
    lv_obj_set_style_radius(id, radius or 6, MAIN_STYLE)

    if lv_obj_set_style_pad_all then
      lv_obj_set_style_pad_all(id, 0, MAIN_STYLE)
    end

    if lv_obj_set_style_clip_corner then
      lv_obj_set_style_clip_corner(id, true, MAIN_STYLE)
    end

    if lv_obj_set_style_shadow_width and lv_obj_set_style_shadow_color and lv_obj_set_style_shadow_opa then
      lv_obj_set_style_shadow_width(id, sw, MAIN_STYLE)
      lv_obj_set_style_shadow_color(id, C.shadow, MAIN_STYLE)
      lv_obj_set_style_shadow_opa(id, sw > 0 and 36 or 0, MAIN_STYLE)
    end

    if lv_obj_clear_flag and rawget(_G, "LV_OBJ_FLAG_SCROLLABLE") then
      lv_obj_clear_flag(id, LV_OBJ_FLAG_SCROLLABLE)
    end
  end)
end

local function draw_line(canvas, x1, y1, x2, y2, color, opa, width)
  if not lv_canvas_draw_line then return end
  pcall(lv_canvas_draw_line, canvas, x1, y1, x2, y2, color, opa or 255, width or 1)
end

local function canvas_frame_begin(id)
  if not id then
    return false
  end

  if lv_canvas_frame_begin then
    local ok = pcall(function() lv_canvas_frame_begin(id) end)
    return ok
  end

  if lv_canvas_begin and lv_canvas_end then
    local ok = pcall(function() lv_canvas_begin(id) end)
    return ok
  end

  return false
end

local function canvas_frame_end(id, use_explicit_frame)
  if not id then
    return
  end

  if use_explicit_frame and lv_canvas_frame_end then
    pcall(function() lv_canvas_frame_end(id) end)
    return
  end

  if use_explicit_frame and lv_canvas_end then
    pcall(function() lv_canvas_end(id) end)
    return
  end

  if lv_obj_invalidate then
    pcall(function() lv_obj_invalidate(id) end)
  end
end

local function mark_chart_dirty()
  S.chart_dirty = true
end

local function chart_error_handler(err)
  err = tostring(err)
  if debug and debug.traceback then
    local ok, trace = pcall(function()
      return debug.traceback(err, 2)
    end)
    if ok and type(trace) == "string" then
      return trace
    end
  end
  return err
end

local function clear_chart_bounds()
  return
end

local function draw_chart_text(x, y, w, text, color, opa, align, font_size)
  if not lv_canvas_draw_text then return end
  local ok = pcall(lv_canvas_draw_text, UI.chart, x, y, w, text, {
    color = color,
    opa = opa or 255,
    align = align or ALIGN_LEFT,
    font_size = font_size or 12,
  })
  if not ok then
    pcall(lv_canvas_draw_text, UI.chart, x, y, w, text, color, opa or 255, align or ALIGN_LEFT, font_size or 12)
  end
end

local function set_chart_bounds(maxp, minp)
  if type(maxp) == "number" and type(minp) == "number" then
    local text_w = 64
    local x = app.CHART_W - text_w - 6
    local y_top = 8
    local y_bottom = app.CHART_H - 20

    draw_chart_text(x, y_top, text_w, fmt_price(maxp), C.text_sub, 255, ALIGN_RIGHT, 10)
    draw_chart_text(x, y_bottom, text_w, fmt_price(minp), C.text_sub, 255, ALIGN_RIGHT, 10)
  else
    clear_chart_bounds()
  end
end

local function chart_inner_rect()
  local x = app.CHART_PAD_L
  local y = app.CHART_PAD_T
  local w = app.CHART_W - app.CHART_PAD_L - app.CHART_PAD_R
  local h = app.CHART_H - app.CHART_PAD_T - app.CHART_PAD_B
  return x, y, w, h
end

local function fmt_clock_utc()
  local raw_time
  if time and time.getutc then
    local ok, t = pcall(function() return time.getutc() end)
    if ok and type(t) == "table" and t.hour ~= nil and t.min ~= nil and t.sec ~= nil then
      return string.format("%02d:%02d:%02d", t.hour, t.min, t.sec)
    end
    raw_time = t
  end

  if time and time.get then
    local ok, sec = pcall(function() return time.get() end)
    if ok then
      if type(sec) == "table" and sec.hour then
        return string.format("%02d:%02d:%02d", sec.hour, sec.min, sec.sec)
      end
      if type(sec) == "number" then
        local h = math.floor((sec / 3600) % 24)
        local m = math.floor((sec / 60) % 60)
        local s = sec % 60
        return string.format("%02d:%02d:%02d", h, m, s)
      end
    end
    raw_time = sec
  end

  if type(raw_time) == "table" and raw_time.hour and raw_time.min and raw_time.sec then
    return string.format("%02d:%02d:%02d", raw_time.hour, raw_time.min, raw_time.sec)
  end

  local s = math.floor(now_ms() / 1000)
  local h = math.floor((s / 3600) % 24)
  local m = math.floor((s / 60) % 60)
  local sec = s % 60
  return string.format("%02d:%02d:%02d", h, m, sec)
end

local function symbol_text(code)
  for i = 1, #app.SYMBOLS do
    if app.SYMBOLS[i].code == code then
      return app.SYMBOLS[i].text
    end
  end
  return code
end

local function allowed_symbol(code)
  for i = 1, #app.SYMBOLS do
    if app.SYMBOLS[i].code == code then
      return true
    end
  end
  return false
end

local function normalize_interval(v)
  if type(v) ~= "string" then
    return nil, nil
  end

  for i = 1, #app.INTERVALS do
    local it = app.INTERVALS[i]
    if v == it.label or v == it.api then
      return it.label, it.api
    end
  end

  return nil, nil
end

local function interval_api(label)
  local _, api = normalize_interval(label)
  return api or "1m"
end

local function find_interval_index(label)
  for i = 1, #app.INTERVALS do
    if app.INTERVALS[i].label == label then
      return i
    end
  end
  return 1
end

local function next_interval_label(delta)
  local idx = find_interval_index(CFG.interval)
  idx = idx + delta
  if idx < 1 then idx = #app.INTERVALS end
  if idx > #app.INTERVALS then idx = 1 end
  return app.INTERVALS[idx].label
end

local function is_allowed_mode(v)
  for i = 1, #app.MODES do
    if app.MODES[i] == v then return true end
  end
  return false
end

local function current_color()
  if type(S.change) == "number" and S.change < 0 then
    return C.down
  end
  return C.up
end

local function ms_to_sec_ceil(target_ms)
  local delta = target_ms - now_ms()
  if delta <= 0 then return 0 end
  return math.floor((delta + 999) / 1000)
end

local function fmt_countdown_short(sec)
  sec = tonumber(sec) or 0
  if sec <= 0 then
    return "0s"
  end
  if sec < 100 then
    return tostring(sec) .. "s"
  end
  if sec < 3600 then
    return tostring(math.floor((sec + 59) / 60)) .. "m"
  end
  if sec < 86400 then
    return tostring(math.floor((sec + 3599) / 3600)) .. "h"
  end
  return tostring(math.floor((sec + 86399) / 86400)) .. "d"
end

local function mode_text(mode)
  if mode == "line" then
    return "Line"
  end
  return "Candle"
end

local function ma_status_text()
  if CFG.ma_enabled then
    return "MA" .. tostring(CFG.ma_period)
  end
  return "MA off"
end

local function status_info()
  local st = "idle"
  local st_color = C.text_dim
  local tone = "idle"

  if S.http_busy then
    if S.http_job == "ticker" then
      st = "live"
    elseif S.http_job == "kline" then
      st = "sync"
    else
      st = "busy"
    end
    st_color = C.warn
    tone = "warn"
  elseif S.kline_loading then
    st = "sync"
    st_color = C.warn
    tone = "warn"
  elseif S.ticker_loading then
    st = "live"
    st_color = C.warn
    tone = "warn"
  elseif S.valid then
    st = CFG.mode == "candle" and "kline" or "line"
    st_color = current_color()
    tone = (type(S.change) == "number" and S.change < 0) and "down" or "up"
  elseif S.last_error then
    st = "err"
    st_color = C.down
    tone = "error"
  end

  return st, st_color, tone
end

local function build_detail_text()
  return CFG.interval .. " " .. mode_text(CFG.mode) .. " " .. ma_status_text()
end

local function build_subinfo_text()
  if S.valid then
    return fmt_signed(S.change) .. " " .. fmt_pct(S.change_pct)
  end
  return short_text(S.last_error or "Waiting data", 18)
end

local function build_updated_text()
  if S.valid and S.last_update_text and S.last_update_text ~= "" then
    return "UPD " .. S.last_update_text
  end
  return "UTC " .. (S.clock_text or "--:--:--")
end

local function build_refresh_text()
  local rt = ms_to_sec_ceil(S.next_ticker_at or 0)
  local rk = ms_to_sec_ceil(S.next_kline_at or 0)
  return fmt_countdown_short(rt) .. "/" .. fmt_countdown_short(rk), rt, rk
end

local function build_footer_left_text()
  return "L/R " .. tostring(CFG.interval or "--")
end

local function mark_ticker_due(ms)
  S.next_ticker_at = now_ms() + (ms or 0)
end

local function mark_kline_due(ms)
  S.next_kline_at = now_ms() + (ms or 0)
end

local function url_decode(s)
  s = s or ""
  s = s:gsub("+", " ")
  s = s:gsub("%%(%x%x)", function(h)
    return string.char(tonumber(h, 16))
  end)
  return s
end

local function parse_query(q)
  local out = {}
  q = q or ""
  for seg in string.gmatch(q, "([^&]+)") do
    local k, v = seg:match("^([^=]*)=(.*)$")
    if not k then
      k = seg
      v = ""
    end
    out[url_decode(k)] = url_decode(v)
  end
  return out
end

local function json_response(tbl)
  local body, err
  if json and json.encode then
    local ok, res, jerr = pcall(json.encode, tbl)
    if ok then
      body, err = res, jerr
    else
      err = res
    end
  else
    err = "json missing"
  end
  if not body then
    body = "{\"ok\":false,\"err\":\"" .. tostring(err) .. "\"}"
  end

  return {
    status = "200 OK",
    type = "application/json",
    headers = {
      ["cache-control"] = "no-store",
      ["access-control-allow-origin"] = "*",
    },
    body = body,
  }
end

local function text_response(body)
  return {
    status = "200 OK",
    type = "text/plain; charset=utf-8",
    headers = { ["cache-control"] = "no-store" },
    body = body or "",
  }
end

local function html_response(body)
  return {
    status = "200 OK",
    type = "text/html; charset=utf-8",
    headers = { ["cache-control"] = "no-store" },
    body = body or "",
  }
end

local function maybe_decompress(body, headers)
  if type(body) ~= "string" then return body, nil end
  if type(headers) ~= "table" then return body, nil end

  local enc = headers["content-encoding"]
  if type(enc) ~= "string" then return body, nil end
  if not enc:find("gzip", 1, true) then return body, nil end

  if not zlib or not zlib.isgzip or not zlib.gunzip then
    return nil, "gzip no zlib"
  end

  if not zlib.isgzip(body) then
    return nil, "gzip bad body"
  end

  local plain, err = zlib.gunzip(body)
  if not plain then
    return nil, err or "gunzip failed"
  end
  return plain, nil
end

local function build_http_error_detail(code, body)
  local num = tonumber(code)
  if not num or num == 0 then
    return "net offline"
  end
  local detail = "http " .. tostring(num)
  if type(body) ~= "string" or #body == 0 then
    return detail
  end

  local text = body
  text = text:gsub("[%c]+", " ")
  text = text:gsub("%s+", " ")
  text = text:gsub("^%s+", "")
  text = text:gsub("%s+$", "")

  if #text == 0 then
    return detail
  end

  if #text > 160 then
    text = text:sub(1, 160) .. "..."
  end

  return text
end

local function finish_http_response(callback, code, body, headers)
  S.http_busy = false
  S.http_job = nil
  if not S.running then return end

  local num_code = tonumber(code)
  if num_code ~= 200 then
    callback(false, nil, build_http_error_detail(code, body), num_code or 0, headers)
    return
  end

  if type(body) ~= "string" or #body == 0 then
    callback(false, nil, "empty body", num_code, headers)
    return
  end

  local plain, derr = maybe_decompress(body, headers)
  if not plain then
    callback(false, nil, derr or "decode body", num_code, headers)
    return
  end

  if not json or not json.decode then
    callback(false, nil, "json missing", num_code, headers)
    return
  end

  local ok, doc, jerr = pcall(json.decode, plain)
  if not ok or not doc then
    callback(false, nil, "json " .. tostring(jerr or doc), num_code, headers)
    return
  end

  callback(true, doc, nil, num_code, headers)
end

local function request_json(job_name, url, callback)
  if S.http_busy then
    return false
  end

  if not http or not http.get then
    callback(false, nil, "http missing", 0, nil)
    return true
  end

  S.http_busy = true
  S.http_job = job_name

  local accept_encoding = "identity"
  if zlib and zlib.isgzip and zlib.gunzip then
    accept_encoding = "gzip, identity"
  end

  local opts = {
    headers = {
      ["Accept"] = "application/json",
      ["Accept-Encoding"] = accept_encoding,
      ["Cache-Control"] = "no-cache",
      ["Pragma"] = "no-cache",
      ["User-Agent"] = "btc-lua-app/4.0",
    },
    timeout = 5000,
  }

  local ok, res, body, headers = pcall(http.get, url, opts, function(code, resp_body, resp_headers)
    finish_http_response(callback, code, resp_body, resp_headers)
  end)

  if not ok then
    S.http_busy = false
    S.http_job = nil
    callback(false, nil, "http error", 0, nil)
    return true
  end

  if res == true then
    return true
  end

  if type(res) == "number" then
    finish_http_response(callback, res, body, headers)
    return true
  end

  S.http_busy = false
  S.http_job = nil
  callback(false, nil, "http unavailable", 0, nil)
  return true
end

-- =====================================
-- data model
-- =====================================
local function build_effective_closes()
  local out = {}
  local n = #S.closes
  for i = 1, n do
    out[i] = S.closes[i]
  end

  if n >= 1 and type(S.live_price) == "number" then
    out[n] = S.live_price
  end

  return out
end

local function build_ma_series(period)
  period = tonumber(period) or 10
  if period < 2 then period = 2 end

  local eff = build_effective_closes()
  local out = {}
  local sum = 0

  for i = 1, #eff do
    sum = sum + eff[i]
    if i > period then
      sum = sum - eff[i - period]
    end

    if i >= period then
      out[i] = sum / period
    else
      out[i] = nil
    end
  end

  return out
end

local function parse_klines(doc)
  if type(doc) ~= "table" then
    return nil, "json type"
  end

  local candles = {}
  local closes = {}

  for _, row in ipairs(doc) do
    if type(row) == "table" then
      local open_t  = tonumber(row[1])
      local open_p  = tonumber(row[2])
      local high_p  = tonumber(row[3])
      local low_p   = tonumber(row[4])
      local close_p = tonumber(row[5])
      local close_t = tonumber(row[7])

      if open_p and high_p and low_p and close_p then
        candles[#candles + 1] = {
          open_time = open_t or 0,
          close_time = close_t or 0,
          open = open_p,
          high = high_p,
          low = low_p,
          close = close_p,
        }
        closes[#closes + 1] = close_p
      end
    end
  end

  if #candles < 2 then
    return nil, "points<2"
  end

  local first = closes[1]
  local last = closes[#closes]
  local prev = closes[#closes - 1] or first

  local minp = candles[1].low
  local maxp = candles[1].high
  for i = 2, #candles do
    if candles[i].low < minp then minp = candles[i].low end
    if candles[i].high > maxp then maxp = candles[i].high end
  end

  return {
    candles = candles,
    closes = closes,
    first_price = first,
    prev_price = prev,
    kline_last_close = last,
    min_price = minp,
    max_price = maxp,
  }
end

local function recompute_derived_fields()
  local curr = S.live_price or S.kline_last_close
  S.current_price = curr

  if type(S.first_price) == "number" and type(curr) == "number" then
    S.change = curr - S.first_price
    if S.first_price ~= 0 then
      S.change_pct = (S.change / S.first_price) * 100
    else
      S.change_pct = 0
    end
  else
    S.change = nil
    S.change_pct = nil
  end

  S.ma = build_ma_series(CFG.ma_period)
end

local function apply_kline_data(parsed)
  S.candles = parsed.candles
  S.closes = parsed.closes
  S.first_price = parsed.first_price
  S.prev_price = parsed.prev_price
  S.kline_last_close = parsed.kline_last_close
  S.min_price = parsed.min_price
  S.max_price = parsed.max_price
  S.valid = true

  recompute_derived_fields()
  mark_chart_dirty()
end

local function apply_live_price(price)
  if type(price) == "number" then
    S.live_price = price
    if S.valid then
      recompute_derived_fields()
      mark_chart_dirty()
    else
      S.current_price = price
    end
  end
end

local function reset_chart_state(reset_live_price)
  S.valid = false
  S.candles = {}
  S.closes = {}
  S.ma = {}
  S.first_price = nil
  S.prev_price = nil
  S.kline_last_close = nil
  S.min_price = nil
  S.max_price = nil
  S.change = nil
  S.change_pct = nil
  S.last_error = nil
  S.last_http_code = nil

  if reset_live_price then
    S.live_price = nil
  end

  if type(S.live_price) == "number" then
    S.current_price = S.live_price
  else
    S.current_price = nil
  end

  mark_chart_dirty()
end

-- =====================================
-- chart
-- =====================================
local function chart_visible_range()
  local n = #S.candles
  if n <= 0 then
    return 1, 0, 0
  end

  if CFG.mode == "candle" then
    local limit = app.CANDLE_VISIBLE_LIMIT or 32
    if n > limit then
      return n - limit + 1, n, limit
    end
  end

  return 1, n, n
end

local function compute_price_bounds()
  if not S.valid or #S.candles == 0 then
    return nil, nil
  end

  local first_idx, last_idx = chart_visible_range()
  local first = S.candles[first_idx]
  if not first then
    return nil, nil
  end

  local minp = first.low
  local maxp = first.high

  for i = first_idx, last_idx do
    local c = S.candles[i]
    if c then
      if c.low < minp then minp = c.low end
      if c.high > maxp then maxp = c.high end
    end
  end

  if CFG.ma_enabled and S.ma then
    for i = first_idx, last_idx do
      local v = S.ma[i]
      if type(v) == "number" then
        if v < minp then minp = v end
        if v > maxp then maxp = v end
      end
    end
  end

  if type(S.live_price) == "number" then
    if S.live_price < minp then minp = S.live_price end
    if S.live_price > maxp then maxp = S.live_price end
  end

  return minp, maxp
end

local function price_to_y(price, lo, hi, iy, ih)
  local ratio = (hi - price) / (hi - lo)
  ratio = clamp(ratio, 0, 1)
  return iy + math.floor(ratio * (ih - 1) + 0.5)
end

local function draw_chart_background()
  if lv_canvas_fill_bg then
    pcall(lv_canvas_fill_bg, UI.chart, C.panel, 255)
  elseif lv_canvas_fill then
    pcall(lv_canvas_fill, UI.chart, C.panel, 255)
  end

  draw_line(UI.chart, 0, 0, app.CHART_W - 1, 0, C.border, 140, 1)
  draw_line(UI.chart, 0, app.CHART_H - 1, app.CHART_W - 1, app.CHART_H - 1, C.border, 140, 1)
  draw_line(UI.chart, 0, 0, 0, app.CHART_H - 1, C.border, 140, 1)
  draw_line(UI.chart, app.CHART_W - 1, 0, app.CHART_W - 1, app.CHART_H - 1, C.border, 140, 1)

  local ix, iy, iw, ih = chart_inner_rect()

  for i = 0, 3 do
    local gy = iy + math.floor(i * (ih - 1) / 3 + 0.5)
    draw_line(UI.chart, ix, gy, ix + iw - 1, gy, C.grid, 120, 1)
  end

  for i = 0, 4 do
    local gx = ix + math.floor(i * (iw - 1) / 4 + 0.5)
    draw_line(UI.chart, gx, iy, gx, iy + ih - 1, C.grid, 80, 1)
  end
end

local function draw_chart_message(msg)
  clear_chart_bounds()
  local y = math.floor((app.CHART_H - 16) / 2)
  draw_chart_text(4, y, app.CHART_W - 8, short_text(msg or "No data", 22), C.text_sub, 255, ALIGN_CENTER, 14)
end

local function draw_chart_empty(msg)
  draw_chart_background()
  draw_chart_message(msg)
end

local function draw_ma_line(lo, hi, ix, iy, iw, ih, first_idx, last_idx)
  if not CFG.ma_enabled then return end
  if not S.ma or #S.ma < 2 then return end

  first_idx = first_idx or 1
  last_idx = last_idx or #S.ma
  if first_idx < 1 then first_idx = 1 end
  if last_idx > #S.ma then last_idx = #S.ma end

  local span = last_idx - first_idx
  if span < 1 then return end

  local last_x = nil
  local last_y = nil

  for i = first_idx, last_idx do
    local v = S.ma[i]
    if type(v) == "number" then
      local x = ix + math.floor((i - first_idx) * (iw - 1) / span + 0.5)
      local y = price_to_y(v, lo, hi, iy, ih)

      if last_x ~= nil then
        draw_line(UI.chart, last_x, last_y, x, y, C.ma, 255, 1)
      end

      last_x = x
      last_y = y
    else
      last_x = nil
      last_y = nil
    end
  end
end

local function draw_live_price_line(lo, hi, ix, iy, iw, ih)
  if type(S.live_price) ~= "number" then return end
  local y = price_to_y(S.live_price, lo, hi, iy, ih)
  draw_line(UI.chart, ix, y, ix + iw - 1, y, C.live, 180, 1)
  if lv_canvas_draw_rect then
    pcall(lv_canvas_draw_rect, UI.chart, ix + iw - 4, y - 2, 4, 5, C.live, 255)
  end
end

local function draw_line_chart(lo, hi, ix, iy, iw, ih)
  local eff = build_effective_closes()
  local n = #eff
  if n < 2 then
    draw_chart_message("No data")
    return
  end

  local color = current_color()
  local last_x = nil
  local last_y = nil

  for i = 1, n do
    local p = eff[i]
    local x = ix + math.floor((i - 1) * (iw - 1) / (n - 1) + 0.5)
    local y = price_to_y(p, lo, hi, iy, ih)

    if last_x ~= nil then
      draw_line(UI.chart, last_x, last_y, x, y, color, 255, 2)
    end

    last_x = x
    last_y = y
  end

  if last_x and last_y and lv_canvas_draw_rect then
    pcall(lv_canvas_draw_rect, UI.chart, last_x - 2, last_y - 2, 5, 5, color, 255)
  end
end

local function draw_candles(lo, hi, ix, iy, iw, ih)
  local n = #S.candles
  if n < 1 then
    draw_chart_message("No data")
    return
  end

  local first_idx, _, visible_n = chart_visible_range()
  if visible_n < 1 then
    draw_chart_message("No data")
    return
  end

  local step = iw / visible_n
  local body_w = math.floor(step * 0.62)
  if body_w < 2 then body_w = 2 end
  if body_w > 6 then body_w = 6 end

  for pos = 1, visible_n do
    local i = first_idx + pos - 1
    local c = S.candles[i]
    local cx = ix + math.floor((pos - 0.5) * step + 0.5)

    local y_open = price_to_y(c.open, lo, hi, iy, ih)
    local y_close = price_to_y(c.close, lo, hi, iy, ih)
    local y_high = price_to_y(c.high, lo, hi, iy, ih)
    local y_low = price_to_y(c.low, lo, hi, iy, ih)

    draw_line(UI.chart, cx, y_high, cx, y_low, C.wick, 255, 1)

    local top = y_open
    local bottom = y_close
    if y_close < y_open then
      top = y_close
      bottom = y_open
    end

    local body_h = bottom - top + 1
    if body_h < 1 then body_h = 1 end

    local color = C.up
    if c.close < c.open then
      color = C.down
    end

    local x = cx - math.floor(body_w / 2)
    if lv_canvas_draw_rect then
      pcall(lv_canvas_draw_rect, UI.chart, x, top, body_w, body_h, color, 255)
    end
  end
end

local function redraw_chart_body()
  if (S.kline_loading or S.http_job == "kline") and not S.valid then
    draw_chart_empty("Loading...")
  elseif not S.valid or #S.candles == 0 then
    draw_chart_empty(S.last_error or "No data")
  else
    draw_chart_background()

    local minp, maxp = compute_price_bounds()
    if type(minp) ~= "number" or type(maxp) ~= "number" then
      draw_chart_message("No data")
    else
      local spread = maxp - minp
      local pad = spread * 0.08
      if pad < 0.5 then pad = 0.5 end

      local lo = minp - pad
      local hi = maxp + pad
      if hi <= lo then hi = lo + 1 end

      local ix, iy, iw, ih = chart_inner_rect()
      local first_idx, last_idx = chart_visible_range()

      if CFG.mode == "line" then
        draw_line_chart(lo, hi, ix, iy, iw, ih)
      else
        draw_candles(lo, hi, ix, iy, iw, ih)
      end

      draw_ma_line(lo, hi, ix, iy, iw, ih, first_idx, last_idx)
      draw_live_price_line(lo, hi, ix, iy, iw, ih)

      set_chart_bounds(maxp, minp)
    end
  end
end

local function redraw_chart(force)
  if not UI.chart then
    return false
  end

  if (not force) and (not S.chart_dirty) then
    return false
  end

  local use_explicit_frame = canvas_frame_begin(UI.chart)
  local ok, err = xpcall(redraw_chart_body, chart_error_handler)
  canvas_frame_end(UI.chart, use_explicit_frame)

  if not ok then
    print("[btc_trend] chart redraw error", err)
    mark_chart_dirty()
    return false
  end

  S.chart_dirty = false
  return true
end

-- =====================================
-- UI
-- =====================================
local function build_ui()
  UI.root = lv_scr_act()
  clear_root()
  init_fonts()
  UI.info_card = nil
  UI.footer_card = nil

  UI.bg = lv_obj_create(UI.root)
  lv_obj_set_pos(UI.bg, 0, 0)
  lv_obj_set_size(UI.bg, app.SCREEN_W, app.SCREEN_H)
  lv_obj_set_style_bg_color(UI.bg, C.bg, MAIN_STYLE)
  lv_obj_set_style_bg_opa(UI.bg, 255, MAIN_STYLE)
  lv_obj_set_style_border_width(UI.bg, 0, MAIN_STYLE)
  lv_obj_set_style_radius(UI.bg, 0, MAIN_STYLE)

  UI.chart_card = lv_obj_create(UI.root)
  lv_obj_set_pos(UI.chart_card, app.CHART_PANEL_X, app.CHART_PANEL_Y)
  lv_obj_set_size(UI.chart_card, app.CHART_PANEL_W, app.CHART_PANEL_H)
  style_card(UI.chart_card, C.panel_soft, C.panel_hi, 6, 0)

  local clip_mode = rawget(_G, "LV_LABEL_LONG_CLIP") or 2

  UI.title = lv_label_create(UI.root)
  lv_label_set_text(UI.title, symbol_text(CFG.symbol))
  lv_obj_set_pos(UI.title, 10, 8)
  set_label_width(UI.title, 136)
  set_label_long_mode(UI.title, clip_mode)
  set_label_font(UI.title, 12)
  set_label_color(UI.title, C.text_sub, 255)

  UI.status = lv_label_create(UI.root)
  lv_label_set_text(UI.status, "idle")
  lv_obj_set_pos(UI.status, 156, 8)
  set_label_width(UI.status, 74)
  set_label_long_mode(UI.status, clip_mode)
  set_label_text_align(UI.status, ALIGN_RIGHT)
  set_label_font(UI.status, 12)
  set_label_color(UI.status, C.text_dim, 255)

  UI.price = lv_label_create(UI.root)
  lv_label_set_text(UI.price, "--")
  lv_obj_set_pos(UI.price, 10, 24)
  apply_price_font()
  set_label_color(UI.price, C.text_main, 255)

  UI.subinfo = lv_label_create(UI.root)
  lv_label_set_text(UI.subinfo, "--")
  lv_obj_set_pos(UI.subinfo, 10, 60)
  set_label_width(UI.subinfo, 118)
  set_label_long_mode(UI.subinfo, clip_mode)
  set_label_font(UI.subinfo, 12)
  set_label_color(UI.subinfo, C.text_sub, 255)

  UI.detail = lv_label_create(UI.root)
  lv_label_set_text(UI.detail, "--")
  lv_obj_set_pos(UI.detail, 128, 60)
  set_label_width(UI.detail, 102)
  set_label_long_mode(UI.detail, clip_mode)
  set_label_text_align(UI.detail, ALIGN_RIGHT)
  set_label_font(UI.detail, 12)
  set_label_color(UI.detail, C.live, 255)

  UI.updated = lv_label_create(UI.root)
  lv_label_set_text(UI.updated, "--:--:--")
  lv_obj_set_pos(UI.updated, 10, 78)
  set_label_width(UI.updated, 220)
  set_label_long_mode(UI.updated, clip_mode)
  set_label_font(UI.updated, 12)
  set_label_color(UI.updated, C.text_dim, 255)

  UI.chart = lv_canvas_create(UI.chart_card, app.CHART_W, app.CHART_H, CANVAS_FMT)
  lv_obj_set_pos(UI.chart, app.CHART_X, app.CHART_Y)
  lv_obj_set_style_radius(UI.chart, 2, MAIN_STYLE)
  lv_obj_set_style_border_width(UI.chart, 0, MAIN_STYLE)
  lv_obj_set_style_bg_opa(UI.chart, 0, MAIN_STYLE)
  if lv_obj_set_style_clip_corner then
    pcall(function() lv_obj_set_style_clip_corner(UI.chart, true, MAIN_STYLE) end)
  end

  UI.maxv = nil
  UI.minv = nil

  UI.footer_left = lv_label_create(UI.root)
  lv_label_set_text(UI.footer_left, "")
  lv_obj_set_pos(UI.footer_left, 10, 218)
  set_label_width(UI.footer_left, 108)
  set_label_long_mode(UI.footer_left, clip_mode)
  set_label_font(UI.footer_left, 12)
  set_label_color(UI.footer_left, C.text_sub, 255)

  UI.footer_right = lv_label_create(UI.root)
  lv_label_set_text(UI.footer_right, "")
  lv_obj_set_pos(UI.footer_right, 122, 218)
  set_label_width(UI.footer_right, 108)
  set_label_long_mode(UI.footer_right, clip_mode)
  set_label_text_align(UI.footer_right, ALIGN_RIGHT)
  set_label_font(UI.footer_right, 12)
  set_label_color(UI.footer_right, C.text_dim, 255)

  redraw_chart()
end

refresh_ui = function()
  local st, st_color = status_info()

  set_label_text(UI.title, symbol_text(CFG.symbol))
  set_label_text(UI.status, string.upper(st))
  set_label_color(UI.status, st_color, 255)
  apply_price_font()

  if type(S.current_price) == "number" then
    set_label_text(UI.price, fmt_price(S.current_price))
    set_label_color(UI.price, current_color(), 255)
  else
    set_label_text(UI.price, "--")
    set_label_color(UI.price, C.text_main, 255)
  end

  set_label_text(UI.detail, build_detail_text())

  if S.valid then
    set_label_text(UI.subinfo, build_subinfo_text())
    set_label_color(UI.subinfo, current_color(), 255)
  else
    set_label_text(UI.subinfo, build_subinfo_text())
    set_label_color(UI.subinfo, C.text_sub, 255)
  end

  local clock_text = fmt_clock_utc()
  if clock_text ~= S.clock_text then
    S.clock_text = clock_text
  end

  set_label_text(UI.updated, build_updated_text())

  local refresh_text = build_refresh_text()
  set_label_text(UI.footer_left, build_footer_left_text())
  set_label_text(UI.footer_right, refresh_text)

  if S.chart_dirty then
    redraw_chart()
  end
end

-- =====================================
-- fetchers
-- =====================================
local function on_request_fail(kind, err, code)
  local num_code = tonumber(code)
  if not num_code or num_code == 0 then
    S.last_error = kind .. " offline"
  else
    S.last_error = kind .. " " .. tostring(err or num_code)
  end
  S.last_http_code = num_code or -1
  if not S.valid then
    mark_chart_dirty()
  end
  print("[btc_trend]", kind, "fail", S.last_http_code, S.last_error)
  refresh_ui()
end

local function fetch_ticker_only()
  if S.http_busy then return false end

  local req_symbol = CFG.symbol
  local url = app.BASE_URL .. "/api/v3/ticker/price?symbol=" .. req_symbol

  S.ticker_loading = true

  local ok = request_json("ticker", url, function(success, doc, err, code)
    S.ticker_loading = false
    mark_ticker_due(app.TICKER_REFRESH_MS)

    if req_symbol ~= CFG.symbol then
      refresh_ui()
      return
    end

    if not success then
      on_request_fail("ticker", err, code)
      return
    end

    local p = nil
    if type(doc) == "table" then
      p = tonumber(doc.price)
    end

    if not p then
      on_request_fail("ticker", "bad price", code)
      return
    end

    apply_live_price(p)
    S.last_error = nil
    S.last_http_code = 200
    S.last_update_ms = now_ms()
    S.last_update_text = fmt_clock_utc()

    refresh_ui()
  end)

  if not ok then
    S.ticker_loading = false
    refresh_ui()
    return false
  end

  refresh_ui()
  return true
end

local function fetch_kline_only()
  if S.http_busy then return false end

  local req_symbol = CFG.symbol
  local req_interval_label = CFG.interval
  local req_interval_api = interval_api(req_interval_label)

  local url = app.BASE_URL
    .. "/api/v3/klines?symbol=" .. req_symbol
    .. "&interval=" .. req_interval_api
    .. "&limit=" .. tostring(app.KLINE_LIMIT)

  S.kline_loading = true
  if not S.valid then
    mark_chart_dirty()
  end

  local ok = request_json("kline", url, function(success, doc, err, code)
    S.kline_loading = false
    mark_kline_due(app.KLINE_REFRESH_MS)

    if req_symbol ~= CFG.symbol or req_interval_label ~= CFG.interval then
      refresh_ui()
      return
    end

    if not success then
      on_request_fail("kline", err, code)
      return
    end

    local parsed, perr = parse_klines(doc)
    if not parsed then
      on_request_fail("kline", "parse " .. tostring(perr), code)
      return
    end

    apply_kline_data(parsed)
    S.last_error = nil
    S.last_http_code = 200
    S.last_update_ms = now_ms()
    S.last_update_text = fmt_clock_utc()

    refresh_ui()
  end)

  if not ok then
    S.kline_loading = false
    if not S.valid then
      mark_chart_dirty()
    end
    refresh_ui()
    return false
  end

  refresh_ui()
  return true
end

process_http_queue = function()
  if S.http_busy then
    return
  end

  local t = now_ms()

  if (not S.valid) and t >= (S.next_kline_at or 0) then
    fetch_kline_only()
    return
  end

  if t >= (S.next_ticker_at or 0) then
    fetch_ticker_only()
    return
  end

  if t >= (S.next_kline_at or 0) then
    fetch_kline_only()
    return
  end
end

-- =====================================
-- settings
-- =====================================
local function queue_full_refresh()
  mark_ticker_due(0)
  mark_kline_due(0)
end

local function apply_settings(new_cfg, fetch_now)
  local need_kline = false
  local need_ticker = false
  local chart_style_changed = false
  local symbol_changed = false

  if new_cfg.symbol and allowed_symbol(new_cfg.symbol) and new_cfg.symbol ~= CFG.symbol then
    CFG.symbol = new_cfg.symbol
    need_kline = true
    need_ticker = true
    symbol_changed = true
  end

  if new_cfg.interval then
    local label = normalize_interval(new_cfg.interval)
    if label and label ~= CFG.interval then
      CFG.interval = label
      need_kline = true
      chart_style_changed = true
    end
  end

  if new_cfg.mode and is_allowed_mode(new_cfg.mode) and new_cfg.mode ~= CFG.mode then
    CFG.mode = new_cfg.mode
    chart_style_changed = true
  end

  if new_cfg.ma_enabled ~= nil then
    if new_cfg.ma_enabled == true or new_cfg.ma_enabled == "1" or new_cfg.ma_enabled == "true" then
      if not CFG.ma_enabled then
        CFG.ma_enabled = true
        chart_style_changed = true
      end
    elseif new_cfg.ma_enabled == false or new_cfg.ma_enabled == "0" or new_cfg.ma_enabled == "false" then
      if CFG.ma_enabled then
        CFG.ma_enabled = false
        chart_style_changed = true
      end
    end
  end

  if new_cfg.ma_period ~= nil then
    local p = tonumber(new_cfg.ma_period)
    if p and p >= 2 and p <= 30 then
      p = math.floor(p)
      if p ~= CFG.ma_period then
        CFG.ma_period = p
        chart_style_changed = true
      end
      if S.valid then
        recompute_derived_fields()
      end
    end
  end

  if need_kline then
    reset_chart_state(symbol_changed)
    S.kline_loading = true
    mark_kline_due(0)
  end
  if need_ticker then
    mark_ticker_due(0)
  end
  if chart_style_changed then
    mark_chart_dirty()
  end

  refresh_ui()

  if fetch_now then
    process_http_queue()
  end
end

-- =====================================
-- web
-- =====================================
local function build_web_html()
  return [=[
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>BTC Trend Console</title>
<style>
*{box-sizing:border-box}
body{margin:0;font-family:system-ui,-apple-system,sans-serif;background:#eef3fb;color:#111827;padding:20px}
.card{max-width:720px;margin:0 auto;background:#fff;border-radius:16px;padding:20px;box-shadow:0 8px 24px rgba(15,23,42,.08)}
h1{margin:0 0 8px;font-size:24px}
.row{display:grid;grid-template-columns:repeat(2,1fr);gap:12px;margin:16px 0}
label{display:flex;flex-direction:column;gap:6px;font-size:13px;color:#475569}
select,input,button{padding:10px 12px;border-radius:10px;border:1px solid #cbd5e1;font:inherit}
button{background:#0a84ff;color:#fff;border:none;font-weight:600;cursor:pointer}
button.sec{background:#e2e8f0;color:#1e293b}
pre{background:#f8fafc;padding:12px;border-radius:10px;overflow:auto;font-size:12px}
</style>
</head>
<body>
<div class="card">
  <h1 id="title">BTC / USDT</h1>
  <div id="price" style="font-size:32px;font-weight:700">--</div>
  <div class="row">
    <label>Symbol<select id="symbol"><option value="BTCUSDT">BTC / USDT</option><option value="ETHUSDT">ETH / USDT</option><option value="SOLUSDT">SOL / USDT</option></select></label>
    <label>Interval<select id="interval"><option value="1m">1m</option><option value="1h">1h</option><option value="1day">1day</option><option value="1week">1week</option></select></label>
    <label>Mode<select id="mode"><option value="candle">Candle</option><option value="line">Line</option></select></label>
    <label>MA Period<input id="ma_period" type="number" min="2" max="30" value="10"></label>
    <label>MA Enabled<select id="ma_enabled"><option value="1">On</option><option value="0">Off</option></select></label>
  </div>
  <div style="display:flex;gap:10px">
    <button onclick="applyCfg()">Apply</button>
    <button class="sec" onclick="refreshNow()">Refresh</button>
  </div>
  <pre id="state">loading...</pre>
</div>
<script>
const base = location.pathname.replace(/\/+$/, '');
async function load(){
  const r = await fetch(base + '/api/state?_=' + Date.now());
  const s = await r.json();
  document.getElementById('title').textContent = s.symbol_text || s.symbol;
  document.getElementById('price').textContent = (s.current_price_text || '--') + ' (' + (s.change_pct_text || '--%') + ')';
  document.getElementById('symbol').value = s.symbol;
  document.getElementById('interval').value = s.interval;
  document.getElementById('mode').value = s.mode;
  document.getElementById('ma_period').value = s.ma_period;
  document.getElementById('ma_enabled').value = s.ma_enabled ? '1' : '0';
  document.getElementById('state').textContent = JSON.stringify(s, null, 2);
}
async function applyCfg(){
  const q = new URLSearchParams({
    symbol: document.getElementById('symbol').value,
    interval: document.getElementById('interval').value,
    mode: document.getElementById('mode').value,
    ma_period: document.getElementById('ma_period').value,
    ma_enabled: document.getElementById('ma_enabled').value
  });
  await fetch(base + '/api/set?' + q.toString());
  load();
}
async function refreshNow(){
  await fetch(base + '/api/refresh');
  load();
}
load();
setInterval(load, 2000);
</script>
</body>
</html>
]=]
end

local function state_snapshot()
  local st, _, tone = status_info()
  local refresh_text = build_refresh_text()
  return {
    ok = true,
    symbol = CFG.symbol,
    symbol_text = symbol_text(CFG.symbol),
    interval = CFG.interval,
    interval_api = interval_api(CFG.interval),
    mode = CFG.mode,
    mode_text = mode_text(CFG.mode),
    ma_enabled = CFG.ma_enabled,
    ma_period = CFG.ma_period,
    ma_text = ma_status_text(),
    detail_text = build_detail_text(),

    status_text = st,
    status_tone = tone,

    http_busy = S.http_busy,
    http_job = S.http_job,
    ticker_loading = S.ticker_loading,
    kline_loading = S.kline_loading,

    valid = S.valid,
    last_error = S.last_error,
    last_http_code = S.last_http_code,

    live_price = S.live_price,
    kline_last_close = S.kline_last_close,
    current_price = S.current_price,
    current_price_text = fmt_price(S.current_price),

    change = S.change,
    change_text = fmt_signed(S.change),
    change_pct = S.change_pct,
    change_pct_text = fmt_pct(S.change_pct),

    min_price = S.min_price,
    max_price = S.max_price,

    last_update = S.last_update_text,
    updated_text = build_updated_text(),
    utc_clock = S.clock_text,
    next_ticker_at = S.next_ticker_at,
    next_kline_at = S.next_kline_at,
    next_ticker_in_s = ms_to_sec_ceil(S.next_ticker_at or 0),
    next_kline_in_s = ms_to_sec_ceil(S.next_kline_at or 0),
    refresh_text = refresh_text,

    count = #S.candles,
  }
end

local function register_route(method, route, handler)
  if not httpd or not httpd.dynamic then return end
  local err = httpd.dynamic(method, route, handler)
  if not err then
    app.routes[#app.routes + 1] = { method = method, route = route }
  end
end

local function unregister_routes()
  if not httpd or not httpd.unregister then
    app.routes = {}
    return
  end
  for i = #app.routes, 1, -1 do
    local item = app.routes[i]
    pcall(function() httpd.unregister(item.method, item.route) end)
  end
  app.routes = {}
end

local function start_web()
  if not httpd or not httpd.start then
    return
  end
  pcall(function()
    httpd.start({
      webroot = "/sd",
      auto_index = httpd.INDEX_NONE,
      max_handlers = 16,
    })
  end)

  local base = app.ROUTE_BASE
  register_route(httpd.GET, base, function() return html_response(build_web_html()) end)
  register_route(httpd.GET, base .. "/", function() return html_response(build_web_html()) end)
  register_route(httpd.GET, base .. "/api/state", function() return json_response(state_snapshot()) end)
  register_route(httpd.GET, base .. "/api/refresh", function()
    queue_full_refresh()
    process_http_queue()
    return json_response(state_snapshot())
  end)
  register_route(httpd.GET, base .. "/api/set", function(req)
    local q = parse_query((req and req.query) or "")
    apply_settings({
      symbol = q.symbol,
      interval = q.interval,
      mode = q.mode,
      ma_period = q.ma_period,
      ma_enabled = q.ma_enabled,
    }, true)
    return json_response(state_snapshot())
  end)
  register_route(httpd.GET, base .. "/health", function() return text_response("ok") end)

  if _G.app and _G.app.set_webui then
    pcall(function() _G.app.set_webui(true) end)
  end
end

-- =====================================
-- key handling
-- =====================================
local function handle_key(key_code)
  if type(key_code) ~= "number" then return end

  local t = now_ms()

  if t < INP.lock_until_ms then
    return
  end

  if (t - INP.last_key_ms) < app.KEY_DEBOUNCE_MS then
    return
  end

  INP.last_key_ms = t

  if key and key_code == key.LEFT then
    INP.lock_until_ms = t + app.KEY_LOCK_MS
    apply_settings({ interval = next_interval_label(-1) }, true)
  elseif key and key_code == key.RIGHT then
    INP.lock_until_ms = t + app.KEY_LOCK_MS
    apply_settings({ interval = next_interval_label(1) }, true)
  end
end

-- =====================================
-- lifecycle
-- =====================================
function app.stop()
  if not S.running then return end
  S.running = false

  if app.timers.tick then
    pcall(function()
      app.timers.tick:stop()
      app.timers.tick:unregister()
    end)
    app.timers.tick = nil
  end

  if key and key.off then
    pcall(function() key.off() end)
  end

  unregister_routes()
  if _G.app and _G.app.set_webui then
    pcall(function() _G.app.set_webui(false) end)
  end

  if lv_scr_act then
    clear_root()
  end
  release_fonts()
end

local function start_timers()
  if not tmr or not tmr.create then return end
  app.timers.tick = tmr.create()
  app.timers.tick:alarm(app.TIMER_TICK_MS, tmr.ALARM_AUTO, function()
    if not S.running then return end
    if _G.app and _G.app.exiting and _G.app.exiting() then
      app.stop()
      return
    end

    process_http_queue()
    refresh_ui()
  end)
end

local function init_events()
  if not key or not key.on then return end
  pcall(function() key.off() end)
  key.on(function(key_code)
    handle_key(key_code)
  end)
end

-- =====================================
-- boot
-- =====================================
build_ui()
refresh_ui()
init_events()
start_web()

mark_kline_due(0)
mark_ticker_due(0)

start_timers()
process_http_queue()
