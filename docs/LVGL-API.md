# LVGL API 支持清单

本文对照官方 [`README_LVGL.md`](../../ref/vibeboard-runtime-gpl/upstream/holocubic-apps/README_LVGL.md)，列出当前**模拟器**（`sim/lua_api.py`）与**固件**（`firmware/components/hc_lua/src/hc_lv_bindings.c`）两侧的 `lv_*` / `LV_*` 支持状态、渲染语义、未覆盖部分与补齐计划。命名遵循 **LVGL 8.3**，对象返回值均为 Lua 层整数 `obj_id` 句柄，`0` 表示当前活动屏（固件侧即 `lv_scr_act()`）。

> 数据口径：2026-12-25，与 `tools/contract_check.py` 第 5 项（LVGL binding surface）同源。
> 官方 App 实测兼容性见 [COMPATIBILITY.md](COMPATIBILITY.md)。

---

## 1. 覆盖统计

| 项目 | 模拟器（P0/P0++） | 固件（hc_lv_bindings.c） | 说明 |
| --- | --- | --- | --- |
| `lv_*` 全局函数 | **418 个** = 124 个真实实现 + 294 个 no-op 桩 | 66 个核心函数表 + 63 个生成式 style setter + 245 个 no-op 兜底 | 官方 App 实际用到 110 个，两侧 **0 缺失** |
| `LV_*` 常量 | **160 个**（137 个功能常量 + 15 个字体 token + 8 个符号） | 118 个（`hc_lv_consts[]`） | 固件侧字体 token 同时接受 `LV_FONT_MONTSERRAT_*` 与 lightuserdata `lv_font_t*` |
| 渲染后端 | 保留式场景树 `LVScene` → `DrawCommand` → Pillow 320×240 | 真实 LVGL 8.3 对象树 + ST7789 | 固件侧 `lv_conf.h` 已启用 PNG/LodePNG/大字库/`LV_FS_STDIO` |
| 文件来源 | `lv_canvas` 像素缓冲、`lv_img` 读 `sim/sd` PNG、`table` 单元格 | `lv_canvas` 缓冲优先 PSRAM、`lv_img` 经 `'S:' → /sd`、`table` 原生 | `hc_http.c` 上传已支持递归建目录 |

**覆盖口径**：官方 `README_LVGL.md` 列出的 408 个函数中，模拟器 124 个真实（30.4%）、294 个以 no-op 桩注册（72.1%），不存在「既非真实也无桩」的缺失项。桩函数的作用是让官方 App 不因 `attempt to call a nil value` 中断，而非宣称控件可用。

---

## 2. 真实实现的 `lv_*`（模拟器侧，124 个）

### 2.1 Screen（2）

| 函数 | 行为 |
| --- | --- |
| `lv_scr_act()` | 返回 `scene.active_screen`（初始 0） |
| `lv_scr_load(scr_id)` | 仅 `sid == 0` 或 `sid in scene.screens` 时切换活动屏 |

### 2.2 Object 创建、删除与几何（11）

| 函数 | 行为 |
| --- | --- |
| `lv_obj_create(parent)` | `parent=nil` 创建独立 screen（320×240）；否则挂到父对象，`kind="obj"` |
| `lv_obj_del(obj_id)` | 递归删除子树，并清理 `root_children`/`active_screen` 与该对象名下的 canvas 缓冲 |
| `lv_obj_set_pos(x, y)` / `lv_obj_set_x(x)` / `lv_obj_set_y(y)` | 记录绝对偏移，参与渲染 |
| `lv_obj_set_size(w, h)` / `lv_obj_set_width(w)` / `lv_obj_set_height(h)` | 支持 `LV_SIZE_CONTENT` 语义的默认值；`width`/`height` 样式属性同样写入 |
| `lv_obj_align(obj_id, align[, x_ofs[, y_ofs]])` | 9 种 `LV_ALIGN_*` 基准，按父对象宽高与 `pad_all` 计算绝对位置；`OUT_*` 回退 `(0,0)` |
| `lv_obj_set_align(...)` | 等价 `lv_obj_align` |
| `lv_obj_center(obj_id)` | 等价 `LV_ALIGN_CENTER` |

