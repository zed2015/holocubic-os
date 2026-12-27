# 阶段路线与验收标准

> **2026-12-27 状态校正**：本文件为早期阶段规划，以下「P1/P2 规划中」已过时。真机已编译烧录调通，Python 模拟器已弃用；**当前最新实现状态以 [`STATUS.md`](STATUS.md) 为单一真源**，生态架构以 [`ECOSYSTEM-VISION.md`](ECOSYSTEM-VISION.md) 为准。下文仅作历史里程碑留档。

本路线图以 [`CONTRACT.md`](../CONTRACT.md) 的交付约定为框架，分 **P0（已完成）→ P1 → P2 → 远期** 四阶段推进。每阶段给出目标、任务清单、验收标准与里程碑，不虚构已实现能力。

## 总览

| 阶段 | 主题 | 状态 | 核心交付 |
| --- | --- | --- | --- |
| **P0** | 模拟器闭环 | ✅ 已完成 | `CONTRACT.md` v1、`sim/` 7 模块 + 2 示例 App、11 个 e2e 用例 + 9 项 selftest、9 篇文档 |
| **P0+** | 虚拟目标板与闭环迭代 | ✅ 已完成 | `sim/admin_http.py`（11 路由同构 `hc_http.c`）、`tools/contract_check.py`、`tools/loop.py`（HTTP 部署→运行→断言闭环）、`docs/VIRTUAL-TARGET.md` |
| **P0++** | 官方 App 兼容与固件 LVGL 绑定 | ✅ 已完成（固件未编译） | `tools/compat_scan.py`、19/20 官方 App 兼容（C1–C9 修复）、`firmware/.../hc_lv_bindings.c` 真实 LVGL 8.3 绑定、`lv_conf.h` 扩展、上传递归建目录、`docs/COMPATIBILITY.md`、`docs/BRINGUP.md` |
| **P1** | 固件上板与 API 实装 | 规划中（需真机与 IDF 环境） | 首次编译/烧录、网络/音频 API 真实实现、`lv_anim`/事件回调、Web 部署页、能力门禁接入 CI |
| **P2** | 动态加载与原生加速 | 规划中 | `.so` 动态加载器与 Host ABI、`viper`/`np` 原生加速 |
| **远期** | WASM 容器 | 愿景 | 跨桌面/固件同源的 WASM App 沙箱 |

---

## P0：模拟器闭环（已完成）

### 目标
在不依赖硬件的前提下，用桌面模拟器验证 ClocTeck App 契约的解析、调度、渲染、错误隔离与退出全生命周期。

### 已完成清单
- `CONTRACT.md`（§1–§5 契约基线 v1）
- `sim/`：`constants.py`、`appinfo.py`、`render.py`、`lua_api.py`、`runtime.py`、`main.py`
- 示例 App：`sim/sd/apps/hello`、`sim/sd/apps/clock`
- 端到端验证：`sim/tests/test_e2e.py`（11 用例）、`sim/main.py selftest`（9 项）
- 文档体系：`README.md` + `docs/` 8 篇（含 [REFERENCE-AUDIT.md](REFERENCE-AUDIT.md)）

### 验收标准（已达成）
| 门禁 | 命令 | 结果 |
| --- | --- | --- |
| 包扫描与校验 | `python sim/main.py list` / `validate hello` / `validate clock` | 2 个 App；均 `PASS` |
| 渲染闭环 | `python sim/main.py run --app hello` | `non_bg_pixels=56436`，导出 3 张 PNG |
| 端到端自检 | `python sim/main.py selftest` | `9/9 passed` |
| 单元测试 | `python -m unittest discover -s sim/tests -v` | `Ran 11 tests ... OK`（P0 时点；现为 20 个） |
| 契约一致性门禁 | `python tools/contract_check.py` | `5/5 in sync`（路由/常量/模块/app.info 必填/LVGL 绑定面） |
| HTTP 部署闭环 | `python tools/loop.py demo` / `cycle ...` | `loop_demo`/`hello`/`clock` 均 `PASS` |

**里程碑 M0**：桌面闭环达成，文档体系交付。
**里程碑 M0+**：虚拟目标板 HTTP 部署面与契约门禁就绪，闭环迭代可一键运行。

---

## P0++：官方 App 兼容与固件 LVGL 绑定（已完成，固件未编译）

### 目标
用真实 ClocTeck 官方 App 作为"最难测试集"打磨模拟器兼容性，并把同一套 `lv_*` 绑定面在固件侧用真实 LVGL 8.3 落地，做到硬件到货即可编译上板。

