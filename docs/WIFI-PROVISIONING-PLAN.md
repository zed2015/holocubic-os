# 新设备 Wi-Fi 配网闭环方案（已落地）

> 状态：**P0/P1/P2 已于 2026-12-27 全量落地**（HAL / HTTP / 手机向导 / 屏幕配网卡片与二维码 / mDNS / SmartConfig），真机验收记录见 §8。参考基准：ClocTeck 官方用户指南 <https://www.holocubic.com/en/guide.html#wifi> 与 `holocubic-apps`。
> 适用范围：微雪 ESP32-S3-LCD-1.3-C 棱镜版新设备（无物理按键，240×240），兼顾后续 ClocTeck 兼容板（Tier 1）。

---

## 1. 参考基准：ClocTeck 官方配网流程

摘自官方 Getting started（Step 03 / 04）：

1. **首次开机自动进入 WiFi Setup**；若未自动打开，用倾斜选到该 App 并后倾约 2 秒启动。
2. 手机或电脑加入以 `clocteck-cubic` 开头的 SoftAP；若未自动弹出配网页，浏览器访问 `192.168.18.1`。
3. 网页 **Scan → 选择家庭网络 → 输入密码 → Connect**，等待**设备屏幕确认**。
4. 成功连接后，**设备屏幕显示 IP / 主机名 / 二维码**；手机或电脑切回同一 Wi-Fi，扫码或输入地址打开控制页。
5. 在控制页 App Store 安装 App，回到屏幕倾斜选择运行。

核心体验要点：**屏幕引导 + 手机网页扫描选网 + 屏幕反馈新地址 + 一键进入控制台 + 可重新配网**。

---

## 2. 现状对照与差距

| 环节 | ClocTeck 官方 | 方案前现状（已全部补齐，见 §8） | 原差距 |
|---|---|---|---|
| 首次启动发现 | 屏幕自动进入 WiFi Setup，显示热点名与入口 | 无 NVS 凭据自动开 SoftAP `HoloCubic-XXXX` / `192.168.4.1`；屏幕仍是图标轮播 | **屏幕无配网引导**，用户不知道热点名和访问地址 |
| 选网 | 网页 Scan 列出附近 Wi-Fi，点选后输密码 | `POST /api/wifi` 需手输 SSID 与密码；无扫描接口 | **无 Wi-Fi 扫描与选择列表**，易输错 |
| 连接反馈 | 等待屏幕确认 | `POST /api/wifi` 同步阻塞最长 8 s 后返回 JSON；屏幕无反馈 | 手机页面可能卡住；无进度/成功失败提示 |
| 地址获取 | 屏幕显示 IP / 主机名 / 二维码 | 仅控制台提示新 IP；`/api/wifi` 可查，但需连着 SoftAP | **手机切回原 Wi-Fi 后找不到板子 IP** |
| 重新配网 | 设置中可重新进入配网 | 凭据保存后 SoftAP 不自动开，无「配网模式」入口；需清 NVS | **换路由器/改密码后无法自助重配** |
| 失败回退 | 超时/失败回到配网页 | 凭据写 NVS，8 s 超时后仍无限退避重连错误凭据 | **错误凭据会把设备卡在离线态** |
| 网络切换 | 扫码/主机名直连 | 退避重连 3→5→10→15 s 已具备；无 mDNS/主机名 | Mesh/AP 切换后旧 IP 失效，需重新发现 |

---

## 3. 目标闭环（新设备开箱到可用）

```
[烧录/上电]
   │  NVS 无 hc_wifi 凭据
   ▼
[SoftAP 配网态]  HoloCubic-XXXX @ 192.168.4.1
   │  屏幕显示：热点名 + 访问地址 + 简明步骤
   ▼
[手机浏览器向导]  GET /api/wifi/scan → 点选 SSID → 输密码 → 异步连接
   │  POST /api/wifi(async=1) → 轮询 /api/wifi 状态
   ▼
[STA 连上]  屏幕显示新 IP（+ 二维码），提示手机切回原 Wi-Fi
   │
   ▼
[控制台 / 设备 App]  一键打开 http://<IP>/，或 holocubic-XXXX.local
   │
   ├─ 失败/超时 → 保留 SoftAP，提示重选或输错重试（不清空，直到用户放弃）
   └─ 日后换网 → 控制台「重新配网」/「忘记网络」→ 回到 SoftAP 配网态
```

