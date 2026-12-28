# 系统架构

本文说明 HoloCubic ClocTeck-Compat Runtime 的目标 L0–L5 分层架构（及当前渐进重构状态）、`sim/` 代码架构、单线程交互架构、四类开放接口契约，以及模拟器到 ESP32-S3 固件的映射。全文以 [`CONTRACT.md`](../CONTRACT.md) 为最高权威基线，并以 [AmoledOS `docs/ARCHITECTURE.md`](../../ref/ESP32S3_AmoledOS/docs/ARCHITECTURE.md) 的分层与动态加载范式为蓝本。

## 1. 与 CONTRACT.md 的对应关系

| CONTRACT.md 章节 | 约定内容 | 本文 / 实现落点 |
| --- | --- | --- |
| §1 运行模型 | 单线程事件循环、每 App 独立 Lua 状态机、1 前台 + ≤5 后台 service、PCall 与预算保护、320×240 | 第 3 节；`sim/runtime.py`、`sim/constants.py` |
| §2 App 包契约 | `/sd/apps/<id>/` + `app.info` + 入口，生命周期与 `APP.stop` | 第 4.1 节；`sim/appinfo.py`；[APP-PACKAGE.md](APP-PACKAGE.md) |
| §3 Lua API 契约 | 18 个全局模块、5 个全局函数、`lv_*` + `LV_*` | 第 4.2–4.3 节；`sim/lua_api.py`；[LUA-API.md](LUA-API.md)、[LVGL-API.md](LVGL-API.md) |
| §4 固件分层 | 目标 L0–L5（`hc_board`、`hc_display`、`hc_core`、`hc_layout`、`hc_hal`、`hc_lua`、`hc_appmgr`、`hc_http`、`hc_dynapp`） | 第 2 节与第 5 节 |
| §5 提交与文档 | 分阶段提交、文档全面、代码自建 | [ROADMAP.md](ROADMAP.md)、[COMPLIANCE.md](COMPLIANCE.md) |

---

## 2. 系统架构（目标 L0–L5 分层）

借鉴 iOS 的「Device Profile → 图形与 Auto Layout → 应用框架 → 接入生态」分层思想，并保留 AmoledOS「上层只依赖稳定能力契约、不直接触碰板级寄存器」的原则，目标分层如下（编号自底向上 L0–L5，禁止旧版 L1.5/L2.5/L3.5/L6 倒置编号）：

```text
┌──────────────────────────────────────────────────────────────────┐
│ L5 接入与生态    main · hc_http · hc_dynapp (P2 .so 加载器)       │
│                  ClocTeck Lua Apps (/sd/apps) · 管理网页端        │
├──────────────────────────────────────────────────────────────────┤
│ L4 应用框架      hc_appmgr · hc_lua_api（当前由 hc_lua 承载绑定） │
├──────────────────────────────────────────────────────────────────┤
│ L3 核心服务      hc_core · hc_layout · hc_input(后续)             │
├──────────────────────────────────────────────────────────────────┤
│ L2 图形与显示    hc_display · lvgl                               │
├──────────────────────────────────────────────────────────────────┤
│ L1 板级 BSP      hc_board · hc_bsp_*(后续)                       │
│                  hc_hal（过渡上帝组件，S3 拆分后退出）             │
├──────────────────────────────────────────────────────────────────┤
│ L0 ESP-IDF       SoC 驱动 / FreeRTOS / FATFS / Wi-Fi / lwIP       │
│                  ↔ 桌面 Pillow 帧缓冲 / FileSandbox / 虚拟时钟     │
└──────────────────────────────────────────────────────────────────┘
```

