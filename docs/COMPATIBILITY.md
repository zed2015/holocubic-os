# 官方 App 兼容性报告（ClocTeck Lua App）

> 数据来源：`python tools/compat_scan.py --frames 3 --json docs/compat-report.json`
> 被测样本：`ref/vibeboard-runtime-gpl/upstream/holocubic-apps` 下的全部 20 个官方 ClocTeck App
> 最近更新：2026-12-25（模拟器侧）；固件 `hc_lv_bindings.c` 同步实现同一绑定面，`tools/contract_check.py` 门禁 5/5 通过

## 1. 总体结论

| 指标 | 结果 |
| --- | --- |
| 能在模拟器中加载并启动（无运行时错误） | **19 / 20** |
| 启动且渲染出非默认画面 | **18 / 18 个 UI App**（`devtools` 为 `kind=service`，按官方注释不拥有屏幕） |
| 唯一失败项 | `BTC`：上游 `main.lua` 首行是 78 个 `+` 字符（仓库文件损坏），不是模拟器/API 问题 |
| 官方 App 用到的 `lv_*` 函数总数 | 110 个，模拟器与固件绑定均 **0 缺失** |
| 官方 App 用到的 `LV_*` 常量 | 全部已注册 |

## 2. 逐个 App 矩阵

| App | kind | 用到的 LVGL 能力 | 用到的模块 | 结果 | 绘制帧 |
| --- | --- | --- | --- | --- | --- |
| `2048` | app | canvas,label,anim,font.bin | key,tmr | OK | 3/3 |
| `BTC` | app | canvas,label,font.bin | app,key,tmr,time,http,httpd | FAIL（上游文件首行损坏） | 1/3 |
| `clock` | app | img,label | tmr,time | OK | 3/3 |
| `codex_buddy` | app | canvas,label | app,key,tmr,file,http | OK | 3/3 |
| `ConwayLife` | app | canvas,label,font.bin | tmr | OK | 3/3 |
| `devtools` | service | label | app,file,httpd | OK（service 无 UI，按设计） | 0/3 |
| `FluidPendant` | app | canvas,label | tmr | OK | 3/3 |
| `hwmon` | app | canvas | app,tmr,file,http,httpd | OK | 3/3 |
| `lv-benchmark` | app | img,table,label,anim | app,tmr | OK | 3/3 |
| `MatrixRain` | app | canvas | tmr | OK | 3/3 |
| `mini_claw` | service | label | app,tmr,file,http,httpd | OK | 3/3 |
| `nesgame` | app | label,font.bin | app,key,tmr,file,nes,gamepad | OK | 3/3 |
| `NixieClock` | app | img | tmr | OK | 3/3 |
| `photos` | app | canvas,label,anim | key,tmr,file | OK | 3/3 |
| `plane` | app | canvas,label,font.bin | app,key,tmr,file,time | OK | 3/3 |
| `settings` | app | label | app,key,tmr,wifi,gamepad | OK | 3/3 |
| `Spectrum` | app | canvas,label | app,key,tmr | OK | 3/3 |
| `videos` | app | label | key,tmr,file | OK | 3/3 |
| `voice_ai` | app | canvas,label,anim,font.bin | app,key,tmr,file,http,i2s | OK | 3/3 |
| `weather` | app | canvas,img,label,font.bin | key,tmr,time,http | OK | 3/3 |

说明：

- `anim` 表示 App 调用了 `lv_anim_*`。模拟器当前把动画注册函数实现为无副作用的空操作（App 仍周期性重绘），不阻塞启动与渲染；真机由 LVGL 8.3 动画引擎接管。
- `font.bin` 表示 App 通过 `lv_font_load()` 加载 `/sd/apps/<id>/font/*.bin`。模拟器返回带像素尺寸的字体 token（按文件名推断字号，如 `weather_num_28.bin → 28px`）并用系统字体按该字号绘制；真机由 LVGL 字体加载器解析原始 .bin。
- `settings` / `devtools` 等 App 还用到 `wifi`、`gamepad`、`httpd`、`http` 等模块；模拟器以完整签名的 STUB 表提供，真机由 `hc_http` / `hc_hal` 实装（P1）。

## 3. 本轮修复的兼容性缺口

以下都是通过**真实官方 App 跑模拟器**暴露出来并修掉的，不是猜测：

