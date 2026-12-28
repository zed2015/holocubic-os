# 应用实时恢复设计（App Resume）

> 最后同步：**2026-12-28**。本方案已按「混合分层冻结」落地（提交 `b60d3fc`）；真机实测数据见 [`APP-SWITCH-PERF.md`](APP-SWITCH-PERF.md)，Lua 超集 API 见 [`LUA-API.md`](LUA-API.md)。

## 1. 目标与约束

目标是让 App 切走再切回「像 iOS 切回前台一样」瞬时恢复，同时守住 ESP32-S3 的边界：

- 单核/单线程主循环（20 ms 帧周期），无 MMU 进程隔离，内部 RAM 紧张（真机实测空闲约 15–24 KB），PSRAM 8 MB（实测空闲约 7.1–7.9 MB）；
- 外部 ClocTeck Lua/HTTP 契约不变；只允许追加超集字段与钩子；
- 不得在 Lua 调用中途销毁 `lua_State`，不得让后台 App 继续消费按键/IMU/到期定时器。

## 2. 四方案对比

| 方案 | 做法 | 恢复耗时 | 内存代价 | 风险 | 结论 |
|---|---|---|---|---|---|
| A. 纯冷启动（基线） | 退出即 `APP.stop("exit")` + `lua_close` + 销毁视图，切回重跑入口 | 黑屏 ~2.9 s，天气满屏 ~4.9 s | 最低 | 体验差、重复 SD 解码 | ❌ 基线，不采用 |
| B. 全量 VM/视图快照 | 序列化 `lua_State` 与 LVGL 对象树到 PSRAM/SD | 中（需反序列化） | 高，且 Lua upvalue/registry 引用难以完整迁移 | 极易出现悬挂引用与恢复失败 | ❌ 复杂度与风险过高 |
| C. 后台保活 | 后台 VM 继续运行、仅隐藏屏幕 | 最快（0 重建） | 随后台 App 数线性增长 | 定时器/网络持续耗电与抢占主线程，状态易串扰 | ❌ 不适合资源受限单线程 |
| **D. 混合分层冻结（推荐并实施）** | 前台退出/切换冻结 VM 与视图（不调度、不派发事件），按 token 隔离对象，LRU + PSRAM 低水位淘汰，切回原子换屏 + `restore`/`resume` | **0.24–0.62 s** 切回，无长黑屏 | 每个缓存实例常驻 PSRAM；上限 8 个；低水位自动回收 | 可控（见 §6） | ✅ 采用 |

## 3. 混合分层设计

```text
hc_appmgr  COLD ──launch──> ACTIVE
              ↑              │ 前台切换 / HOME 长按退到图标界面
              │              ▼
              └──evict/stop── FROZEN  (VM + 私有根屏常驻 PSRAM，不调度)
```

- **ACTIVE**：唯一前台 VM；按帧 resume 主协程、派发事件/定时器/异步回调；独占当前活动屏。
- **FROZEN**：`lua_State` 与 owner 视图保留；`hc_lua_vm_set_frozen(true)` 后不 resume 主协程，`dispatch_event()` 直接丢弃按键/IMU/到期定时器；异步 HTTP/Wi-Fi 回调按 owner token 暂存待投队列（HTTP 上限 24 条），不跨 VM 误投。
- **COLD**：从未运行、被 LRU 淘汰、服务停止或 `hc_appmgr_deinit()` 后的状态。

**切换路径**：

1. `hc_appmgr_launch()` 遇不同前台先 `hc_appmgr_freeze_foreground()`：触发 `pause` → 标记冻结 → 复制实例到 PSRAM → `hc_lv_detach_active_screen()` 换上暂存屏 → 保留冻结视图完好。
2. 若目标在 FROZEN 缓存中：`hc_appmgr_restore_frozen()` 取回实例 → `hc_lua_vm_set_frozen(false)` → `hc_lv_commit_switch(token)` 原子切回 → `restore` → `resume`。
3. 否则冷启动：新 VM 在私有暂存屏完成首帧 → `hc_lv_commit_switch(token)` 原子切屏，不刷黑。

