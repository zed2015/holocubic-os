# 桌面模拟器使用指南

`sim/` 是 P0 的桌面闭环验证环境：用 `lupa`（Lua 5.5）执行 ClocTeck App，用 `Pillow` 渲染 320×240 帧并导出 PNG。**不需要 ESP-IDF、SDL2 或硬件开发板**。

## 1. 安装依赖

环境要求：Python 3.11+（实测 3.13.14）。

```bash
pip install lupa Pillow
```

实测版本与许可：`lupa 2.9`（MIT，内嵌 Lua 5.5）、`Pillow 13.0.0`（`MIT-CMU`）。在项目根目录运行下列命令；`sim/main.py` 与 `sim/tests/test_e2e.py` 均自行把项目根加入 `sys.path`，因此也可从任意工作目录以绝对路径调用。

---

## 2. CLI 全命令

`python sim/main.py <command> ...`（`sim/main.py:229–257`）：

| 命令 | 参数 | 默认值 | 退出码 | 作用 |
| --- | --- | --- | --- | --- |
| `list` | 无 | 扫描 `sim/sd/apps` | 恒 0 | 列出所有合法 App，坏包以 `[skip]` 行显示 |
| `validate` | `id`（`/sd/apps` 下的目录名） | — | 0 通过 / 1 失败 | 校验指定 App 包 |
| `run` | `--app <id>`（必填）、`--frames N`、`--out DIR` | `--frames 3`（钳制 1–`MAX_FRAMES=10000`）；`--out` 默认 `sim/out/<app>` | 0 渲染非空 / 1 未找到或 `non_bg_pixels == 0` | 启动 App、渲染 N 帧并导出 PNG |
| `selftest` | 无 | 预算 400 ms、帧 20 ms | 0 全通过 / 1 有失败 | 9 项端到端自检 |
| `serve` | `--host`、`--port` | `127.0.0.1:8080` | Ctrl-C 退出 | 启动虚拟目标板管理 HTTP 服务（与 `hc_http.c` 11 路由同构），详见 [VIRTUAL-TARGET.md](VIRTUAL-TARGET.md) |

### 2.1 `list` 输出示例

```text
$ python sim/main.py list
Scanned 2 app(s) in D:\...\clocteck-compat\sim\sd\apps
ID           NAME                 KIND       ENTRY        CAPABILITIES
------------------------------------------------------------------------------
clock        Simple Clock         app        main.lua     lvgl,tmr,key,sjson,time
hello        Hello HoloCubic      app        main.lua     lvgl,tmr,key,sjson,file,sys
```

### 2.2 `validate` 输出示例

```text
$ python sim/main.py validate hello
PASS OK: Hello HoloCubic (app) entry=main.lua

$ python sim/main.py validate clock
PASS OK: Simple Clock (app) entry=main.lua
```

失败示例：`FAIL missing required field(s): entry`、`FAIL entry escapes app directory: '../../evil.lua'`。

### 2.3 `run` 输出示例

```text
$ python sim/main.py run --app hello
[hello] hello app started
App: hello  frames: 3  budget: 400 ms
Renderer: {'size': [320, 240], 'frame_count': 3, 'last_command_count': 4, 'non_bg_pixels': 56436, 'unique_colors': 439}
PNG frames: 3 -> D:\...\clocteck-compat\sim\out\hello
```

`run --app clock` 的 `non_bg_pixels` 为 `56502`（数值随真实时钟秒数略有差异）。可用 `--frames 10 --out /tmp/ct_frames` 覆盖帧数与导出目录；若发生 Lua 错误，额外打印 `last_error: ...`。

### 2.4 `selftest` 输出示例