`LVScene._align_pos()` 负责对齐计算；布局（flex/grid）与滚动的设置函数为桩。

### 2.3 Label 与 Line（5）

| 函数 | 行为 |
| --- | --- |
| `lv_label_create(parent)` | 创建 `kind="label"` 对象 |
| `lv_label_set_text(obj_id, text)` | 写入文本，`nil` 视为空串 |
| `lv_label_set_text_fmt(obj_id, fmt, ...)` | 优先 Lua `string.format`，失败回退 Python `%` |
| `lv_line_create(parent)` | 创建 `kind="line"` 对象 |
| `lv_line_set_points(obj_id, points, point_cnt)` | 接受 `{ {x,y}, ... }` / `{x=,y=}` / 扁平数字数组 |

### 2.4 Canvas（14）——真实像素缓冲

`lv_canvas_create(parent, w, h, fmt)` 分配 Pillow RGBA 缓冲，挂在 `scene.canvases[obj_id]`；每帧 `emit_commands()` 把缓冲作为 `image` 命令提交渲染器（RGBA + alpha 合成），像素级可断言。

| 函数 | 行为 |
| --- | --- |
| `lv_canvas_create(parent, w, h, fmt)` | 分配 `w×h` RGBA 缓冲；`fmt` 接受 `LV_IMG_CF_TRUE_COLOR*` 数值 |
| `lv_canvas_fill_bg(obj_id, color[, opa])` / `lv_canvas_fill(...)` | 整块填充 |
| `lv_canvas_draw_rect(obj_id, x, y, w, h, ...)` | 兼容 `(dsc_table)` 与 `(color, opa, radius)` 两类官方签名 |
| `lv_canvas_draw_line(obj_id, ...)` | 兼容 `(x1,y1,x2,y2,color,opa,width)` 与 `(points, cnt, color, opa, width)` 两种签名（C7） |
| `lv_canvas_draw_text(obj_id, x, y, max_w, text, ...)` | 兼容 `(text, align, color, opa, font)` 与 `(dsc_table)`；`LV_TEXT_ALIGN_CENTER` 支持 |
| `lv_canvas_draw_text_font(...)` | 同 `lv_canvas_draw_text`（官方旧命名的别名） |
| `lv_canvas_set_px_color(obj_id, x, y, color[, opa])` | 单像素写入，越界忽略 |
| `lv_canvas_frame_begin/end`、`lv_canvas_begin/end`、`lv_begin/lv_end` | 可变参数空实现（C9：`lv_begin()/lv_end()` 无参调用不报错） |

### 2.5 Image（10）——从 `/sd` 读 PNG

| 函数 | 行为 |
| --- | --- |
| `lv_img_create(parent)` | 创建 `kind="img"` 对象 |
| `lv_img_set_src(obj_id, src)` | 接受字符串或 `{src=...}` 表；`S:/apps/x/a.png`、`/sd/apps/x/a.png` 均映射到 `sim/sd` |
| `lv_img_set_src_path(obj_id, path)` | 直接设置已解析路径 |
| `lv_img_set_zoom(obj_id, zoom)` | 256 = 原比例，渲染器按 `zoom/256` 缩放 |
| `lv_img_set_angle(obj_id, angle)` | 记录角度（渲染器暂不旋转） |
| `lv_img_set_antialias / set_offset_x / set_offset_y / set_pivot` | 记录，不改变像素 |
| `lv_img_free_handle(handle)` | 返回 `True` |

`sim/render.py::_load_image()` 带 `image_cache`，缺失文件保持透明不影响其余绘制。

### 2.6 Table（9）——真实单元格存储

