# 实现状态单一真源（STATUS）

> **维护铁律**：任何代码、后台、交互、配置或 App 改动后，必须在同一轮同步更新本文件与对应专题文档，不等用户询问。规范见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
> 最后同步：**2026-12-28**（iOS 式分层架构落地：`hc_board` 板级 profile + `hc_display` 逻辑/物理缩放与 safeArea + `hc_layout` Cassowary 约束求解器 + `hc`/`layout` Lua 超集 API；QEMU 240×240 直通与 320×240 letterbox 双模式实测通过）

---

## 1. 板级与运行时

| 项 | 状态 | 备注 |
|---|---|---|
| 板级 profile：微雪 ESP32-S3-LCD-1.3-C 棱镜版 | ✅ 真机跑通 | R16N8：16 MB Flash + 8 MB OPI PSRAM，240×240 ST7789V2 SPI（SCK40/MOSI41/DC38/CS39/RES42/BL20，40 MHz），棱镜 `MADCTL=0x88`/`yoff=80`/`INVON` |
| QMI8658 (0x6B, SDA47/SCL48)、WS2812 (GPIO15)、TF 卡 `/sd`、片上回退 | ✅ | 50 Hz IMU 采样 + 25 Hz `HC_EV_IMU`；影子帧缓冲 `/api/screenshot` BMP565 |
| QEMU 硬件级模拟 | ✅ | `esp_develop_9.2.2_20261109`，`open_eth` + `hostfwd tcp::8080-:80`；见 [`QEMU-VERIFY.md`](QEMU-VERIFY.md) |
| 板级 profile 层 `hc_board` | ✅ 已落地 | 编译期单一真源（微雪棱镜 / ClocTeck 320×240 / QEMU RGB / Generic R16N8），`Kconfig` 可选逻辑画布与 fit 策略；`hc_hal.h` 保留兼容别名 |
| 显示抽象层 `hc_display` | ✅ QEMU 双模式验收 | traits（logic/phys/viewport/safeArea/scale/fit/prism/passthrough）、正逆坐标统一映射、定点最近邻 letterbox 缩放 + 一行缓冲；320×240→240×240（0.75×、上下 30px 黑边）QEMU 实拍通过 |
| 约束布局层 `hc_layout`（Amoeba/Cassowary） | ✅ QEMU 验收 | MIT 单文件求解器（Auto Layout 同源算法），Lua `layout.new/constraint/solve` + 声明式锚点 + `hc.traits/api_level/safe_area`；见 [`LUA-API.md`](LUA-API.md) |
| 多板适配进展 | 🟡 Tier 2 完成、Tier 3 待硬件 | 逻辑缩放与 trait 协商已具备；ClocTeck 实物引脚/SH8601 驱动待校验，见 [`MULTI-BOARD-R16N8.md`](MULTI-BOARD-R16N8.md) |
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

`/api/info`、`/api/apps`、`/api/launch`、`/api/stop`、`/api/rescan`、`/api/screenshot`、`/api/panel`、`/api/imu`、`/api/input`、`/api/system/fs/read`、`/api/traits`（**2026-12-28 新增**：Open API 超集契约，暴露 `api_level="clocteck-superset-1"`、board、logic/physical/viewport/safe_area/scale/fit/has_prism/passthrough；`/api/info` 同步返回 `version`/`api_level`/`board`/`logic_w/h`/`phys_w/h`）。

**Wi-Fi 配网闭环（2026-12-27 全量落地，详见 [`WIFI-PROVISIONING-PLAN.md`](WIFI-PROVISIONING-PLAN.md)）**：

