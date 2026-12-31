-- weather: 240x240 HoloCubic 天气卡片（固件异步 HTTP + 渐进式图片补齐）
-- 数据在 /sd/apps/weather/weather.json：
--   city      城市名，如「武汉」（默认接口自动 geocoding → 经纬度）
--   api_url   可选自定义天气接口，占位符 {city}/{lat}/{lon}，返回 {"code":"200","now":{...}}
--   refresh_s 自动刷新间隔（秒，默认 600，范围 60..86400）
--   lat/lon/geo_city 默认接口缓存的经纬度，避免每次重复 geocoding
--   code/now 最近一次实况缓存（离线先显示，联网后自动刷新并写回）
-- 官方 320x240 完整版见同目录 main.upstream.lua。
--
-- 实时恢复优化：
--  1) 启动先 render() 纯色骨架 + 缓存文字，首帧 <100ms；背景/图标 PNG 每帧渐进补齐 1 张；
--  2) http.get(url, {timeout=5000}, cb) 异步签名，不阻塞主线程 5s、不二次整屏 render；
--  3) 切到后台由固件冻结 VM/视图，恢复时 app.on("restore") 仅在缓存过期时异步刷新。

local W, H = 240, 240
local BASE = "/sd/apps/weather"
local CFG = BASE .. "/weather.json"

local DEFAULT = {
    city = "武汉",
    api_url = "",
    refresh_s = 600,
    code = "200",
    now = {
        temp = "--", humidity = "--", windSpeed = "--", precip = "--",
        text = "Loading...", icon = "", obsTime = "",
    },
}

-- 国内直连 geocoding-api 对百分号编码的中文名常返回空 results，
-- 内置常用城市经纬度直接命中，既快又稳；英文城市名仍可走在线 geocoding。
local CITIES = {
    ["武汉"]   = { "30.58333", "114.26667" },
    ["北京"]   = { "39.90420", "116.40740" },
    ["上海"]   = { "31.23040", "121.47370" },
    ["广州"]   = { "23.12910", "113.26440" },
    ["深圳"]   = { "22.54310", "114.05790" },
    ["杭州"]   = { "30.27410", "120.15510" },
    ["南京"]   = { "32.06030", "118.79690" },
    ["宁波"]   = { "29.86830", "121.54400" },
    ["成都"]   = { "30.57280", "104.06680" },
    ["重庆"]   = { "29.56300", "106.55160" },
    ["西安"]   = { "34.34160", "108.93980" },
    ["苏州"]   = { "31.29890", "120.58530" },
    ["天津"]   = { "39.34340", "117.36160" },
    ["长沙"]   = { "28.22820", "112.93880" },
    ["青岛"]   = { "36.06710", "120.38260" },
    ["厦门"]   = { "24.47980", "118.08940" },
    ["合肥"]   = { "31.82060", "117.22720" },
    ["郑州"]   = { "34.74660", "113.62540" },
    ["济南"]   = { "36.65120", "117.12010" },
    ["福州"]   = { "26.07450", "119.29650" },
    ["昆明"]   = { "25.03890", "102.71830" },
    ["大连"]   = { "38.91400", "121.61470" },
    ["沈阳"]   = { "41.80570", "123.43150" },
    ["哈尔滨"] = { "45.80380", "126.53500" },
    ["中国香港"] = { "22.31930", "114.16940" },
}

local THEME_BG = {
    sunny = 0x12324E, partly = 0x102A44, cloudy = 0x0E2236,
    night = 0x081628, fog = 0x122634, rain = 0x0B2038,
    snow = 0x183148, storm = 0x0A182C,
}

-- 异步 HTTP：固件已支持 http.get(url, {timeout=5000}, cb) -> true（入队成功）
-- 回调签名 cb(code, body, headers[, err])；同时兼容仅同步返回的桩实现。
local function http_get_async(url, cb)
    local ok, a, b, c, d = pcall(http.get, url, { timeout = 5000 }, cb)
    if not ok then
        cb(0, nil, nil, tostring(a))
        return
    end
    if a == true then return end      -- 固件异步请求已入队
    if type(a) == "number" then       -- 同步/桩返回 code, body, headers
        cb(a, b, c, d)
    else
        cb(0, nil, nil, "http.get unavailable")
    end
