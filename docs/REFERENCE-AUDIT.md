# 参考库横向审计：代码、架构分层与代码质量

本报告基于对本地 `../ref/` 下三个参考库的**实际源码查阅**，从分层结构、组件边界、依赖方向、代码规模、编码规范与静态检查、动态加载机制、错误防护、可维护性与活跃度、许可等维度给出可核查的结论，并说明本工程为何以 AmoledOS 为范式蓝本。

> 统计口径：文件数与行数按各库全树（排除 `.git`）逐文件换行符计数；「核心源码」行数为剔除自动生成字体/图标资源、vendored 第三方解释器与模拟器镜像后的 `.c/.h/.lua/.py/.mjs` 估算，用于横向公平性参考。三库实际文件数为 **28608 / 766 / 226**，与直觉规模一致。

---

## 1. 三库总览

| 维度 | ESP32S3_AmoledOS | vibeboard-runtime-gpl | szpi-esp32s3（SZPI-OS） |
| --- | --- | --- | --- |
| 许可 | **MIT**（含 Apache-2.0、GPL-2.0 子组件） | **GPL-3.0-only** | **MIT** |
| 版权 / 作者 | Charlie Gallo, 2026 | VibeBoard（吸收 ClocTeck 上游） | Nie Mingzhao, 2026 |
| 目标硬件 | Waveshare ESP32-S3-Touch-AMOLED-1.8（368×448 AMOLED） | LCKFB/Lichuang ESP32-S3（320×240 ST7789 + PSRAM + SD） | 立创·实战派 ESP32-S3（320×240 ST7789 + FT6336 + QMI8658） |
| Lua / LVGL | Lua 5.4.8 / LVGL（含多版本组件） | Lua 5.5 / LVGL 8.3 | Lua 5.5（`espressif/lua ~5.5.0`）/ LVGL 9 |
| 总文件 / 总行数 | 28608 / 1,884,668 | 766 / 219,154 | 226 / 458,205 |
| 主要源码规模 | `.c` 1020 文件 682,231 行；`.h` 592 / 94,815；`.py` 198 / 81,443 | `.c` 38 / 69,422；`.h` 86 / 6,127；`.lua` 66 / 45,229；`.mjs` 51 / 18,567 | `.c` 83 / 247,387；`.h` 74 / 4,954；`.py` 23 / 3,209 |
| 剔除生成资产后核心源码 | ≈1,223 文件 / ≈606,844 行 | ≈245 文件 / ≈93,197 行 | ≈182 文件 / ≈43,052 行 |
| 文档 | `docs/*.md` 31 篇；`README.md` 134,882 B；`CHANGELOG.md` 145,738 B | `docs/*.md` 55 篇；`README.md` 11,422 B | `docs/*.md` 11 篇；`README.md` 11,751 B；`AGENTS.md` 93,900 B |
| 应用数量 | 78 个动态 app 目录 + 46 个 faces 目录 | 41 个 curated app 目录 + 64 个 `app.info` | 22 个内置原生 App + TF 卡脚本 |
| 自动化门禁 | `tools/` 58 项（多套 `*_harness.c`、`audit_layout.sh`、生成器） | `tools/` 17 个 Node 工具目录、18 个 `test.mjs`、`npm test` 串联 20 项 | `tools/check_*.py` **12 个** + `run_checks.py` + 工具单测 + CI |
| 动态加载形态 | **`.so` + Lua + Python 三轨** | `app.info` + Lua + native ABI | 单 Lua 脚本（`@perm` 裁剪） |

---

## 2. ESP32S3_AmoledOS 深度审计

### 2.1 分层结构、组件边界与依赖方向

`docs/ARCHITECTURE.md` 开篇给出全工程的最高约束：

> **`aos_ui` 和 `aos_apps` include only LVGL and `aos_hal.h` — never an ESP-IDF header.**