| 函数 | 行为 |
| --- | --- |
| `lv_table_create(parent)` | 创建 `kind="table"`，初始 `rows=1, cols=1` |
| `lv_table_set_row_cnt` / `lv_table_set_col_cnt` | 更新行列数（最小 1） |
| `lv_table_set_col_width(obj_id, col, w)` | 列宽（默认 40） |
| `lv_table_set_cell_value(obj_id, row, col, text)` / `lv_table_get_cell_value(...)` | 单元格文本读写 |
| `lv_table_add_cell_ctrl` / `lv_table_clear_cell_ctrl` | 记录型空实现 |
| `lv_table_get_selected_cell(obj_id)` | 返回 `(0, 0, True)` |

`LVScene._emit_table()` 按列宽与行高发出背景 `rect` 与 `text` 命令。

### 2.7 Font（3）

| 函数 | 行为 |
| --- | --- |
| `lv_font_load(path)` | 返回字体 token `{__font=<path>, size=<px>, STUB="font-metrics"}`；字号从文件名中最后一个数字推断（如 `weather_num_28.bin → 28`），钳制 6–96（C8） |
| `lv_font_free(handle)` | 空实现 |
| `lv_font_get_line_height(handle)` | 返回 `size + 4` |

渲染文本时 `_font_px()` 会把字体 token（table / 数字 / `LV_FONT_MONTSERRAT_*`）换成像素字号交给 Pillow 字体缓存。

### 2.8 Style setter（63）

由 `STYLE_PROPS`（`sim/lua_api.py`）循环生成 `lv_obj_set_style_<prop>(obj_id, value, selector=0)`；所有 `*_color` 属性经 `_as_color()` 归一化为 `0xRRGGBB`：

```text
bg_color, bg_opa, bg_grad_color, bg_grad_dir, bg_main_stop, bg_grad_stop,
border_width, border_color, border_opa, border_side, radius,
text_color, text_opa, text_align, text_font, text_letter_space, text_line_space,
opa, pad_all, pad_left, pad_top, pad_right, pad_bottom, pad_row, pad_column, pad_gap,
line_width, line_color, line_opa, line_dash_width, line_dash_gap,
outline_width, outline_color, outline_opa, outline_pad,
shadow_width, shadow_color, shadow_opa, shadow_ofs_x, shadow_ofs_y, shadow_spread,
clip_corner,
transform_width, transform_height, transform_angle, transform_zoom,
transform_pivot_x, transform_pivot_y, blend_mode,
arc_width, arc_color, arc_opa, arc_rounded,
img_opa, img_recolor, img_recolor_opa,
anim_duration, width, height, min_width, max_width, min_height, max_height
```

> 渲染器实际消费的样式为 `bg_*`（含渐变方向）/`border_*`/`radius`/`pad_*`/`line_*`/`text_*`/`img_opa`；`shadow_*`、`outline_*`、`transform_*`、`arc_*`、`clip_corner`、`blend_mode` 等写入 `obj.styles` 但不产生像素效果。`selector` 参数被忽略（不支持 state/part 分离样式）——所以官方 `settings` 等 App 调用 `lv_obj_set_style_shadow_opa(...)` 不再报 nil（C3），但没有阴影像素。

### 2.9 监控与工具（5）

| 名称 | 行为 |
| --- | --- |
| `lv_lvgl_monitor_reset()` / `lv_lvgl_monitor_get()` | 返回 `render_cnt, time_sum_ms, px_sum, last_time_ms, last_px`，由 `SimRuntime.step()` 每帧更新 |
| `lv_pct(v)` / `lv_grid_fr(v)` | 返回整数 `v` |
| `lv_anim_t` / `lv_style_t` / `lv_group_create` | 返回 `{STUB=true, name=...}` 的表令牌，允许 App 当作句柄传递而不崩 |

### 2.10 真实调用示例