| 路由 | 说明 |
|---|---|
| `GET /api/wifi` | 扩展 `mode/ap/sta/ip/ssid/saved_ssid/ap_ssid/ap_ip/hostname/state/provisioning/smartconfig/ap_persist/reconnect_tries`，保留旧字段 |
| `GET /api/wifi/scan` | 附近 AP 列表（`ssid/rssi/auth/channel`，PSRAM 缓冲，上限 24） |
| `POST /api/wifi` | JSON/表单，新增 `async=1` 后台连接并轮询状态 |
| `POST /api/wifi/provision` | `{"enable":true\|false}` 显式进出配网态（APSTA + 目标 SSID 过滤） |
| `POST /api/wifi/forget` | 清 NVS `"hc_wifi"` 凭据、回 SoftAP 配网态 |
| `POST /api/wifi/smartconfig` / `POST /api/wifi/ap` | SmartConfig 嗅探开关、STA 连上后 SoftAP 常开开关（默认 30 s 后关） |

状态机：`UNPROVISIONED → PROVISIONING → CONNECTED`，断线 `OFFLINE_RETRY`（3→5→10→15 s 退避，连续 6 次失败自动回退 SoftAP），用户主动重配 `REPROVISION`；mDNS `holocubic-XXXX.local`；手机控制台扫描选网向导；屏幕在配网态显示热点名+二维码+`192.168.4.1`，连上后显示新 IP+二维码 12 s 再回图标轮播（`LV_USE_QRCODE=1`）。LAN 侧会改变 Wi-Fi 模式的操作（重配/忘记/开 SoftAP/SmartConfig 启停）统一通过 400 ms 延迟动作队列交由 `hc_hal_wifi_tick()` 执行，保证 HTTP 响应先落地；HTTP 大缓冲、扫描记录、mDNS 均允许 PSRAM，LCD 双缓冲 24 行，`CONFIG_SPIRAM_MALLOC_RESERVE_INTERNAL=98304` 为 Wi-Fi beacon DMA 保留内部 RAM。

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

## 6.5 iOS 式分层与 Open API 超集（2026-12-28 落地）

| 层 | 组件 | 职责 | 借鉴 iOS 的概念 |
|---|---|---|---|
| L1.5 | `hc_board` | 板级不可变 profile（物理/逻辑尺寸、引脚、LCD 控制器、棱镜、IMU/按键、fit） | Device / Board Profile |
| L2.5 | `hc_display` | traits、safeArea、正逆坐标统一映射、定点最近邻 letterbox/crop/stretch flush | Point × scale、Safe Area、坐标转换 |
| L3.5 | `hc_layout` | Amoeba Cassowary 约束求解器 + 声明式锚点求解（`layout.solve`） | Auto Layout（同源 Cassowary 算法） |
| L4 | `hc`/`layout` Lua + `/api/traits` | `hc.traits/api_level/version/safe_area`、`layout.new/constraint/solve` | Trait Collection / 能力协商 |

分层依赖单向：`hc_display → hc_board`，`hc_hal → hc_display/hc_board`，`hc_layout → hc_display/hc_board`；板级 MADCTL/yoff/INVON 永不泄漏到 App。ClocTeck 原模块签名全部保持不变，新增 `hc`/`layout` 与 `/api/traits` 构成超集（`clocteck-superset-1`）。示例 App `sim/sd/apps/AdaptiveLayout/` 演示底层求解器 + 高层锚点绑定 safeArea。

## 7. 变更记录（最新在前）