`components/` 共 11 个组件，职责边界清晰：`aos_hal`（唯一平台契约：`aos_hal.h` + `aos_hal_esp32.c` + 共享的 `aos_http.c`/`aos_notif.c`）、`aos_board`（AXP2101/PCF85063A/QMI8658）、`aos_ui`（启动器、表盘、导航、主题、i18n、通知层）、`aos_apps`（20 个内置 App）、`aos_dynapp`（`.so` 加载与符号表）、`aos_ble`（NimBLE/ANCS/AMS）、`aos_web`（内嵌 Web Portal）、`aos_fonts`、`elf_loader`（Espressif，Apache-2.0 vendored）、`picotts`（SVOX Pico，Apache-2.0）。

依赖方向为 `main/`（板级启动）与 `sim/`（SDL2 桌面启动）→ `aos_hal` → `aos_ui`/`aos_apps` → LVGL，`aos_dynapp`/`elf_loader` 处于横向加载层。`sim/CMakeLists.txt` 直接以 `file(GLOB ...)` 复用 `components/aos_ui/*.c`、`components/aos_apps/*.c`、`components/aos_fonts/*.c` 与 `apps/*/main/*.c`、`faces/*/main/*.c`，编译期加 `AOS_SIM_BUILTIN`/`AOS_SIM`，链接 SDL2 + mbedtls + libavcodec。README 明确「The simulator is not a toy」：真 UI、真 App、真通知策略、真 HTTP 客户端都在桌面跑。这是本工程 `sim/` 与 `hc_hal` 映射设计的直接来源。

### 2.2 代码规模、编码规范与静态检查

- 体量最大：`README.md` 134,882 B、`CHANGELOG.md` 145,738 B、`docs/*.md` 31 篇，且 `docs/` 下有 `i18n/`、`img/` 资源；`README.md:1298–1359` 用表格列出 27 篇文档索引，`:1359–1398` 专门设「A note on what is written down」章节，列出 8 个**实测推翻直觉**的案例（如触摸死区来自自身校准、LVGL 拉伸画布 129 ms/帧、SPIFFS `stat()` 逐页扫描致启动 0.6 s→索引读 34 ms、20 行列表重建 111–124 ms vs 填充 18–31 ms）。注释文化以解释「为什么」和实测数据为主。
- `tools/` 58 项：`*_harness.c`（`qr_harness.c`、`nt_harness.c`、`ancs_harness.c`、`tx_harness.c`、`http_harness.c` 等）、`tools/audit_layout.sh`（遍历所有 App × 所有已装语言，报告文本溢出与超出触控上限）、`tools/gen_symbols.py`、`tools/pack_lang.py`。`sim/CMakeLists.txt:171` 对自有代码启用 `-Wall -Wextra -Wno-unused-parameter`，同时把 Lua、MicroPython、Doom、NES、Game Boy 第三方内核拆成独立静态库并以 `-w` 隔离告警，避免污染自有代码检查。
- `docs/ARCHITECTURE.md` 末尾给出测试台清单表，覆盖协议字节级、布局多语言、游戏脏矩形双缓冲比对。

### 2.3 动态加载机制（三轨）

1. **`.so` 动态 App**：`aos_dynapp/` + `elf_loader/`。`docs/ARCHITECTURE.md`「Dynamic apps」记载：启动时扫描 `/sdcard/apps`，`dlopen()` 并校验 ABI 版本；`.so` 不链接任何库，对 LVGL/HAL/libc 的调用留空，由 `tools/gen_symbols.py` 生成的 **2447 个符号**表在加载时填充。入口是**两个函数而非结构体**（Espressif 加载器按 `STT_FUNC` 过滤索引，`dlsym` 找不到数据对象）。App 按需加载：开机仅读描述符即关闭；代码中 `elf_loader/src/soc/esp_elf_esp32s3.c` 通过 `esp_mmu_map()` 把 `.text` 置于 PSRAM 并映射到指令总线，摆脱早期 48 KB 内部 RAM 连续池约束。
2. **Lua 轨**：Lua 5.4.8 编进 `lua.so`（144 KB），`apps/lua/main/lua_app.c` 头部注释定义 `init()`/`tick(dt)`/`draw()`/`touch(x,y,ev)`/`gesture(...)` 五个可选回调，脚本放 `/sdcard/lua/*.lua`，可用 `-- @name Cubo` 自声明启动器条目（最多 `LUA_MAX_APPS=192`、`LUA_MAX_SCRIPTS=256`、`LUA_MAX_SOURCE=48*1024`），同名 `.aic` 提供图标；门户 `/lua` 页编辑并热重载。`docs/LUA.md:36` 显示 `aos` 表为唯一可达 API。
3. **Python 轨**：v0.22.0 引入 MicroPython 1.29，脚本放 `/sdcard/python/apps`，`/python` 页面编辑运行，通过 `aos` 模块绘制（`README.md:857–868`、`sim/CMakeLists.txt` 中 `aos_upy` 静态库）。

