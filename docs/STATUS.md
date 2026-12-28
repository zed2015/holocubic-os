# 实现状态单一真源（STATUS）

> **维护铁律**：任何代码、后台、交互、配置或 App 改动后，必须在同一轮同步更新本文件与对应专题文档，不等用户询问。规范见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
> 最后同步：**2026-12-28**（本轮最终收尾：条目 1 兼容包袱清理、条目 2 分层门禁 S0+S1、条目 3+4 原子切屏/视图常驻/VM 冻结恢复与天气异步渐进渲染，**真机编译烧录与 LAN 验收全部通过**，详见 §7 最新条目与 §9；此前 iOS 式分层架构落地：`hc_board` 板级 profile + `hc_display` 逻辑/物理缩放与 safeArea + `hc_layout` Cassowary 约束求解器 + `hc`/`layout` Lua 超集 API，QEMU 240×240 直通与 320×240 letterbox 双模式实测通过；本轮修复 launcher 配网回归、固化输入默认值、新增 `HC_WIFI_STATE_REPROVISION`、修复 App「管理」按钮全灰，并上线官网文档阅读页；**真机验收完成**，LAN `192.168.1.10`；**用户澄清后已将倾斜默认恢复为板子原值 20/20/20/20, exit 10, home 20, guard 10，不再保留旧调优默认兼容分支**，详见 §2、§7）

---

## 1. 板级与运行时

| 项 | 状态 | 备注 |
|---|---|---|
| 板级 profile：微雪 ESP32-S3-LCD-1.3-C 棱镜版 | ✅ 真机跑通 | R16N8：16 MB Flash + 8 MB OPI PSRAM，240×240 ST7789V2 SPI（SCK40/MOSI41/DC38/CS39/RES42/BL20，40 MHz），棱镜 `MADCTL=0x88`/`yoff=80`/`INVON` |
| QMI8658 (0x6B, SDA47/SCL48)、WS2812 (GPIO15)、TF 卡 `/sd`、片上回退 | ✅ | 50 Hz IMU 采样 + 25 Hz `HC_EV_IMU`；影子帧缓冲 `/api/screenshot` BMP565 |
| QEMU 硬件级模拟 | ✅ | `esp_develop_9.2.2_20261109`，`open_eth` + `hostfwd tcp::8080-:80`；见 [`QEMU-VERIFY.md`](QEMU-VERIFY.md) |
| 启动器与配网屏 `hc_launcher` | ✅ 真机验收通过 | 修复配网引入的回归：App 退出后不再永久停在连网二维码界面；仅未配网 / 配网中 / `REPROVISION`（含断线回退 SoftAP）显示 `SETUP WIFI` 二维码，配网成功一次性 12 s IP+二维码提示后回图标轮播；已连网（含 AP 常开）直接回主页图标轮播；QEMU 下隔离虚拟 Wi-Fi 状态；真机 `/api/screenshot` 垂直翻转校正后为 `2048` 图标网格，`foreground=2048`，未停留在配网二维码界面 |
| 板级 profile 层 `hc_board` | ✅ 已落地 | 编译期单一真源（微雪棱镜 / ClocTeck 320×240 / QEMU RGB / Generic R16N8），`Kconfig` 可选逻辑画布与 fit 策略；`hc_hal.h` 保留兼容别名 |
| 显示抽象层 `hc_display` | ✅ QEMU 双模式验收 | traits（logic/phys/viewport/safeArea/scale/fit/prism/passthrough）、正逆坐标统一映射、定点最近邻 letterbox 缩放 + 一行缓冲；320×240→240×240（0.75×、上下 30px 黑边）QEMU 实拍通过 |
| 约束布局层 `hc_layout`（Amoeba/Cassowary） | ✅ QEMU 验收 | MIT 单文件求解器（Auto Layout 同源算法），Lua `layout.new/constraint/solve` + 声明式锚点 + `hc.traits/api_level/safe_area`；见 [`LUA-API.md`](LUA-API.md) |
| 多板适配进展 | 🟡 Tier 2 完成、Tier 3 待硬件 | 逻辑缩放与 trait 协商已具备；ClocTeck 实物引脚/SH8601 驱动待校验，见 [`MULTI-BOARD-R16N8.md`](MULTI-BOARD-R16N8.md) |
| Python 模拟器 | ❌ 已弃用 | 仅留历史契约审计资料，**不作为验收手段** |

