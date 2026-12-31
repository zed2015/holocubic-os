-- ClocTeck-Compat clock app: tmr.ALARM_AUTO + dynamic lv_* refresh + sjson/time.
local cfg = sjson.decode('{"name":"Simple Clock","refresh_ms":1000,"timezone":"local"}')

local root = lv_scr_act()
local panel = lv_obj_create(root)
lv_obj_set_pos(panel, 16, 20)
lv_obj_set_size(panel, 208, 196)
lv_obj_set_style_bg_color(panel, 0x12202B, 0)
lv_obj_set_style_border_width(panel, 2, 0)
lv_obj_set_style_border_color(panel, 0x3DDC97, 0)
lv_obj_set_style_radius(panel, 10, 0)

local clock_lbl = lv_label_create(panel)
lv_obj_set_pos(clock_lbl, 20, 24)
lv_obj_set_size(clock_lbl, 180, 40)
lv_obj_set_style_text_color(clock_lbl, 0x3DDC97, 0)
lv_obj_set_style_text_font(clock_lbl, LV_FONT_MONTSERRAT_28, 0)

local meta_lbl = lv_label_create(panel)
lv_obj_set_pos(meta_lbl, 20, 84)
lv_obj_set_size(meta_lbl, 180, 24)
lv_obj_set_style_text_color(meta_lbl, 0x9FB3C8, 0)
lv_obj_set_style_text_font(meta_lbl, LV_FONT_MONTSERRAT_12, 0)

local hint = lv_label_create(panel)
lv_obj_set_pos(hint, 20, 128)
lv_obj_set_size(hint, 180, 24)
lv_label_set_text(hint, "HOME to exit")
lv_obj_set_style_text_color(hint, 0xEAF2FA, 0)
lv_obj_set_style_text_font(hint, LV_FONT_MONTSERRAT_12, 0)

local function refresh()
  local sec, usec = time.get()
  local cal = time.epoch2cal(sec)
  lv_label_set_text(clock_lbl, string.format("%02d:%02d:%02d", cal.hour, cal.min, cal.sec))
  local payload = sjson.encode({ epoch = sec, usec = usec, name = cfg.name, tz = cfg.timezone })
  lv_label_set_text(meta_lbl, payload)
end

refresh()
local updater = tmr.create()
updater:alarm(cfg.refresh_ms, tmr.ALARM_AUTO, refresh)

key.on(key.HOME, function(evt_type)
  if evt_type == key.SHORT then
    app.exit()
  end
end)

print("clock app started")

while not app.exiting() do
  sleep(20)
end

updater:unregister()
key.off()
print("clock app exited")
