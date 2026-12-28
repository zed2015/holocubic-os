# 系统架构

本文说明 HoloCubic ClocTeck-Compat Runtime 的六层系统架构、`sim/` 代码架构、单线程交互架构、四类开放接口契约，以及模拟器到 ESP32-S3 固件的映射。全文以 [`CONTRACT.md`](../CONTRACT.md) 为最高权威基线，并以 [AmoledOS `docs/ARCHITECTURE.md`](../../ref/ESP32S3_AmoledOS/docs/ARCHITECTURE.md) 的分层与动态加载范式为蓝本。

## 1. 与 CONTRACT.md 的对应关系

| CONTRACT.md 章节 | 约定内容 | 本文 / 实现落点 |
| --- | --- | --- |
| §1 运行模型 | 单线程事件循环、每 App 独立 Lua 状态机、1 前台 + ≤5 后台 service、PCall 与预算保护、320×240 | 第 3 节；`sim/runtime.py`、`sim/constants.py` |
| §2 App 包契约 | `/sd/apps/<id>/` + `app.info` + 入口，生命周期与 `APP.stop` | 第 4.1 节；`sim/appinfo.py`；[APP-PACKAGE.md](APP-PACKAGE.md) |
| §3 Lua API 契约 | 18 个全局模块、5 个全局函数、`lv_*` + `LV_*` | 第 4.2–4.3 节；`sim/lua_api.py`；[LUA-API.md](LUA-API.md)、[LVGL-API.md](LVGL-API.md) |
| §4 固件分层 | `hc_hal`、`hc_core`、`hc_lua`、`hc_appmgr`、`hc_http`、`hc_dynapp` | 第 2 节与第 5 节 |
| §5 提交与文档 | 分阶段提交、文档全面、代码自建 | [ROADMAP.md](ROADMAP.md)、[COMPLIANCE.md](COMPLIANCE.md) |

---

## 2. 系统架构（六层）

仿照 AmoledOS「`aos_ui` 与 `aos_apps` 只依赖 LVGL 与 `aos_hal.h`，从不 include ESP-IDF 头文件」的单一契约原则，本工程以 **`hc_hal` 作为板级能力的唯一出口**，自上而下单向依赖：

```text
┌──────────────────────────────────────────────────────────────────┐
│ L6 应用与接入层   ClocTeck Lua Apps (/sd/apps) · hc_http 管理页  │
│                   · hc_dynapp (P2 .so 加载器)                    │
├──────────────────────────────────────────────────────────────────┤
│ L5 应用管理层     hc_appmgr：app.info 解析 / 扫描 / 调度 / 热重载 │
├──────────────────────────────────────────────────────────────────┤
│ L4 Lua 运行时层   hc_lua：Lua 5.5 + 全量 API 绑定 + 保护模式      │
├──────────────────────────────────────────────────────────────────┤
│ L3 核心服务层     hc_core：事件总线 / 定时器池 / 设置 / 路径工具  │
├──────────────────────────────────────────────────────────────────┤
│ L2 板级能力层     hc_hal：LCD / SD / IMU / I2S / 按键 / RGB LED  │
│                   / Wi-Fi  ——  对应 AmoledOS aos_hal             │
├──────────────────────────────────────────────────────────────────┤
│ L1 硬件 / 虚拟设备层 ESP32-S3(ST7789 320×240, PSRAM, FAT32, ...  │
│                   ↔ 桌面 Pillow 帧缓冲 / FileSandbox / 虚拟时钟   │
└──────────────────────────────────────────────────────────────────┘
```

