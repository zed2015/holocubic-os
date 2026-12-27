# 许可合规说明

## 1. 基本原则：API 契约对齐、代码自建

本工程（`HoloCubic ClocTeck-Compat Runtime`）坚持以下策略：

1. **只对齐公开接口契约与行为事实**：模块名（`tmr`/`sjson`/`file`/`app` 等 18 个）、函数签名、常量取值、`lv_*` 命名、`app.info` 字段与生命周期语义属于接口事实，由 [`CONTRACT.md`](../CONTRACT.md) 固化。对接口事实的兼容实现不构成对参考库表达性源码的复制。
2. **代码全部自建**：`sim/`、`docs/`、未来 `firmware/` 与 `tools/` 均由本工程独立编写，不拷贝 `../ref/` 下任何 `.c`/`.h`/`.lua`/`.py`/`.mjs` 源码、字体位图或资源文件。
3. **参考库仅作审计与契约核对**：`../ref/` 位于工作区外、不在本工程交付与构建路径中；[REFERENCE-AUDIT.md](REFERENCE-AUDIT.md) 中对具体文件路径、行号、函数名与实测数值的引用属于技术事实描述，不含源码转载。
4. **保留许可自主**：不引入 GPL-3.0-only 代码或链接其库，避免本工程固件被迫整体采用 GPL-3.0。

> 法律提示：本节为工程合规设计说明，不构成正式法律意见；若未来计划引入第三方源码或商业闭源分发，应由法务按实际依赖树复核。

---

## 2. 参考三库许可

| 参考库 | 主许可 | 版权 / 上游 | 关键子组件许可 | 与本工程边界 |
| --- | --- | --- | --- | --- |
| `../ref/ESP32S3_AmoledOS/` | **MIT** | Copyright (c) 2026 Charlie Gallo（`LICENSE`） | `components/elf_loader/` Apache-2.0（Espressif）；`components/picotts/` Apache-2.0（SVOX Pico）；`apps/doom/` GPL-2.0（Chocolate Doom/doomgeneric）；LVGL、ESP-IDF 各自许可 | 仅借鉴分层契约与防护范式；不复制任何源码 |
| `../ref/vibeboard-runtime-gpl/` | **GPL-3.0-only** | `LICENSE`（GNU GPL v3）；`NOTICE.md` 声明吸收 `upstream/holocubic-apps/`（https://github.com/clocteck/holocubic-apps）与 `upstream/holocubic-nes-esp32/`，二者同为 GPL-3.0 | 吸收的上游 App/NES 源码均 GPL-3.0 | **高风险参考**：仅核对公开 API 文档（`README_LUA.md`/`README_LVGL.md`/`app.info` 事实），严禁复制其 `.lua`/`.c`/`.mjs` |
| `../ref/szpi-esp32s3/` | **MIT** | Copyright (c) 2026 Nie Mingzhao（`LICENSE`） | ESP-IDF、LVGL 9、`espressif/lua` 各自许可 | 仅借鉴分层纪律与静态检查思路；不复制源码 |

三库的逐项代码审计、架构对比与选型依据见 [REFERENCE-AUDIT.md](REFERENCE-AUDIT.md)。

---

## 3. GPL 传染边界

**核心判断**：GPL-3.0 的传染性取决于是否构成「衍生作品」或「链接/合并分发」，而非是否兼容同一套 API。因此本工程设置三条硬边界：

| 边界 | 允许 | 禁止 |
| --- | --- | --- |
| **接口层** | 对齐 `README_LUA.md` / `README_LVGL.md` 中的模块名、函数签名、常量值、`app.info` 字段、行为语义 | 复制其 Lua 示例脚本、App 实现、C 绑定源码或文档大段原文 |
| **代码层** | 独立实现 `sim/` 与 `firmware/`；参考 MIT 库的设计思想（算法/架构 idea） | 复制、改写或微调 VibeBoard 及其 `upstream/holocubic-apps/`、`upstream/holocubic-nes-esp32/` 的源码；链接 GPL-only 库 |
| **分发层** | 以本工程自有许可单独分发 `sim/`、`firmware/`、`docs/` | 将 GPL-3.0 源码与本工程二进制静态链接或合并为单一衍生作品后以非 GPL 条款分发 |