- **2026-12-28 · iOS 式分层架构与 Open API 超集（QEMU 双模式实测通过）**：新增 `hc_board`/`hc_display`/`hc_layout` 三个组件，引入 MIT 许可的 Amoeba（Cassowary）约束求解器与 `hc`/`layout` Lua 超集 API、`/api/traits`；`hc_hal` 的 display flush 与截图统一经显示抽象层。QEMU 实测发现并修复 3 处缺陷：Amoeba `am_addconstant` 在关系之后为右手项（`hc_layout_eq` 多取负号）、`hc_layout_anchor_terms` 对 `safe`/`env` 目标漏构造 LHS 且未传表达式 offset、`hc_board.h` 未包含 `sdkconfig.h` 致 Kconfig 选项编译期不可见；另修正 `Kconfig` 的 `HC_DISPLAY_SCALE_DEMO` 依赖并给 QEMU 非直通路径加整帧聚合（虚拟 RGB 驱动不支持逐行 draw_bitmap）。240×240 直通与 320×240 letterbox 缩放两档均验证 `/api/traits`、`AdaptiveLayout` 求解与实拍画面；真机固件编译通过（`0x23da90`，44% 余量），详见 [`ARCHITECTURE.md`](ARCHITECTURE.md)、[`QEMU-VERIFY.md`](QEMU-VERIFY.md)。
- **2026-12-28 · 官网新增 Apple 式分层配网流程**：`website/` 新增 `#setup` 完整叙事章节（概览四步条 `#setup` → 设备/手机双屏交互分步 `#setup-steps` → 关键能力三栏 `#setup-highlights` → `<details>` 渐进披露技术细节与 API `#setup-details`），全局导航与移动菜单加「配网」入口，开发者安装步骤与页脚链接指向配网指南；新增真机棱镜视角实拍 `assets/setup-wifi.png`；桌面 1440px 与移动 500px 视口及步骤切换交互截图验证通过，并发布至公开仓库 `zed2015/holocubic-os`。
- **2026-12-27 · 新设备 Wi-Fi 配网闭环全量落地并真机验收通过**：HAL/HTTP/手机控制台/屏幕二维码 P0+P1+P2 全部实装并烧录（固件 `0x22d875`）：扫描选网、异步连接与轮询、错误密码回退 SoftAP、忘记网络、SmartConfig、AP 常开开关、mDNS、屏幕 `SETUP WIFI` 二维码与连接 IP 提示；验收 9/9 通过，核心 HTTP 接口全部 200，详见 [`WIFI-PROVISIONING-PLAN.md`](WIFI-PROVISIONING-PLAN.md) 第 8 节。期间修复内部 RAM/mDNS 崩溃、SoftAP beacon DMA 失败、LAN 配网 HTTP socket 被重置、SmartConfig 停启与 forget 延迟判断等问题。
- **2026-12-27 · 主线固件推送私有仓库 + 配网闭环方案**：主线工程推送至私有仓库 `zed2015/holocubic-os-fw`（master，339 文件，无敏感信息）；对照 ClocTeck 官方用户指南形成 `docs/WIFI-PROVISIONING-PLAN.md`（P0/P1/P2 分期与待确认取舍），**配网代码尚未改动，等待方案确认**。

- **2026-12-27 · 产品官网上线 GitHub Pages**：新建公开仓库 `zed2015/holocubic-os`（https://github.com/zed2015/holocubic-os），根目录发布 `website/` 静态站点 + `docs/*.md` 文档镜像 + `CNAME`（`holocubic.zcwxt.com`）+ `.nojekyll`，已开启 Pages（main/root）。公网部署下修正「打开设备控制台」为输入设备 IP 跳转、`docs/STATUS.md` 链接保留并随仓库发布文档镜像。

- **2026-12-27 · 产品网站截图校正为棱镜视角**：`/api/screenshot` 导出的是影子帧缓冲原始 BMP565，因硬件设置 `MADCTL=0x88 / yoff=80 / INVON` 补偿棱镜，直接转 PNG 会上下颠倒；新增 `tools/capture_prism_shots.py` 在解析 BMP565 时做垂直翻转输出棱镜观察方向。按最新真机状态重抓 `website/assets/` 全部 6 张实拍（武汉 4.5°/Clear/60%、霓虹鱼缸投食前后、图标启动器 3/8 与 4/8、Hello HoloCubic），并同步修正网站文案与 40°/15° 默认阈值说明；1440px 与 390px 视口复验通过。

