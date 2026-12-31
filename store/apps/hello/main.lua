-- ClocTeck-Compat hello app: real LVGL-subset rendering, tmr and key exit.
local root = lv_scr_act()

local card = lv_obj_create(root)
lv_obj_set_pos(card, 16, 20)
lv_obj_set_size(card, 208, 196)
lv_obj_set_style_bg_color(card, 0x1B2834, 0)
lv_obj_set_style_border_width(card, 2, 0)
lv_obj_set_style_border_color(card, 0x3DA9FC, 0)
lv_obj_set_style_radius(card, 10, 0)

local title = lv_label_create(card)
lv_obj_set_pos(title, 16, 14)
lv_obj_set_size(title, 184, 30)
lv_label_set_text(title, "Hello, HoloCubic!")
lv_obj_set_style_text_color(title, 0x3DA9FC, 0)
lv_obj_set_style_text_font(title, LV_FONT_MONTSERRAT_20, 0)

local hint = lv_label_create(card)
lv_obj_set_pos(hint, 16, 52)
lv_obj_set_size(hint, 184, 24)
lv_label_set_text(hint, "Press HOME to exit")
lv_obj_set_style_text_color(hint, 0x9FB3C8, 0)
lv_obj_set_style_text_font(hint, LV_FONT_MONTSERRAT_12, 0)

local status = lv_label_create(card)
lv_obj_set_pos(status, 16, 100)
lv_obj_set_size(status, 184, 28)
lv_label_set_text(status, "Ticks: 0")
lv_obj_set_style_text_color(status, 0xEAF2FA, 0)
lv_obj_set_style_text_font(status, LV_FONT_MONTSERRAT_14, 0)

local ticks = 0
local tick = tmr.create()
tick:alarm(500, tmr.ALARM_AUTO, function()
  ticks = ticks + 1
  lv_label_set_text(status, "Ticks: " .. tostring(ticks) .. "  ms: " .. tostring(millis()))
end)

key.on(key.HOME, function(evt_type, ts_ms)
  if evt_type == key.SHORT then
    app.exit()
  end
end)

print("hello app started")

while not app.exiting() do
  sleep(20)
end

tick:unregister()
key.off()
print("hello app exited")