### 已完成清单
- `sim/lua_api.py`：`lupa` 元组展开、`_expose/_wrap_api` 真 Lua table 边界、63 项 `STYLE_PROPS`、补齐 `LV_*` 常量，真实实现 `lv_canvas_*` / `lv_img_*` / `lv_table_*` / `lv_font_load`、`app.set_webui` 降级、`viper.compile_c` 显式抛错。
- `sim/render.py`：新增 `image` 命令（PNG 缓存 + canvas RGBA alpha 合成），`_load_image()`。
- `sim/lua_api.py::LVScene`：`table` 单元格渲染 `_emit_table()`、canvas 缓冲生命周期随对象删除清理。
- `tools/compat_scan.py`：官方 App 批量扫描（表格 / JSON / 末帧 PNG）。
- `sim/tests/test_official_apps.py`：9 个官方 App 冒烟 / API 对齐 / Lua 边界用例。
- `firmware/components/hc_lua/src/hc_lv_bindings.c`：真实 LVGL 8.3 绑定（句柄表、66 核心函数、63 生成式 style setter、118 常量、245 no-op 兜底）。
- `firmware/main/lv_conf.h`：大字库、PNG/LodePNG、`LV_FS_STDIO` `'S:' → /sd`。
- `firmware/components/hc_http/src/hc_http.c`：`ensure_parent_dirs()` 上传前递归建目录。
- `tools/contract_check.py`：第 5 项 LVGL binding surface 门禁（官方 110 个 `lv_*` 双侧 0 缺失）。
- 文档：[COMPATIBILITY.md](COMPATIBILITY.md)（20 App 矩阵 + C1–C9 修复记录）、[BRINGUP.md](BRINGUP.md)（上板指南）、`docs/compat-report.json`。

### 验收结果（已达成）
| 门禁 | 命令 | 结果 |
| --- | --- | --- |
| 官方 App 兼容 | `python tools/compat_scan.py --frames 3` | 19/20 启动干净；18/18 个 UI App 渲出非默认像素；`BTC` 为上游文件损坏 |
| 单元测试 | `python -m unittest discover -s sim/tests` | `Ran 20 tests ... OK` |
| 自检 | `python sim/main.py selftest` | `9/9 passed` |
| 契约门禁 | `python tools/contract_check.py` | `5/5 in sync`（`official=110 fw_missing=none sim_missing=none`） |
| 闭环回归 | `python tools/loop.py demo` | `PASS` |

**里程碑 M0++**：模拟器对官方 App 的兼容面与固件绑定面一致且可自动回归（当前状态）。**尚未完成**：固件在 ESP-IDF 工具链下的首次编译与真机烧录验证。

---

## P1：固件 `hc_*` 组件落地、网络/音频 API 实装、Web 部署页

### 目标
将 P0 模拟器概念 1:1 落到 ESP32-S3（320×240 ST7789 + PSRAM + FAT32），把 `STUB` 模块转为真实实现，并提供浏览器侧 App 部署能力。

### 任务清单
1. **固件六组件**（`CONTRACT.md` §4，对齐 AmoledOS 组件划分）：
   - `hc_hal/`：LCD（ST7789）、SD/FATFS、IMU（QMI8658）、I2S、按键、RGB LED、Wi-Fi，对板级寄存器与 ESP-IDF 的唯一封装层。
   - `hc_core/`：事件总线、定时器池、统一设置、FATFS 路径工具，跨层通信只走事件总线（借鉴 SZPI-OS `svc_event_bus`）。
   - `hc_lua/`：Lua 5.5 运行时 + 全量 ClocTeck API 绑定 + `lua_pcall` + `LUA_MASKCOUNT` 指令钩子 + `LUAI_MAXCCALLS=40` + `MALLOC_CAP_SPIRAM` heap（照搬 AmoledOS `apps/lua/main/lua_app.c` 已验证防护）。
   - `hc_appmgr/`：`app.info` 解析、`/sd/apps` 扫描、1 前台 + ≤5 service 调度、热重载与 `APP.stop(reason)`。
   - `hc_http/`：内置管理 HTTP Server。
   - `hc_dynapp/`：P2 预留目录与 Host ABI 骨架，P1 仅定义接口不启用。
2. **Lua API 实装**：`wifi`/`net`/`httpd`/`http`/`websocket`/`mqtt`/`i2s`（Lua 5.5 + LVGL 8.3），`time` 的 RTC/NTP 系列，`sjson` 流式 `encoder`/`decoder`，`app` 的 service/WebUI 扩展；`np`/`viper`/`nes` 留在 P2。
3. **LVGL 8.3 绑定补全**（P0++ 已落地 `hc_lv_bindings.c` 的 `obj/label/line/img/canvas/table/font_load` + 63 style setter + 118 常量）：补齐 `btn`/`checkbox`/`dropdown`/`textarea`/`list`/`bar`/`slider`/`switch`/`tabview`/`chart` 的 Lua 绑定、共享 `lv_style_t` 与 selector、事件回调与 `lv_anim_*`；`LV_*` 常量改为由 LVGL 头文件批量导出；完成首次编译与真机显示验证（见 [BRINGUP.md](BRINGUP.md)）。
4. **Web 部署页**（`hc_http`）：提供 `/status`、`/apps`、`/rescan`、`/launch`、`/stop`、App 上传/commit/删除与本地 Web UI（借鉴 VibeBoard HTTP 8080 + `device-web-ui`）；引入 capability 声明与 `manifest.json` sha256 完整性校验（借鉴 VibeBoard `app-validator`/`app-packager`）。
5. **工程质量门禁**（`tools/`）：借鉴 SZPI-OS 12 个 `check_*.py` 与 AmoledOS `audit_layout.sh`，建立分层 include 检查、TAG 一致性、API 白名单、中文字体 cmap 覆盖、多语言布局审计；构建 CI。