## 2. 交互定稿（QMI8658 等效输入）

- App 内左/右倾只投递 LEFT/RIGHT 方向键，**不切 App**。
- 前倾保持 ≥2500 ms = HOME 长按 → 固件统一退出前台 App，退回并定位刚退出 App 的图标。
- 图标界面左右摇切图标；短前倾（HOME 专用角）= 启动选中 App。
- 后台可配：`fwd/back/left/right/exit/home/guard/long_ms/tap_g/tap_count/flip/reset`，NVS `"hc_input"` 持久化。编译默认单一真源为 `hc_hal.h` 的 `HC_INPUT_*_DEFAULT_*`（**用户确认恢复板子原值，不再保留上一轮 25/35/30/30/14/40/15 调优默认兼容分支**；`hc_hal.c` 旧 `HC_TILT_*` 宏仅作兼容别名）：`profile=home`、`fwd=20° back=20° left=20° right=20° exit=10° home=20° guard=10°`、`home_long_ms=2500`、`tap_g=0.25`、`tap_count=2`、`flip=true`（仅取反 roll 使前倾为正，pitch 保持左倾为正）。新设备或清除 NVS 时生效，NVS `"hc_input"` 已存角度键仍优先覆盖；`flip` 以 NVS 校准键优先且 `reset=1` 不清 `flip`。
- `|pitch| >= guard` 时抑制 HOME，倾斜期间不做敲击识别，避免摇图标误进 App。
- **真机 NVS 注意事项（2026-12-28 两轮）**：本轮按用户澄清把源码宏默认值改回板子原值后，真机 `192.168.1.10` 执行 `POST /api/input?reset=1` 擦除旧角度键（保留 `flip`），但当时设备仍在运行上一轮固件（编译默认 25/35/30/30/14/40/15），故 reset 后 `GET /api/input` 恢复为 `profile=home, fwd=25, back=35, left=30, right=30, exit=14, enter=25, home=40, guard=15, flip=true, home_long_ms=2500, tap_g=0.25, tap_count=2`；随后通过 `POST /api/input?profile=home&enter=20&exit=10&home=20&guard=10&long_ms=2500&tap_g=0.25&tap_count=2` 把 NVS 显式对齐到板子原值，`GET /api/input` 复验为 `profile=home, fwd=20, back=20, left=20, right=20, exit=10, enter=20, home=20, guard=10, flip=true, home_long_ms=2500, tap_g=0.25, tap_count=2`。**要让设备编译默认也与源码一致，仍需协调 agent 统一重刷固件；本轮未编译/未烧录。**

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
| `/api/webui` | ✅ 本固件扩展（2026-12-28 向后兼容扩展，真机验收通过） | 无参保留 `ok/foreground/routes`，追加 `webui_apps`（`app.info` 声明 `allow_webui`）与 `live_apps`（已有 Lua 路由）；`?id=<app>` 返回 `ok/id/foreground/allow_webui/live/url/routes`（详见 [`CLOCTECK-HTTP-COMPAT.md`](CLOCTECK-HTTP-COMPAT.md) §3.1）；真机无参返回 `webui_apps:["CyberAquarium","weather"], live_apps:[]`，`?id=CyberAquarium` 与 `?id=weather` 均 `allow_webui:true`，内嵌控制台 HTML 含 `webui_apps`/`live_apps`/`data-admin` |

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

状态机：`UNPROVISIONED → PROVISIONING → CONNECTED`，断线 `OFFLINE_RETRY`（3→5→10→15 s 退避，连续 6 次失败自动回退 SoftAP 并进入新增的 `HC_WIFI_STATE_REPROVISION`），成功 / `forget` / `provision_start` / `provision_stop` / `ap` 配置等清除重配标志；`REPROVISION` 仅代表连续失败后真正需要用户重新配网，`OFFLINE_RETRY` / `ap_persist` / SmartConfig 不伪造成配网态；mDNS `holocubic-XXXX.local`；手机控制台扫描选网向导。屏幕在 `UNPROVISIONED`/`PROVISIONING`/`REPROVISION`（及 `OFFLINE_RETRY` 且 SoftAP 已开）显示热点名+二维码+`192.168.4.1`，仅配网成功瞬间展示一次新 IP+二维码 12 s 后回图标轮播（已连网含 AP 常开、App 退出均不再重弹，`LV_USE_QRCODE=1`）。LAN 侧会改变 Wi-Fi 模式的操作（重配/忘记/开 SoftAP/SmartConfig 启停）统一通过 400 ms 延迟动作队列交由 `hc_hal_wifi_tick()` 执行，保证 HTTP 响应先落地；HTTP 大缓冲、扫描记录、mDNS 均允许 PSRAM，LCD 双缓冲 24 行，`CONFIG_SPIRAM_MALLOC_RESERVE_INTERNAL=98304` 为 Wi-Fi beacon DMA 保留内部 RAM。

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

