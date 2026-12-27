# App 包规范与生命周期

本文定义 ClocTeck App 包的 `app.info` 字段、目录约定、生命周期（`app.exiting()` / `APP.stop`），逐行讲解 `hello` 与 `clock` 两个示例 App，并给出新增 App 的完整校验流程。权威依据为 [`CONTRACT.md`](../CONTRACT.md) §2 与 `sim/appinfo.py`、`sim/runtime.py`。

## 1. `app.info` 字段规范

`app.info` 采用 INI 风格 `key = value`，位于 App 目录根。解析器 `parse_appinfo()`（`sim/appinfo.py:68`）忽略空行与 `#`/`;` 开头的注释，剔除 UTF-8 BOM，键名统一转小写，值支持成对单/双引号包裹。

| 字段 | 必填 | 类型与默认值 | 含义与解析规则 |
| --- | --- | --- | --- |
| `name` | **是** | `str` | 启动器显示名称；缺失即 `AppInfoError: missing required field(s): name` |
| `entry` | **是** | `str`，默认 `main.lua` | 入口 Lua 文件，相对 App 目录解析；`_safe_entry_path()` 拒绝绝对路径与含 `..` 的路径穿越（`sim/appinfo.py:97`） |
| `kind` | 否 | `app` / `service` / `launcher`，默认 `app` | 非法值报 `invalid kind`；`service` 的 `app.exiting()` 恒为 `False`（`sim/lua_api.py:615`） |
| `capabilities` | 否 | `list[str]`，默认 `[]` | 逗号、空格或分号分隔；如 `lvgl, tmr, key, sjson, file, sys` |
| `icon` | 否 | `str`，默认 `""` | 图标文件名（如 `main.png`）；P0 仅保存元数据，不渲染图标 |
| `version` | 否 | `str`，默认 `""` | 版本号字符串 |
| `category` | 否 | `str`，默认 `""` | 分类，如 `demo` |
| `autostart_service` | 否 | `str`，默认 `""` | 声明开机自启的 service id（P0 仅保存元数据） |
| `allow_webui` | 否 | `bool`，默认 `False` | `1`/`true`/`yes`/`on`（不区分大小写）视为 `True`（`sim/appinfo.py:150`） |
| `name_zh_cn` | 否 | `str`，默认 `""` | 简体中文名称 |
| `name_en` | 否 | `str`，默认 `""` | 英文名称 |
| `description` | 否 | `str`，默认 `""` | 简短描述 |

`AppInfo.to_dict()`（`sim/appinfo.py:48`）把上述字段加上 `id` 与 `path="/sd/apps/"+id` 输出为 Lua/JSON 友好字典，供 `app.list()` / `app.current()` 使用。

**校验策略**：必填字段仅 `name` 与 `entry`（与 `CONTRACT.md` §2 一致）；`load_appinfo()` 对缺失 `app.info`、无法读取、必填字段缺失、入口不存在或路径穿越、`kind` 非法均抛 `AppInfoError`。`scan_apps()`（`sim/appinfo.py:160`）按目录名排序扫描，单个坏包被跳过并通过 `errors` 参数收集 `(dir_name, message)`，不中断整盘扫描；以 `.` 开头的目录被忽略。

与 VibeBoard `docs/app-package-format.md` 的差异：官方 validator 将 `description` 列为必填并要求 capability 声明与 `manifest.json` sha256 门禁；本项目 P0 按 `CONTRACT.md` 仅强制 `name`/`entry`，capability 门禁与完整性清单列入 P1（见 [ROADMAP.md](ROADMAP.md)）。

---

## 2. 目录约定

```text
/sd/apps/<id>/                    # 固件 FATFS 路径
  ├── app.info                    # 必填元数据
  ├── <entry>                     # 入口脚本，默认 main.lua
  ├── main.png                    # 可选图标（P0 仅元数据）
  └── assets/                     # 可选资源目录
```

模拟器把固件 `/sd` 映射到 `sim/sd`，因此真实目录为 `sim/sd/apps/<id>/`；**目录名即 App id**（`load_appinfo()` 默认 `app_id = app_dir.name`）。`file` 模块通过 `FileSandbox` 访问 `sim/sd`，App 内读写 `/sd/...` 与 `S:/...` 均落在同一沙箱。

当前内置两个 App：