| 层 | 固件组件（当前落点，`CONTRACT.md` §4） | 职责 | 对应 AmoledOS | 模拟器 P0 等价物 |
| --- | --- | --- | --- | --- |
| L1 | `hc_board/`、`hc_hal/`（过渡） | 板级 Profile、物理外设（LCD/SD/IMU/按键/RGB LED/Wi-Fi） | `main/` + `aos_board/` + `aos_hal/` | `sim/render.py`、`sim/lua_api.py:FileSandbox`、`SimRuntime._now_ms` |
| L2 | `hc_display/`、`lvgl__lvgl` | 逻辑画布 ↔ 物理面板映射、traits / safeArea、LVGL 8.3 | `aos_hal` 显示部分 + LVGL | `sim/render.py` |
| L3 | `hc_core/`、`hc_layout/`（`hc_input/` 后续） | 事件总线、定时器池、设置、路径工具、Cassowary 约束求解 | `aos_ui`/core | `Event`/`event_queue`、`LuaTimer`、`constants.py` |
| L4 | `hc_lua/`、`hc_appmgr/` | Lua 5.5 + ClocTeck API 绑定/保护钩子；`app.info` 扫描、前台/后台调度 | `apps/lua/`、`aos_apps/` | `sim/lua_api.py`、`sim/runtime.py:_BOOTSTRAP`、`sim/appinfo.py` |
| L5 | `main/`、`hc_http/`、`hc_dynapp/` | 单任务入口、管理 HTTP Server、`.so` 动态加载与 Host ABI | `aos_web/`、`aos_dynapp/`+`elf_loader/` | 命令行 `sim/main.py`；P2 规划 |

**允许依赖方向**：仅允许向下依赖（L5 → L4 → L3 → L2 → L1 → L0），同层按职责组合；禁止 L1/L2 → L3+，禁止 `hc_display → hc_hal`，禁止组件 include `main/` 头，禁止顶层全局 `-I` 注入组件 include 目录。硬件事件（按键/IMU/定时器/HTTP 请求）上行一律走 `hc_core_event_post()`，由 `hc_appmgr_step()` 在主任务统一出队，避免跨任务进入 Lua/LVGL。Lua 沙箱屏蔽 `os`、`io`、`package`（`sim/runtime.py:251–253`），与 AmoledOS「`io`/`os`/`package`/`debug` 源码不编入二进制」策略一致。

**当前状态（S0/S1 后，非终态）**：`hc_hal` 仍是横跨 L1/L2 的上帝组件，L3+ 对其依赖列为 KNOWN 债务由 S3 拆分；`hc_board` 仍以编译期宏为主，板级描述符真源尚未落地（S2）；版本真源已收敛到 `hc_core.h` 的 `HC_VERSION` / `HC_API_LEVEL`，`HC_QEMU` 已从核心/HTTP/UI 层清除。静态门禁见第 7 节与 `tools/check_layers.py`。

---

## 3. 代码架构（`sim/` 模块依赖与职责）

```text
constants.py  ←── appinfo.py      （必填字段、合法 kind、路径常量）
      ↑              ↑
      │              ├── main.py（list / validate / run / selftest）
      │              │
render.py ←── lua_api.py ←── runtime.py ←── main.py
                                    ↑
                             tests/test_e2e.py
```