App 列表操作列固定三列「**启动 | 退出 | 管理**」，管理在第三列；无 WebUI 的 App 第三列留空。控制台依据 `/api/apps` 的 `allow_webui` 与 `/api/webui` 的 `webui_apps`/`live_apps`/`?id=` 判定：App 声明 `allow_webui` 或已有 Lua 路由时「管理」按钮可点（不再因未运行而全灰置灰），未运行时自动 `POST /api/launch` 并轮询 `?id=` 的 `live` 后直达 `/<app-id>/`（无 `/admin`）；当前 `CyberAquarium`、`weather` 有 WebUI 路由。

## 6.5 iOS 式分层与 Open API 超集（2026-12-28 落地）

| 层 | 组件 | 职责 | 借鉴 iOS 的概念 |
|---|---|---|---|
| L1.5 | `hc_board` | 板级不可变 profile（物理/逻辑尺寸、引脚、LCD 控制器、棱镜、IMU/按键、fit） | Device / Board Profile |
| L2.5 | `hc_display` | traits、safeArea、正逆坐标统一映射、定点最近邻 letterbox/crop/stretch flush | Point × scale、Safe Area、坐标转换 |
| L3.5 | `hc_layout` | Amoeba Cassowary 约束求解器 + 声明式锚点求解（`layout.solve`） | Auto Layout（同源 Cassowary 算法） |
| L4 | `hc`/`layout` Lua + `/api/traits` | `hc.traits/api_level/version/safe_area`、`layout.new/constraint/solve` | Trait Collection / 能力协商 |

分层依赖单向：`hc_display → hc_board`，`hc_hal → hc_display/hc_board`，`hc_layout → hc_display/hc_board`；板级 MADCTL/yoff/INVON 永不泄漏到 App。ClocTeck 原模块签名全部保持不变，新增 `hc`/`layout` 与 `/api/traits` 构成超集（`clocteck-superset-1`）。示例 App `sim/sd/apps/AdaptiveLayout/` 演示底层求解器 + 高层锚点绑定 safeArea。

## 7. 变更记录（最新在前）

- **2026-12-28 · 本轮最终收尾（4 条实现 + 真机验收 + 方案归档）**：条目 1 `c427918` 清理内部兼容包袱；条目 2 `c09c9bd` 分层门禁 S0/S1、全局 `-I` 收回与版本/Kconfig 真源；条目 3+4 `b60d3fc` 原子切屏、视图常驻、VM 冻结恢复与天气异步渐进渲染。修复 3 处编译问题（`LV_CONF_PATH` 多余引号、`hc_layout.c` 的 `HC_API_VERSION` 残留、`hc_lua.c` 的 `PRIu32` 格式与 `hc_lua_vm_token()` 访问器）。限并发编译 exit 0，app `0x23cd10`（44% 空闲）；CH343P 节流烧录 180.3 s `Hash of data verified`；LAN `192.168.1.10` 验收 ①–⑥ 全通过，无长黑屏。归档 4 份方案并同步官网，详见 §9。
- **2026-12-28 · 用户澄清：倾斜默认恢复板子原值（覆盖开发，不做旧默认兼容）**：
  1. 用户明确澄清「产品仍在打磨阶段，很多东西不需要向后兼容，可以直接覆盖开发」，要求固件默认倾斜角度改回板子原值：`fwd=20° back=20° left=20° right=20° exit=10° home=20° guard=10°`、`home_long_ms=2500`、`flip=true`、`tap_g=0.25`、`tap_count=2`、`profile=home`，直接覆盖上一轮固化的 25/35/30/30/14/40/15。
  2. `firmware/components/hc_hal/include/hc_hal.h` 直接覆盖 `HC_INPUT_*_DEFAULT_*` 单一真源及结构体注释；`hc_hal.c` 的 `HC_TILT_*_DEFAULT_*` 兼容宏与静态输入默认初始化、`hc_hal_input_config_reset()` 均引用该单一真源，保留 `flip` NVS 校准键优先与 `reset=1` 不清 `flip` 的既有行为；`firmware/main/hc_event.c` 注释中默认 40°/15° 同步改为 20°/10°（事件逻辑不变）。
  3. 真机 LAN `192.168.1.10`：`POST /api/input?reset=1` 擦除旧角度键（保留 `flip`）后仍返回旧编译默认 25/35/30/30/14/40/15（设备固件未重刷），随即经 `/api/input` 参数把 NVS 对齐到板子原值并复验 12 项完全一致；**编译默认在真机生效需后续统一重刷，本轮未编译/未烧录**。
  4. `docs/STATUS.md`、`docs/BRINGUP.md` 同步默认值表并注明用户澄清，`.workbuddy/memory/2026-12-28.md` 追加记录；重跑 `website/build_docs.py` 同步公开仓库 `zed2015/holocubic-os`。