| 编号 | 现象 | 根因 | 修复 |
| --- | --- | --- | --- |
| C1 | `plane` 报 `attempt to perform arithmetic on a POBJECT` | `lupa.LuaRuntime()` 默认不展开 Python tuple；`time.get()` 应返回 `sec, usec` 两个值 | 改用 `LuaRuntime(unpack_returned_tuples=True)` |
| C2 | `nesgame` 报 `'running'`、`hwmon` 报 `'start'`、`weather` 报 `'cubicserver'` | Python `dict` 直接暴露为 userdata，访问缺失字段抛异常而非返回 `nil` | `_expose()`/`_wrap_api()` 把模块表与 dict/list 返回值递归转成真正的 Lua table |
| C3 | `settings` 报 `lv_obj_set_style_shadow_opa` 为 nil | 样式属性表不完整（缺 shadow_opa / ofs_x / ofs_y / spread / clip_corner / arc_* / img_* 等 20 余项） | 扩全 `STYLE_PROPS`（63 项），并新增 `LV_*` 缺失常量（`LV_BORDER_SIDE_*`、`LV_GRAD_DIR_VER`、`LV_EVENT_*`、`LV_FONT_MONTSERRAT_46` 等） |
| C4 | `devtools`/`hwmon`/`mini_claw` 因 `app.set_webui` 缺失报错 | 官方 App 会先 `if not app.set_webui then` 探测 | `app.set_webui` 补为返回 `(false, "webui not available in simulator")` 的接口（与官方“不支持则降级”语义一致） |
| C5 | `ConwayLife`/`MatrixRain`/`NixieClock`/`Spectrum` 等只有空帧 | `lv_canvas_*`、`lv_img_*`、`lv_table_*` 全是 no-op 桩 | 实现真实 canvas 像素缓冲（RGBA + alpha 合成）、`lv_img` 从 SD 读 PNG 渲染、`lv_table` 行列/单元格/列宽，以及渲染器 `image` 命令 |
| C6 | `FluidPendant` 报 `attempt to call nil (field 'clear_scatter')` | `viper.compile_c` 返回 `nil`，App 误以为 viper 可用 | 让 `viper.compile_c` 显式抛错 → 被 App 的 `pcall` 捕获 → 走官方自带的纯 Lua 回退路径 |
| C7 | `Spectrum` 报 `draw_line` 参数个数不符 | 官方存在两种调用风格：`(x1,y1,x2,y2,color,opa,width)` 与 `(points,count,color,opa,width)` | `lv_canvas_draw_line` 兼容两种签名 |
| C8 | `weather` 反复告警 `font load failed` | `lv_font_load` 返回 nil | 返回带像素尺寸的字体 token，`lv_font_free`/`lv_font_get_line_height` 同步支持 |
| C9 | `2048` 报 `lv_canvas_frame_begin` 缺参数 | `lv_begin()/lv_end()` 无参调用 | frame 标记类函数改为可变参数 |

## 4. 已知限制（不影响已列 App 的启动与渲染）

| 项 | 现状 | 说明 / 计划 |
| --- | --- | --- |
| `BTC` | 上游 `main.lua` 首行 78 个 `+` | 上游快照文件损坏；未在加载器里做脏数据清洗，保持“按原样执行”的忠实语义 |
| `lv_anim_*` | no-op | 模拟器不跑属性补间；真机 LVGL 动画引擎直接支持 |
| `lv_obj_add_event_cb` | no-op | 触摸/点击类交互在模拟器里不触发；真机由 LVGL 事件派发 |
| 网络/蓝牙/音频（`wifi/http/httpd/websocket/mqtt/i2s/ble/gamepad/viper/np/nes`） | 完整签名 STUB | 模拟器返回默认值并带 `STUB=true` 标记；真机 P1/P2 实装 |
| 字体 .bin | 按文件名推断字号 | 真机用 LVGL `lv_font_load` 解析真实字形 |
| `lv_canvas_draw_img` / blur / transform | 固件与模拟器均未做真实绘制 | 官方 App 未在关键路径使用；已在绑定层注册占位 |

## 5. 如何复现

```bash
# 全量扫描（表格 + 退出码：0 = 全部干净启动）
python tools/compat_scan.py --frames 3

# 导出 JSON 报告与末帧 PNG（sim/out/compat/<app>/frame_last.png）
python tools/compat_scan.py --frames 3 --json docs/compat-report.json --keep

# 只测某几个 App
python tools/compat_scan.py --app clock --app weather --frames 2

# 对应的自动化回归（ref 目录不存在时自动跳过）
python -m unittest sim.tests.test_official_apps -v
```

## 6. 固件侧对齐

固件 `firmware/components/hc_lua/src/hc_lv_bindings.c` 按同一套契约实现：

- 整数 `obj_id ↔ lv_obj_t*` 句柄表（0 = `lv_scr_act()`）；
- `lv_obj_*` / `lv_label_*` / `lv_img_*` / `lv_canvas_*` / `lv_table_*` / `lv_font_load` 真实调用 LVGL 8.3；
- 63 个 `lv_obj_set_style_<prop>` 生成式注册（upvalue 传属性枚举）；
- 官方 App 用到的 110 个 `lv_*` 名称全部有实现或 no-op 兜底。

`python tools/contract_check.py` 的第 5 项会直接比对「官方 App 用到的 `lv_*`」与「固件绑定符号 / 模拟器环境」，当前结果：

```
PASS LVGL binding surface  official=110 fw_missing=none sim_missing=none
```