**特别注意**：
- `vibeboard-runtime-gpl/modules/nes/` 与 `upstream/holocubic-nes-esp32/` 为 GPL-3.0。P2 若在 [ROADMAP.md](ROADMAP.md) 中实现 `nes` 模块，必须**独立编写**或选用兼容许可的实现，不得直接合入上述源码；否则须触发 GPL-3.0 整体合规评估。
- AmoledOS 虽为 MIT 主许可，但 `apps/doom/` 为 GPL-2.0、`elf_loader/` 与 `picotts/` 为 Apache-2.0。本工程不复制这些子组件，P2 若参考 `elf_loader` 的 Apache-2.0 实现，需保留其版权与 NOTICE 并遵守 Apache-2.0 条款。
- 本项目选择 **MIT 蓝本 + 契约对齐**，正是为了在保持 ClocTeck App 生态兼容的同时，将 GPL 传染风险控制在零。

---

## 4. 依赖组件许可表

### 4.1 P0 桌面模拟器运行依赖（实测）

| 组件 | 版本 | 许可 | 用途 |
| --- | --- | --- | --- |
| Python | 3.11+（实测 3.13.14） | PSF License | 模拟器宿主解释器 |
| `lupa` | 2.9 | MIT | Python ↔ Lua 5.5 桥接；内嵌 Lua 5.5（MIT） |
| `Pillow` | 13.0.0 | `MIT-CMU`（HPND） | 320×240 RGB 帧渲染、字体与 PNG 导出 |
| Python 标准库 `unittest` / `json` / `zlib` / `argparse` / `pathlib` | 随 Python | PSF License | CLI、`sjson`、`zlib`、端到端测试 |

`sim/render.py` 的 `FONT_CANDIDATES` 仅**按路径引用操作系统字体**（Windows `msyh.ttc`/`simhei.ttf`/`arial.ttf`，macOS `PingFang.ttc`，Linux `DejaVuSans.ttf`），不随工程分发字体文件；字体本身遵循各自系统许可（如微软字体不得随工程再分发）。

### 4.2 P1 / P2 规划中的固件与工具依赖

| 组件 | 预期用途 | 许可 | 合规注意 |
| --- | --- | --- | --- |
| ESP-IDF / FreeRTOS | 固件基础 SDK | Apache-2.0 / MIT（按组件） | 保留第三方组件清单与版权声明 |
| Lua 5.5（`espressif/lua`） | `hc_lua` 运行时 | MIT | 与 `lupa` 内嵌版本一致 |
| LVGL 8.3 | `hc_lua/lv_bindings` | MIT | 保持 8.3 命名与官方头文件常量一致 |
| FATFS | SD 文件系统 | BSD-3-Clause 类 | 遵循上游 NOTICE |
| lwIP / mbedtls | 网络与 TLS | BSD-3-Clause / Apache-2.0 | 与 AmoledOS `sim/CMakeLists.txt` 同栈思路 |
| Espressif `elf_loader`（如 P2 采用） | `.so` 加载 | Apache-2.0 | 保留版权与 NOTICE，不得当作自有代码 |
| `esp32-viper`（如 P2 采用） | `viper.compile_c()` | 按上游仓库许可复核 | 引入前单独做许可审计 |
| NES 模拟器（如 P2 采用） | `nes` 模块 | 上游多为 GPL | **禁止直接合入 GPL 实现**，需自建或复核 |

---

## 5. 本工程许可声明建议

本工程尚未在根目录放置 `LICENSE` 文件；在进入对外分发阶段前，建议由维护者确定并添加自有许可（考虑参考范式与依赖均为 MIT 兼容，可采用 MIT 或自有商业友好条款），并在根目录 `LICENSE` 与 `docs/COMPLIANCE.md` 中同步声明：

- 本工程自建代码与文档的许可与版权；
- 依赖组件的许可清单（第 4 节）；
- 与 ClocTeck 官方 API 契约兼容、但不包含其 GPL 源码的明确说明。

在此之前，本工程仅供内部开发与契约验证，不得将 `../ref/vibeboard-runtime-gpl/` 中的任何文件纳入本工程分发包。