| 文件 | 关键符号 | 职责 |
| --- | --- | --- |
| `sim/constants.py` | `SCREEN_W/H=320/240`、`FRAME_MS=20`、`LUA_BUDGET_MS=400`、`LUA_HOOK_COUNT=1000`、`NATIVE_SLEEP_CAP_MS=20`、`MAX_SERVICES=5`、`MAX_FRAMES=10000`、`REQUIRED_APPINFO_FIELDS=("name","entry")`、`VALID_KINDS=("app","service","launcher")` | 集中所有策略常量，便于与 `hc_core` / `hc_lua` 对齐 |
| `sim/appinfo.py` | `AppInfo`、`parse_appinfo()`、`load_appinfo()`、`_safe_entry_path()`、`scan_apps()`、`find_app()`、`validate_app()`、`AppInfoError` | INI 风格 `key = value` 解析（容忍 BOM、注释、引号）；必填字段校验、路径穿越防护；坏包跳过并收集错误 |
| `sim/render.py` | `DrawCommand`、`CommandBuffer`、`Renderer`、`to_rgb()`、`_blend()` | 320×240 Pillow 渲染；支持 `clear`/`rect`/`frame`/`line`/`pixel`/`circle`/`text` 绘制原语；`stats()`/`pixel()`/`non_bg_pixel_count()` 供测试断言；`save_png()` |
| `sim/lua_api.py` | `build_environment()`、`LV_CONSTANTS`、`STYLE_PROPS`、`LV_EXTRA_STUB_FUNCS`、`LVScene`、`LVObject`、`LuaTimer`、`FileSandbox`、`make_stub_object()`、`_stub_fn()`、`_build_stub_modules()` | 构建单 App 的完整 Lua 全局环境；保留式场景树发出 `DrawCommand`；真实模块与带 `STUB`/`_STUB_NOTE` 标记的全签名桩 |
| `sim/runtime.py` | `SimRuntime`、`AppInstance`、`Event`、`_BOOTSTRAP`、`BudgetExceeded` | 单线程事件循环、延迟 launch/exit、定时器、事件分发、协程主循环、预算钩子、错误隔离与 PNG 帧导出 |
| `sim/main.py` | `cmd_list()`、`cmd_validate()`、`cmd_run()`、`cmd_selftest()`、`build_parser()` | CLI 入口；`selftest` 以临时目录构造探针 App 做 9 项端到端检查 |
| `sim/tests/test_e2e.py` | `TestAppInfo`、`TestHelloApp`、`TestSchedulingAndIsolation` | 11 个 `unittest` 用例，覆盖包校验、渲染、按键退出、定时器、错误隔离、死循环、桩模块 |

`sim/sd/apps/hello/` 与 `sim/sd/apps/clock/` 为两个真实示例 App，逐行讲解见 [APP-PACKAGE.md](APP-PACKAGE.md)。

---

## 4. 交互架构：事件队列 / 生命周期状态机 / 单线程模型

### 4.1 单线程事件循环

`SimRuntime.step()` 是唯一的推进单元，每帧固定前进 `FRAME_MS = 20` ms，按六个确定阶段执行（`sim/runtime.py:405–465`）：

```text
1. _now_ms += frame_ms
2. 处理延迟请求 _pending_exit / _pending_launch（绝不在 Lua 调用中途销毁状态）
3. 到期定时器 → Event("timer", app_id, (timer,), ts) 入队
   · mode 0 ALARM_SINGLE：触发后 running=False
   · mode 1 ALARM_AUTO：重排 next_fire_ms
   · mode 2 ALARM_SEMI：触发后 running=False，等待 start()
4. 消费 event_queue（每帧上限 256 条，防事件风暴死锁）
   · _dispatch_event 按 key_all → key_handlers[code]
     → key_type_handlers[(code,type)] → app_handlers["key"/"imu"] 顺序回调
5. 恢复前台与 services 的主协程 _resume_main()
6. scene.emit_commands() + command_buffer.drain() → Renderer.render_frame()
   → 更新 monitor → 如设置 out_dir 则保存 frame_NNNN.png
```

`Event` 结构（`sim/runtime.py:79–87`）：`kind ∈ {"key","imu","timer"}`、`app_id`、`args`、`ts_ms`。外部可通过 `post_key()` / `post_imu()` 注入，详见 [SIMULATOR-GUIDE.md](SIMULATOR-GUIDE.md)。

### 4.2 生命周期状态机

```text
[未加载] --launch(id)--> [创建 LuaRuntime + 注入全局表 + _BOOTSTRAP]
                              |
                              v
                        [active: 前台或 service]
                         |        |          |
            app.exit() / |        | 出错或   | app.launch(other)
            切到后台     |        | 预算超时 |
                         v        v          v
                    [exiting]--[stopped]--[pending_exit]
                              |
                        stop_app()
                              |
          APP.stop("exit") → 清 timers/key/app 回调/open_files
          → scene.delete_owner(app_id) → lua = None → [已销毁]
```