```lua
-- 普通控件（sim/sd/apps/hello/main.lua 风格）
local root = lv_scr_act()
local card = lv_obj_create(root)
lv_obj_set_pos(card, 16, 20)
lv_obj_set_size(card, 288, 196)
lv_obj_set_style_bg_color(card, 0x1B2834, 0)
lv_obj_set_style_border_width(card, 2, 0)
lv_obj_set_style_radius(card, 10, 0)
local title = lv_label_create(card)
lv_label_set_text(title, "Hello, HoloCubic!")
lv_obj_set_style_text_font(title, LV_FONT_MONTSERRAT_20, 0)

-- Canvas 像素动画（MatrixRain / ConwayLife 风格）
local cv = lv_canvas_create(root, 320, 240, LV_IMG_CF_TRUE_COLOR)
lv_canvas_fill_bg(cv, 0x000000, 255)
lv_canvas_set_px_color(cv, 10, 20, 0x00FF88, 255)
lv_canvas_draw_line(cv, 0, 0, 319, 239, 0x3DA9FC, 255, 2)

-- 图片（NixieClock 风格）
local img = lv_img_create(root)
lv_img_set_src(img, "S:/apps/NixieClock/assets/bg.png")
lv_obj_center(img)
```

---

## 3. `LV_*` 常量（模拟器 160 个）

| 分组 | 代表常量与值 |
| --- | --- |
| 对齐 | `LV_ALIGN_TOP_LEFT=0` … `LV_ALIGN_OUT_RIGHT_BOTTOM=20`；`LV_HOR_ALIGN_LEFT/CENTER/RIGHT`；`LV_VER_ALIGN_TOP/CENTER/BOTTOM` |
| 文本对齐 / 长文本 | `LV_TEXT_ALIGN_LEFT/CENTER/RIGHT/AUTO`；`LV_LABEL_LONG_WRAP/DOT/SCROLL/SCROLL_CIRCULAR/CLIP` |
| Part / State | `LV_PART_MAIN=0` …；`LV_STATE_DEFAULT/CHECKED/FOCUSED/EDITED/…/USER_4/ANY` |
| Flag | `LV_OBJ_FLAG_HIDDEN=1<<0`、`CLICKABLE=1<<1`、`SCROLLABLE=1<<5`、`FLOATING=1<<17` 等 |
| 边框 / 渐变方向 | `LV_BORDER_SIDE_NONE/TOP/BOTTOM/LEFT/RIGHT/FULL`；`LV_GRAD_DIR_NONE/VER/HOR` |
| 布局 | `LV_LAYOUT_NONE/FLEX/GRID`、`LV_FLEX_FLOW_ROW/COLUMN/…`、`LV_FLEX_ALIGN_*` |
| 渲染与图像 | `LV_BLEND_MODE_*`、`LV_IMG_CF_TRUE_COLOR/TRUE_COLOR_ALPHA/TRUE_COLOR_CHROMA_KEYED`、`LV_RADIUS_CIRCLE=0x7FFF`、`LV_SIZE_CONTENT=0x7FFF`、`LV_DPI_DEF=130` |
| 动画 / 屏切换 | `LV_ANIM_OFF/ON/REPEAT_INFINITE`、`LV_SCR_LOAD_ANIM_*`、`LV_EVENT_*` |
| 尺寸 / 滚动 | `LV_DIR_*`、`LV_SCROLL_SNAP_*` |
| 控件专用 | `LV_DROPDOWN_POS_LAST`、`LV_ROLLER_MODE_*`、`LV_TEXTAREA_CURSOR_LAST`、`LV_BTNMATRIX_*`、`LV_TABLE_*`、`LV_KEYBOARD_MODE_*` 等 |
| 字体 token（15） | `LV_FONT_MONTSERRAT_8/10/12/14/16/20/24/28/36/40/46/48` + 3 个 `LV_FONT_BENCHMARK_*`（映射到 Pillow 像素字号） |
| 符号（8） | `LV_SYMBOL_OK/CLOSE/LEFT/RIGHT/UP/DOWN/HOME/WIFI` → Unicode 字符串 |