end

local function url_encode(s)
    s = tostring(s or "")
    return string.gsub(s, "[^%w%.%_%-%~]", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
end

local function load_data()
    local ok, raw = pcall(file.getcontents, CFG)
    if ok and type(raw) == "string" and raw ~= "" then
        local dok, doc = pcall(sjson.decode, raw)
        if dok and type(doc) == "table" and type(doc.now) == "table" then
            doc.city = doc.city or DEFAULT.city
            doc.refresh_s = tonumber(doc.refresh_s) or 600
            doc.api_url = doc.api_url or ""
            return doc
        end
    end
    return DEFAULT
end

local data = load_data()
local http_err = false
local fetch_inflight = false

local function save_data()
    local ok, encoded = pcall(sjson.encode, data)
    if ok and type(encoded) == "string" then
        pcall(file.putcontents, CFG, encoded)
    end
end

-- WMO weather_code -> 官方背景/图标主题 + 英文描述（内置字体不含中文）
local function wmo_info(code)
    local c = tonumber(code)
    if c == nil then return "partly", "Partly Cloudy" end
    if c == 0 then return "sunny", "Clear"
    elseif c == 1 then return "partly", "Mainly Clear"
    elseif c == 2 then return "partly", "Partly Cloudy"
    elseif c == 3 then return "cloudy", "Overcast"
    elseif c == 45 or c == 48 then return "fog", "Fog"
    elseif c >= 51 and c <= 57 then return "rain", "Drizzle"
    elseif c >= 61 and c <= 67 then return "rain", "Rain"
    elseif c >= 71 and c <= 77 then return "snow", "Snow"
    elseif c >= 80 and c <= 82 then return "rain", "Showers"
    elseif c >= 85 and c <= 86 then return "snow", "Snow Showers"
    elseif c >= 95 then return "storm", "Thunderstorm"
    end
    return "partly", "Partly Cloudy"
end

local function apply_open_meteo(cur, time_str)
    if type(cur) ~= "table" then return false end
    local theme, text = wmo_info(cur.weather_code)
    data.code = "200"
    data.now = {
        temp = tostring(cur.temperature_2m or "--"),
        humidity = tostring(cur.relative_humidity_2m or "--"),
        windSpeed = tostring(cur.wind_speed_10m or "--"),
        precip = tostring(cur.precipitation or "0"),
        text = text,
        icon = tostring(cur.weather_code or ""),
        obsTime = tostring(time_str or ""):gsub("T", " "),
    }
    return true
end

local function pick_theme(text, icon, code)
    local s = string.lower(tostring(text or "") .. " " .. tostring(icon or ""))
    local c = tostring(code or "")
    if string.find(s, "partly") then
        return "partly"
    elseif string.find(s, "storm") or string.find(s, "thunder") or string.find(s, "96") or string.find(s, "95") then
        return "storm"
    elseif string.find(s, "snow") or string.find(s, "71") or string.find(s, "73") or string.find(s, "75") then
        return "snow"
    elseif string.find(s, "rain") or string.find(s, "drizzle") or string.find(s, "shower") or string.find(s, "61") or string.find(s, "63") or string.find(s, "65") then
        return "rain"
    elseif string.find(s, "fog") or string.find(s, "mist") or string.find(s, "45") or string.find(s, "48") then
        return "fog"
    elseif string.find(s, "overcast") or string.find(s, "cloudy") then
        return "cloudy"
    elseif string.find(s, "clear") or string.find(s, "sunny") or c == "1000" then
        return "sunny"
    end
    return "partly"
end

-- 中文字体（18chinese.bin）加载成功则用于城市名，固件字体缓存跨 App 复用
local cjk_font = nil
local okf, loaded_font = pcall(lv_font_load, BASE .. "/font/18chinese.bin")
if okf and loaded_font then cjk_font = loaded_font end

local root = lv_scr_act()

-- 骨架控件句柄：刷新时只改文字，避免每次 lv_obj_clean + 重复解码 PNG
local lbl_city, lbl_time, lbl_temp, lbl_desc, lbl_hint
local lbl_humidity, lbl_wind, lbl_precip
local img_bg, img_icon, img_hum, img_wind, img_prec
local shown_theme = nil
local asset_step = 0
local asset_tmr = nil

local function plain_box(x, y, w, h, color, opa, radius)
    local o = lv_obj_create(root)
    lv_obj_remove_style_all(o)
    lv_obj_set_pos(o, x, y)
    lv_obj_set_size(o, w, h)
    lv_obj_set_style_bg_color(o, color)
    lv_obj_set_style_bg_opa(o, opa)
    lv_obj_set_style_radius(o, radius or 0)
    lv_obj_set_style_border_width(o, 0)
    lv_obj_set_style_pad_all(o, 0)
    return o
end

local function label(x, y, text, size, color, font)
    local l = lv_label_create(root)
    lv_obj_set_pos(l, x, y)
    if font then
        lv_obj_set_style_text_font(l, font)
    else
        lv_obj_set_style_text_font(l, size)
    end
    lv_obj_set_style_text_color(l, color)
    lv_label_set_text(l, tostring(text))
    return l
end

local function hidden_img(x, y)
    local im = lv_img_create(root)
    lv_obj_set_pos(im, x, y)
    lv_obj_add_flag(im, LV_OBJ_FLAG_HIDDEN)
    return im
end

local function current_theme()
    local now = data.now or DEFAULT.now
    local obs = tostring(now.obsTime or "")
    local hour = tonumber(string.match(obs, "(%d%d):%d%d") or "12")
    local theme = pick_theme(now.text, now.icon, data.code)
    if hour and (hour >= 19 or hour < 6) and theme == "sunny" then
        theme = "night"
    end
    return theme
end

local function update_hint()
    if lbl_hint == nil then return end
    local hint = http_err and "HTTP FAILED  |  HOME LONG: ICONS"
                           or "HOME LONG: ICONS  TAP: RUN"
    lv_label_set_text(lbl_hint, hint)
    lv_obj_set_style_text_color(lbl_hint, http_err and 0xFF9AA5 or 0x9FBBD6)
end

-- 渐进补齐 PNG：每帧最多解码 1 张，避免首帧 132KB 背景 + 图标一起扫屏
local function load_next_assets()
    local theme = shown_theme
    if theme == nil then return end
    local step = asset_step
    local target, path, zoom = nil, nil, nil
    if step == 0 then
        target, path = img_bg, BASE .. "/assets/bg/" .. theme .. ".png"
    elseif step == 1 then
        target, path, zoom = img_icon, BASE .. "/assets/icons/" .. theme .. ".png", 300
    elseif step == 2 then
        target, path = img_hum, BASE .. "/assets/icons/humidity_sm.png"
    elseif step == 3 then
        target, path = img_wind, BASE .. "/assets/icons/wind_sm.png"
    elseif step == 4 then
        target, path = img_prec, BASE .. "/assets/icons/precip_sm.png"
    end
    if target == nil or shown_theme ~= theme then
        asset_tmr = nil
        return
    end
    lv_img_set_src(target, path)
    if zoom then lv_img_set_zoom(target, zoom) end
    lv_obj_clear_flag(target, LV_OBJ_FLAG_HIDDEN)
    asset_step = step + 1
    if asset_step < 5 and shown_theme == theme then
        if asset_tmr then pcall(function () asset_tmr:stop() end) end
        asset_tmr = tmr.create()
        asset_tmr:alarm(20, tmr.ALARM_SINGLE, load_next_assets)
    else
        asset_tmr = nil
    end
end

-- 首帧：纯色主题底 + 全部文字/卡片，无 PNG 解码，<100ms 可感
function render()
    if asset_tmr then pcall(function () asset_tmr:stop() end) end
    asset_tmr = nil
    lv_obj_clean(root)

    local now = data.now or DEFAULT.now
    local obs = tostring(now.obsTime or "")
    local hhmm = string.match(obs, "(%d%d:%d%d)") or "--:--"
    local theme = current_theme()
    shown_theme = theme
    asset_step = 0

    lv_obj_set_style_bg_color(root, THEME_BG[theme] or 0x081628)
    lv_obj_set_style_bg_opa(root, 255)

    -- 图片对象先隐藏占位，由 load_next_assets() 每帧渐进补齐
    img_bg = hidden_img(-40, 0)
    img_icon = hidden_img(150, 36)
    img_hum = hidden_img(26, 151)
    img_wind = hidden_img(98, 151)
    img_prec = hidden_img(172, 151)

    -- 顶部状态条：城市名（后台配置）+ 观测时间
    plain_box(0, 0, W, 26, 0x0A1A2E, 165, 0)
    local city = tostring(data.city or "")
    if city == "" then city = "WEATHER" end
    if cjk_font then
        lbl_city = label(12, 3, city, 12, 0xB8D6F2, cjk_font)
    else
        lbl_city = label(12, 7, city, 12, 0xB8D6F2)
    end
    lbl_time = label(186, 7, hhmm, 12, 0xE4F2FF)

    -- 主温度与天气描述
    lbl_temp = label(16, 40, tostring(now.temp or "--") .. "\194\176", 48, 0xFFFFFF)
    lbl_desc = label(18, 104, tostring(now.text or "Unknown"), 14, 0xD8EAFA)

    -- 底部三列指标卡
    plain_box(12, 142, 216, 68, 0x0A1A2E, 175, 14)
    lbl_humidity = label(26, 176, tostring(now.humidity or "--") .. "%", 14, 0xFFFFFF)
    label(26, 195, "HUMIDITY", 10, 0x9FC0DF)
    lbl_wind = label(98, 176, tostring(now.windSpeed or "--") .. " km/h", 14, 0xFFFFFF)
    label(98, 195, "WIND", 10, 0x9FC0DF)
    lbl_precip = label(172, 176, tostring(now.precip or "--") .. " mm", 14, 0xFFFFFF)
    label(172, 195, "PRECIP", 10, 0x9FC0DF)

    lbl_hint = label(14, 222, "", 10, 0x9FBBD6)
    update_hint()

    asset_tmr = tmr.create()
    asset_tmr:alarm(30, tmr.ALARM_SINGLE, load_next_assets)
end

-- 仅在主题不变时更新文字；主题变化才重建骨架并渐进补齐图片
local function apply_ui()
    if shown_theme ~= current_theme() then
        render()
        return
    end
    local now = data.now or DEFAULT.now
    local obs = tostring(now.obsTime or "")
    local hhmm = string.match(obs, "(%d%d:%d%d)") or "--:--"
    lv_label_set_text(lbl_city, tostring(data.city or "") ~= "" and tostring(data.city) or "WEATHER")
    lv_label_set_text(lbl_time, hhmm)
    lv_label_set_text(lbl_temp, tostring(now.temp or "--") .. "\194\176")
    lv_label_set_text(lbl_desc, tostring(now.text or "Unknown"))
    lv_label_set_text(lbl_humidity, tostring(now.humidity or "--") .. "%")
    lv_label_set_text(lbl_wind, tostring(now.windSpeed or "--") .. " km/h")
    lv_label_set_text(lbl_precip, tostring(now.precip or "--") .. " mm")
    update_hint()
end

local function finish_error(msg)
    fetch_inflight = false
    http_err = true
    data.http_err = msg
    -- 网络失败保留上次 data.now，仅更新底部提示
    update_hint()
end

local function finish_success()
    fetch_inflight = false
    http_err = false
    data.http_err = ""
    data.last_sync_ms = millis()
    save_data()
    apply_ui()
end

local function fetch_forecast(lat, lon)
    local furl = "http://api.open-meteo.com/v1/forecast?latitude=" .. url_encode(lat)
        .. "&longitude=" .. url_encode(lon)
        .. "&current=temperature_2m,relative_humidity_2m,wind_speed_10m,precipitation,weather_code"
        .. "&timezone=Asia%2FShanghai"
    http_get_async(furl, function(code, body, headers, err)
        if tonumber(code) ~= 200 or type(body) ~= "string" or body == "" then
            finish_error("HTTP " .. tostring(code) .. " " .. tostring(err or "request failed"))
            return
        end
        local dok, doc = pcall(sjson.decode, body)
        if dok and type(doc) == "table" and apply_open_meteo(doc.current, doc.current and doc.current.time) then
            finish_success()
        else
            finish_error("forecast JSON parse failed")
        end
    end)
end

local function start_fetch()
    if fetch_inflight then return end
    fetch_inflight = true
    local city = tostring(data.city or "")
    local api_url = tostring(data.api_url or "")

    if api_url ~= "" then
        -- 自定义接口：URL 模板支持 {city} / {lat} / {lon}
        -- replacement 用函数返回，避免 URL 编码中的 % 被 gsub 当成捕获符
        local url = string.gsub(api_url, "{city}", function () return url_encode(city) end)
        url = string.gsub(url, "{lat}", function () return url_encode(data.lat or "") end)
        url = string.gsub(url, "{lon}", function () return url_encode(data.lon or "") end)
        http_get_async(url, function(code, body, headers, err)
            if tonumber(code) ~= 200 or type(body) ~= "string" or body == "" then
                finish_error("HTTP " .. tostring(code) .. " " .. tostring(err or "request failed"))
                return
            end
            local dok, doc = pcall(sjson.decode, body)
            if dok and type(doc) == "table" and type(doc.now) == "table" then
                data.code = doc.code or "200"
                data.now = doc.now
                if type(doc.city) == "string" and doc.city ~= "" then data.city = doc.city end
                finish_success()
            else
                finish_error("custom api JSON parse failed")
            end
        end)
        return
    end

    -- 默认 Open-Meteo：经纬度优先取缓存/内置城市表，未命中再走在线 geocoding
    local lat, lon = data.lat, data.lon
    if city == "" or not lat or not lon or data.geo_city ~= city then
        lat, lon = nil, nil
        local builtin = CITIES[city]
        if builtin then
            lat, lon = builtin[1], builtin[2]
        elseif city ~= "" then
            local gurl = "http://geocoding-api.open-meteo.com/v1/search?name="
                .. url_encode(city) .. "&count=1&format=json"
            http_get_async(gurl, function(code, body, headers, err)
                if tonumber(code) == 200 and type(body) == "string" and body ~= "" then
                    local gok, gdoc = pcall(sjson.decode, body)
                    if gok and type(gdoc) == "table" and type(gdoc.results) == "table"
                        and type(gdoc.results[1]) == "table" then
                        local r = gdoc.results[1]
                        if r.latitude and r.longitude then
                            local glat, glon = tostring(r.latitude), tostring(r.longitude)
                            data.lat, data.lon, data.geo_city = glat, glon, city
                            fetch_forecast(glat, glon)
                            return
                        end
                    end
                    finish_error("city not found (try English name or api_url)")
                else
                    finish_error("HTTP " .. tostring(code) .. " " .. tostring(err or "geocoding failed"))
                end
            end)
            return
        end
        if lat and lon then
            data.lat, data.lon, data.geo_city = lat, lon, city
        end
    end
    if lat and lon then
        fetch_forecast(lat, lon)
    else
        finish_error("no lat/lon")
    end
end

-- ---------------------------------------------------------------------------
-- App 自带 Web 后台（ClocTeck 契约：app.route_base() = /<app-id> = /weather）
-- 固件不内置天气后台，配置页面与保存/刷新路由全部由本 Lua App 注册。
-- ---------------------------------------------------------------------------
local WEB_BASE = app.route_base()
local ticker = nil
local one_shot = nil

local function normalize_period(v)
    local n = tonumber(v) or 600
    if n < 60 then n = 60 end
    if n > 86400 then n = 86400 end
    return n
end

local function schedule_periodic()
    if ticker then pcall(function () ticker:stop() end) end
    ticker = tmr.create()
    ticker:alarm(normalize_period(data.refresh_s) * 1000, tmr.ALARM_AUTO, start_fetch)
end

local function refresh_soon()
    if one_shot then pcall(function () one_shot:stop() end) end
    one_shot = tmr.create()
    one_shot:alarm(100, tmr.ALARM_SINGLE, start_fetch)
end

local function json_reply(obj, status)
    return {
        status = status or "200 OK",
        type = "application/json; charset=utf-8",
        headers = { ["Cache-Control"] = "no-store" },
        body = sjson.encode(obj),
    }
end

local function config_snapshot()
    return {
        city = data.city or "",
        api_url = data.api_url or "",
        refresh_s = normalize_period(data.refresh_s),
        lat = data.lat, lon = data.lon, geo_city = data.geo_city,
        code = data.code or "200", now = data.now or DEFAULT.now,
        http_err = data.http_err or "",
    }
end

httpd.start({ webroot = BASE, auto_index = httpd.INDEX_NONE, max_handlers = 16 })
local function route(method, suffix, handler)
    local ok, err = pcall(httpd.dynamic, method, WEB_BASE .. suffix, handler)
    if not ok or err then
        print("weather webui route failed: " .. suffix .. " " .. tostring(err or ""))
    end
end

route(httpd.GET, "/", function()
    local raw = file.getcontents(BASE .. "/admin.html")
    if type(raw) ~= "string" then
        return { status = "500 Internal Server Error", type = "text/plain; charset=utf-8",
                 body = "admin.html missing" }
    end
    return { status = "200 OK", type = "text/html; charset=utf-8",
             headers = { ["Cache-Control"] = "no-store" }, body = raw }
end)

route(httpd.GET, "/config", function()
    return json_reply({ ok = true, config = config_snapshot() })
end)

route(httpd.POST, "/config", function(req)
    local dok, doc = pcall(sjson.decode, req.getbody() or "")
    if not dok or type(doc) ~= "table" then
        return json_reply({ ok = false, error = "invalid JSON" }, "400 Bad Request")
    end
    if doc.city ~= nil then
        local city = tostring(doc.city)
        if city == "" then city = DEFAULT.city end
        if city ~= (data.city or "") then
            data.lat, data.lon, data.geo_city = nil, nil, nil
        end
        data.city = city
    end
    if doc.api_url ~= nil then data.api_url = tostring(doc.api_url) end
    if doc.refresh_s ~= nil then data.refresh_s = normalize_period(doc.refresh_s) end
    save_data()
    schedule_periodic()
    refresh_soon()
    return json_reply({ ok = true, message = "配置已保存，正在刷新天气",
                        config = config_snapshot() })
end)

route(httpd.POST, "/refresh", function()
    refresh_soon()
    return json_reply({ ok = true, message = "已触发立即刷新",
                        config = config_snapshot() })
end)

-- 先显示缓存与骨架，0.3s 后异步请求真实天气；按 refresh_s 周期刷新
render()
local boot = tmr.create()
boot:alarm(300, tmr.ALARM_SINGLE, function()
    start_fetch()
    schedule_periodic()
end)

key.on(key.HOME, function(evt_type)
    if evt_type == key.SHORT then
        app.exit()
    end
end)

-- P2 超集钩子：从 FROZEN 缓存恢复时，仅当缓存超过刷新周期才异步刷新，不阻塞切屏
app.on("restore", function()
    if (millis() - (data.last_sync_ms or 0)) >= normalize_period(data.refresh_s) * 1000 then
        refresh_soon()
    end
end)