- **前台独占**：`launch()` 加载前台前先 `stop_app(foreground)`；`app.exiting()` 在 `service` 上恒返回 `False`，在前台 App 上于 `exiting=True` 或 `foreground_id != app_id` 时返回 `True`（`sim/lua_api.py:612–617`）。
- **后台 service 上限**：`MAX_SERVICES=5`，service 不直接操作前台 UI 对象树，由 `app.start_service()` / `stop_service()` / `start_service()` 管理（`sim/runtime.py:234–240, 336–346`）。
- **延迟切换**：Lua 内 `app.launch()` 仅设置 `_pending_launch`，`app.exit()` 仅设置 `_pending_exit`，均在下一帧 `step()` 开头统一处理（`sim/runtime.py:324–334, 409–418`），避免在运行中拆毁 `lua_State`。
- **资源回收**：`stop_app()` 若存在全局 `APP.stop` 则调用 `APP.stop("exit")`，再关闭打开的文件、清空定时器与事件回调、删除该 App 拥有的全部 LVGL 对象（`sim/runtime.py:286–315`）。

### 4.3 保护模式与预算钩子

与 AmoledOS `apps/lua/main/lua_app.c` 的三重防护一一对应：

| 机制 | 模拟器 P0 | AmoledOS 参考实现 |
| --- | --- | --- |
| 保护调用 | `_with_budget()` 捕获所有异常并 `_on_error()` 记录 `[app] ErrorType: msg`，在帧缓冲顶部绘制红色错误条（最多 44 字符） | `call_lua()` 中 `lua_pcall()` → `show_error()`（`lua_app.c:362–372`） |
| 指令/时间预算 | `_BOOTSTRAP` 在主线程与主协程各设 `debug.sethook(..., "", 1000)`；`_budget_check()` 超过 `400 ms` 抛 `BudgetExceeded` | `budget_hook()` + `lua_sethook(..., LUA_MASKCOUNT, LUA_HOOK_COUNT=2000)`、`LUA_BUDGET_MS=400`（`lua_app.c:85–87, 296–307, 756`） |
| 解析递归上限 | 复用 Lua 5.5 默认编译期限制 | `LUAI_MAXCCALLS=40`（`apps/lua/CMakeLists.txt:42`） |
| 堆来源与沙箱 | `lupa.LuaRuntime()` 独立状态；`os`/`io`/`package` 置 `None`；文件访问限制在 `sim/sd` | `lua_Alloc → heap_caps_realloc(..., MALLOC_CAP_SPIRAM)` 仅耗 52 字节内部 RAM，`os`/`io`/`package`/`debug` 未编译进二进制 |

主循环长任务通过 `_BOOTSTRAP` 中的协程包装运行：`sleep(ms)` 在 `_hc_main_self` 协程内 `coroutine.yield(ms)` 交还调度权，否则退化为 `_hc_native_sleep`（单次最多阻塞 `NATIVE_SLEEP_CAP_MS=20` ms），因此 `while not app.exiting() do sleep(20) end` 可与定时器、按键事件并发推进。

---

## 5. 开放接口四类契约

| 类别 | 契约要点 | 权威定义 | 覆盖文档 |
| --- | --- | --- | --- |
| **① App 包契约** | `/sd/apps/<id>/app.info` + 入口（默认 `main.lua`），必填 `name`/`entry`，`kind ∈ {app,service,launcher}`；`app.exiting()` 与 `APP.stop(reason)` | `CONTRACT.md` §2 | [APP-PACKAGE.md](APP-PACKAGE.md) |
| **② Lua API 契约** | 18 个全局模块（NodeMCU 风格 8 + 扩展 10）、5 个全局函数；无需 `require`；返回风格 `value \| nil, err` 或 `bool`/抛错 | `CONTRACT.md` §3 | [LUA-API.md](LUA-API.md) |
| **③ UI 契约** | 全局 `lv_*` 函数 + `LV_*` 常量（LVGL 8.3 命名），`obj_id` 句柄，`0` 为 root 伪 id | `CONTRACT.md` §3 | [LVGL-API.md](LVGL-API.md) |
| **④ 固件分层契约** | 目标 L0–L5 分层边界、仅向下依赖、无全局 `-I` 逃逸、事件上行统一走 `hc_core_event_post()` | `CONTRACT.md` §4 | 本文第 2、7 节 |