### 2.4 错误处理与防护（证据最扎实）

`apps/lua/main/lua_app.c` 头部注释与实现给出三层承诺「a broken script is a message with a line number on a black screen, never a reboot」：

| 防护 | 具体位置与数值 |
| --- | --- |
| 保护调用 | `apps/lua/main/lua_app.c:362–372` `call_lua()` 使用 `lua_pcall(ctx->L, nargs, 0, 0)`，失败则 `show_error()` 带行号显示并继续运行 |
| 指令钩子 | `lua_app.c:85–87` `LUA_FRAME_MS=20`、`LUA_BUDGET_MS=400`、`LUA_HOOK_COUNT=2000`；`budget_hook()`（`:296–307`）在 `LUA_MASKCOUNT` 下检测 `lv_tick_elaps(ctx->call_start) > LUA_BUDGET_MS` 后 `luaL_error()`；`lua_sethook()` 于 `:756` 安装 |
| C 递归边界 | `apps/lua/CMakeLists.txt:42` `idf_build_set_property(COMPILE_DEFINITIONS "LUAI_MAXCCALLS=40" APPEND)`；`docs/LUA.md:149` 说明 LVGL 任务栈 16 KB，实测 66 层括号存活、68 层崩板，设 40 后千层括号只报普通 Lua 错误 |
| PSRAM heap | `lua_app.c:291` `heap_caps_realloc(ptr, nsize, MALLOC_CAP_SPIRAM)`；`docs/LUA.md:170` 实测 77 KB Lua 状态仅占 52 字节内部 RAM（默认分配器会占 50 KB） |
| 沙箱与参数 | `lua_app.c:20–21` 明确 `io`/`os`/`package` 源码未编入；`docs/LUA.md:153` 所有数值经 `luaL_checkinteger` 并在进入绘图引擎前钳制坐标 |
| 性能实测 | `docs/LUA.md`: 200,000 次循环 105 ms（≈1.9M/s），`cubo.lua` 单立方体帧 40 ms（脚本 3 + 升采样 8 + 推屏 25），通过脏行仅推屏 76/224 行时 40 ms→21 ms |

### 2.5 可维护性与许可

`README.md:1398–1428`「Status」逐项记录实机验证（WiFi/BLE 对真 iPhone、音频出入、SD、Portal、TLS、OTA、USB 设备模式、双表联动、离线地图），并诚实列出已知缺口（低电量曲线、整夜深睡未测）。许可为 MIT（`LICENSE`）；`README.md:1429–1440` 明确 `elf_loader/` 与 `picotts/` 为 Apache-2.0、`apps/doom/` 为 GPL-2.0，LVGL/ESP-IDF 由组件管理器各自许可。活跃度最高（`CHANGELOG.md` 145 KB，v0.25.0+，多轮版本实测记录）。

---

## 3. vibeboard-runtime-gpl 深度审计

### 3.1 分层结构、组件边界与依赖方向

`docs/architecture.md` 全文仅 16 行，定义**两层模型**：烧录到板子的 runtime firmware 层（拥有驱动、Lua、LVGL 绑定、启动器、存储、网络服务与可选 native module ABI）与基于文件的 app 层（`app.info` + Lua + assets）。依赖链为：

```text
runtime firmware -> launcher -> app.info -> Lua entry -> LVGL screen -> optional native module
```

