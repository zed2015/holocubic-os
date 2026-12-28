# Lua API 覆盖清单（固件实现 · 对照 ClocTeck `README_LUA.md`）

> 最后同步：**2026-12-28**。覆盖状态以 [`STATUS.md`](STATUS.md) 为单一真源；官方接口定义见 `../ref/vibeboard-runtime-gpl/upstream/holocubic-apps/README_LUA.md`。
> 所有模块作为全局表注入，无需 `require`；`os`、`io`、`package` 不开放。固件实现主要在 `firmware/components/hc_lua/src/`。

## 1. 模块总览

| 模块 | 固件源文件 | 对齐状态 |
|---|---|---|
| `app` `key` `imu` `tmr` `sjson` `time` `file` `sys` `zlib` | `hc_lua_bindings.c` | ✅ 真实实现 |
| `http` | `hc_lua_http.c` | ✅ 官方签名 + 同步/异步回调 |
| `wifi` | `hc_lua_wifi.c` | ✅ 真实实现（NodeMCU 风格） |
| `net` `websocket` `mqtt` | `hc_lua_net.c` | ✅ 真实实现（`ws://`；`wss://` 待 TLS） |
| `np` `viper.buf` | `hc_lua_num.c` | ✅ 真实实现（纯 C） |
| `httpd` | `hc_http/src/hc_http_lua.c` | ✅ 真实实现 |
| `lv_*` / `LV_*` | `hc_lv_bindings.c` | ✅ 见 [`LVGL-API.md`](LVGL-API.md) |
| `viper.compile_c` | `hc_lua_num.c` | ❌ 显式不可用（需 Xtensa 机器码编译器） |
| `nes` | — | ❌ 显式不可用（需移植 NES 模拟器） |
| `i2s` | `hc_lua_bindings.c` | ⚠️ 仅常量表（当前板无音频硬件） |

## 2. `http` — 官方签名（2026-12-27 重构）

```lua
http.get(url[, options][, callback])               -- 同步 -> code, body, headers；异步 callback(code, body, headers)
http.post(url, options, body[, callback])          -- 同上
http.put(url, options, body[, callback])           -- 同上
http.delete(url[, options][, body][, callback])    -- 同上
http.request(url, method[, options][, body][, cb]) -- 同上
http.createConnection(url[, method][, options])    -- connection
```

- `options`：`headers`（table）、`timeout`（**毫秒**，200–60000，默认 5000）、`bufsz`（默认 16 KB，上限 256 KB）、`max_redirects`、`cert`。
- 无 `callback` 同步执行；有 `callback` 由后台任务执行，主循环派发回调（通过 VM token 防跨 App 误投递）。
- 连接对象：`on(event, fn)`、`request()`、`setmethod()`、`seturl()`、`setheader()`、`setbody()`、`ack()`、`close()`；事件 `connect`/`headers`/`data`/`complete`。
- **历史兼容**：`http.get(url, timeout_ms) -> body, status` 与 `http.post(url, body, timeout_ms) -> body, status` 保留，已部署的旧版 App 不中断；新代码请用官方签名。

## 3. `wifi`（NodeMCU 风格）

常量：`NULLMODE(0)`、`STATION(1)`、`SOFTAP(2)`、`STATIONAP(3)`。

- `wifi.mode(mode[, save])`、`start()`、`stop()`、`getmode()`、`getchannel()`
- `wifi.sta.config(cfg[, save])`、`connect()`、`disconnect()`、`getip()`、`getmac()`、`scan(cfg, cb)`、`on(event, fn)`
- `wifi.ap.config(cfg[, save])`、`getip()`、`on(event, fn)`
- 事件：`start`、`stop`、`connected`、`disconnected`、`got_ip`；回调 `fn(ev, info)`，`info` 为 Lua table（含 `ip`/`netmask`/`gateway`/`ssid`/`channel`/`reason` 等）。
- 与 `hc_hal` 共享同一 esp_wifi/esp_netif 实例；`wifi.sta.config(cfg, true)` 会写入 NVS `"hc_wifi"` 并触发连接。

## 4. `net` / `websocket` / `mqtt`

### `net`
- 常量 `TCP(0)`、`UDP(1)`；`createConnection([type[, secure]])`、`createServer([type[, timeout]])`、`createUDPSocket()`、`dns.resolve(host, cb)`。
- TCP socket：`on(event, fn)`、`connect(port, host)`、`send(data[, cb])`、`close()`；事件 `connection`/`receive`/`sent`/`disconnection`，回调 `fn(sock, ...)`。
- `createServer:listen([port][, ip], cb)`：accept 后回调 `fn(client_sock)`；UDP `listen([port][, ip])`、`send(port, ip, data)`，`receive` 回调 `fn(data, port, ip)`。
- 所有 Lua userdata 在主线程创建，后台任务仅投递纯 C 事件。