| id | name | kind | capabilities | 入口 |
| --- | --- | --- | --- | --- |
| `hello` | Hello HoloCubic | `app` | `lvgl, tmr, key, sjson, file, sys` | `main.lua`（54 行） |
| `clock` | Simple Clock | `app` | `lvgl, tmr, key, sjson, time` | `main.lua`（58 行） |

---

## 3. 生命周期

### 3.1 加载与执行

`SimRuntime.launch(app_id)`（`sim/runtime.py:227`）：

1. 查找 `AppInfo`；前台模式先 `stop_app(foreground)`；service 模式检查 `len(services) < MAX_SERVICES(5)`。
2. 新建 `lupa.LuaRuntime()`，调用 `build_environment()` 注入全局表，并把 `os`/`io`/`package` 置 `None`、`_hc_budget_check` 注入。
3. 执行 `_BOOTSTRAP`（`sim/runtime.py:50–76`）：覆盖全局 `sleep(ms)` 为协程 yield，安装 `debug.sethook` 计数预算钩子（1000 条指令 / 400 ms），提供 `_hc_start_main(chunk, name)` 与 `_hc_resume_main()`。
4. 以 `"@<entry_path>"` 作为 chunk 名加载入口源码并立即恢复主协程一次；之后每帧由 `step()` 继续 `_resume_main()`。

### 3.2 `app.exiting()` 语义

`app.exiting()`（`sim/lua_api.py:612`）：

```python
if app_state.exiting: return True
if app_state.kind == "service": return False
return ctx.foreground_id is not None and ctx.foreground_id != app_state.app_id
```

因此前台 App 的推荐主循环固定为：

```lua
while not app.exiting() do
  sleep(20)
end
```

`sleep(20)` 在主协程内 `coroutine.yield(20)` 把控制权交还调度器，使定时器与按键回调得以在同帧执行；退出循环后应 `timer:unregister()`、`key.off()` 释放资源。

### 3.3 `APP.stop(reason)` 与清理

`stop_app()`（`sim/runtime.py:286`）在销毁前若全局 `APP` 表定义了 `stop` 字段，则在预算保护下调用 `APP.stop("exit")`。随后依次：清空 `timers`、`key_handlers`、`key_type_handlers`、`key_all`、`app_handlers`；关闭 `open_files`；`scene.delete_owner(app_id)` 删除该 App 创建的全部 LVGL 对象；置 `lua = None`、`exiting = True`、`stopped = True`，并清除前台/service 引用。

Lua 内 `app.exit()` 与 `app.launch(id)` 不会立即拆毁当前 `lua_State`，而是分别设置 `_pending_exit` / `_pending_launch`，在下一帧 `step()` 开头统一处理（`sim/runtime.py:409–418`）。出错或预算超时时 `_on_error()`（`sim/runtime.py:206`）记录 `last_error`、置 `exiting/stopped` 并在帧缓冲顶部绘制红色错误条，运行时本身继续存活。

---

## 4. 示例 App 逐行讲解

### 4.1 `hello/main.lua`（54 行）

| 行号 | 代码要点 | 说明 |
| --- | --- | --- |
| 1 | 注释 | 声明使用真实 LVGL 子集、`tmr`、`key` 退出 |
| 2 | `local root = lv_scr_act()` | 取活动屏 id（初始 0），作为根父对象 |
| 4–10 | `lv_obj_create(root)` + `set_pos(16,20)` + `set_size(288,196)` + `set_style_bg_color/border_width/border_color/radius` | 建立 288×196 蓝色描边卡片；真实样式生效于 `LVScene.emit_commands()` |
| 12–17 | `lv_label_create(card)` → `title`，`lv_label_set_text(title, "Hello, HoloCubic!")`，`LV_FONT_MONTSERRAT_20` | 标题；字体 token 映射为 20 px |
| 19–24 | `hint` 标签 `"Press HOME to exit"`，`MONTSERRAT_12` | 交互提示 |
| 26–31 | `status` 标签 `"Ticks: 0"`，`MONTSERRAT_14` | 由定时器动态更新的状态行 |
| 33–38 | `local tick = tmr.create()`；`tick:alarm(500, tmr.ALARM_AUTO, function() ... lv_label_set_text(status, "Ticks: " .. tostring(ticks) .. "  ms: " .. tostring(millis())) end)` | 每 500 ms 自增并按虚拟时钟刷新标签；`ALARM_AUTO` 由 `step()` 重排 `next_fire_ms` |
| 40–44 | `key.on(key.HOME, function(evt_type, ts_ms) if evt_type == key.SHORT then app.exit() end end)` | 短按 HOME 请求退出（下一帧生效） |
| 46 | `print("hello app started")` | 输出 `[hello] hello app started` |
| 48–50 | `while not app.exiting() do sleep(20) end` | 协程让出式主循环，保持定时器与按键事件消费 |
| 52–54 | `tick:unregister()`、`key.off()`、`print("hello app exited")` | 清理资源并打印退出日志 |

