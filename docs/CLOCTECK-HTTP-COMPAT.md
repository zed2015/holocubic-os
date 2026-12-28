# ClocTeck HTTP 服务与网页端兼容（公开资料 + 实现状态）

## 1. 公开资料（2026-12-26 核对）

| 来源 | 能拿到什么 |
|---|---|
| `clocteck.com/pages/holocubic` | 官方规格：ESP32-S3、应用分辨率 **320×240**、Wi-Fi/BT、倾斜切 App + 背面 Home、无触控、Lua + LVGL 8.3 + C++ Host、固件版本 1.221、来源为稚晖君开源 HoloCubic |
| `github.com/clocteck/holocubic-apps` → `README.md` | 部署/调试文档：DevTools 页 `/devtools/`、固件原生文件 API `/api/system/fs/*`、DevTools API `/devtools/api/*`、上传流程、`curl` 示例（本文 §2 的来源） |
| `README_LUA.md` / `README_LVGL.md` | `httpd` 模块（`start/stop/static/dynamic/unregister`）、`app.route_base()`、`allow_webui`、`app.set_home_exit()`、`sys` 设备控制（含 `GET /audio/api/settings`、`POST /audio/api/settings?volume=35`） |
| `README_HOST_ABI.md` | C/C++ `.so` 模块 ABI、BLE ABI（与 HTTP 无关） |
| `clocteck.com/pages/holocubic-vibe-coding` | 安装流程：电脑与设备同局域网 → 用设备 IP 上传 App → 在设备上打开确认 |
| `clocteck.com/pages/holocubic-apps` | 应用中心 45 个 App（`devtools` 文件管理 111 KiB、`settings`、`wifi_guide` 等） |
| hackaday.io ClocTeck 项目页 | ESP32-S3 + 8 MiB PSRAM、SD 卡 App、320×240 |
| **未公开** | ClocTeck 硬件原理图/引脚表、固件源码（1.221 闭源）、`/api/apps` 之外的启动器控制 API、OTA/应用商店服务端协议、Wi-Fi 配网页具体路由 |

> 硬件结论：ClocTeck 版 HoloCubic 的引脚/屏幕驱动 IC 没有公开资料；可参考的开源硬件是原版 `peng-zhihui/HoloCubic`（ESP32-PICO-D4 + 240×240 ST7789，与 ClocTeck 版不是同一块板）。因此板级参数只能先做占位 profile，拿到实物/原理图后再填（见 `MULTI-BOARD-R16N8.md`）。

## 2. ClocTeck 公开的 HTTP 契约

### 2.1 固件原生文件 API（不依赖 DevTools 服务是否在跑）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/system/fs/list?path=/sd/apps` | 列目录 |
| GET | `/api/system/fs/stat?path=...` | 文件/目录元信息 |
| PUT | `/api/system/fs/upload?path=...` | 原始二进制 body 上传 |
| POST | `/api/system/fs/mkdir?path=...` | 建目录 |
| POST | `/api/system/fs/rename?from=...&to=...` | 重命名/移动 |
| DELETE | `/api/system/fs/remove?path=...` | 删文件 |
| DELETE | `/api/system/fs/rmdir?path=...` | 删空目录（无递归） |

约定：query 值需要 URL 编码；路径以 `/sd/...` 开头；上传后看响应里的 `entry.size` 或用 `stat/list` 核对；单文件上限 64 MB（TF 卡）。

### 2.2 DevTools 服务（App 级 WebUI，`devtools/package`）

- 页面入口 `/devtools/`（兼容路由 `/codeeditor/` 重定向到 `/devtools/`），功能：文件管理（浏览/预览/下载/上传/重命名/删除/建目录）、上传 App 到 `/sd/apps/<id>/`、**App update**（`/reload`）、DevRun 在线编辑 `/sd/apps/devrun/main.lua` 并运行。
- API 前缀 `/devtools/api`：`GET info|list|stat|read|apps|code/read`，`POST mkdir|rename|reload|code/save|code/run`，`PUT upload?path=&offset=&total=`（旧版 Lua 分块上传，慢），`DELETE remove|rmdir?recursive=1`。
- 读接口分块返回、浏览器下载走文件流；实现方式是 Lua `httpd.dynamic()` 注册路由（即不是固件写死）。

### 2.3 App WebUI 模型（Lua 侧）

