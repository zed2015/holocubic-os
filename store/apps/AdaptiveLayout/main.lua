-- HoloCubic OS: iOS-style adaptive layout demo (ClocTeck Open API superset)
-- hc.traits() + layout.solve() + low-level Cassowary solver.
local tr = hc.traits()
print("AdaptiveLayout board=", tr.board, "logic=", tr.logic_w, "x", tr.logic_h,
      "phys=", tr.phys_w, "x", tr.phys_h, "safe=", tr.safe_x, tr.safe_y, tr.safe_w, tr.safe_h,
      "api=", hc.api_level())

-- 1) Low-level Cassowary solver (Amoeba, same algorithm as Auto Layout)
local solver = layout.new(true)
local a = solver:var("a")
local b = solver:var("b")
assert(solver:add(solver:constraint()(a) "==" (10)))
local c2 = solver:constraint()
c2:add(b):relation("=="):add(a):add(5)
assert(solver:add(c2))
print("AdaptiveLayout low-level b =", b:value())

-- 2) High-level declarative anchors bound to the safe area
local f = layout.solve({
  views = {
    header = { left = "safe.left", right = "safe.right",
               top = "safe.top", height = 40 },
    footer = { left = "safe.left", right = "safe.right",
               bottom = "safe.bottom", height = 32 },
    hero   = { left = "safe.left + 12", right = "safe.right - 12",
               top = "header.bottom + 10", bottom = "footer.top - 10" },
  },
})

local root = lv_scr_act()
local function card(parent, r, bg, border)
  local o = lv_obj_create(parent)
  lv_obj_set_pos(o, r.x, r.y)
  lv_obj_set_size(o, r.w, r.h)
  lv_obj_set_style_bg_color(o, bg, 0)
  lv_obj_set_style_border_width(o, 2, 0)
  lv_obj_set_style_border_color(o, border, 0)
  lv_obj_set_style_radius(o, 8, 0)
  return o
end
local function text(parent, x, y, w, h, s, color, font)
  local l = lv_label_create(parent)
  lv_obj_set_pos(l, x, y)
  lv_obj_set_size(l, w, h)
  lv_label_set_text(l, s)
  lv_obj_set_style_text_color(l, color, 0)
  lv_obj_set_style_text_font(l, font, 0)
  return l
end

local head = card(root, f.header, 0x1B2834, 0x3DA9FC)
text(head, 10, 4, f.header.w - 20, 20,
     "HoloCubic OS  " .. tr.logic_w .. "x" .. tr.logic_h,
     0x3DA9FC, LV_FONT_MONTSERRAT_14)
text(head, 10, 22, f.header.w - 20, 16,
     "safe " .. tr.safe_w .. "x" .. tr.safe_h .. "  fit=" .. tr.fit,
     0x9FB3C8, LV_FONT_MONTSERRAT_12)

local hero = card(root, f.hero, 0x13202C, 0x52E5C5)
text(hero, 12, 14, f.hero.w - 24, 28, "Cassowary Layout",
     0x52E5C5, LV_FONT_MONTSERRAT_20)
text(hero, 12, 50, f.hero.w - 24, 22, "b = a + 5 = " .. tostring(b:value()),
     0xEAF2FA, LV_FONT_MONTSERRAT_14)
text(hero, 12, 76, f.hero.w - 24, 22,
     "hero " .. f.hero.w .. "x" .. f.hero.h .. " @" .. f.hero.x .. "," .. f.hero.y,
     0x9FB3C8, LV_FONT_MONTSERRAT_12)

local foot = card(root, f.footer, 0x1B2834, 0x3DA9FC)
text(foot, 10, 6, f.footer.w - 20, 18, hc.api_level(),
     0xEAF2FA, LV_FONT_MONTSERRAT_12)

key.on(key.HOME, function(evt_type)
  if evt_type == key.SHORT then app.exit() end
end)

while not app.exiting() do
  sleep(20)
end
key.off()
print("AdaptiveLayout exited")