固件集中在 `firmware/vibeboard_runtime/main/`，从 `tools/firmware-static-check/test.mjs:14–60` 的文件清单可见清晰的功能切分：`lua_lvgl.c`/`lua_lvgl_canvas.c`/`lua_lvgl_widgets.c`/`lua_lvgl_fs.c`（绑定）、`lua_file.c`/`lua_http.c`/`lua_sjson.c`/`lua_tmr.c`/`lua_key.c`/`lua_gamepad.c`/`lua_imu.c`/`lua_i2s.c`（模块）、`app_registry.c`/`app_runner.c`/`install_service.c`/`launcher_ui.c`（应用管理）、`native_module_loader.c`/`module_host_api.c`/`nes_native_adapter.c`（原生 ABI）。相比 AmoledOS 与 SZPI-OS，其分层文档化程度较弱，但工具链与契约门禁极为完备。

### 3.2 代码规模、编码规范与验证工具

- 766 文件 / 219,154 行；`.c` 38 文件 69,422 行中单文件 `firmware/vibeboard_runtime/main/vb_font_common_cn_13.c` 即 48,751 行生成中文字体；`.lua` 66 文件 45,229 行（大量直接来自官方上游 App，例如 `upstream/holocubic-apps/BTC/main.lua` 2481 行、`apps/fluid_pendant/main.lua` 2261 行）；`.mjs` 51 文件 18,567 行；`.md` 76 文件 22,179 行。
- **validator 是亮点**：`tools/app-validator/index.mjs` 定义 `CAPABILITY_USAGE_PATTERNS`（`lvgl`/`timer`/`network`/`audio`/`camera`/`file`/`input`/`webui`/`module`），`readSupportedLvglSymbols()`（`:26–41`）直接从 `lua_lvgl*.c` 正则抽取 `lua_setglobal(L, "lv_...")` 与符号表项生成 `SUPPORTED_LVGL_SYMBOLS`，再与 `SUPPORTED_LUA_API_SYMBOLS`（`:43+` 白名单）共同构成静态校验基线；据此拒绝缺失元数据、越界 entry、未声明 capability、`requires.*` 超出当前版本、未在 Runtime 暴露的 Lua/LVGL API，并输出 `Runtime update required: unsupported LVGL API <name>`（见 `docs/app-package-format.md:12–30`）。
- **打包完整性**：`tools/app-packager` 生成 `manifest.json`（schema `vibeboard-runtime-app-package@2`）含 `requires`/`provides`/`integrity.filesDigest`（sha256），并把 RGB565 BMP 转成 `.vbimg`；`tools/app-uploader` 与板端 staged install/commit 均按 size+sha256 校验，失败则保留旧 App。
- **测试体系**：`package.json` 的 `test` 串联 20 个 `node --test` 套件（`test:validator`、`test:upstream-map`、`test:ai-contract`、`test:packager`、`test:uploader`、`test:firmware-static` 及 12 个 smoke 套件）；`tools/firmware-static-check/test.mjs` 以显式文件清单防止固件文件缺失或改名；`README.md`「Smoke Commands」列出真机 HTTP 8080 上的 lifecycle/input/gamepad/i2s/nes/voice-ai/app-manager smoke 命令。

### 3.3 动态加载机制与错误防护

`app.info` + `/sdcard/apps/<app-id>/main.lua`（`docs/app-package-format.md`）：必填 `name`、`entry`、`description`（**比本项目多要求 `description`**），可选 `capabilities`、`kind`、`requires.*`、`provides.services`。HTTP 服务（8080）提供 `/status`、`/apps`、`/rescan`、`/launch`、`/stop`、staged upload/commit 与删除；native ABI 为 `vibeboard-native-module-abi@1`（`tools/app-validator/index.mjs:19`），`modules/nes/` 吸收 `holocubic-nes-esp32`。错误防护主要体现在**安装前静态门禁**（validator 白名单 + capability + sha256 + staged commit 回滚），Lua 运行时的 `lua_pcall`/指令预算/栈保护在公开文档中没有 AmoledOS 那样量化的设计与实测记录。

### 3.4 许可与功能定位

