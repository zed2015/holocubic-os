# App 切换秒进：现象、根因与优化实测

> 最后同步：**2026-12-28**。实现见提交 `b60d3fc`；实测为 LAN `192.168.1.10` 真机数据（`--noproxy 192.168.1.10`）。实现状态以 [`STATUS.md`](STATUS.md) 为准。

## 1. 现象与基线

上一轮真机以 `POST /api/launch?id=weather` + 轮询 `/api/screenshot`（跳过 66 B BMP565 头统计非零字节）测得：

- 切屏后 **黑屏约 2.9 s**；
- 天气画面填满约 **4.9 s**。

用户体验为「点开 App 后先盯一段黑屏，再等整屏慢慢出现」，且切走再切回仍走完整冷启动。

## 2. 根因拆解

1. **先刷黑再建 UI**：`hc_appmgr_stop_app()` 退出旧前台时调用 `hc_lv_clear_screen()` 主动整屏复位刷黑，新 App 的 UI 在之后才逐帧建立，黑屏被主动拉长。
2. **SD 图片与同步 HTTP 阻塞主线程**：天气 `main.lua` 启动即同步 `http.get()`（最长 5 s 超时）并一次性解码多张大 PNG，导致首帧迟迟不到来；主线程被占住时连 `/api/screenshot` 也变慢。
3. **无视图与 VM 常驻**：前台退出即 `APP.stop("exit")` + `hc_lv_owner_destroy()` + `lua_close()`，切回必须重读 `app.info`、重建 Lua VM、重跑入口、重解码图片。
4. **全局 LVGL 句柄表**：旧 `lv_*` 绑定在切屏时重置全局表，无法为多个 App 保留各自的对象树。

## 3. P0–P2 优化

| 阶段 | 措施 | 代码落点 |
|---|---|---|
| **P0 原子切屏** | 新 App 在私有暂存屏构建首帧；完成后 `hc_lv_commit_switch(vm_token)` 原子换屏并回收旧暂存屏，**不主动刷黑**；`hc_lv_detach_active_screen()` 分离活动屏，避免误删冻结视图 | `hc_lv_bindings.c`、`hc_appmgr.c`、`hc_lua.h` |
| **P1 视图常驻与 owner 隔离** | `lv_*` 句柄表按 `vm_token` 隔离；`hc_lv_owner_destroy(token)` 仅在真正销毁 VM 时回收画布/私有根屏；LVGL 图像缓存 `LV_IMG_CACHE_DEF_SIZE=6`、文件读缓存 `LV_FS_STDIO_CACHE_SIZE=4096` 避免二次 SD 解码 | `hc_lv_bindings.c`、`lv_conf.h` |
| **P2 VM 冻结/恢复 + LRU** | 前台切换改 `COLD → FROZEN → ACTIVE`，冻结 VM 与视图常驻 PSRAM，暂停事件与异步回调并按 token 暂存；上限 8 个、PSRAM 低水位 1.5 MB 按 LRU 淘汰；切回触发 `app.on("restore")`/`resume()` | `hc_appmgr.c/h`、`hc_lua.c/h`、`hc_lua_http.c` |
| **天气渐进渲染** | 首帧 `render()` 纯色骨架 + 缓存文字；背景/图标 PNG 每帧渐进补齐 1 张；改 `http.get(url, {timeout=5000}, cb)` 异步签名，数据到达后仅局部更新 | `sim/sd/apps/weather/main.lua` |

## 4. 真机实测（本轮）

采样方式：`POST /api/launch?id=<app>` 后以约 4–5 Hz 轮询 `/api/screenshot`，统计 66 B 头后 115200 字节中的非零数（0 = 纯黑）。

### 4.1 冷启动 launcher → weather（6 s 窗口）

| 指标 | 上一轮基线 | 本轮实测 |
|---|---|---|
| 首次非黑帧 | 黑屏约 **2.9 s** | **0.265 s**（首采样 115200/115200 非零，纯色骨架；全程 0 个纯黑采样） |
| 渐进 PNG / 文字补齐 | — | **1.139 s**（111698 非零，背景与图标加载） |
| 实况数据更新 / 稳态 | 天气满屏约 **4.9 s** | **3.756 s**（111703 非零）；视觉复核骨架约 0.95 s 抓拍完成、完整天气约 2.2 s 已呈现 `5.3° / Mainly Clear / 68% / 5.0 km/h` |
| PSRAM 水位 | — | 7,930,376 → 7,329,660 B（-600 KB，首启 VM + 图像缓存） |

**结论**：黑屏从 ~2.9 s 降为「无长黑屏」，首帧骨架 < 0.3 s；完整天气可见约 2.2 s，较 ~4.9 s 基线显著缩短。

### 4.2 A→B→A 切换与 FROZEN 恢复

序列 `hello → clock → weather → hello` 与帧哈希精测：

| 切换 | 首次新画面 / 稳态 | PSRAM 水位（空闲） | `last_error` |
|---|---|---|---|
| `weather → hello`（冷） | 0.455 s 首采样仍为旧屏，0.7 s 显示 hello（81400 非零） | 7,329,660 → 7,243,292 B | `""` |
| `hello → clock`（冷） | 0.303 s（81400 非零；与 hello 非零字节数相同，以帧哈希区分） | 7,243,192 → 7,153,144 B | `""` |
| `clock → weather`（恢复） | **0.235 s** 首次不同帧（89236），**0.589 s** 满屏 111703；哈希精测 0.476 s 满屏 | 7,153,144 → 7,153,144 B（0 增量） | `""` |
| `weather → hello`（恢复） | 0.409 s 仍为旧屏，**0.616 s** 显示 hello（81400） | 7,152,252 B（较前一步 -892 B） | `""` |

运行日志确认 `frozen <id> (cached=N)`、`restored <id> from frozen cache`、`launched <id> (restored)` 在同一时间戳完成；PSRAM 全程稳定在约 7.15–7.24 MB，远高于 1.5 MB 淘汰线，**未触发 LRU 淘汰**。

## 5. 异步 HTTP 与非阻塞验证

- 冷启动时首帧骨架在 HTTP 数据返回前即已显示，后续 `/api/screenshot` 在 HTTP 抓取期间持续以 ~0.2–0.5 s 间隔响应，无主线程 5 s 卡顿；`last_error` 始终为空。
- 切到后台时冻结 VM 的 HTTP 回调按 owner token 入队（上限 24），恢复后再投递，避免跨 App 误投与 `cb_ref` 泄漏。

## 6. 已知限制

- 纯黑判定依赖「非零字节数」；骨架为满屏纯色，非零数高，因此「首次非零」只表示有画面，不直接等价于最终内容完整，需结合非零数变化与视觉复核。
- 内置 launcher 的 `info.id` 为空，退出时冻结槽日志显示 `frozen  (cached=1)`，会占用一个缓存槽；不影响功能，可在后续给内置 launcher 固定 id 或跳过冻结。