### 关键状态机（与 ClocTeck 经验对齐）
- `UNPROVISIONED`：无凭据 → SoftAP 常开，屏幕显示配网卡片。
- `PROVISIONING`：APSTA，手机提交目标 `ssid`；**只认目标 SSID 的 `got_ip` 事件**，避免 STA 驱动自动连回旧 AP 造成「配网成功即关热点」的误判（参考 `ref/szpi-esp32s3/AGENTS.md` 的同款坑）。
- `CONNECTED`：STA 拿到 IP，屏幕显示地址；SoftAP 保留一段时间便于回查，随后自动关闭（控制台仍有入口）。
- `OFFLINE_RETRY`：已保存凭据但断线 → 3→5→10→15 s 退避；连续失败 N 次（如 6 次 / 约 90 s）后**自动回退到 SoftAP 配网态**，并在屏幕提示「网络不可达，请重新配网」，同时保留原凭据以便网络恢复后自动重连。
- `REPROVISION`：用户在控制台点「重新配网」或「忘记网络」，显式切回 `UNPROVISIONED`。

---

## 4. 技术改动清单

### 4.1 固件 HAL（`hc_hal_wifi.c` / `hc_hal.h`）
1. `hc_hal_wifi_scan()`：`esp_wifi_scan_start` 同步扫描，返回 AP 列表（SSID / RSSI / auth / channel），结果放 PSRAM，上限 ~20 条。
2. 配网态显式管理：`hc_hal_wifi_provision_start()` / `is_provisioning()` / `provision_finish()`；记录 `s_prov_target_ssid`，`got_ip` 时按 SSID 过滤。
3. `hc_hal_wifi_forget()`：清 NVS `"hc_wifi"` 的 `ssid`/`pass`，回到 SoftAP。
4. 断线失败计数与回退：`WIFI_EVENT_STA_DISCONNECTED` 统计连续失败，超过阈值自动开 SoftAP（APSTA），避免刷固件救砖。
5. 稳定 hostname + mDNS：`holocubic-<MAC4>.local`（`mdns` 组件，P1）。

### 4.2 HTTP API（`hc_http.c`）
| 路由 | 说明 |
|---|---|
| `GET /api/wifi` | 扩展返回 `mode/ap/sta/ip/ssid/saved_ssid/ap_ssid/provisioning/hostname`，保留旧字段兼容 |
| `GET /api/wifi/scan` | 返回附近 AP 数组，供手机网页点选 |
| `POST /api/wifi` | 兼容现有 JSON/表单；新增 `async=1` 立即返回并后台连接，前端轮询状态，避免 8 s 阻塞 |
| `POST /api/wifi/provision` | 显式进入/退出配网态（`{"enable":true\|false}`） |
| `POST /api/wifi/forget` | 忘记网络并回到 SoftAP |

> 保持 ClocTeck 公开契约不冲突：保留 `/api/system/fs/*`、`/audio/api/settings`、`/<app-id>/...` 等现有路由。

### 4.3 手机端控制台（`hc_http/web/index.html`）
- 「系统」页 Wi-Fi 卡片升级为**配网向导**：「扫描网络」按钮 → 信号强度列表（点选即填入 SSID，加密 AP 弹出密码输入）→ 「连接」→ 轮询进度 → 成功后显示板子新 IP 与「打开控制台」按钮。
- 新增「重新配网（保留凭据）」与「忘记网络（二次确认）」。
- 复用已适配的 44px 触控、原生 sheet、安全区与底部标签栏，不引入外部依赖。

### 4.4 屏幕侧引导（`hc_launcher.c` 或新增 `hc_provision.c`）
- `UNPROVISIONED` / `PROVISIONING` 态：屏幕显示配网卡片（热点名 `HoloCubic-XXXX`、地址 `192.168.4.1`、步骤提示），替代纯图标轮播。
- `CONNECTED` 态：短暂显示新 IP（P1 加二维码，指向 `http://<IP>/`），随后回到图标轮播。
- 无物理按键下的「重新配网」入口：控制台按钮为主；屏幕侧可用 launcher 特殊图标（如 WiFi Setup 图标）或长按 HOME + 方向组合，避免误触。

---

## 5. 分期落地