- `httpd.start(cfg)` / `stop()` / `static(route, content_type)` / `dynamic(method, route, handler)` / `unregister(method, route)`。
- 响应表字段：`status`、`type`、`headers`、`body` 或 `getbody`；请求字段：`method`、`uri`、`query`、`headers`、`getbody()`。
- `app.route_base()` 返回当前 App 的 WebUI 前缀；底层通过「是否注册了 `route_base .. "/"` 首页路由」判断该 App 有没有 WebUI；`app.info` 文件里 `allow_webui = true` 声明该 App 具备 WebUI 能力（`/api/apps` 与 Lua `app.list()` / `app.current()` 均返回此字段）。
- 因此官方 App 的网页控制（赛博鱼缸投喂/选鱼、mp3_player/radio 网页管理、settings、wifi_guide）都是「Service 启动后注册 `/<app-id>/...` 路由」，不是固件内建页面；本固件 `/api/webui` 在此基础上向后兼容扩展了按 App 维度的能力清单（见 §3.1）。

## 3. 本固件实现状态

### 已实现（2026-12-28 更新；状态单一真源见 [`STATUS.md`](STATUS.md)）

| 项 | 位置 | 状态 |
|---|---|---|
| `/api/system/fs/list`（`path=`，兼容旧 `dir=`，条目带 `mtime`） | `hc_http.c` | ✅ |
| `/api/system/fs/stat`（返回 `path/size/is_dir/mtime` + `entry{...}`） | `hc_http.c` | ✅ |
| `/api/system/fs/upload`：**PUT** raw body（ClocTeck 原生）+ 保留旧 **POST** | `hc_http.c` | ✅ |
| `/api/system/fs/mkdir` / `rename`（兼容 `path/new_path`） / `remove` / `rmdir`（仅空目录） | `hc_http.c` | ✅ |
| `GET/POST /audio/api/settings`（`?volume=0..100`，NVS `"hc_audio"/"volume"`） | `hc_http.c` + `hc_lua_bindings.c` | ✅ 2026-12-27 |
| `GET /api/webui`：原有 `ok/foreground/routes` 保留；2026-12-28 向后兼容扩展 `webui_apps`/`live_apps` 与 `?id=<app>` 查询（见 §3.1） | `hc_http_lua.c` + `hc_http.c` | ✅ 2026-12-27 新增，2026-12-28 扩展 |
| 内置网页控制台 `GET /`、`GET /devtools/`，`/codeeditor/` → 302 `/devtools/`；**不含 `/admin/*` 假后台**，App 列表直达 `/<app-id>/`；手机端适配（ClocTeck DevTools 浅色触控规范）；2026-12-28 修复「管理」按钮全灰并支持自动启动后直达 | `hc_http/web/index.html` + `tools/gen_http_web.py` 内嵌 | ✅ 真机验收通过（2026-12-28） |
| 旧管理接口 `/api/apps`、`/api/launch`(`/launch`)、`/api/stop`、`/api/rescan`(`/rescan`)、`/api/info`(`/info`) | `hc_http.c` | ✅ 保留 |
| 真机抓图 `GET /api/screenshot`：返回 240×240 16bpp BMP565（`BI_BITFIELDS`，由 LVGL flush 旁路维护 PSRAM 影子帧缓冲，逐区域累积以支持局部刷新；QEMU 直读 VRAM） | `hc_http.c` + `hc_hal.c` | ✅ 本固件扩展，用于无回读通道的 ST7789V2 屏幕调试 |
| 调屏 `GET /api/panel[?madctl=0x88&yoff=80&inv=1]`：运行时改 ST7789 MADCTL / 行偏移 / 反色，返回当前参数 | `hc_http.c` + `hc_hal.c` | ✅ 本固件扩展，棱镜/无棱镜对屏无需重烧 |
| Wi-Fi 配网闭环：`GET /api/wifi`（扩展 `mode/ap/sta/ip/ssid/saved_ssid/ap_ssid/ap_ip/hostname/state/provisioning/smartconfig/ap_persist/reconnect_tries`）、`POST /api/wifi`（JSON/表单，支持 `async=1` 后台连接）、`GET /api/wifi/scan`（附近 AP）、`POST /api/wifi/provision`（进入/退出配网态、可选 SmartConfig）、`POST /api/wifi/forget`（清凭据回 SoftAP）、`POST /api/wifi/smartconfig`、`POST /api/wifi/ap`（AP 常开开关） | `hc_http.c` + `hc_hal.c`（`hc_hal_wifi_tick()` 接入 `main.c`） | ✅ 2026-12-27 全量落地；手机端扫描选网向导 + 屏幕配网卡片/二维码；mDNS `holocubic-XXXX.local`；错误密码/断线自动回退 SoftAP |
| 桌面孪生与契约门禁：`sim/admin_http.py` 同步 19 条路由，`tools/contract_check.py` 支持 PUT/DELETE | `sim/`、`tools/` | ✅ 5/5 |
| 回归：`unittest` 23/23（新增 `sim/tests/test_http_fs.py` 3 项） | `sim/tests/` | ✅ |

