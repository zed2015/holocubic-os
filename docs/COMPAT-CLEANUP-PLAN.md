# 兼容包袱清理方案（保留基线 vs 内部包袱）

> 最后同步：**2026-12-28**。产品仍在打磨期，遵循「**保留对外发布契约、直接覆盖内部兼容包袱**」原则；对外基线见 [`../CONTRACT.md`](../CONTRACT.md) 与 [`CLOCTECK-HTTP-COMPAT.md`](CLOCTECK-HTTP-COMPAT.md)。

## 1. 判断原则

用户已明确澄清：「产品还在打磨阶段，很多东西不需要向后兼容，可以直接覆盖开发。」因此清理分两类：

- **保留基线（不可动）**：已对外承诺或真机/官方 App 依赖的 Lua 模块签名、HTTP 路由与字段、`app.info` 包契约、输入校准 NVS 语义、`clocteck-superset-1` 超集字段。
- **内部包袱（可覆盖/可删）**：未发布期的临时别名、旧默认值兼容分支、仅用于早期骨架的构建残留和过时文档陈述。

## 2. 保留基线清单

| 基线 | 契约说明 |
|---|---|
| ClocTeck Lua API | 18 个全局模块、5 个全局函数、`lv_*`/`LV_*`；旧 `http.get(url, timeout_ms)` 返回风格保留 |
| ClocTeck HTTP 契约 | `/api/system/fs/*`、App WebUI 路由、`/api/webui` 及 `webui_apps`/`live_apps`/`?id=` 扩展 |
| 超集契约 | `HC_VERSION "1.0.0"`、`HC_API_LEVEL "clocteck-superset-1"`、`/api/info`/`/api/traits`、`hc`/`layout` 模块 |
| 输入默认值与校准 | 板子原值 `20/20/20/20, exit 10, home 20, guard 10, long 2500, flip true, tap 0.25×2`；NVS `"hc_input"` 已存键优先，`reset=1` 不清 `flip` |
| App 生命周期 | `APP.stop("exit")`、`app.exiting()`；本轮新增 `app.on("pause"/"resume"/"restore")` 与 `cached`/`frozen` 字段为超集追加 |

## 3. 已清理的内部包袱（批次一，2026-12-28，提交 `c427918`）

| 位置 | 清理内容 | 决策依据 |
|---|---|---|
| `hc_hal.c` / `hc_hal.h` | 删除 `HC_TILT_*` 内部别名与 `hc_hal_switch_nvs_clear()`；静态输入默认与 `hc_hal_input_config_reset()` 直接引用 `HC_INPUT_*_DEFAULT_*` 单一真源 | 别名仅服务未发布的旧调优默认；直接覆盖，不做分支 |
| `hc_board.c` | 删除未使用的遗留宏 | 无引用 |
| `firmware/README.md` | 刷新「未编译、未烧录」骨架表述、旧 `-I` 与 stub 清单，对齐当前真机 profile、构建方式与组件状态 | 文档真源与实现脱节 |
| `firmware/sdkconfig.old` | 删除旧配置残留（未纳入 git 跟踪，无需提交删除） | 构建残留 |

验证：`python3 tools/check_layers.py` PASS、真机编译 exit 0、真机 `/api/info` 与 `/api/input` 复验一致。

## 4. 批次二：边界与真源收口（2026-12-28，提交 `c09c9bd`）

- 收回顶层全局 `-I`（`main/`、`hc_board/include`、`hc_display/include`、QEMU 接口目录），改 `LV_CONF_PATH` 与显式 `REQUIRES`。
- `HC_QEMU` 在核心/HTTP/UI 层的分支改为 `CONFIG_HC_LUA_BUDGET_MS` 与 `hc_board` 能力位。
- `HC_VERSION`/`HC_API_LEVEL` 收敛到 `hc_core.h`，`hc_http.c`/`hc_layout.c`/`hc_lua_bindings.c` 不再各自硬编码。
- 同时清空 `firmware/components/hc_hal/include/hc_hal.h` 中仅供旧实现的兼容宏，保持对外行为不变。

## 5. 后续批次（暂不动）

| 批次 | 对象 | 时机 |
|---|---|---|
| 批次三 | `hc_hal.h` 中 `HC_SCREEN_W/HC_LCD_*` 等板级兼容别名，随 S2 运行时 `hc_board_desc_t` 退场 | S2 描述符落地并真机回归后 |
| 批次四 | `/api/system/fs` 旧顶层字段 `path/size/is_dir/mtime`、旧 `http.get(url, timeout_ms)` 兼容 | 仅在确认官方存量 App 不再依赖后评估，**当前保留** |

## 6. 决策记录

- 不为「旧默认值 25/35/30/30/14/40/15」保留运行时开关；真机 NVS 已按板子原值对齐，源码默认值与编译产物一致。
- 兼容性删除以「静态门禁 PASS + 真机编译/烧录/接口验收」为放行条件，不凭代码审阅判定。
