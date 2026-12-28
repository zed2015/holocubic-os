# 架构评审与分层路线图（iOS × 嵌入式）

> 最后同步：**2026-12-28**。实现状态以 [`STATUS.md`](STATUS.md) 为准；分层契约真源见 [`../CONTRACT.md`](../CONTRACT.md) §4 与 [`ARCHITECTURE.md`](ARCHITECTURE.md) §2、§7。

## 1. 评审结论：6.0 / 10

对现有固件做「可长期迭代的 ESP32 上的 iOS」评审，综合得分 **6.0 / 10**：功能覆盖与真机闭环扎实（ClocTeck 超集 API、Wi-Fi 配网、LVGL 8.3、Cassowary 布局均已跑通），但架构债务使后续迭代成本偏高。

- **加分项**：单线程事件循环 + 延迟切换避免了跨任务进入 Lua/LVGL；`hc_board`/`hc_display`/`hc_layout` 已建立板级 profile、traits/safeArea 与 Auto Layout 基类；对外 `clocteck-superset-1` 保持兼容超集。
- **扣分项**：`hc_hal` 仍为横跨 L1/L2 的上帝组件，L3+ 处处直连；板级 profile 以编译期宏为主、缺少运行时描述符真源；顶层曾以全局 `-I` 把 `main/` 与组件头文件注入所有编译单元；`HC_QEMU` 分支散落在核心/HTTP/UI 层；版本号与 `api_level` 多处硬编码；Lua 模块注册分散在多个组件。
- **结论**：先做「边界门禁与真源收口」（S0/S1），再逐步拆分与上层迁移（S2–S5），不在功能迭代中一次性推倒重来。

## 2. iOS 概念到嵌入式的映射

| iOS 概念 | HoloCubic OS 落点 | 工程价值 |
|---|---|---|
| Device Profile | `hc_board`（板型、尺寸、引脚、LCD 控制器、棱镜、IMU/fit 能力位） | 板级差异收敛到 L1，App 不接触寄存器 |
| Trait Collection / 能力协商 | `hc_display_traits()`、`/api/traits`、`hc.traits()`、`hc.safe_area()` | 同一 App 在 240×240 棱镜板与 320×240 板自适应 |
| Point × scale / 坐标转换 | `hc_display_flush_mapped()`、`map_point()` / `unmap_point()` | 逻辑画布与物理面板解耦，定点最近邻仅一行行缓冲 |
| Auto Layout（Cassowary） | `hc_layout`（MIT Amoeba 单文件求解器）、`layout.new/constraint/solve` | 约束声明式布局，支持 `safe.*` 锚点与强度 |
| Compatibility Mode | `CONFIG_HC_DISPLAY_SCALE_DEMO` | 未修改的 320×240 官方 App 以 0.75× 居中 letterbox 运行 |
| App Lifecycle / 状态恢复 | `COLD → FROZEN → ACTIVE` + `app.on("pause"/"resume"/"restore")` | 后台视图常驻，切回秒进（见 [`APP-RESUME-DESIGN.md`](APP-RESUME-DESIGN.md)） |
| 沙箱与预算 | Lua 屏蔽 `os`/`io`/`package`、路径限 `/sd`、`LUA_MASKCOUNT` + 墙钟预算 | 无 MMU 条件下的进程级替代约束 |

## 3. 目标 L0–L5 分层

编号自底向上，取代旧版倒置的 L1.5/L2.5/L3.5/L6 表述。

```text
L5  接入与生态     main · hc_http · hc_dynapp(P2) · /sd/apps
L4  应用框架       hc_appmgr · hc_lua / hc_lua_api(S5)
L3  核心服务       hc_core · hc_layout · hc_input(后续)
L2  图形与显示     hc_display · lvgl__lvgl
L1  板级 BSP       hc_board · hc_bsp_*(S3) · hc_hal(过渡)
L0  ESP-IDF        SoC 驱动 / FreeRTOS / FATFS / Wi-Fi / lwIP
```

**铁律**：仅允许向下依赖（L5 → L4 → L3 → L2 → L1 → L0）；禁止 L1/L2 → L3+，禁止 `hc_display → hc_hal`，禁止组件 include `main/` 头，禁止顶层全局 `-I` 注入组件 include 目录；硬件事件上行一律经 `hc_core_event_post()`，由 `hc_appmgr_step()` 在主任务统一消费。

## 4. S0–S5 路线与当前进度

| 阶段 | 目标 | 状态 |
|---|---|---|
| **S0 静态门禁** | `tools/check_layers.py` 校验 HARD/SOFT 规则，登记 22 处 KNOWN 豁免与清理计划 | ✅ 已完成（NEW 0 / KNOWN 22 / 失效 0，PASS） |
| **S1 边界与真源收口** | 删顶层全局 `-I`，`LV_CONF_PATH` 显式绑定；`hc_lua` 补 `hc_board`/`hc_display` 显式 REQUIRES；`CONFIG_HC_LUA_BUDGET_MS` 替代核心/HTTP/UI 层 `HC_QEMU` 分支；`HC_VERSION`/`HC_API_LEVEL` 真源收敛到 `hc_core.h` | ✅ 已完成（真机编译与验收通过） |
| **S2 板级描述符真源** | 编译期 profile 宏收敛为运行时 `hc_board_desc_t` + 能力位；`main` 补显式 `PRIV_REQUIRES hc_board`；消除 profile 空转 | ⏳ 待续 |
| **S3 拆分 `hc_hal` BSP 群** | 拆为 `hc_bsp_display`/`input`/`wifi`/`storage`/`led`，L3+ 不再整体依赖 `hc_hal`，清零 `KNOWN-01`（18 处） | ⏳ 待续 |
| **S4 策略层上移** | 把残留在 HAL/入口的显示与输入策略上移到 L2/L3，收敛层级倒置 | ⏳ 待续 |
| **S5 统一 Lua 注册中心** | 抽出 `hc_lua_api` 收敛各组件模块注册与版本上报，消除 `hc_layout → espressif__lua`（`KNOWN-02`），清零 `KNOWN-03` | ⏳ 待续 |

**当前豁免明细**：`KNOWN-01` 18 处（`hc_hal` 上帝组件 → S3）；`KNOWN-02` 2 处（`hc_layout` 直连 Lua 库与版本真源 → S5 + CMake 补 `hc_core`）；`KNOWN-03` 2 处（`main` 能力位未显式 `PRIV_REQUIRES` → S2/S3）。门禁命令：`python3 tools/check_layers.py --show-known`；豁免清零后用 `--strict` 收紧 CI。

> S0/S1 只完成静态边界、配置与真源收口，**不等于分层重构完成**；`hc_hal` 上帝组件与板级 profile 空转仍需 S2–S5 解决。

## 5. 实施顺序建议

1. 先 S2 消除板级宏散落，让 S3 的 BSP 拆分有稳定描述符可依。
2. S3 按「显示 → 输入 → Wi-Fi → 存储 → LED」逐块剥离 `hc_hal`，每块跑一次 `check_layers.py` 与真机回归。
3. S4 与 S5 可并行评估：前者处理策略归属，后者统一 Lua 注册并顺带解决 `hc_layout` 的 CMake 目标级 include 补丁。
4. 全程保持 `CONTRACT.md` 公开契约与 `clocteck-superset-1` 对外值不变；验收以真机 LAN 为准，不使用 Python 模拟器。