网页控制台功能：应用（列表/启动/退出/重扫/管理）、文件（浏览 `/sd`、新建目录、多文件上传走 `PUT /api/system/fs/upload`、重命名、删除文件/空目录）、系统（`/api/info` 实时刷新 + 接口速查）。控制台 HTML（`web/index.html` 约 50 KB）由 `tools/gen_http_web.py` 生成 `src/hc_http_web_html.h` 随固件内嵌，无外部依赖。

### 3.1 `GET /api/webui` 向后兼容扩展（2026-12-28）

原有 `ok`、`foreground`、`routes` 字段与类型全部保留，仅追加按 App 维度的清单，旧调用方无需改动。

| 形式 | 返回字段 | 说明 |
|---|---|---|
| `GET /api/webui` | `ok`, `foreground`, `routes`（原样保留）+ `webui_apps`, `live_apps` | `webui_apps`：`app.info` 声明 `allow_webui = true` 的 App id 数组；`live_apps`：当前已注册 Lua httpd 路由（匹配 `/<id>` 或 `/<id>/...`，按分隔符精确匹配避免前缀误命中）的 App id 数组 |
| `GET /api/webui?id=<app>` | `ok`, `id`, `foreground`, `allow_webui`, `live`, `url`, `routes` | App 不存在返回 `404 {"ok":false,"err":"app not found"}`；`allow_webui` 来自 `app.info`；`live` 表示 `route_base()` 首页路由已注册；`url` 恒为 `/<app-id>/`；`routes` 为该 App 的活动路由数组 |

配套前端行为：App 列表操作列固定「启动 | 退出 | 管理」三列；有 `allow_webui` 或已注册路由的 App 显示可点的「管理」按钮（不再因未运行而置灰），点击先查 `?id=<app>`，若 `live=false` 则自动 `POST /api/launch?id=<app>` 并轮询至 `live=true`，随后直达 `/<app-id>/`（无 `/admin`）；无 WebUI 路由的 App 第三列留空。当前 `CyberAquarium`、`weather` 有 WebUI 路由。

| Lua `httpd` 模块（`start/stop/static/dynamic/unregister/INDEX_NONE`） | `hc_http/src/hc_http_lua.c` + `hc_http.c` 通配路由 | ✅ 2026-12-26 |
| `/<app-id>/...` App WebUI 路由（`app.route_base()` 返回真实 `/<id>`，64 条动态路由表，请求经主循环队列回调 Lua handler） | `hc_http_lua.c`、`hc_appmgr.c` | ✅ 2026-12-26 |
| `sjson.decode` 递归下降 JSON 解析（含 `\uXXXX`/转义/数组/对象/浮点） | `hc_lua_bindings.c` | ✅ 2026-12-26（官方 App POST `/feed`、`/settings` 依赖） |

**生态闭环实测（QEMU + `open_eth`，`hostfwd tcp::8080-:80`）**：官方 `CyberAquarium`（v1.3.36，240×240 适配）启动后注册 14 条 `/CyberAquarium/...` 路由；`GET /CyberAquarium/` 返回控制页、`GET /CyberAquarium/state` 返回帧数/FPS/鱼数/token、`POST /CyberAquarium/feed` 校验 token 后 `feeds+1/food+2`、`POST /CyberAquarium/settings` 切换 style 1↔4 并写 `settings.*.json`；固件原生 `/devtools/`、`/api/info`、`/api/apps`、`/api/system/fs/*` 同时可用。

### 3.2 本轮契约复核（2026-12-28，无 HTTP 契约变更）