| 阶段 | 内容 | 验收标准 |
|---|---|---|
| **P0 · 闭环必需** | `/api/wifi/scan`、手机扫描选网向导、屏幕热点/IP 提示、`POST /api/wifi/provision` + `forget`、目标 SSID 过滤、失败回退 SoftAP | 新设备擦除 NVS 后，仅用手机完成开机→连热点→选网→连上→切回原 Wi-Fi→打开控制台→装 App，全程不碰串口 |
| **P1 · 体验对齐 ClocTeck** | 异步连接状态与进度、屏幕二维码、mDNS `holocubic-XXXX.local`、STA 成功后延时关闭 SoftAP | 手机扫码直达控制台；Mesh/AP 切换后旧地址失效时可用 `.local` 重新发现 |
| **P2 · 可选增强** | SmartConfig（借鉴 `ref/szpi-esp32s3` 的已验证经验，回调只注册一次、连上即停）、BLE 辅助配网 | 无路由器密码输入场景可用 EspTouch 配网 |

---

## 6. 验证方案（真机，不用 Python 模拟器）

1. **新设备模拟**：`esp_wifi_clear` / 清 NVS `"hc_wifi"` → 重启 → 确认屏幕出现配网卡片、手机搜到 `HoloCubic-XXXX`。
2. **正常闭环**：手机连热点 → 浏览器 `192.168.4.1` → 扫描 → 选家庭 SSID → 输密码 → 成功 → 屏幕显示新 IP → 手机切回原 Wi-Fi → 打开控制台与 `/weather/`。
3. **异常路径**：错误密码（保留 SoftAP、屏幕提示重试、不无限离线）、目标 AP 断电（退避后自动回退配网态）、换路由器（控制台「忘记网络」重配）。
4. **回归**：`/api/info`、`/api/wifi`、13/13 Lua API、8 个正式 App 与控制台手机端 390px 视口。

---

## 7. 落地取舍（2026-12-27 定稿）

1. **热点加密**：保持开放网络 `WIFI_AUTH_OPEN`，与 ClocTeck `clocteck-cubic*` 一致，手机无密码一键连热点。
2. **STA 连上后 SoftAP**：默认 30 s 后自动关闭；控制台「AP 常开」开关可切为 APSTA 常开（`POST /api/wifi/ap`）。
3. **重新配网入口**：以控制台「重新配网 / 忘记网络」为主；屏幕侧无额外 Setup 图标，避免与 App 图标轮播混淆，但在无凭据/配网中/断线回退时自动显示屏幕配网卡片。
4. **SmartConfig 与二维码**：与 P0 一起做（SmartConfig 可经控制台开关，二维码用 LVGL `LV_USE_QRCODE=1` 渲染，指向 `http://192.168.4.1/` 或新 STA IP）。

## 8. 实现对照与真机验收（持续更新）

| 模块 | 文件 | 落地内容 |
|---|---|---|
| HAL 状态机 | `components/hc_hal/src/hc_hal.c`、`include/hc_hal.h` | `hc_hal_wifi_scan`、`hc_hal_wifi_sta_begin_async`、`hc_hal_wifi_provision_start/end`、`hc_hal_wifi_forget`、`hc_hal_wifi_smartconfig_start/stop`、`hc_hal_wifi_ap_persist_set`、`hc_hal_wifi_tick`；目标 SSID 过滤 `got_ip`、3→5→10→15 s 退避、连续 6 次失败回退 SoftAP；mDNS `holocubic-XXXX.local`；`HC_WIFI_AP_IP` 公开为 `"192.168.4.1"` |
| HTTP API | `components/hc_http/src/hc_http.c` | `GET /api/wifi` 扩展、`POST /api/wifi`（含 `async=1`）、`GET /api/wifi/scan`、`POST /api/wifi/provision`、`/forget`、`/smartconfig`、`/ap`；统一 `json_escape` |
| 手机控制台 | `components/hc_http/web/index.html` + `tools/gen_http_web.py` | 扫描选网向导、密码显隐、异步进度、成功 IP 一键打开、重新配网 / 忘记网络 / SmartConfig / AP 常开开关 |
| 屏幕引导 | `main/hc_launcher.c` + `main/lv_conf.h` | 启用 `LV_USE_QRCODE=1`；`UNPROVISIONED/PROVISIONING/OFFLINE_RETRY+AP` 显示热点名+二维码+`192.168.4.1`；`CONNECTED` 显示新 IP+二维码 12 s 后回图标轮播，任意倾斜可跳过 |

### 真机验收记录（2026-12-27，微雪 ESP32-S3-LCD-1.3-C 棱镜版，固件 `0x22d875`）