---

## 4. 渲染管线（模拟器）

```text
Lua App 调用 lv_*
  → LVScene 对象树（LVObject: kind/pos/size/styles/table + canvases[id]=RGBA）
  → emit_commands() 每帧遍历活动屏子树
      rect   ← 背景/边框/radius/pad
      line   ← lv_line_set_points
      text   ← label / table 单元格
      image  ← lv_img（PNG 缓存）与 lv_canvas（RGBA 缓冲）
  → CommandBuffer → Renderer.apply() → PIL.Image 320×240 → PNG / stats() / pixel()
```

- 保留式：每帧重新遍历整棵树生成命令，所以 `lv_label_set_text` 后无需手动 `lv_obj_invalidate()`。
- `Renderer.stats()` 返回 `size / frame_count / last_command_count / non_bg_pixels / unique_colors`。
- 背景 `BG_COLOR=0x101820`，文字默认 `0xEAF2FA` / 14 px，字体按 `FONT_CANDIDATES` 依次回退。

---

## 5. no-op 桩（模拟器 294 个）

`LV_EXTRA_STUB_FUNCS` 声明 334 个名字：其中 40 个后来升级成真实实现（`lv_obj_set_align`、`lv_obj_center`、`lv_obj_set_width/height`、`lv_obj_add_flag/clear_flag`、`lv_obj_add_state/clear_state`、`lv_obj_clean`、`lv_obj_move_foreground`、`lv_obj_invalidate`、`lv_obj_get_x/y/width/height`、`lv_label_set_long_mode`、`lv_img_*`、`lv_table_*`、`lv_checkbox_*` 等），其余 294 个仍在册。

| 官方章节 | 代表性桩函数 | 桩返回值 |
| --- | --- | --- |
| Screen / Object / Event | `lv_scr_load_anim`、`lv_layer_top`、`lv_obj_set_parent`、`lv_obj_get_child*`、`lv_obj_move_background`、`lv_obj_del_async`、`lv_obj_set_flex_flow`、`lv_obj_set_grid_cell`、`lv_event_send`、`lv_obj_add_event_cb` | `None` / `0` / `False` |
| Style 共享对象 | `lv_obj_add_style`、`lv_style_init/reset`、`lv_style_set_*`（19 项） | `None` |
| 其它控件 | `lv_btn_create`、`lv_checkbox_*`、`lv_dropdown_*`、`lv_btnmatrix_*`、`lv_textarea_*`、`lv_keyboard_*`、`lv_roller_*`、`lv_spinbox_*`、`lv_list_*`、`lv_menu_*`、`lv_switch_create`、`lv_tabview_*`、`lv_slider_*`、`lv_bar_*`、`lv_arc_*`、`lv_chart_*`、`lv_meter_*`、`lv_group_*`、`lv_gif_*`、`lv_calendar_*`、`lv_colorwheel_*`、`lv_led_*`、`lv_msgbox_*`、`lv_win_*` | 创建类返回 `None`（不会得到有效 `obj_id`）；查询类按前缀返回 `0`/`False` |
| 动画 / 资源 / 快照 | `lv_anim_start`、`lv_anim_del`、`lv_anim_timeline_*`、`lv_anim_path_*`、`lv_snapshot_*`、`lv_canvas_draw_img/blur_hor/blur_ver`、`lv_canvas_transform` | `None` / `0`；`lv_anim_t` 返回表令牌 |

> 桩函数统一由 `_stub_fn()` 生成，`__doc__` 以 `STUB:` 开头，便于自动化区分真实/桩。

---

## 6. 固件侧绑定 `hc_lv_bindings.c`（约 1300 行）