### `websocket`
- 常量 `TEXT(1)`、`BINARY(2)`；`createClient()`、`config(params)`、`connect(url)`、`on(event, fn)`、`send(message[, opcode])`、`close()`。
- 事件 `connection`/`receive`/`close`，回调 `fn(client[, data[, opcode]])`；支持 PING/PONG 与分片重组（≤64 KB）。
- 当前支持 `ws://`；`wss://` 显式报错（待接入 `esp-tls`）。

### `mqtt`
- `mqtt.Client(clientid, keepalive[, username[, password[, cleansession]]])`
- `client:on(event, fn)`、`connect(host[, port[, secure[, autoreconnect]]][, on_connect[, on_fail]])`、`publish(topic, payload, qos, retain[, cb])`、`subscribe(topic_or_table, qos_or_cb[, cb])`、`unsubscribe(topic_or_table[, cb])`、`lwt(topic, message[, qos[, retain]])`、`close()`。
- 事件 `connect`/`connfail`/`offline`/`message`/`suback`/`unsuback`/`puback`；`message` 回调 `fn(client, topic, payload)`；基于 ESP-IDF `mqtt` 组件。

## 5. `np` 与 `viper`

- `np` 数组下标 **1-based**：`array`/`zeros`/`empty`/`frombuffer`/`shape`/`to_table`/`fill`/`add`/`multiply`/`divide`/`sqrt`/`square`/`clip`/`where`/`sum`/`matmul`/`convolve2d`/`convolve`/`hanning`，以及 `np.fft.rfft`/`rfftfreq`。支持 `out` 原地输出与数组方法 `arr:shape()`/`arr:to_table()`/`arr:fill(v)`。
- `viper.buf(size)` 下标 **0-based**：`len()`、`get8/16/32/f32(index)`、`set8/16/32/f32(index, value)`。
- 精度注意：本固件 Lua `number` 为单精度浮点（float32），大于 2^24 的整数常量无法精确表示；需要精确 32 位数值时用 `set8`/`get8` 逐字节读写，或把常量控制在 2^24 以内。
- `viper.compile_c(source)` 显式报错（不提供假成功桩，与官方 `FluidPendant` 的 `pcall` 回退模式一致）。

## 6. 核心模块补齐（2026-12-27）

| 模块 | 补齐内容 |
|---|---|
| `sjson` | 流式 `sjson.encoder(value[, opts]) -> encoder:read([size])`、`sjson.decoder([opts]) -> decoder:write(chunk)/result()` |
| `time` | `getlocal()`、`set(sec[, usec])`、`cal2epoch(calendar)`、`settimezone(tz)`、`initntp([server])`、`ntpenabled()`、`ntpstop()`（SNTP） |
| `file` | `rmdir(path)`、真实 `close([fd])`（无参关闭最近打开的 fd）；原有 `open/read/readline/write/writeline/seek/flush/exists/list/mkdir/remove/rename/listdir/stat/getcontents/putcontents` |
| `key` | `key.off(code, type)` 按事件类型精确解绑（位掩码过滤）；`key` 表同时注册别名 `keys` |
| `sys` | 原有 `version/usage/setbrightness/getbrightness/setled/getled/setcpufreq/getcpufreq`，新增 `getvolume/setvolume`（对应 `GET/POST /audio/api/settings`） |
| `httpd` | `start/stop/static/dynamic/unregister` + `INDEX_NONE`，`app.route_base()` = `/<app-id>`；`app.list()` / `app.current()` 返回的表含 `allow_webui`（来自 `app.info` 文件），配合 `/api/webui?id=<app>` 的 `live` 判定 WebUI 是否就绪 |

**WebUI 契约（2026-12-28）**：App 的 `app.info` 中 `allow_webui = true` 声明具备 WebUI 能力；`httpd.dynamic()` 注册 `app.route_base() .. "/"` 及子路由后，`GET /api/webui?id=<app>` 的 `live=true` 表示后台可立即打开，前端「管理」按钮据此自动启动并直达 `/<app-id>/`（无 `/admin`）；`GET /api/webui` 的 `webui_apps` / `live_apps` 为向后兼容追加字段，详见 [`CLOCTECK-HTTP-COMPAT.md`](CLOCTECK-HTTP-COMPAT.md) §3.1。

## 7. 实现要点与历史记录