- **2026-12-28 · 真机验收结论（LAN `192.168.1.10`）**：
  1. 编译与烧录：限并发 `CMAKE_BUILD_PARALLEL_LEVEL=4 idf.py -B build build` exit 0，app `0x23e9b0`（2353584 B 烧录镜像，44% 分区空闲）；关键 warning 为既存 `-Wformat-truncation`/`-Wtype-limits`/deprecated `sntp_*`。CH343P 节流烧录 `slow_flash.py 128 0.012 0.3` 成功，183.6 s，`Hash of data verified`。真机 LAN 为 `192.168.1.10`（非 `192.168.1.16`）。
  2. **输入默认值与 `POST /api/input?reset=1` 注意事项（该轮默认 25/35/30/30/14/40/15 已被上一条用户澄清覆盖为板子原值 20/20/20/20/10/20/10）**：首次启动因 NVS `hc_input` 旧角度键覆盖当轮固件默认，串口日志为 `fwd/back/left/right=20/20/20/20 deg, exit=10, home=20/guard=10 deg, home_long=2500ms, flip=true, tap=0.25x2`；随后 `POST /api/input?reset=1` 擦除旧角度键并恢复当轮固件默认（保留 `flip` 校准键），`GET /api/input` 复验 `profile=home, fwd=25, back=35, left=30, right=30, exit=14, enter=25, home=40, guard=15, flip=true, home_long_ms=2500, tap_g=0.25, tap_count=2`，`last_error:""`。无 HTTP 重启接口，未做硬件 RESET 复验串口启动行，需人工按 RESET 确认。
  3. WebUI 契约验收通过：`/api/webui` 返回 `webui_apps:["CyberAquarium","weather"], live_apps:[]`；`?id=CyberAquarium` 与 `?id=weather` 均 `allow_webui:true`；内嵌控制台 HTML 含 `webui_apps`/`live_apps`/`data-admin`。
  4. 屏幕验收通过：`/api/screenshot` 垂直翻转校正后为 `2048` 图标网格，`foreground=2048`，未停留在配网二维码界面。
  5. 既存非本轮异常（如实记录，不归因于本轮改动）：`sdmmc_card_init failed (0x107)`、`rescan: 8 apps, 1 errors`、`font load failed`。本机 Mac Wi-Fi 全程未切换；未用 Python 模拟器；无遗留 QEMU 进程。