固件用**整数句柄表**把 Lua 的 `obj_id` 映射到真实 LVGL 对象，`hc_lv_register()` 返回自增 id，id 0 保留给 `lv_scr_act()`；每次 `hc_lua_register_lv_bindings()` 开头调用 `hc_lv_reset_handles()` 清空，避免热重载后悬垂。

| 模块 | 实现方式 |
| --- | --- |
| 核心函数表（66 项 `hc_lv_core_funcs[]`） | `lv_scr_act/load`、`lv_obj_create/del/clean/set_pos/x/y/size/width/height/align/center/set_hidden/add_flag/clear_flag/has_flag/add_state/clear_state/remove_style_all/move_foreground/invalidate/get_width/height/x/y`、`lv_label_create/set_text/long_mode/text_fmt`、`lv_line_create/set_points`、`lv_img_*`、`lv_canvas_*`、`lv_table_*`、`lv_font_load/free`、`lv_pct` 等 |
| Style setter（63 项） | `hc_style_prop_t` 枚举 + `hc_style_names[63]` + `hc_lv_set_style`（upvalue 传属性下标），注册名由 `snprintf("lv_obj_set_style_%s")` 拼出，与模拟器 `STYLE_PROPS` 一一对应 |
| Canvas 缓冲 | `LV_CANVAS_BUF_SIZE_TRUE_COLOR(w,h)` 分配，优先 `heap_caps_malloc(..., MALLOC_CAP_SPIRAM)`，挂 `lv_canvas_set_buffer(..., LV_IMG_CF_TRUE_COLOR)`；卸载时释放 |
| 图片路径 | `lv_img_set_src` 把 `/sd/...` 改写为 `S:/...`，由 `LV_FS_STDIO` 的 `'S'` 盘符（`LV_FS_STDIO_PATH "/sd"`）读取真实文件；PNG 由 `LV_USE_LODEPNG` 解码 |
| 字体 | `hc_lv_font_from_value()`：数字 token → `lv_font_montserrat_*`（`lv_conf.h` 已开 28/36/40/46/48）；lightuserdata → 视为 `lv_font_t*`（来自 `lv_font_load` 的 `.bin`） |
| 常量（118 条） | `hc_lv_consts[]` 经 `hc_lv_set_consts()` 注入；`LV_FONT_MONTSERRAT_*` 另注册为整数 token |
| no-op 兜底（245 个） | `hc_lv_noop_names[]` 注册为共享的 `hc_lv_noop`（返回 nil），保证官方 App 不因缺符号中断 |

`lv_conf.h` 关键开关：`LV_FONT_MONTSERRAT_{28,36,40,46,48}=1`、`LV_FONT_FMT_TXT_LARGE=1`、`LV_USE_FONT_COMPRESSED=1`、`LV_USE_PNG=1`、`LV_USE_LODEPNG=1`、`LV_USE_FS_STDIO=1`、`LV_FS_STDIO_LETTER='S'`、`LV_FS_STDIO_PATH="/sd"`。

**状态（2026-12-26 更新）**：已在 QEMU 与真机（`build/`）双构建通过，并跑通官方 CyberAquarium
（240×240 适配）；为支持官方 App 新增以下绑定（均在 `hc_lv_bindings.c`）：

| 新增绑定 | 说明 |
|---|---|
| `lv_canvas_draw_arc(canvas,x,y,r,a0,a1,color,opa,width)` | 弧线绘制（鱼卵、气泡等） |
| `lv_canvas_draw_img(canvas,x,y,src,opts)` | `src` 支持 `{handle=}` / `{canvas_id=}` / 画布整数；`opts` 支持 `zoom/angle/pivot/antialias` |
| `lv_canvas_transform(dst,src,angle,zoom,off_x,off_y,pivot_x,pivot_y,aa)` | 委托 LVGL 内建 `lv_canvas_transform` |
| `lv_canvas_blit_rgb565(canvas,x,y,w,h,data,opts)` | RGB565 原始像素块写入，支持 `full_rewrite/byte_order/offset`、chroma-key/alpha |
| `lv_img_load_bmp565(path)` | 读取 16bpp BI_BITFIELDS (F800/07E0/001F) BMP，返回图像句柄，支持 bottom-up/行对齐 |
| `lv_snapshot_take(obj,cf)` / `lv_snapshot_free(handle)` / `lv_img_free_handle(handle)` | 图像句柄表（384 槽），把隐藏 canvas 快照为 `TRUE_COLOR_ALPHA` 精灵 |
| `hc_lv_canvas_draw_text` 的 `dsc.font_handle` | 支持 `lv_font_load` 返回的 `lv_font_t*` 句柄 |