| 层 | 固件组件（`CONTRACT.md` §4） | 职责 | 对应 AmoledOS | 模拟器 P0 等价物 |
| --- | --- | --- | --- | --- |
| L1 | 板级外设 | 显示、SD、IMU、音频、按键、Wi-Fi | `main/` + `aos_board/` | `sim/render.py`、`sim/lua_api.py:FileSandbox`、`SimRuntime._now_ms` |
| L2 | `hc_hal/` | 板级能力接口（唯一平台契约） | `aos_hal/`（`aos_hal.h` + `aos_hal_esp32.c`） | `SimRuntime.set_led`、`build_environment` 中的设备状态 |
| L3 | `hc_core/` | 事件总线、定时器池、统一设置、FATFS 路径工具 | `aos_ui`/core | `Event`/`event_queue`、`LuaTimer`、`constants.py` |
| L4 | `hc_lua/` | Lua 5.5 + ClocTeck API 绑定 + 保护模式 / 指令钩子 | `apps/lua/`（`lua_app.c`、`lx_api.c`） | `sim/lua_api.py` + `sim/runtime.py:_BOOTSTRAP` |
| L5 | `hc_appmgr/` | `app.info` 解析、`/sd/apps` 扫描、前台/后台调度、热重载 | `aos_apps/`、`aos_dynapp/` | `sim/appinfo.py` + `SimRuntime.launch/stop_app/rescan` |
| L6 | `hc_http/`、`hc_dynapp/` | 管理 HTTP Server、`.so` 动态加载与 Host ABI | `aos_web/`、`aos_dynapp/`+`elf_loader/` | 命令行 `sim/main.py`；P2 规划 |

**依赖方向**：L6 → L5 → L4 → L3 → L2 → L1；下层绝不反向引用上层。Lua 沙箱屏蔽 `os`、`io`、`package`（`sim/runtime.py:251–253`），与 AmoledOS「`io`/`os`/`package`/`debug` 源码不编入二进制」策略一致。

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
| **④ 固件分层契约** | `hc_hal` / `hc_core` / `hc_lua` / `hc_appmgr` / `hc_http` / `hc_dynapp` 六组件边界与依赖方向 | `CONTRACT.md` §4 | 本文第 2、5 节 |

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

## 7. iOS 式分层架构（2026-12-28 落地）

目标：把「ESP32 上的 iOS」落成可长期迭代的分层体系；对外 Open API 是 ClocTeck 公开契约的超集（`api_level = clocteck-superset-1`），所有既有模块签名与 HTTP 路由向后兼容。

```text
┌──────────────────────────────────────────────────────────────┐
│ Lua App（ClocTeck 原版 / HoloCubic 自适应 App）                │
│   hc.traits() / layout.solve() / lv_* / http / wifi ...       │
├───────────────────────────┬──────────────────────────────────┤
│ hc_layout (L3.5)          │ hc_http /api/traits, /api/info   │
│ Amoeba Cassowary 求解器    │                                  │
├───────────────────────────┴──────────────────────────────────┤
│ hc_display (L2.5)  traits / safeArea / 正逆映射 / letterbox   │
├──────────────────────────────────────────────────────────────┤
│ hc_board (L1.5)    编译期板级 profile（尺寸/引脚/驱动/棱镜）    │
├──────────────────────────────────────────────────────────────┤
│ hc_hal / ESP-IDF   面板 flush、输入、Wi-Fi、FATFS、PSRAM       │
└──────────────────────────────────────────────────────────────┘
```

- **依赖方向单向**：`hc_display → hc_board`、`hc_layout → hc_display/hc_board`、`hc_hal → hc_display/hc_board`；不存在反向依赖或板级宏泄漏到 App。
- **逻辑/物理解耦（对应 Point × scale）**：App 用 `hc.traits().logic_w/logic_h` 与 `safe_area` 布局；`hc_display_flush_mapped()` 在 flush 通路做定点最近邻缩放，仅需一行物理宽行缓冲，无需二级 framebuffer；`map_point`/`unmap_point` 为同一套正逆变换，供未来触控输入反变换复用。
- **约束求解（对应 Auto Layout）**：`hc_layout` 内置 MIT 许可的 Amoeba（Cassowary 算法单文件实现，源码见 `components/hc_layout/src/vendor/`），提供底层 `layout.new/constraint` 与高层声明式 `layout.solve({views=...})`，支持 `safe.left/right ± n`、`view.anchor ± n`、`50%`、强度 `weak/medium/strong/required`。
- **兼容性兜底（对应 Compatibility Mode）**：`CONFIG_HC_DISPLAY_SCALE_DEMO` 让未修改的 320×240 官方 App 在 240×240 面板上以 0.75× 居中 letterbox 运行（上下各 30px 黑边）；自家 App 可按 traits 原生自适应。
- **板级单一真源**：`hc_board/Kconfig` 选择板型、逻辑画布宽高与 fit 策略；`hc_hal.h` 保留同名 `HC_SCREEN_W/HC_LCD_*` 兼容别名，既有代码无需改动。`hc_board.h` 显式包含 `sdkconfig.h`，确保 Kconfig 选项在编译期可见。