`LICENSE` 为 GNU GPL v3；`NOTICE.md` 声明直接吸收 `upstream/holocubic-apps/`（https://github.com/clocteck/holocubic-apps）与 `upstream/holocubic-nes-esp32/`，二者同为 GPL-3.0。`README.md` 与 `upstream/holocubic-apps/README_LUA.md`、`README_LVGL.md` 是 **ClocTeck 官方 Lua/LVGL API 契约的第一手来源**，硬件目标同为 320×240 ST7789 + Lua 5.5 + LVGL 8.3。

---

## 4. szpi-esp32s3（SZPI-OS）深度审计

### 4.1 五层单向架构与组件边界

`README.md:59–74`「架构」给出最严格的层次约束（调用只能自上而下，不允许反向）：

```text
Apps / 脚本  ->  Framework  ->  Services  ->  Peripherals  ->  Drivers  ->  ESP-IDF + FreeRTOS
```

- `main/framework/src/` 11 个文件：`fw_app_mgr.c`、`fw_asset.c`、`fw_boot_animation.c`、`fw_init.c`、`fw_input.c`、`fw_pairing.c`、`fw_script.c`、`fw_statusbar.c`、`fw_theme.c`、`fw_ui.c`、`fw_window.c`。
- `main/drivers/src/` 11 个文件：`bsp_init.c`、`drv_camera.c`、`drv_es7210.c`、`drv_es8311.c`、`drv_ft6336.c`、`drv_i2c.c`、`drv_key.c`、`drv_ledc.c`、`drv_pca9557.c`、`drv_qmi8658.c`、`drv_st7789.c`。
- Services 层提供 `svc_event_bus`、`svc_settings`、`svc_audio`、`svc_net`、`svc_bt`、`svc_web` 等 18 项；跨层通信统一走事件总线 `svc_event_bus`；界面操作两条硬约束：非 LVGL 任务碰 LVGL 必须加锁、App 不直接调 IDF/Peripherals/Drivers，缺接口就往 Services 加薄封装。

### 4.2 代码规模与静态检查门禁（工程纪律最强）

226 文件 / 458,205 行；其中 `main/framework/assets/fw_fonts.c` 单文件 198,268 行为生成的 GB2312+GBK 中文字库，`fw_icons.c` 12,111 行；真正手写核心约 43,052 行。`docs/` 11 篇按 `01-requirements` / `02-architecture` / `03-design` 三段组织，`AGENTS.md` 93,900 B；`.clang-format`（4 空格、列宽 100）、`.pre-commit-config.yaml`、`docker/Dockerfile`、`releases/szpi-esp32s3.bin` 单一合并固件与 `.github/workflows/ci.yml`（checks→build→refresh）构成完整工程闭环。

**12 个 `tools/check_*.py`**（由 `tools/run_checks.py` 统一按文件名排序执行，任一失败退出码 1；用户口径常称 11 个，实际仓库文件为 12 个，以实查为准）：

| 脚本 | 检查内容 |
| --- | --- |
| `check_cn_text.py` | 界面文案非 ASCII 字符是否被字体 cmap 覆盖 |
| `check_ui_colors.py` | 创建标签却未显式设色 |
| `check_api_includes.py` | 调用的函数/宏其声明头是否可见 |
| `check_decl_order.py` | 文件内 `static` 定义晚于使用 |
| `check_lvgl_api.py` | 用到的 LVGL 9 标识符是否存在；列出带 `%s` 的 `snprintf` 供确认截断 |
| `check_comments.py` | 注释里的 Markdown 格式 / 引用块 / emoji / 外部文档引用 |
| `check_terms.py` | 术语写法（I2C / Wi-Fi / TF 卡 / SPIFFS） |
| `check_deprecated_lvgl.py` | 是否使用 LVGL 已废弃别名 |
| `check_printf.py` | 是否直接用 `printf`/`puts`（应统一走 `ESP_LOGx`） |
| `check_tag.py` | 每个 `.c` 都有且仅有一个 `TAG`，前缀与所在层一致（`drv.`/`bsp.`、`periph.`、`svc.`、`fw.`、`app.`、`szpi-os`） |
| `check_app_callbacks.py` | App 描述符回调搭配（`on_pause` 须有 `on_start`/`on_resume`） |
| `check_app_registry.py` | `fw_app_desc_t` 定义与 `app_common.c` 中 `fw_app_mgr_register()` 一一对应 |