- **2026-12-28 · 配网回归修复、输入默认值固化、App「管理」按钮与官网文档阅读页（固件已实现，真机验收通过，见上条）**：
  1. `firmware/main/hc_launcher.c` 修复配网回归：App 退出后不再永久停在连网二维码界面；仅未配网 / 配网中 / `REPROVISION`（及断线回退 SoftAP）显示 `SETUP WIFI`，配网成功一次性 12 s IP+二维码提示后回图标轮播；`need_setup` 纳入 `REPROVISION`，QEMU 下隔离虚拟 Wi-Fi 状态。
  2. `firmware/components/hc_hal` 新增 `HC_WIFI_STATE_REPROVISION`（连续 6 次失败自动回退 SoftAP 时置位，连接成功 / `forget` / `provision_start` 等清除）；保留 3→5→10→15 s 退避、400 ms 延迟动作队列与 forget `was_connected`。
  3. `firmware/main/hc_event.c` + `hc_hal` 输入段把真机调优参数固化为 `hc_hal.h` 的 `HC_INPUT_*_DEFAULT_*` 单一真源（`profile=home`、25/35/30/30/14/40/15°、`home_long_ms=2500`、`tap_g=0.25`、`tap_count=2`、`flip=true`），NVS `"hc_input"` 已存值仍优先覆盖；**该调优默认值已按用户澄清覆盖回板子原值 20/20/20/20/10/20/10，见本条之前的最新条目**。
  4. `firmware/components/hc_http/src/hc_http.c` + `web/index.html` + `tools/gen_http_web.py` 重新生成 `src/hc_http_web_html.h`：修复 App 列表「管理」按钮全灰；`/api/webui` 向后兼容扩展 `webui_apps`/`live_apps` 与 `?id=<app>` 查询（`live/allow_webui/url/routes`）；管理按钮可点时自动启动并直达 `/<app-id>/`，无 WebUI 路由的 App 第三列留空。
  5. `website/build_docs.py` 静态生成器把主线 `docs/*.md` 渲染为 Apple 官网风格阅读页 `website/docs/*.html`（侧栏/目录/代码卡片/表格，无外部 CDN）；官网所有文档入口改 `.html` 并同步 2026-12-28 iOS 式分层架构状态。已发布公开仓库 `zed2015/holocubic-os` 提交 `d28a579`，`holocubic.zcwxt.com` 复核 200。详见 [`CLOCTECK-HTTP-COMPAT.md`](CLOCTECK-HTTP-COMPAT.md) §3.1、[`BRINGUP.md`](BRINGUP.md) §1。
- **2026-12-28 · iOS 式分层架构与 Open API 超集（QEMU 双模式实测通过）**：新增 `hc_board`/`hc_display`/`hc_layout` 三个组件，引入 MIT 许可的 Amoeba（Cassowary）约束求解器与 `hc`/`layout` Lua 超集 API、`/api/traits`；`hc_hal` 的 display flush 与截图统一经显示抽象层。QEMU 实测发现并修复 3 处缺陷：Amoeba `am_addconstant` 在关系之后为右手项（`hc_layout_eq` 多取负号）、`hc_layout_anchor_terms` 对 `safe`/`env` 目标漏构造 LHS 且未传表达式 offset、`hc_board.h` 未包含 `sdkconfig.h` 致 Kconfig 选项编译期不可见；另修正 `Kconfig` 的 `HC_DISPLAY_SCALE_DEMO` 依赖并给 QEMU 非直通路径加整帧聚合（虚拟 RGB 驱动不支持逐行 draw_bitmap）。240×240 直通与 320×240 letterbox 缩放两档均验证 `/api/traits`、`AdaptiveLayout` 求解与实拍画面；真机固件编译通过（`0x23da90`，44% 余量），详见 [`ARCHITECTURE.md`](ARCHITECTURE.md)、[`QEMU-VERIFY.md`](QEMU-VERIFY.md)。
- **2026-12-28 · 官网新增 Apple 式分层配网流程**：`website/` 新增 `#setup` 完整叙事章节（概览四步条 `#setup` → 设备/手机双屏交互分步 `#setup-steps` → 关键能力三栏 `#setup-highlights` → `<details>` 渐进披露技术细节与 API `#setup-details`），全局导航与移动菜单加「配网」入口，开发者安装步骤与页脚链接指向配网指南；新增真机棱镜视角实拍 `assets/setup-wifi.png`；桌面 1440px 与移动 500px 视口及步骤切换交互截图验证通过，并发布至公开仓库 `zed2015/holocubic-os`。
- **2026-12-27 · 新设备 Wi-Fi 配网闭环全量落地并真机验收通过**：HAL/HTTP/手机控制台/屏幕二维码 P0+P1+P2 全部实装并烧录（固件 `0x22d875`）：扫描选网、异步连接与轮询、错误密码回退 SoftAP、忘记网络、SmartConfig、AP 常开开关、mDNS、屏幕 `SETUP WIFI` 二维码与连接 IP 提示；验收 9/9 通过，核心 HTTP 接口全部 200，详见 [`WIFI-PROVISIONING-PLAN.md`](WIFI-PROVISIONING-PLAN.md) 第 8 节。期间修复内部 RAM/mDNS 崩溃、SoftAP beacon DMA 失败、LAN 配网 HTTP socket 被重置、SmartConfig 停启与 forget 延迟判断等问题。
- **2026-12-27 · 主线固件推送私有仓库 + 配网闭环方案**：主线工程推送至私有仓库 `zed2015/holocubic-os-fw`（master，339 文件，无敏感信息）；对照 ClocTeck 官方用户指南形成 `docs/WIFI-PROVISIONING-PLAN.md`（P0/P1/P2 分期与待确认取舍），**配网代码尚未改动，等待方案确认**。