---

## 6. 模拟器到 ESP32-S3 固件的映射

| 模拟器概念（P0） | 固件落点（P1/P2） | 说明 |
| --- | --- | --- |
| `sim/sd/apps/` + `appinfo.py` | `hc_appmgr/` + FATFS `/sd/apps` | 同一套必填字段与路径穿越防护规则 |
| `lupa.LuaRuntime()` 每 App 一个 | `hc_lua/` 每 App 一个 `lua_State` + `lua_close` | 保持状态隔离 |
| `_BOOTSTRAP` + `_with_budget` | `hc_lua/` 的 `lua_pcall` + `LUA_MASKCOUNT` 钩子 + `LUAI_MAXCCALLS` | 照搬 AmoledOS 防护范式 |
| `LVScene` + `Renderer`（Pillow） | LVGL 8.3 + `hc_hal` LCD 驱动（ST7789 320×240） | `lv_*` 绑定保持同一函数签名 |
| `sim/lua_api.py` 的 `lv_*` 全局（canvas/img/table/font/style） | `hc_lua/src/hc_lv_bindings.c`（整数句柄表 ↔ `lv_obj_t*`） | 同一套 `lv_*` 名称与签名；`tools/contract_check.py` 第 5 项锁定符号面（官方 110 个双侧 0 缺失） |
| `FileSandbox` → `sim/sd` | FATFS `/sd` 路径工具（`hc_core`） | 统一 `/sd/...` 与 `S:/...` 前缀 |
| `Event` 队列 + `SimRuntime.step()` | `hc_core` 事件总线 + 单任务主循环 | 定时器/按键/IMU/HTTP 回调统一投递 |
| `sys.setled/setbrightness`、虚拟时钟 | `hc_hal/` RGB LED、背光、RTC/PSRAM heap | 设备能力经 HAL 暴露 |
| CLI `list/validate/run` | `hc_http` 管理页 + `tools/` 校验打包 | 见 [ROADMAP.md](ROADMAP.md) P1 |

三库横向审计与范式选型依据见 [REFERENCE-AUDIT.md](REFERENCE-AUDIT.md)。

---

## 7. iOS 式分层架构：S0/S1 落地与 S2–S5 路线

目标：把「ESP32 上的 iOS」落成可长期迭代的 L0–L5 分层体系；对外 Open API 是 ClocTeck 公开契约的超集（`api_level = clocteck-superset-1`），所有既有模块签名与 HTTP 路由向后兼容。iOS 概念映射：**Device Profile** → `hc_board` / `hc_display` traits，**Point × scale** → `hc_display_flush_mapped()` 与 `map_point`/`unmap_point`，**Auto Layout** → `hc_layout`（Amoeba/Cassowary，源码见 `components/hc_layout/src/vendor/`），**Compatibility Mode** → `CONFIG_HC_DISPLAY_SCALE_DEMO`（320×240 官方 App 在 240×240 面板上 0.75× 居中 letterbox，上下各 30px 黑边）。

### 7.1 允许依赖方向与静态门禁（S0）

目标分层与方向以第 2 节为准；`tools/check_layers.py`（纯 stdlib，可被 CI 调用）扫描顶层与各组件 `CMakeLists.txt` 的 `REQUIRES`、自研 `.c/.h` 的 `#include "hc_*.h"` 与能力符号、顶层全局 `-I` 及 `HC_QEMU` 宏泄漏：