### 4.2 `clock/main.lua`（58 行）

| 行号 | 代码要点 | 说明 |
| --- | --- | --- |
| 1–2 | `sjson.decode('{"name":"Simple Clock","refresh_ms":1000,"timezone":"local"}')` | 启动时解析配置表，演示 `sjson` 真实解码 |
| 4–11 | `lv_scr_act()` + `panel` 288×196，`0x12202B` 背景、`0x3DDC97` 绿色描边 | 时钟面板 |
| 13–17 | `clock_lbl` 标签，`LV_FONT_MONTSERRAT_28` | 大号时间显示 |
| 19–23 | `meta_lbl` 标签，`MONTSERRAT_12` | JSON 元信息行 |
| 25–30 | `hint` 标签 `"HOME to exit"` | 交互提示 |
| 32–38 | `refresh()`：`time.get()` 获取 `sec, usec`；`time.epoch2cal(sec)` 取日历；`string.format("%02d:%02d:%02d", ...)` 刷新时钟；`sjson.encode(...)` 生成元信息字符串 | 组合 `time` + `sjson` + `lv_label_set_text` |
| 40–42 | `refresh()` 立即执行一次；`updater = tmr.create()`；`updater:alarm(cfg.refresh_ms, tmr.ALARM_AUTO, refresh)` | 按配置的 1000 ms 周期刷新 |
| 44–48 | `key.on(key.HOME, ...)`，`key.SHORT` 调 `app.exit()` | HOME 短按退出 |
| 50–54 | `print` + `while not app.exiting() do sleep(20) end` | 主循环 |
| 56–58 | `updater:unregister()`、`key.off()`、`print("clock app exited")` | 清理 |

---

## 5. 如何新增一个 App

以新增 `demo_calc` 为例：

**1) 建目录与 `app.info`**

```bash
mkdir -p sim/sd/apps/demo_calc
```

```ini
; sim/sd/apps/demo_calc/app.info
name = Demo Calc
name_zh_cn = 演示计算器
entry = main.lua
kind = app
version = 1.0.0
category = demo
capabilities = lvgl, tmr, key, file, sys
description = Minimal ClocTeck-Compat app
```

**2) 编写入口 `main.lua`**

```lua
-- sim/sd/apps/demo_calc/main.lua
local root = lv_scr_act()
local label = lv_label_create(root)
lv_obj_set_pos(label, 20, 20)
lv_obj_set_size(label, 280, 40)
lv_label_set_text(label, "Demo Calc")
lv_obj_set_style_text_font(label, LV_FONT_MONTSERRAT_20, 0)

key.on(key.HOME, function(evt_type)
  if evt_type == key.SHORT then app.exit() end
end)

while not app.exiting() do
  sleep(20)
end
key.off()
```

**3) 校验与运行**

```bash
python sim/main.py validate demo_calc
python sim/main.py list
python sim/main.py run --app demo_calc --frames 3 --out sim/out/demo_calc
```

`validate` 成功输出 `PASS OK: Demo Calc (app) entry=main.lua`；`run` 若 `non_bg_pixels == 0` 会以退出码 1 失败（防止空白渲染通过），否则输出 PNG 帧路径与 `Renderer` 统计。

**4) 加入自动化测试**（可选）

在 `sim/tests/test_e2e.py` 中用 `_write_app()` 构造临时 App，断言 `launch()`、`renderer.stats()["non_bg_pixels"] > 0` 与退出后 `foreground_id is None`；随后运行：

```bash
python -m unittest discover -s sim/tests -v
python sim/main.py selftest
```

完整 CLI 参数与事件注入方式见 [SIMULATOR-GUIDE.md](SIMULATOR-GUIDE.md)；Lua API 与 UI 函数清单见 [LUA-API.md](LUA-API.md)、[LVGL-API.md](LVGL-API.md)。