- **2026-12-27 · 产品官网上线 GitHub Pages**：新建公开仓库 `zed2015/holocubic-os`（https://github.com/zed2015/holocubic-os），根目录发布 `website/` 静态站点 + `docs/*.md` 文档镜像 + `CNAME`（`holocubic.zcwxt.com`）+ `.nojekyll`，已开启 Pages（main/root）。公网部署下修正「打开设备控制台」为输入设备 IP 跳转、`docs/STATUS.md` 链接保留并随仓库发布文档镜像。

- **2026-12-27 · 产品网站截图校正为棱镜视角**：`/api/screenshot` 导出的是影子帧缓冲原始 BMP565，因硬件设置 `MADCTL=0x88 / yoff=80 / INVON` 补偿棱镜，直接转 PNG 会上下颠倒；新增 `tools/capture_prism_shots.py` 在解析 BMP565 时做垂直翻转输出棱镜观察方向。按最新真机状态重抓 `website/assets/` 全部 6 张实拍（武汉 4.5°/Clear/60%、霓虹鱼缸投食前后、图标启动器 3/8 与 4/8、Hello HoloCubic），并同步修正网站文案与 40°/15° 默认阈值说明（现已被 2026-12-28 用户澄清恢复为板子原值 20°/10°）；1440px 与 390px 视口复验通过。

- **2026-12-27 · 手机端控制台 + Apple 风格产品网站（真机 390px 验收通过）**：内嵌控制台 `hc_http/web/index.html` 按 ClocTeck DevTools 触控规范重构（底部标签栏、卡片列表、原生 sheet、安全区、44px 触控、16px 输入），重新生成 `hc_http_web_html.h`（39 KB）并真机烧录；真机 390×844 验证应用/文件/系统切换、弹层、输入字号与 Weather「管理」直达 `/weather/` 全部通过。新增 `website/` 静态产品站（Apple 官网视觉规范 + ClocTeck 官网信息架构，全部屏幕图为真机实拍），1440px 与 390px 视口截图检查通过。

- **2026-12-27 · 生态级开源规范 + API 全面对齐（真机 13/13 验收通过）**：建立本文件、`ECOSYSTEM-VISION.md`、`CONTRIBUTING.md`、`REPOSITORY-LAYOUT.md`，重写 `README.md`；`http` 对齐官方签名（同步/异步/`createConnection`）；实装 `wifi/net/websocket/mqtt/np/viper.buf`；补齐 `sjson` 流式、`time` NTP、`file.rmdir/close`、`key.off(code,type)`、`/audio/api/settings` 与 `sys.getvolume/setvolume`。真机回归发现并修复 4 处缺陷：`http` options.headers 的 `lua_next` 栈失衡、`http.createConnection` 与 `net/websocket/mqtt` 元表绑定错位、`hc_net_check_ud()` 误返回栈索引导致 `LoadProhibited` 崩溃、异步 HTTP 队列满时 opts 泄漏；天气 App 官方签名强制刷新拉到武汉实况 `4.9°/Clear/59%/6.3 km/h`。
- 2026-12-27 · HOME 专用倾角（40°）与左右抗误触门限（15°），App 操作列固定三列对齐（现已按用户澄清改为 20° / 10°）。
- 2026-12-27 · 移除固件 `/admin` 假后台，App WebUI 全部改由各 App Lua 路由提供，新增 `/api/webui`。
- 2026-12-27 · 分方向倾斜阈值可调并持久化（25/35/30/30/14°；现已按用户澄清恢复板子原值 20/20/20/20/10°）。
- 2026-12-27 · 天气内置中文城市坐标表与自定义接口 gsub 转义修复、中文字体句柄修复。

## 8. 产品官网信息架构（`website/`，Apple 官网规范）