画布缓冲按 `MALLOC_CAP_SPIRAM|8BIT` 分配（真机 8MB OPI PSRAM，QEMU 1.7MB 准 PSRAM），
`lv_obj_del`/`lv_obj_clean` / VM 重置时统一释放；`lv_canvas_create` 后显式调用
`lv_canvas_set_buffer()`。

---

## 7. 与官方 `README_LVGL.md` 的差异及 P1 计划

| 差异 / 缺口 | 现状（模拟器 / 固件） | 计划 |
| --- | --- | --- |
| 控件体系 | 模拟器真实绘制 `obj/label/line/canvas/img/table`，其余控件为桩；固件全部转调真实 LVGL 8.3（控件本身可用，仅缺 Lua 侧绑定函数） | **P1**：按官方 App 使用频次补绑 `btn/checkbox/dropdown/textarea/list/bar/slider/switch/tabview/chart` |
| 共享 `lv_style_t` 与 selector | 模拟器仅直写对象样式、忽略 selector；固件 setter 传入 `selector` 但只作用于 `LV_PART_MAIN|LV_STATE_DEFAULT` | **P1**：`lv_style_t()` + `lv_obj_add_style()` + part/state selector |
| 布局与滚动 | flex/grid/scroll 为桩 | **P1**：透传 LVGL flex/grid；滚动容器按真机行为 |
| 事件回调 | `lv_obj_add_event_cb` 为桩，触摸点击不触发 | **P1**：把 LVGL 事件桥回 Lua，并接入 `key`/IMU |
| 动画 | `lv_anim_*` 为桩，模拟器不跑补间（官方 App 靠周期重绘仍能渲出画面）；固件侧真机由 LVGL 动画引擎执行，但 Lua 绑定尚未接通 | **P1**：`lv_anim_t`/`lv_anim_start` 真实绑定（固件）+ 模拟器补间执行器 |
| Canvas 高级绘制 | `lv_canvas_draw_img/blur_hor/blur_ver/transform` 为注册占位；`lv_img_set_zoom` 仅模拟器缩放、`angle` 不旋转 | **P2**：按需补齐 |
| 字体 `.bin` | 模拟器按文件名推断字号用系统字体；固件走 LVGL `lv_font_load` 解析真实字形 | 上板验证字体渲染与中文 cmap |
| `LV_*` 常量 | 模拟器 160 个、固件 118 个，均覆盖官方 App 实际使用 | **P1**：由 LVGL 头文件批量导出求全 |
| 渲染后端 | 模拟器 Pillow 文本（Windows `msyh.ttc`/`simhei.ttf`/`arial.ttf`，macOS `PingFang.ttc`，Linux `DejaVuSans.ttf`） | 固件 ST7789 320×240 + LVGL 位图字体；中文显示需做 cmap 覆盖检查 |

> 边界声明：示例 App `hello` / `clock` 与官方 18 个 UI App 在模拟器可观测渲染；依赖 `btn`/`textarea` 等桩控件的第三方 App 可加载运行但不会画出对应控件。App 包规则见 [APP-PACKAGE.md](APP-PACKAGE.md)，阶段目标见 [ROADMAP.md](ROADMAP.md)。