```text
$ python sim/main.py selftest
=== ClocTeck-Compat Simulator Selftest ===
frame_ms=20 lua_budget_ms=400 max_services=5
PASS scan app.info                              apps=['clock', 'hello']
[hello] hello app started
PASS launch hello + export PNG frames           non_bg_pixels=56436 pngs=3
PASS tmr.ALARM_AUTO fires callbacks             ticks=4
[hello] hello app exited
PASS key.on(HOME) + app.exit lifecycle          foreground=None
[hello] hello app started
PASS app.list/current/launch                    info=3,launcher foreground=hello
[error] [broken] RuntimeError: [string "<python>"]:15: intentional failure
PASS error isolation (bad Lua does not crash)   last_error=[broken] RuntimeError: ...
[error] [hang] RuntimeError: Lua script exceeded 60 ms budget
PASS infinite loop guard (budget hook)          last_error=[hang] RuntimeError: ...
PASS all ClocTeck modules registered            missing=
[clock] clock app started
PASS clock app runs with ALARM_AUTO             non_bg_pixels=56492
=== Result: 9/9 passed ===
```

9 项检查依次为：`scan app.info`、`launch hello + export PNG frames`、`tmr.ALARM_AUTO fires callbacks`、`key.on(HOME) + app.exit lifecycle`、`app.list/current/launch`、`error isolation (bad Lua does not crash)`、`infinite loop guard (budget hook)`、`all ClocTeck modules registered`、`clock app runs with ALARM_AUTO`。测试过程会在 `sim/sd` 写临时标记文件并在结束时删除，使用临时目录构造探针 App，不污染内置示例。

### 2.5 配套脚本（`tools/`）

| 命令 | 作用 | 退出码 |
| --- | --- | --- |
| `python tools/compat_scan.py [--frames N] [--app ID]... [--json PATH] [--keep]` | 把 `../ref/vibeboard-runtime-gpl/upstream/holocubic-apps/` 下每个官方 App 复制到临时目录加载运行，统计"启动成功 / 非默认像素帧数"，打印表格；`--json` 输出原始报告，`--keep` 保留末帧 PNG 到 `sim/out/compat/<app>/` | 0 = 全部干净启动；1 = 有失败 |
| `python tools/loop.py demo` / `loop.py cycle <dir> --id <id> [--frames N]` | 启动进程内虚拟目标板（`sim/admin_http.py`），走真实 HTTP 上传 `app.info`+`main.lua` → `/api/rescan` → `/api/launch` → 渲染 → 断言 | 0 = PASS；1 = FAIL |
| `python tools/contract_check.py` | 固件↔模拟器契约门禁（5 项：HTTP 路由、核心数值常量、Lua 模块注册、`app.info` 必填字段、LVGL 绑定符号面） | 0 = 全部同步；1 = 有漂移 |

`compat_scan.py` 的输出字段：`id / kind / launched / error / frames / nonblank / blank / elapsed_ms / hints / logs`；`hints` 会从 `attempt to call a nil value (field 'xxx')` 一类错误里提取缺失符号，便于直接补接口。最近一次全量结果见 [COMPATIBILITY.md](COMPATIBILITY.md)（19/20 启动干净，18/18 个 UI App 非空）。

---

## 3. 渲染帧导出

- 导出位置：默认 `sim/out/<app>/frame_0000.png`、`frame_0001.png`、……；命名由 `PNG_PREFIX="frame"`、`PNG_DIGITS=4` 决定（`sim/constants.py:37–38`、`sim/runtime.py:461–464`），可由 `--out` 覆盖。
- 格式：320×240 RGB PNG，`sim/out/` 已列入 `.gitignore`。
- `Renderer.stats()`（`sim/render.py:331`）返回 `size`、`frame_count`、`last_command_count`、`non_bg_pixels`、`unique_colors`，可用于回归基线比对；`pixel(x,y)` 与 `non_bg_pixel_count()` 供断言使用。
- 帧缓冲默认背景色 `BG_COLOR=0x101820`，文字默认 `0xEAF2FA`、14 px；字体按 `FONT_CANDIDATES`（`sim/render.py:27–33`）依次尝试 Windows `msyh.ttc`/`simhei.ttf`/`arial.ttf`、macOS `PingFang.ttc`、Linux `DejaVuSans.ttf`，均不可用回退 Pillow 默认字体（中文可能缺字）。

---

## 4. 事件注入方式