- HARD 规则（不可豁免）：禁止 `hc_board`/`hc_display`/`hc_hal` 反向依赖 L3+；禁止 `hc_display → hc_hal`；禁止非 main 组件 include `main/` 头；禁止顶层全局 `-I`；禁止 `HC_QEMU` 进入核心/HTTP/Lua/UI 层。
- SOFT 规则（须登记 KNOWN 并给清理计划）：显式 `REQUIRES` 完整性与向下方向、L3+ 对 `hc_hal` 上帝组件的过渡依赖。

当前豁免项为 `KNOWN-01`（`hc_hal` 上帝组件，18 处 → S3）、`KNOWN-02`（`hc_layout` 的 Lua 库依赖与版本真源依赖，2 处 → S5 + CMake 补 `hc_core`）、`KNOWN-03`（`main` 使用 `hc_board` 能力位但未显式 `PRIV_REQUIRES`，2 处 → S2/S3）。命令：`python3 tools/check_layers.py`（`--show-known` 查看明细，`--strict` 在豁免清零后收紧 CI）。

### 7.2 S1 已落地（边界与真源收口，非架构终态）

- 删除顶层把 `main/`、`hc_board/include`、`hc_display/include` 与 QEMU 接口目录注入全部编译单元的全局 `-I`；LVGL 配置改由 `LV_CONF_PATH` 显式指向 `main/lv_conf.h`，组件头文件仅经显式 `REQUIRES` 可见。
- `hc_lua/CMakeLists.txt` 补 `hc_board`、`hc_display` 显式 `REQUIRES`（`hc_lv_bindings.c` 使用 `hc_display_traits()` 与板级能力）。
- `hc_core.h:29` 的 `HC_QEMU` 预算分支改为 `CONFIG_HC_LUA_BUDGET_MS`（`components/hc_core/Kconfig`：真机 2000 / `HC_BOARD_QEMU` 3000；`-DHC_QEMU=1` 由顶层 CMake 追加单键 defaults 保持 3000）；`hc_http.c` `/api/imu` 与 `hc_launcher.c` 配网屏改用 `hc_board` 能力判定。
- 版本真源收敛到 `hc_core.h` 的 `HC_VERSION "1.0.0"` 与 `HC_API_LEVEL "clocteck-superset-1"`，`hc_http.c`、`hc_lua_bindings.c`、`hc_layout.c` 不再各自硬编码。

### 7.3 S2–S5 后续路线（尚未实施）

1. **S2 板级描述符真源**：把 `hc_board.h` 的编译期 profile 宏收敛为运行时 `hc_board_desc_t` + 能力位（含 Wi-Fi/IMU/显示能力），由 Kconfig 生成的描述符单一真源驱动，`hc_hal.h` 兼容别名逐步退场，消除「profile 空转」与板级宏散落。
2. **S3 拆分 `hc_hal` BSP 群**：将上帝组件按职责拆为 L1 的 `hc_bsp_display` / `hc_bsp_input` / `hc_bsp_wifi` / `hc_bsp_storage` / `hc_bsp_led`，L3+ 不再整体依赖 `hc_hal`，清零 `KNOWN-01`；硬件事件全部经 `hc_core_event_post()` 上行。
3. **S4 策略层上移**：明确 L3 `hc_core`（事件/定时器/路径）与 `hc_layout`（约束求解）、L2 `hc_display`（traits/映射）边界，把残留在 HAL/入口中的显示与输入策略上移到对应层，收敛层级倒置，落实单向依赖。
4. **S5 统一 Lua 注册中心**：抽出 `hc_lua_api` 作为 L4 统一注册入口，收敛 `hc_lua_bindings.c`、`hc_lv_bindings.c`、`hc_layout.c` 的模块/全局注册与版本上报，消除 `hc_layout → espressif__lua` 向上依赖（`KNOWN-02`），保持 ClocTeck 公开 API 不变。

> 本轮仅完成 S0 + S1 的静态边界、配置与真源收口；`hc_hal` 上帝组件、板级 profile 空转与 Lua 注册分散仍然存在，不能视为分层重构完成。