| 项 | 结果 | 说明 |
|---|---|---|
| `1) CONNECTED` 启动态 | ✅ | STA `192.168.1.16`，mDNS `holocubic-d7ec.local` |
| `2) provision ON` | ✅ 0.04 s | 进入 `PROVISIONING`，400 ms 后 APSTA 起 `HoloCubic-D7EC @ 192.168.4.1`；屏幕显示 `SETUP WIFI` + 二维码 + `192.168.4.1`（棱镜视角实拍核验） |
| `3) ap_persist` 开/关 | ✅ | `/api/wifi/ap` 切换生效 |
| `4) /api/wifi/scan` | ✅ 2.93 s | 17 个 AP，含目标 `waiting` |
| `5) /api/wifi/smartconfig` 开/关 | ✅ 0.03 s | ESPTouch/AirKiss 启停均及时返回 |
| `6) POST /api/wifi` 错误密码 `async=1` | ✅ 0.05 s | 202 及时返回；随后 STA 断开、LAN 不可达，SoftAP 保留供重试 |
| `7) 凭据恢复与连接卡片` | ✅ | `/api/wifi` 回到 `CONNECTED`；前台应用运行时屏幕显示应用，退出后显示新 IP+二维码 12 s 再回图标轮播 |
| `8) /api/wifi/forget` | ✅ 0.02 s | 状态 `UNPROVISIONED`，主循环延迟 400 ms 后重开 SoftAP（串口日志确认） |
| `9) 回归` | ✅ | `/api/info`、`/api/apps`、`/api/webui`、`/audio/api/settings`、`/api/input`、`/api/imu`、`/api/system/fs/list`、`/` 全部 200 |

**关键稳定性修复（真机暴露后修复并复验）**：
- 内部 RAM 不足致 mDNS lwIP `sys_sem_signal` 崩溃：HTTP 大缓冲、Wi-Fi 扫描记录、mDNS 任务/缓冲迁 PSRAM，LCD 双缓冲收缩至 24 行，`CONFIG_SPIRAM_MALLOC_RESERVE_INTERNAL=98304` 保障 WiFi beacon DMA。
- LAN 侧 HTTP 配网时 `esp_wifi_disconnect()` / `esp_wifi_set_mode()` / `esp_smartconfig_stop()` 会重置 HTTP socket（`httpd_sock_err: error in send : 113`）：统一改为**延迟动作队列**（`HC_WIFI_DEFER_APPLY_STA/FORGET/START_AP/SMARTCONFIG`，400 ms 宽限），由 `hc_hal_wifi_tick()` 在主循环执行，HTTP 响应先落地。
- `hc_hal_wifi_forget()` 曾先清零 `s_sta_got_ip` 再判断延迟条件，导致分支永不命中；改为 `was_connected` 快照。
- 真机验收期间本机 Wi-Fi 全程保持连接路由器的 `waiting`，不切换 SoftAP；SoftAP 侧状态由串口日志与屏幕抓图验证，避免调试过程打断用户网络。

## 9. 产品官网展示（2026-12-28）

官网 <https://holocubic.zcwxt.com> 已按 Apple 官网的信息分层把配网流程纳入主叙事，位于「交互」与「应用」之间：

| 层级 | 锚点 | 内容 |
|---|---|---|
| 概览层 | `#setup` | 「开箱即连，四步点亮空中桌面」+ 四步总览条（上电发现 / 连入热点 / 扫描选网 / 确认地址），CTA 直达分步指南与本方案文档 |
| 任务层 | `#setup-steps` | 左侧四步 tablist（含键盘方向键导航），右侧设备屏 + iOS 风格手机界面双视角；前 3 步设备屏用真机棱镜视角实拍 `website/assets/setup-wifi.png`，第 4 步为连接完成示意；成功页「打开控制台」沿用输入设备 IP 的公网跳转逻辑 |
| 能力层 | `#setup-highlights` | 屏幕即入口（QR）、异步响应 0.05 s、连续 6 次失败自动回退 SoftAP |
| 细节层 | `#setup-details` | `<details>` 渐进披露：状态机与失败恢复、SmartConfig / mDNS、重新配网与 AP 常开、7 条 HTTP 接口一览 |

全局导航与移动菜单均已加入「配网」入口；开发者安装步骤和页脚文档区链接到本方案。桌面 1440px 与移动 500px 视口、步骤切换交互（含第 4 步成功页）均经无头浏览器截图核验。