事件队列由 `SimRuntime.post_key()` / `post_imu()` 注入（`sim/runtime.py:349–358`），不指定 `app_id` 时投递给当前前台 App：

| 方法 | 签名 | 对应 Lua 回调 |
| --- | --- | --- |
| `post_key` | `(code, evt_type=KEY_SHORT, app_id=None)` | `key.on(code, fn)` → `fn(evt_type, ts_ms)`；`key.on(fn)` → `fn(code, evt_type, ts_ms)`；`app.on("key", fn)` → `fn("key", evt_type, code, ts_ms)` |
| `post_imu` | `(roll, pitch, gx=0, gy=0, gz=0, app_id=None)` | `app.on("imu", fn)` → `fn("imu", roll, pitch, gx, gy, gz, ts_ms)` |

常量定义于 `sim/runtime.py:40–41` 并与 `key` 模块一致：`KEY_LEFT/RIGHT/UP/DOWN/HOME = 1..5`，`KEY_START/SHORT/LONG_START/LONG_REPEAT/LONG_END/EXIT = 1..6`。每帧最多消费 256 条事件。

Python 侧注入示例：

```python
from sim.runtime import SimRuntime, KEY_HOME, KEY_SHORT, KEY_LEFT

rt = SimRuntime(out_dir="sim/out/manual")
rt.launch("hello")
rt.step()                       # 先让主协程建立 LVGL 场景
rt.post_key(KEY_LEFT, KEY_SHORT)
rt.step()                       # 消费按键事件
rt.post_imu(12.5, -3.0)         # 投递 IMU 事件（app.on("imu", ...)）
rt.run_frames(3)
rt.post_key(KEY_HOME, KEY_SHORT)
rt.run_frames(2)                # hello 收到 HOME 短按后调用 app.exit()
assert rt.foreground_id is None
rt.shutdown()
```

定时器事件由到期 `LuaTimer` 自动入队，无需外部注入；Lua 内部 `app.launch()` / `app.exit()` 通过 `_pending_launch` / `_pending_exit` 在下一帧生效。

---

## 5. 如何写 unittest

`sim/tests/test_e2e.py` 使用标准库 `unittest`。推荐模式：用 `tempfile.TemporaryDirectory` 建隔离 `apps_root`，用 `_write_app()` 写 `app.info` 与 `main.lua`，再用 `SimRuntime(apps_root=..., sd_root=SD_ROOT)` 驱动并断言。

```python
import tempfile, unittest
from pathlib import Path
from sim.runtime import SimRuntime

class TestMyApp(unittest.TestCase):
    def test_hello(self):
        rt = SimRuntime(out_dir=Path(tempfile.mkdtemp(prefix="ct_")))
        try:
            self.assertTrue(rt.launch("hello"))
            rt.run_frames(3)
            stats = rt.renderer.stats()
            self.assertEqual(stats["size"], [320, 240])
            self.assertGreater(stats["non_bg_pixels"], 100)
            self.assertEqual(len(rt.exported_frames), 3)
        finally:
            rt.shutdown()
```

运行全部 20 个现有用例：

```bash
python -m unittest discover -s sim/tests -v
```

预期结尾：`Ran 20 tests in ...s` / `OK`。用例分布：

| 文件 | 类 | 数量 | 覆盖 |
| --- | --- | --- | --- |
| `test_e2e.py` | `TestAppInfo` | 4 | 扫描、校验、必填缺失拒绝、路径穿越拒绝 |
| | `TestHelloApp` | 2 | 非空 PNG 渲染、按键退出与场景清理 |
| | `TestSchedulingAndIsolation` | 5 | `ALARM_AUTO` 触发、错误隔离、`app.list/current/launch`、死循环预算、桩模块与 `wifi.STUB` |
| `test_official_apps.py` | `TestOfficialApps` | 4 | 官方 App 冒烟（`clock`/`MatrixRain`/`NixieClock`/`weather`/`plane`/`settings`）、`clock` 非平凡像素、canvas 像素、img 加载 PNG |
| | `TestApiParity` | 2 | 扫描官方全部 Lua 的 `lv_*` 函数与 `LV_*` 常量使用，断言模拟器无缺失符号 |
| | `TestLuaBoundary` | 3 | `time.get()` 双返回值、缺字段为 `nil` 不抛错、canvas/img 绑定存在 |

