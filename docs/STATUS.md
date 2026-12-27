# 实现状态单一真源（STATUS）

> **维护铁律**：任何代码、后台、交互、配置或 App 改动后，必须在同一轮同步更新本文件与对应专题文档，不等用户询问。规范见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
> 最后同步：**2026-12-27**（产品网站截图按棱镜视角重抓并固化抓屏工具）

---

## 1. 板级与运行时

| 项 | 状态 | 备注 |
|---|---|---|
| 板级 profile：微雪 ESP32-S3-LCD-1.3-C 棱镜版 | ✅ 真机跑通 | R16N8：16 MB Flash + 8 MB OPI PSRAM，240×240 ST7789V2 SPI（SCK40/MOSI41/DC38/CS39/RES42/BL20，40 MHz），棱镜 `MADCTL=0x88`/`yoff=80`/`INVON` |
| QMI8658 (0x6B, SDA47/SCL48)、WS2812 (GPIO15)、TF 卡 `/sd`、片上回退 | ✅ | 50 Hz IMU 采样 + 25 Hz `HC_EV_IMU`；影子帧缓冲 `/api/screenshot` BMP565 |
| QEMU 硬件级模拟 | ✅ | `esp_develop_9.2.2_20261109`，`open_eth` + `hostfwd tcp::8080-:80`；见 [`QEMU-VERIFY.md`](QEMU-VERIFY.md) |
| 多板 profile / 逻辑 320×240 缩放层 | 🟡 设计中 | 见 [`MULTI-BOARD-R16N8.md`](MULTI-BOARD-R16N8.md) |
| Python 模拟器 | ❌ 已弃用 | 仅留历史契约审计资料，**不作为验收手段** |

## 2. 交互定稿（QMI8658 等效输入）

- App 内左/右倾只投递 LEFT/RIGHT 方向键，**不切 App**。
- 前倾保持 ≥2500 ms = HOME 长按 → 固件统一退出前台 App，退回并定位刚退出 App 的图标。
- 图标界面左右摇切图标；短前倾（HOME 专用角）= 启动选中 App。
- 后台可配：`fwd/back/left/right/exit/home/guard/long_ms/tap_g/tap_count/flip/reset`，NVS `"hc_input"` 持久化。默认 `fwd=25° back=35° left=30° right=30° exit=14° home=40° guard=15° long_ms=2500`。
- `|pitch| >= guard` 时抑制 HOME，倾斜期间不做敲击识别，避免摇图标误进 App。

## 3. HTTP 契约实现矩阵

### 3.1 ClocTeck 公开契约

| 路由 | 状态 | 说明 |
|---|---|---|
| `/api/system/fs/list\|stat\|upload(PUT/POST)\|mkdir\|rename\|remove\|rmdir` | ✅ | 固件原生文件 API，路径 `/sd` 沙箱、自动建父目录 |
| `/audio/api/settings`（GET/POST `?volume=`） | ✅ **2026-12-27 新增** | NVS `"hc_audio"/"volume"` 持久化，默认 35 |
| `/devtools/`、`/codeeditor/` → 302 | ✅ | 内建设备级控制台（非官方 devtools service 页面） |
| `/devtools/api/*`（官方 devtools App 16 条路由） | 🟡 未实现 | 页面层已有等价文件管理；可在后续部署官方 `devtools` Lua service 补齐 |
| App WebUI `/<app-id>/...` | ✅ | Lua `httpd.dynamic` + `app.route_base()`；固件不内置特定 App 后台 |
| 控制台 `/`、`/devtools/` 手机端适配 | ✅ **2026-12-27** | 参考 ClocTeck DevTools 浅色触控规范：`viewport-fit=cover` / 安全区、≤720px 底部标签栏、App/文件卡片化、44px 触控、16px 输入防 iOS 缩放、底部 sheet 替代 `prompt/confirm`；桌面保持三列表格对齐 |
| `/api/webui` | ✅ 本固件扩展 | 返回当前已注册 Lua 路由表与 `foreground` |

### 3.2 本固件扩展