`python -m unittest discover -s tools/tests` 测试检查器本身：每个自检的坏样例必须报错、好样例必须放行，图标与字体生成结果必须与仓库一致（字体可复现检查可用 `$env:SZPI_TEST_FONTS = "1"` 开启）。这种「对门禁做单元测试」的做法在三库中最为严谨。

### 4.3 动态加载机制（单脚本）与防护

`main/framework/src/fw_script.c`（4,718 行）是单文件脚本运行时：`luaL_newstate()`（`:4355`）→ 按 `read_perm()`（`:4212`）解析头部 `-- @perm io,file,net`（`:4122` 注释）→ 按 `s_module_defs`（`:4141–4158` 共 18 个模块：`ui`/`sys`/`timer`/`input`/`event`/`io`/`file`/`audio`/`net`/`mqtt`/`ws`/`bt`/`camera`/`imu`/`settings`/`util`/`json`/`web`）做能力裁剪先于注册 → `luaL_loadfile()`（`:4377`）→ `lua_pcall()`（`:4386`）→ 退出 `lua_close()`（`:4331`）；`script_pcall()`（`:3586–3588`）统一保护调用并把错误交给 `script_error()`。脚本不放在固定目录，脚本管理 App 递归扫 TF 卡与内置存储收录 `.lua`，同一时刻仅运行一个前台脚本，离开脚本页即停止。权限模型（`-- @perm`）与 `svc_io` 硬件代理值得 P1 借鉴，但其 API 命名（`ui.*`、`timer.*`）与 ClocTeck 不兼容，也没有 AmoledOS 式指令预算钩子或 `.so` 动态加载。

### 4.4 许可与活跃度

MIT（`LICENSE`，Copyright 2026 Nie Mingzhao），ESP-IDF v6.1 + Lua 5.5 + LVGL 9；CI 与一键发布工作流齐备、单一合并固件随版本提交，中文文档体系完整，工程可维护性与自动化程度最高。

---

## 5. 横向对比矩阵

| 对比项 | AmoledOS | VibeBoard | SZPI-OS |
| --- | --- | --- | --- |
| 分层清晰度 | 高（11 组件、`aos_hal` 单契约，板/桌面同源） | 中（文档仅 2 层，固件功能目录清晰） | **最高（5 层严格单向 + 事件总线 + 硬约束）** |
| 静态检查 / 测试 | 高（多套 harness + 多语言布局审计） | 高（validator + manifest sha256 + 20 项 `node --test` + 真机 smoke） | **最高（12 check_*.py + 检查器自测 + CI + pre-commit）** |
| 文档与实测密度 | **最高（31 篇 + 145 KB CHANGELOG + 实测数据文化）** | 高（55 篇，中文状态日志 + 上游映射） | 高（11 篇需求/架构/设计 + 93 KB AGENTS.md） |
| 动态加载强度 | **最强（`.so` + Lua + Python 三轨；2447 符号；PSRAM+MMU 按需加载）** | 中强（`app.info` + Lua + native ABI + HTTP 部署） | 弱（单脚本 `@perm` 裁剪，无 `.so`） |
| Lua 错误防护 | **最强（`lua_pcall` + count hook 400 ms/2000 指令 + `LUAI_MAXCCALLS=40` + PSRAM heap）** | 中（静态门禁为主） | 中（`lua_pcall` + `@perm` 裁剪） |
| 与 ClocTeck 功能形态相似度 | 低（手表形态、Lua 5.4、`aos` 专用 API） | **最高（直接吸收官方 apps，320×240、Lua 5.5、LVGL 8.3、README_LUA/LVGL）** | 低（`ui`/`timer` 自有 API、LVGL 9） |
| 许可友好度 | MIT（需注意 GPL-2.0 Doom 子组件） | GPL-3.0-only（强传染） | MIT |