`test_official_apps.py` 在 `../ref/vibeboard-runtime-gpl/upstream/holocubic-apps/` 不存在时整体 `skip`，不影响自建用例。

---

## 6. 调试与已知限制

| 限制 / 调试点 | 说明 |
| --- | --- |
| **stub 模块** | `wifi`/`net`/`httpd`/`http`/`websocket`/`mqtt`/`i2s`/`np`/`viper`/`nes` 为全签名桩，返回占位值并带 `STUB`/`_STUB_NOTE`；`viper.compile_c` 显式抛错让 App 走 `pcall` 回退。`lv_*` 侧 418 个符号中 124 个真实（含 63 个 style setter 与 canvas/img/table/font_load），294 个为 no-op 桩，无缺失符号。详见 [LUA-API.md](LUA-API.md)、[LVGL-API.md](LVGL-API.md) |
| **无真实 SDL2 窗口** | 帧以 PNG 文件导出，无交互窗口、无真实触摸/显示驱动；按键与 IMU 需通过 `post_key()`/`post_imu()` 注入 |
| **虚拟时钟** | `now_ms()` 由 `step()` 每帧 +20 ms 推进，与墙钟无关；`millis()`、`tmr`、`time.time()` 均基于虚拟时钟，`time.now()`/`get()` 使用宿主机 Unix 时间 |
| **`sleep(ms)` 语义** | 主协程内 `coroutine.yield(ms)`；非协程回退 `_hc_native_sleep`，单次最多阻塞 `NATIVE_SLEEP_CAP_MS=20` ms |
| **预算保护** | `debug.sethook` 每 1000 条指令检查，单次调用超过 `LUA_BUDGET_MS=400` ms 抛 `BudgetExceeded`；错误记录于 `app.last_error()` / `runtime.last_error` 并在首帧顶部显示红色错误条（截断至 44 字符） |
| **文件沙箱** | `file.*` 仅能访问 `sim/sd`，`/sd/...`、`S:/...` 均映射到此；越界抛 `OSError`；`file.fsinfo()` 返回固定 1 MB |
| **简化状态** | `sys.setcpufreq/getcpufreq`、`tmr.softwd/wdclr`、`app.set_home_exit`、`app.route_base` 为简化实现；`allow_webui`、`autostart_service`、`icon` 仅保存元数据，无 WebUI/自启/图标渲染 |
| **样式渲染子集** | `LVScene.emit_commands()` 消费 `bg_*`/`border_*`/`radius`/`pad_*`/`line_*`/`text_*`/`img_opa`，以及 `image` 命令（PNG 与 canvas RGBA 缓冲，含 alpha 合成）和 `table` 单元格；忽略 `shadow_*`/`outline_*`/`transform_*`/`arc_*`/`clip_corner`/`blend_mode` 与 style selector |
| **官方 App 兼容边界** | 19/20 个官方 App 可干净启动，18/18 个 UI App 渲出非默认像素；`BTC` 因上游 `main.lua` 首行 78 个 `+` 无法解析（不做脏数据清洗）；`lv_anim_*` 与 `lv_obj_add_event_cb` 仍为 no-op，不影响启动与周期重绘。见 [COMPATIBILITY.md](COMPATIBILITY.md) |
| **调试建议** | 先 `python sim/main.py validate <id>` 排除包格式问题，再 `run --app <id> --frames 1` 看 `last_error`；需要精确断言时用 `SimRuntime.step()` 逐帧推进并检查 `renderer.stats()`、`runtime.last_error`、`runtime.scene.objects` |

P1 阶段将补齐固件 `hc_*`、网络/音频真实 API 与 Web 部署页，并丰富 `tools/` 静态校验，见 [ROADMAP.md](ROADMAP.md)。