`/api/info`、`/api/apps`、`/api/launch`、`/api/stop`、`/api/rescan`、`/api/wifi`、`/api/screenshot`、`/api/panel`、`/api/imu`、`/api/input`、`/api/system/fs/read`。

差异：单文件上传上限 8 MB（ClocTeck 64 MB TF 卡）；无鉴权（仅局域网/SoftAP 可达）。

## 4. Lua 模块与签名兼容（对照官方 `README_LUA.md`）

| 模块 | 状态 | 签名/能力说明 |
|---|---|---|
| `app` `key` `tmr` `sjson` `time` `file` `sys` `zlib` `imu` `httpd` | ✅ | 其中 `sjson` 补齐流式 `encoder`/`decoder`；`time` 补齐 `getlocal/cal2epoch/set/settimezone/initntp/ntpenabled/ntpstop`；`file` 补齐 `rmdir` 与真实 `close([fd])`；`key.off(code, type)` 精确解绑；`sys` 新增 `getvolume/setvolume` |
| `http` | ✅ **2026-12-27 重构** | 对齐官方 `get/post/put/delete/request/createConnection`，支持 `options(headers/timeout/bufsz/max_redirects/cert)`、同步 `code, body, headers` 与异步 `callback(code, body, headers)`；保留旧 `http.get(url, timeout_ms) -> body, status` 兼容 |
| `wifi` | ✅ **2026-12-27 实装** | `mode/start/stop/getmode/getchannel/sta.{config,connect,disconnect,getip,getmac,scan,on}/ap.{config,getip,on}`，事件经异步总线派发 `fn(ev, info)` |
| `net` | ✅ **2026-12-27 实装** | `createConnection/createServer/createUDPSocket/dns.resolve`；TCP/UDP 收发、事件 `connection/receive/sent/disconnection`，UDP `receive(data, port, ip)`，DNS `resolve(host, cb)` |
| `websocket` | ✅ **2026-12-27 实装** | RFC6455 `ws://`：createClient/config/connect/on/send/close，事件 `connection/receive/close`；`wss://` 显式拒绝（待 TLS） |
| `mqtt` | ✅ **2026-12-27 实装** | 基于 ESP-IDF `mqtt` 组件：Client/on/connect/publish/subscribe/unsubscribe/lwt/close，7 类事件 |
| `np` | ✅ **2026-12-27 实装** | 纯 C 数组计算：array/zeros/empty/frombuffer/shape/to_table/fill/add/multiply/divide/sqrt/square/clip/where/sum/matmul/convolve2d/convolve/hanning/fft.rfft/fft.rfftfreq |
| `viper.buf` | ✅ **2026-12-27 实装** | 0-based `len/get8/16/32/f32/set8/16/32/f32`；注意 Lua `number` 为 float32，大于 2^24 的整数需用 `set8/get8` 逐字节读写 |
| `viper.compile_c` | ❌ 不可用 | 需 Xtensa 机器码编译器；显式报错，不做「假成功」桩 |
| `nes` | ❌ 不可用 | 需移植完整 NES 模拟器，非当前生态核心；显式不可用 |
| `i2s` | ⚠️ 仅常量表 | 当前板无音频麦克风/I2S DAC，保持不可用降级路径，避免 App 误判 |

## 5. STUB 可行性评估（回答「纯 STUB 能实现吗」）

| 原 STUB | 可行性 | 结论 |
|---|---|---|
| `wifi` | 高：HAL 已有完整 esp_wifi/esp_netif | ✅ 本轮实装 |
| `net` | 高：lwIP BSD socket + FreeRTOS 任务 | ✅ 本轮实装 |
| `websocket` | 中：RFC6455 握手+帧解析约 300 行 | ✅ 本轮实装 `ws://`；`wss://` 待 TLS |
| `mqtt` | 高：ESP-IDF 内置 `mqtt` 组件 | ✅ 本轮实装 |
| `np` | 高：纯 C 数值计算，无需 ESP-DSP | ✅ 本轮实装常用子集 |
| `viper.buf` | 高：原始字节缓冲 | ✅ 本轮实装 |
| `viper.compile_c` | 低：运行时 C→Xtensa 机器码编译 | ❌ 成本过高且官方 App 实际未调用，显式不可用 |
| `nes` | 低：模拟器+ROM+音频+手柄 | ❌ 可选生态插件，不在核心运行时内 |
| `i2s` | 硬件依赖 | ⚠️ 板级无麦克风，需硬件扩展后实装 |