### 验收标准
- ESP32-S3 实机启动，`hello` 与 `clock` 在 320×240 屏渲染正确，HOME 短按退出并回到启动器。
- 18 个 Lua 模块在固件侧真实可用（除明确推迟到 P2 的 `np`/`viper`/`nes`），`selftest` 的等价套件在板端通过（含错误隔离、死循环预算保护、service 上限）。
- HTTP 管理页可完成上传 → 校验 → commit → 启动 → 停止 → 删除闭环，坏包不破坏已装 App。
- 静态自检与编译 CI 全绿；`CONTRACT.md` 无需破坏性修订即可支撑固件与模拟器共存。

**里程碑 M1**：固件真机可跑通 P0 示例与网络/音频 API；**M2**：Web 部署页与质量门禁就绪。

---

## P2：`.so` 动态加载与 Host ABI、`viper`/`np` 原生加速

### 目标
突破单一 Lua 解释执行形态，引入原生动态模块与热点计算加速，对齐 AmoledOS 的动态加载强度。

### 任务清单
1. **`.so` 动态加载器**（`hc_dynapp/`）：基于 Espressif `elf_loader` 思路，建立版本化 Host ABI 与符号表生成器（由固件导出 LVGL / `hc_hal` / `hc_core` 符号），`.so` 不链接实现库、加载时解析；入口采用两个 `STT_FUNC` 函数而非导出结构体；`.text` 置于 PSRAM 经 `esp_mmu_map()` 映射到指令总线，按需加载/卸载。
2. **热重载与启动器集成**：`/sd/apps` 同时容纳 Lua 与 `.so` App，统一 `app.info` 菜单；脚本文件变更时热重载（参考 AmoledOS `/lua` 门户）。
3. **`viper` 原生加速**：对接 `esp32-viper`，实现 `viper.compile_c()` 与 `viper.buf()` 0-based 读写接口，热点循环相对纯 Lua 显著提速。
4. **`np` / `nes` 模块**：对接 ESP32-DSP 实现 `np` 数组/FFT 子集；按需引入 NES 原生模块（注意 GPL 边界，见 [COMPLIANCE.md](COMPLIANCE.md)）。

### 验收标准
- 第三方 `.so` App 与 Lua App 在同一启动器共存，ABI 版本不匹配被拒绝且不影响系统。
- 符号表与 PSRAM/MMU 映射有可复现的构建与内存占用报告（借鉴 AmoledOS `docs/RAM-AUDIT.md`）。
- `viper` 基准函数相对纯 Lua 循环提速达到可量化目标；`np` 常用算子通过数值一致性测试。

**里程碑 M3**：Lua + `.so` 双轨动态加载与原生加速可用。

---

## 远期：WASM 容器

### 目标
在桌面模拟器与 ESP32-S3 固件之上提供统一的 WASM 应用容器，以更强的内存/CPU 隔离承载第三方或非 Lua 应用。

### 任务清单
- 选定轻量 WASM 解释器（WASI 子集），定义与 `hc_hal`/LVGL 的宿主导入接口。
- 实现按 App 的线性内存上限、执行 fuel/指令预算与文件/网络能力声明（借鉴 SZPI-OS `@perm` 与 VibeBoard capability）。
- 桌面与固件共用同一 WASM 运行时与宿主 ABI，支持同一 `.wasm` 包双端回归。

### 验收标准
- 同一 `.wasm` App 在桌面模拟器与 ESP32-S3 输出一致帧（像素级或明确容差内）。
- 越界内存、死循环、未声明能力访问均被容器拦截且不影响宿主运行时；资源限额可强制生效。

**里程碑 M4**：WASM 容器 PoC 与双端一致性验证通过。

---

## 风险与依赖

| 风险 | 缓解 |
| --- | --- |
| 固件与模拟器 API 漂移 | 以 `CONTRACT.md` 为唯一基线，P1 用等价 `selftest` 双端回归 |
| LVGL 8.3 绑定工作量 | 按 App 真实调用频次分批补齐，先控件后动画/Canvas |
| GPL 传染 | 坚持「契约对齐、代码自建」，不复制 GPL 源码，模块级许可单独评估（[COMPLIANCE.md](COMPLIANCE.md)） |
| ESP32-S3 内部 RAM 紧张 | Lua heap 走 `MALLOC_CAP_SPIRAM`，`.text` 走 PSRAM+MMU，静态自检限制大块 static 缓冲 |