- `/api/info` 的 `version="1.0.0-holocubic-os"`、`api_level="clocteck-superset-1"` 改由 `hc_core.h` 的 `HC_VERSION` / `HC_API_LEVEL` 单一真源拼装，**对外值不变**；`/api/traits` 同步复用 `HC_API_LEVEL`。
- `GET /api/imu` 与 launcher 配网屏的 QEMU 分支改用 `hc_board` 能力位，响应结构不变。
- `POST /api/launch?id=<app>` 路由与返回不变；内部前台切换由「停止旧 App 并刷黑」改为「冻结旧 App + 原子切屏」，切回 FROZEN 实例秒恢复（见 [`APP-RESUME-DESIGN.md`](APP-RESUME-DESIGN.md)）。
- 真机复核：`/api/info` `last_error=""`；`/api/webui` 与 `?id=weather` 在天气前台时 `live=true`、`/weather/` 200；天气 App 改异步 `http.get` 后，HTTP 抓取期间 `/api/screenshot` 持续响应无阻塞。

### 未实现（下一步）

| 项 | 说明 | 计划 |
|---|---|---|
| DevTools `/devtools/api/*` | 官方是 `devtools` App 用 Lua `httpd` 实现，我们在页面层已提供等价的文件管理；API 级兼容（`info/list/stat/read/apps/code/*/upload`） | 用内建 Lua service 或固件路由补齐；`read` 分块、`upload` 分块、`rmdir?recursive=1` |
| `websocket` 的 `wss://` TLS 传输 | 当前实装 `ws://` 完整 RFC6455；`wss://` 显式拒绝 | 接入 `esp-tls` 客户端 |
| 官方 App 的网页控制（鱼缸投喂、音乐/电台网页管理、天气配置） | `httpd`、`http`、`wifi`、`net`、`websocket`、`mqtt` **均已实装**；鱼缸与天气已跑通 | 逐个部署剩余官方 App 验收 |
| Settings WebUI / 应用中心（Cubic Store） | ClocTeck 未公开协议；Wi-Fi 配网闭环已按自有接口全量落地（见 `WIFI-PROVISIONING-PLAN.md`） | 保持自有接口，不臆造 ClocTeck 私有接口 |
| OTA 固件更新 | ClocTeck 未公开 | 不做兼容承诺 |

### 与 ClocTeck 的已知差异

- 单文件上传上限：ClocTeck 64 MB（TF 卡）；本固件 `HC_HTTP_UPLOAD_MAX = 8 MB`（无卡时内部 FATFS 仅 ~6 MB）。官方大包（如 CyberAquarium 4.19 MiB）在 8 MB 内可通过；接 TF 卡后可上调。
- 认证：ClocTeck `/api/system/fs` 公开文档未描述鉴权（同局域网可访问）；本固件同样未加鉴权，仅在 STA 局域网/SoftAP 下可达，后续可加可选 token。
- 响应结构：ClocTeck 文档只明确了上传响应带 `entry.size`；我们的 `entry` 为 `{name,path,size,is_dir,mtime}`，并额外保留旧顶层字段 `path/size/is_dir/mtime`，`list` 返回数组。

## 4. 怎么用

```bash
# 首次上电：连 SoftAP HoloCubic-XXXX → http://192.168.4.1/
# STA 后：浏览器打开 http://<设备IP>/  或  http://<设备IP>/devtools/

IP=192.168.1.50
curl "http://$IP/api/system/fs/list?path=/sd/apps"
curl -X POST "http://$IP/api/system/fs/mkdir?path=/sd/apps/hello"
curl -X PUT --data-binary @hello/main.lua "http://$IP/api/system/fs/upload?path=/sd/apps/hello/main.lua"
curl -X PUT --data-binary @hello/app.info "http://$IP/api/system/fs/upload?path=/sd/apps/hello/app.info"
curl -X POST "http://$IP/api/rescan"
curl -X POST "http://$IP/api/launch?id=hello"
curl "http://$IP/api/info"
curl "http://$IP/api/webui?id=weather"       # 查询 App WebUI 能力与活动路由
curl -X DELETE "http://$IP/api/system/fs/remove?path=/sd/apps/hello/main.lua"
```

> QEMU 构建现已有 `open_eth` 虚拟网卡与 `-nic user,hostfwd=tcp::8080-:80`，`hc_http_start()` 正常启动，可直接用 `curl http://127.0.0.1:8080/...` 验证完整 HTTP + App WebUI 闭环（见 `QEMU-VERIFY.md`）；桌面孪生 `sim/admin_http.py` 仅作历史契约门禁。