- **2026-12-27 · 手机端控制台 + Apple 风格产品网站（真机 390px 验收通过）**：内嵌控制台 `hc_http/web/index.html` 按 ClocTeck DevTools 触控规范重构（底部标签栏、卡片列表、原生 sheet、安全区、44px 触控、16px 输入），重新生成 `hc_http_web_html.h`（39 KB）并真机烧录；真机 390×844 验证应用/文件/系统切换、弹层、输入字号与 Weather「管理」直达 `/weather/` 全部通过。新增 `website/` 静态产品站（Apple 官网视觉规范 + ClocTeck 官网信息架构，全部屏幕图为真机实拍），1440px 与 390px 视口截图检查通过。

- **2026-12-27 · 生态级开源规范 + API 全面对齐（真机 13/13 验收通过）**：建立本文件、`ECOSYSTEM-VISION.md`、`CONTRIBUTING.md`、`REPOSITORY-LAYOUT.md`，重写 `README.md`；`http` 对齐官方签名（同步/异步/`createConnection`）；实装 `wifi/net/websocket/mqtt/np/viper.buf`；补齐 `sjson` 流式、`time` NTP、`file.rmdir/close`、`key.off(code,type)`、`/audio/api/settings` 与 `sys.getvolume/setvolume`。真机回归发现并修复 4 处缺陷：`http` options.headers 的 `lua_next` 栈失衡、`http.createConnection` 与 `net/websocket/mqtt` 元表绑定错位、`hc_net_check_ud()` 误返回栈索引导致 `LoadProhibited` 崩溃、异步 HTTP 队列满时 opts 泄漏；天气 App 官方签名强制刷新拉到武汉实况 `4.9°/Clear/59%/6.3 km/h`。
- 2026-12-27 · HOME 专用倾角（40°）与左右抗误触门限（15°），App 操作列固定三列对齐。
- 2026-12-27 · 移除固件 `/admin` 假后台，App WebUI 全部改由各 App Lua 路由提供，新增 `/api/webui`。
- 2026-12-27 · 分方向倾斜阈值可调并持久化（25/35/30/30/14°）。
- 2026-12-27 · 天气内置中文城市坐标表与自定义接口 gsub 转义修复、中文字体句柄修复。

## 8. 产品官网信息架构（`website/`，Apple 官网规范）

- **全局层**：48px 毛玻璃导航（概览 / 显示 / 交互 / 配网 / 应用 / 开发者 / 规格 + 打开控制台），移动折叠菜单、跳过链接、`prefers-reduced-motion`。
- **叙事层（明暗交替全宽 section，kicker → h2 → lede → 视觉证据）**：Hero `#top` → 显示 `#display` → 交互 `#controls` → **配网 `#setup`** → 应用 `#apps` → 开发者 `#developers` → 控制台 CTA `#console` → 规格 `#specs`。
- **配网流程分层（用户拿到设备后的第一件事，置于交互与应用之间）**：
  1. `#setup` 概览：价值主张 + 四步总览条（上电发现 / 连入热点 / 扫描选网 / 确认地址）；
  2. `#setup-steps` 分步交互：左侧 `role="tablist"` 四步选择器（支持键盘方向键 / Home / End），右侧设备屏（真机 `assets/setup-wifi.png` 与前 3 步对应、第 4 步连接完成示意）+ iOS 风格手机界面（Wi-Fi 列表、扫描选网、异步进度、成功 IP 与一键打开控制台）；
  3. `#setup-highlights` 关键能力三栏：屏幕即入口（QR）、异步不卡顿（0.05 s）、失败会自救（6×）；
  4. `#setup-details` 渐进披露：状态机与失败恢复、手机向导 / SmartConfig / mDNS、重新配网与 AP 常开、HTTP 接口一览（原生 `<details>` 手风琴，链接 `docs/WIFI-PROVISIONING-PLAN.md`）。
- **发布**：公开仓库 `zed2015/holocubic-os` 的 main/root，根目录含 `CNAME=holocubic.zcwxt.com`、`.nojekyll` 及 `docs/*.md` 镜像；主线私仓 `zed2015/holocubic-os-fw` 保留同源 `website/`。