- 2026-12-26：`sjson.decode` 递归下降解析（含 `\uXXXX`）；`httpd` 通配路由 + 64 条 Lua 路由表；`file:read(n)` 4 MB 上限与短读循环；`i2s` 纯常量表以走官方 `microphone.lua` 的 `unavailable` 降级；Lua VM 分代 GC + 启动入口 10 s 预算。
- 2026-12-27：统一异步事件总线（`hc_lua_msg_post/poll` 与 `hc_lua_net_poll`），后台任务只投递纯 C 事件，Lua userdata 与回调全部在主线程执行；`http` 异步回调通过 VM token 防跨 App 误投递。

## 7.5 HoloCubic OS 超集 API（2026-12-28 新增）

ClocTeck 原模块名与签名全部不变；新增全局 `hc` 与 `layout` 构成 Open API 超集（`hc.api_level() == "clocteck-superset-1"`）。

### `hc` 系统能力模块

| 函数 | 返回 | 说明 |
|---|---|---|
| `hc.version()` | string | `"1.0.0"` |
| `hc.api_level()` | string | `"clocteck-superset-1"` |
| `hc.board()` | string | 板级 profile 名（如 `waveshare-lcd13-prism`、`qemu-esp32s3-rgb`） |
| `hc.traits()` | table | `board, logic_w, logic_h, phys_w, phys_h, safe_x, safe_y, safe_w, safe_h, scale_x, scale_y, has_prism, passthrough, fit` |
| `hc.safe_area()` | 4 个 integer | `safe_x, safe_y, safe_w, safe_h`；对应 HTTP `/api/traits` |

### `layout` 约束布局（底层 Amoeba Cassowary + 高层声明式）

- 底层完整注册 Amoeba Lua 绑定：`layout.new(auto_update)`、`solver:var(name)`、`solver:constraint()`、`solver:add(c)`、`var:value()`、强度 `layout.weak/medium/strong/required` 与关系 `==/<=/>=`。
- 高层 `layout.solve(spec) -> { [name] = {x, y, w, h}, ... }`：
  - `spec.width/height` 覆盖环境尺寸（默认取 `safe_area`）；
  - `spec.views[name]` 支持锚点 `left/right/top/bottom/width/height/center_x/center_y`，值为数字、`"50%"` 或 `"safe.left + 12"` / `"header.bottom + 10"` / `"footer.top - 10"` 形式的相对表达式；
  - 单 view 可设 `strength = "weak"|"medium"|"strong"|"required"`（默认 required）；
  - 自动附加弱约束保证在安全区内，冲突时优先退让弱约束。
- 也可能通过 `layout.traits()` / `layout.safe_area()` / `layout.version()` 查询显示能力（与 `hc` 同义）。

示例见 `sim/sd/apps/AdaptiveLayout/main.lua`：底层求解 `b = a + 5 = 15.0`，高层把 `header/footer/hero` 绑定到 `safe.*`；在 QEMU 240×240 与 320×240 逻辑缩放两档均通过。

### `app` 生命周期超集钩子与恢复字段（2026-12-28 新增）

ClocTeck 原有 `app.list()` / `app.current()` / `app.route_base()` / `APP.stop(reason)` 语义不变，仅追加字段与可选钩子：

| API | 说明 |
|---|---|
| `app.on("pause", fn)` | 前台即将冻结（切走或 HOME 长按退到图标界面）时调用；适合停止动画、记录时间戳。之后 VM 与私有视图常驻 PSRAM，不调度、不派发事件与异步回调 |
| `app.on("restore", fn)` | 从 FROZEN 缓存恢复且已原子切回视图时调用；适合条件刷新（如天气仅在缓存过期时异步请求） |
| `app.on("resume", fn)` | 恢复后继续调度时调用，位于 `restore` 之后 |
| `app.list()` / `app.current()` 的 `cached` | bool：该 App 是否存在 FROZEN 实例可秒恢复 |
| `app.list()` / `app.current()` 的 `frozen` | bool：该 App 当前是否处于冻结态 |

- 三钩子均为可选超集，老 App 不实现时固件状态机照常工作；真正销毁（LRU 淘汰 / 服务停止 / 退出）仍调用 `APP.stop("exit")`。
- 异步 `http.get(url, {timeout=5000}, cb)` 等回调按 VM owner token 路由：冻结期间暂存队列，恢复后再投递，不跨 App 误投。
- 设计与实测见 [`APP-RESUME-DESIGN.md`](APP-RESUME-DESIGN.md) 与 [`APP-SWITCH-PERF.md`](APP-SWITCH-PERF.md)。

## 8. 历史模拟器说明

早期 Python 桌面模拟器（`sim/lua_api.py` 中的 `STUB = true` 模块）已弃用，其 `test_e2e.py` 与 `selftest` 断言仅对应历史代码，**不再代表固件状态**；固件/App 验收一律走 QEMU 或真机（见 [`CONTRIBUTING.md`](CONTRIBUTING.md) §5）。