- **全局层**：48px 毛玻璃导航（概览 / 显示 / 交互 / 配网 / 应用 / 开发者 / 规格 + 打开控制台），移动折叠菜单、跳过链接、`prefers-reduced-motion`。
- **叙事层（明暗交替全宽 section，kicker → h2 → lede → 视觉证据）**：Hero `#top` → 显示 `#display` → 交互 `#controls` → **配网 `#setup`** → 应用 `#apps` → 开发者 `#developers` → 控制台 CTA `#console` → 规格 `#specs`。
- **配网流程分层（用户拿到设备后的第一件事，置于交互与应用之间）**：
  1. `#setup` 概览：价值主张 + 四步总览条（上电发现 / 连入热点 / 扫描选网 / 确认地址）；
  2. `#setup-steps` 分步交互：左侧 `role="tablist"` 四步选择器（支持键盘方向键 / Home / End），右侧设备屏（真机 `assets/setup-wifi.png` 与前 3 步对应、第 4 步连接完成示意）+ iOS 风格手机界面（Wi-Fi 列表、扫描选网、异步进度、成功 IP 与一键打开控制台）；
  3. `#setup-highlights` 关键能力三栏：屏幕即入口（QR）、异步不卡顿（0.05 s）、失败会自救（6×）；
  4. `#setup-details` 渐进披露：状态机与失败恢复、手机向导 / SmartConfig / mDNS、重新配网与 AP 常开、HTTP 接口一览（原生 `<details>` 手风琴，链接 `docs/WIFI-PROVISIONING-PLAN.md`）。
- **文档阅读层（2026-12-28）**：新增 `website/build_docs.py` 静态生成器，将主线 `docs/*.md` 渲染为 Apple 官网风格阅读页 `website/docs/*.html`（侧栏、目录、代码卡片、表格，无外部 CDN，入口 `website/docs/index.html`）；官网所有文档入口改 `.html`，并同步 2026-12-28 iOS 式分层架构与 `clocteck-superset-1` 状态。
- **发布**：公开仓库 `zed2015/holocubic-os` 的 main/root，根目录含 `CNAME=holocubic.zcwxt.com`、`.nojekyll` 及 `docs/*.md` 镜像；主线私仓 `zed2015/holocubic-os-fw` 保留同源 `website/`。本轮文档阅读页发布提交 `d28a579`，`holocubic.zcwxt.com` 复核 200。

---

## 9. 本轮最终收尾（2026-12-28，真机验收通过）

### 9.1 四条实现与提交

| 条目 | 主线提交 | 内容 | 状态 |
|---|---|---|---|
| 1 兼容包袱清理 | `c427918` | `hc_hal.c/h` 删 `HC_TILT_*` 别名与 `hc_hal_switch_nvs_clear()`、`hc_board.c` 删未用宏、`firmware/README.md` 刷新、删未跟踪残留 `firmware/sdkconfig.old` | ✅ |
| 2 架构分层 S0+S1 | `c09c9bd` | 新增 `tools/check_layers.py` 与 `hc_core/Kconfig`、删顶层全局 `-I`、补显式 REQUIRES、`HC_VERSION`/`HC_API_LEVEL`/`CONFIG_HC_LUA_BUDGET_MS` 真源、`HC_QEMU` 收敛、`docs/ARCHITECTURE.md` 与 `CONTRACT.md` 更新；`hc_lua_bindings.c` 版本真源引用随条目 3+4 的 `hc_lua` 整目录提交一并落地 | ✅ |
| 3+4 秒进与实时恢复 | `b60d3fc` | `hc_appmgr`/`hc_lua`/`hc_lv_bindings`/`lv_conf.h` 实现 P0 原子切屏、P1 视图常驻+owner 句柄隔离、P2 VM 冻结/恢复+LRU+`app.on("pause"/"resume"/"restore")`；天气骨架首帧+渐进 PNG+异步 `http.get`；`hc_qemu_apps.c` 重生成 | ✅ |
| 收尾归档 | 见 §8 与本节同步提交 | 4 份调研方案归档、文档更新、官网阅读页重建与公开仓同步 | ✅ |

编译修复项（在已授权文件范围内）：`firmware/CMakeLists.txt` 的 `LV_CONF_PATH` 去掉多余 C 引号；`hc_layout.c` 的 `hc_l_version()` 改用 `HC_VERSION`；`hc_lua.c` 补 `<inttypes.h>` 与 `PRIu32` 格式并新增 `hc_lua_vm_token()` 供 `hc_appmgr.c` 跨组件读取 owner token。静态门禁 `python3 tools/check_layers.py`：NEW 0 / KNOWN 22 / 失效 0，PASS。