## 6. 应用生态

| App | 后台入口 | 状态 |
|---|---|---|
| `CyberAquarium` | `/CyberAquarium/`（官方 `web.lua`，14 条路由） | ✅ 240×240 适配，投食/设置/状态闭环 |
| `weather` | `/weather/`（`main.lua` + `admin.html`，3 条路由） | ✅ 真实 HTTP（Open-Meteo 默认 + 自定义接口），`allow_webui=true` |
| `MatrixRain` `ConwayLife` `2048` `clock` `hello` | 无 | ✅ 控制台不显示「管理」按钮 |

App 列表操作列固定三列「**启动 | 退出 | 管理**」，管理在第三列；无 WebUI 的 App 第三列留空；仅 `allow_webui=true` 且已注册 Lua 路由时按钮可点，直达 `/<app-id>/`。

## 7. 变更记录（最新在前）

- **2026-12-27 · 产品网站截图校正为棱镜视角**：`/api/screenshot` 导出的是影子帧缓冲原始 BMP565，因硬件设置 `MADCTL=0x88 / yoff=80 / INVON` 补偿棱镜，直接转 PNG 会上下颠倒；新增 `tools/capture_prism_shots.py` 在解析 BMP565 时做垂直翻转输出棱镜观察方向。按最新真机状态重抓 `website/assets/` 全部 6 张实拍（武汉 4.5°/Clear/60%、霓虹鱼缸投食前后、图标启动器 3/8 与 4/8、Hello HoloCubic），并同步修正网站文案与 40°/15° 默认阈值说明；1440px 与 390px 视口复验通过。

- **2026-12-27 · 手机端控制台 + Apple 风格产品网站（真机 390px 验收通过）**：内嵌控制台 `hc_http/web/index.html` 按 ClocTeck DevTools 触控规范重构（底部标签栏、卡片列表、原生 sheet、安全区、44px 触控、16px 输入），重新生成 `hc_http_web_html.h`（39 KB）并真机烧录；真机 390×844 验证应用/文件/系统切换、弹层、输入字号与 Weather「管理」直达 `/weather/` 全部通过。新增 `website/` 静态产品站（Apple 官网视觉规范 + ClocTeck 官网信息架构，全部屏幕图为真机实拍），1440px 与 390px 视口截图检查通过。

- **2026-12-27 · 生态级开源规范 + API 全面对齐（真机 13/13 验收通过）**：建立本文件、`ECOSYSTEM-VISION.md`、`CONTRIBUTING.md`、`REPOSITORY-LAYOUT.md`，重写 `README.md`；`http` 对齐官方签名（同步/异步/`createConnection`）；实装 `wifi/net/websocket/mqtt/np/viper.buf`；补齐 `sjson` 流式、`time` NTP、`file.rmdir/close`、`key.off(code,type)`、`/audio/api/settings` 与 `sys.getvolume/setvolume`。真机回归发现并修复 4 处缺陷：`http` options.headers 的 `lua_next` 栈失衡、`http.createConnection` 与 `net/websocket/mqtt` 元表绑定错位、`hc_net_check_ud()` 误返回栈索引导致 `LoadProhibited` 崩溃、异步 HTTP 队列满时 opts 泄漏；天气 App 官方签名强制刷新拉到武汉实况 `4.9°/Clear/59%/6.3 km/h`。
- 2026-12-27 · HOME 专用倾角（40°）与左右抗误触门限（15°），App 操作列固定三列对齐。
- 2026-12-27 · 移除固件 `/admin` 假后台，App WebUI 全部改由各 App Lua 路由提供，新增 `/api/webui`。
- 2026-12-27 · 分方向倾斜阈值可调并持久化（25/35/30/30/14°）。
- 2026-12-27 · 天气内置中文城市坐标表与自定义接口 gsub 转义修复、中文字体句柄修复。