---

## 6. 明确结论

1. **论架构分层与代码质量谁最高**：**SZPI-OS（szpi-esp32s3）**。理由是五层严格单向依赖 + `svc_event_bus` 跨层约束 + 12 个 `check_*.py` 门禁（含 TAG 层前缀、App 注册一致性、LVGL 9 标识符）与对检查器本身的 unittest + CI/pre-commit 闭环，工程纪律在三库中最完整。若把「实测数据驱动的代码质量与文档实证深度」单列，**AmoledOS** 同样处于顶尖水平（`README.md:1359–1398` 的实测纠错清单与全套 `*_harness.c`）。
2. **论功能形态谁最像 ClocTeck**：**VibeBoard Runtime GPL**。它直接吸收 `upstream/holocubic-apps/` 与 `upstream/holocubic-nes-esp32/`，硬件同为 320×240 ST7789，运行时同为 Lua 5.5 + LVGL 8.3，`app.info` + `README_LUA.md` + `README_LVGL.md` 就是 ClocTeck 官方契约本身。
3. **论动态加载机制谁最强**：**ESP32S3_AmoledOS**。`.so`（2447 符号 Host ABI + `esp_mmu_map()` PSRAM 按需加载）+ Lua 5.4.8 + MicroPython 1.29 三轨并存，并配套启动器条目自声明、图标与门户热重载；其 Lua 侧 `lua_pcall` + `LUA_MASKCOUNT` + `LUAI_MAXCCALLS=40` + `MALLOC_CAP_SPIRAM` 的防护组合也是三库中最扎实的。
4. **各自适合借鉴什么**：

| 参考库 | 本工程应借鉴 |
| --- | --- |
| AmoledOS | `aos_hal` 单一平台契约与桌面模拟器同源构建、`lua_pcall` + 指令钩子 + PSRAM heap 防护、实测驱动的性能/文档文化、`.so` Host ABI 与按需加载（P2） |
| VibeBoard | ClocTeck API 全量清单（18 模块）、`app.info` 与 capability 门禁、validator + sha256 打包 + HTTP `/status`/`/apps`/`/launch` 部署、真机 smoke 命令 |
| SZPI-OS | 严格分层与依赖方向纪律、事件总线、`check_*.py` 静态自检门禁与「检查器自测」、`@perm` 权限裁剪与 TAG/注册表一致性约束 |

### 为何本项目以 AmoledOS 为范式蓝本

本工程要解决的核心命题是「**先有可闭环验证的运行时骨架，再原样承载 ClocTeck App 契约并移植到 ESP32-S3**」。AmoledOS 提供了这一骨架所需的两项不可替代能力：其一，`aos_hal.h` 单一契约让桌面模拟器与固件共享同一套上层语义，直接对应本工程 `hc_hal` 与 `sim/` 的映射（[ARCHITECTURE.md](ARCHITECTURE.md) 第 2、6 节）；其二，`lua_pcall` + `LUA_MASKCOUNT` 计数钩子 + `LUAI_MAXCCALLS` + PSRAM heap 的四层防护已被实机量化验证，本工程在 `sim/runtime.py:_BOOTSTRAP` 与 `_with_budget` 中按 `LUA_BUDGET_MS=400` / `LUA_HOOK_COUNT=1000` 同构复刻，P1 固件可原样升级为 C 实现。

ClocTeck 兼容性并不由 AmoledOS 提供，而是由 [`CONTRACT.md`](../CONTRACT.md) 与 VibeBoard 吸收的官方 `README_LUA.md`/`README_LVGL.md` 提供（见 [LUA-API.md](LUA-API.md)、[LVGL-API.md](LVGL-API.md)）；SZPI-OS 的分层纪律与静态门禁则在 P1 落地固件 `hc_*` 组件与 `tools/` 时补齐。三库各取所长，而**架构范式选定 AmoledOS**，同时其 MIT 主许可与「代码自建、契约对齐」策略避免了 VibeBoard 的 GPL-3.0 传染（详见 [COMPLIANCE.md](COMPLIANCE.md)）。