## 4. API 契约（ClocTeck 超集追加）

- `app.on("pause", fn)`：前台即将冻结时调用，适合停动画、释放临时资源、记录时间。
- `app.on("restore", fn)`：从 FROZEN 恢复且已原子切回视图时调用，适合条件刷新（天气仅在缓存过期时异步拉取）。
- `app.on("resume", fn)`：恢复后继续调度时调用，位于 `restore` 之后。
- `app.list()` / `app.current()` 超集字段：`cached`（bool，存在可秒恢复的 FROZEN 实例）、`frozen`（bool，当前是否冻结）；既有字段全部保留。
- 真正销毁（LRU 淘汰 / 服务停止 / deinit）仍调用 `APP.stop("exit")` 与 `hc_lv_owner_destroy(token)`，语义不变。

## 5. 内存预算

| 项 | 预算 / 实测 | 说明 |
|---|---|---|
| FROZEN VM 实例数 | 上限 **8**（`HC_MAX_FROZEN_VMS`） | 实例本体在 PSRAM 分配，BSS 仅留指针数组，不增加内部 RAM 大数组 |
| PSRAM 低水位 | **1.5 MB**（`HC_PSRAM_LOW_WATER`） | 主循环每帧检查，低于阈值按 `last_active_ms` LRU 淘汰最旧 FROZEN VM |
| LVGL 图像缓存 | `LV_IMG_CACHE_DEF_SIZE=6` | 缓存解码后的天气背景/图标，避免二次 SD 读与解码 |
| LVGL 文件读缓存 | `LV_FS_STDIO_CACHE_SIZE=4096` | 配合 `CONFIG_SPIRAM_MALLOC_ALWAYSINTERNAL=1024` 落 PSRAM |
| Lua heap | `MALLOC_CAP_SPIRAM` | 与既有策略一致 |
| 真机水位实测 | 冷启天气后 7.33 MB → A→B→A 全程约 7.15–7.24 MB | 恢复无新增分配，未触发 LRU |

PSRAM 分配失败时保守降级为「真停止」，不消耗紧张的内部 RAM，并记录 warning。

## 6. 风险与缓解

| 风险 | 缓解 |
|---|---|
| PSRAM 被 WebUI/HTTP 大缓冲挤占 | 每帧低水位检查 + LRU 淘汰；分配失败降级停止；日志输出淘汰前后空闲水位 |
| 异步回调在冻结期间丢失或错投 | `hc_lua_http.c` 与事件总线按 `owner_token` 路由，冻结时入队、恢复时投递，`hc_lua_msg_purge`/`hc_lua_http_purge` 在销毁时清理 |
| App 未实现 `pause`/`restore` | 钩子为可选超集，固件状态机独立于 Lua 钩子工作，不影响老 App |
| 运行期出错的 App 被缓存 | `stopped == true` 的 VM 不进入 FROZEN，直接真停止回收 |
| 内置 launcher 的 `info.id` 为空 | 当前冻结槽日志显示空 id 并占 1 槽；后续给内置 launcher 固定 id 或跳过冻结 |
| 无 MMU 进程隔离 | 继续依赖 Lua 沙箱（屏蔽 `os`/`io`/`package`、路径限 `/sd`）与墙钟预算钩子；P2 原生 `.so` 需额外能力声明 |

## 7. 验收口径

以真机 LAN 为准，不使用 Python 模拟器：冷启动与 A→B→A 切换均以 `/api/screenshot` 66 B 头后非零字节数与帧哈希计时，并检查 `/api/info` 的 `last_error`、`heap_psram` 与串口 `frozen`/`restored` 日志；实测结果见 [`APP-SWITCH-PERF.md`](APP-SWITCH-PERF.md) §4–5。