### 9.2 编译与烧录

- `CMAKE_BUILD_PARALLEL_LEVEL=4 idf.py -B build build` exit 0；app `0x23cd10`（44% 分区空闲）；关键 warning：`hc_appmgr.c` `-Wformat-truncation`、`hc_lua_bindings.c` deprecated `sntp_*`、`hc_launcher.c` 两处 `-Wunused-function`（QEMU 分支专用函数）。
- CH343P 节流烧录（`/tmp/slow_flash.py 128 0.012 0.3`，115200 bps）180.3 s，`Wrote 2346256 bytes`，`Hash of data verified`，`Hard resetting via RTS pin...`。

### 9.3 真机验收（LAN `192.168.1.10`，`curl --noproxy 192.168.1.10`）

| 项 | 结果 |
|---|---|
| ① `/api/info` | `version="1.0.0-holocubic-os"`、`api_level="clocteck-superset-1"`、`board="waveshare-lcd13-prism"`、`logic/phys=240x240`、`apps=8`、`foreground="2048"`（初始）、`last_error=""`、`heap_internal=24074`、`heap_psram=7930040` |
| ② `/api/input` | `fwd/back/left/right=20/20/20/20`、`exit=10`、`enter=20`、`home=20`、`guard=10`、`home_long_ms=2500`、`flip=true`、`tap_g=0.25`、`tap_count=2`、`imu_available=true` |
| ③ `/api/webui` / `?id=weather` | 无参 `webui_apps:["CyberAquarium","weather"]`、`live_apps:[]`；`?id=weather` 初始 `allow_webui:true, live:false`，天气前台时 `live:true`、4 条路由、`/weather/` 返回 200（5746 B） |
| ④ App 切换秒进 | 冷启 launcher→weather：首采样 **0.265 s** 即非黑（0 个纯黑采样；上一轮基线黑屏 ~2.9 s）、1.139 s 渐进补齐、3.756 s 稳态（111703 非零；上一轮满屏 ~4.9 s）；视觉复核骨架约 0.95 s 抓拍完成、完整天气 `5.3°/Mainly Clear/68%/5.0 km/h` 约 2.2 s 呈现。A→B→A：`clock→weather` 0.235 s 首变帧 / 0.476–0.589 s 满屏，`weather→hello` 0.616 s 显示 hello；PSRAM 稳定约 7.15–7.24 MB（恢复 0 增量，未触发 1.5 MB LRU 淘汰）；串口 `frozen`/`restored ... from frozen cache` 同刻完成 |
| ⑤ 天气首帧与异步 HTTP | 首帧为 4×4 灰色骨架，PNG 渐进补齐；异步 `http.get` 期间 `/api/screenshot` 持续 ~4–5 Hz 响应、无 5 s 主线程阻塞、`last_error=""` |
| ⑥ 串口启动日志 | `hc_hal: display ready logic 240x240 -> phys 240x240 ...`（1511 ms）与 `hc_event: event source adapter ready (profile=home, fwd/back/left/right=20/20/20/20 deg, exit=10, home=20/guard=10 deg, home_long=2500ms, flip=true, tap=0.25x2)`（5006 ms）均存在 |

既存非本轮异常（如实记录）：`sdmmc_card_init failed (0x107)`、`rescan: 8 apps, 1 errors`、`font load failed`；内置 launcher 冻结槽因 `info.id` 为空显示 `frozen  (cached=1)` 并占 1 槽。全程未切换 Mac Wi-Fi、未连 SoftAP、未用 Python 模拟器。

### 9.4 归档方案文档

- [`ARCHITECTURE-ROADMAP.md`](ARCHITECTURE-ROADMAP.md)：6.0/10 评审结论、iOS×嵌入式映射、L0–L5 目标分层、S0–S5 路线（S0/S1 已完成，S2–S5 待续）。
- [`COMPAT-CLEANUP-PLAN.md`](COMPAT-CLEANUP-PLAN.md)：保留基线 vs 内部包袱清单与批次。
- [`APP-SWITCH-PERF.md`](APP-SWITCH-PERF.md)：现象、根因、新旧实测基线与 P0–P2 优化。
- [`APP-RESUME-DESIGN.md`](APP-RESUME-DESIGN.md)：四方案对比、混合分层推荐、状态机/API/内存预算/风险。
