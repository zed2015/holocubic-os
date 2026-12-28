# 微雪 ESP32-S3-LCD-1.3-C（带棱镜版）开箱烧录与 ClocTeck Lua App 指南

> 目标：板子到手后**直接烧录** `firmware/build/holocubic_clocteck_compat.bin`，屏幕亮起、连上 SoftAP 后通过 HTTP 把 ClocTeck Lua App 推到 `/sd/apps` 并运行。
> 状态：macOS + ESP-IDF v5.4 从零干净重建通过（2026-12-26），板级参数按微雪官方 Wiki / 原理图 / ESP-IDF 工厂程序逐项核对。

## 0. 一页速览

```
Type-C 接电脑（CH343P 串口）──► idf.py -p <串口> flash monitor（或一键烧录 bin）
                                        │
                 屏幕点亮 240x240，串口打印 PSRAM / TF 卡 / QMI8658 / Wi-Fi IP
                                        │
                 连 Wi-Fi "HoloCubic-XXXX" ──► http://192.168.4.1
                                        │
          curl -X POST /api/system/fs/upload?path=/sd/apps/hello/... （上传 app.info + main.lua）
          curl -X POST /api/rescan ; curl -X POST /api/launch?id=hello
                                        │
                                        ▼
                    240x240 屏幕运行 Lua App；倾斜板子触发 imu.on，按 BOOT 退出
```

## 1. 板级规格与真实 GPIO（已写入 `hc_hal.h`）

微雪 **ESP32-S3-LCD-1.3-C**（SKU 30559，带棱镜）：ESP32-S3R8（16 MB Quad Flash + 8 MB OPI PSRAM）、1.3" 240×240 **ST7789V2** SPI 屏、QMI8658 六轴 IMU、TF 卡槽、板载单颗 WS2812、CH343P USB-UART。

> 2026-12-26 按微雪官方 `docs.waveshare.net/ESP32-S3-LCD-1.3` 与 `ESP32-S3-LCD-1.3-Demo.zip`
> （`User_Setup.h` / `ST7789_Init.h` / `ST7789_Rotation.h` / `AstronautClock_Prism.ino` / `SD_Video_Prism.ino`）
> 逐项校验并修正：屏驱动实为 ST7789V2（非 SH8601）、背光 GPIO20（非 GPIO4）、
> 棱镜版 `MADCTL=0x88` + `rowstart=80` + `INVON`、板上无物理按键。

| 外设 | GPIO | 说明 |
| --- | --- | --- |
| LCD `SCK / MOSI / DC / CS / RST / BL` | `40 / 41 / 38 / 39 / 42 / 20` | SPI2_HOST，20 MHz；`LCD_BL=20` 高电平亮（LEDC ch3 PWM） |
| QMI8658 `SCL / SDA` | `48 / 47` | I2C0，400 kHz，WHO_AM_I = 0x05，地址 0x6B（回退 0x6A） |
| TF 卡 `CLK / CMD / D0` | `21 / 18 / 16` | SDMMC 1-wire，同官方 `sd_card_bsp.c` |
| WS2812 | `15` | 单颗，RMT 驱动 |
| 按键 | 无 | GPIO0 接自动下载/复位电路，不可轮询；5 个按键全部 `-1` |
| UART0（CH343P） | `43(TX) / 44(RX)` | 烧录与日志口，115200 bps |

板载**没有**物理按键，ClocTeck 的 Home / 倾斜交互由 QMI8658 通过 `hc_event.c` 合成标准按键事件 + `HC_EV_IMU` 承接，官方 Lua App 无需修改。

### ClocTeck 输入全集与微雪板等效替代

ClocTeck 官方硬件输入（`clocteck.com/pages/holocubic`、`holocubic-apps/README_LUA.md`）：
- **背面 HOME 键**：`key.HOME` 的 `START/SHORT/LONG_START/LONG_REPEAT/LONG_END`（短按退出，长按退出/菜单）；
- **姿态倾斜**：左/右倾选 App、后倾约 2 s 打开；App 内通过 `app.on("imu")` 收 `roll/pitch`，通过 `key.LEFT/RIGHT/UP/DOWN` 做方向交互；
- **蓝牙手柄**：`gamepad` / `nes.input`（2048、nesgame、settings 等）。

微雪板只有 QMI8658，固件层（`firmware/main/hc_event.c` + `hc_hal.c`）的等效映射：

| ClocTeck 输入 | 微雪板等效动作（默认 `home` 模式） | 产出事件 |
| --- | --- | --- |
| HOME 短按 | 纯正前倾 `roll > +20°` 且 `\|pitch\| < 10°` 后回正；或水平时 1.5 s 内轻敲板子 2 下 | `key.HOME` START + SHORT |
| HOME 长按 | 纯正前倾保持 ≥2500 ms（默认，`/api/input?long_ms` 可调 500–10000） | `key.HOME` LONG_START / LONG_REPEAT / LONG_END → 退回图标选择界面（定位当前 App 图标） |
| LEFT / RIGHT | 左倾 `pitch > +20°` / 右倾 `pitch < -20°`（10° 滞回） | `key.LEFT` / `key.RIGHT` 完整序列 |
| UP | 前左对角（前倾 >20° + 左倾 >20°） | `key.UP` 完整序列 |
| DOWN | 后倾 `roll < -20°` | `key.DOWN` 完整序列 |
| 摇一摇 / 后倾 2.5 s | 物理摇晃 / 后倾保持 2.5 s | 原生 `app.on("imu")`、`imu.raw()`（鱼缸投食 / 切钓鱼模式） |

**分方向阈值 + HOME 专用角**：板子原值默认已固化为 `firmware/components/hc_hal/include/hc_hal.h` 的 `HC_INPUT_*_DEFAULT_*` 单一真源（**2026-12-28 用户澄清：产品仍在打磨阶段，直接覆盖开发，不再保留上一轮 25/35/30/30/14/40/15 的旧默认兼容分支**；新设备 / 清除 NVS `"hc_input"` 时生效，已存 NVS 角度键仍优先覆盖，`flip` 以 NVS 校准键优先且 `reset=1` 不清 `flip`；`hc_hal.c` 旧 `HC_TILT_*` 宏仅保留兼容别名）：

| 参数 | 编译默认宏 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `profile` | —（代码默认 `HC_INPUT_PROFILE_HOME`） | `home` | 前倾=HOME、左/右倾=LEFT/RIGHT、后倾=DOWN、前左对角=UP |
| `fwd` | `HC_INPUT_FWD_DEFAULT_DEG` | `20°` | 前倾 / UP 对角进入角（各方向进入角 12–85° 可调） |
| `back` | `HC_INPUT_BACK_DEFAULT_DEG` | `20°` | 后倾 DOWN 进入角 |
| `left` / `right` | `HC_INPUT_LEFT_DEFAULT_DEG` / `HC_INPUT_RIGHT_DEFAULT_DEG` | `20°` / `20°` | 左 / 右倾进入角 |
| `exit` | `HC_INPUT_EXIT_DEFAULT_DEG` | `10°` | 回正滞回，自动保证低于最小进入角至少 4° |
| `home` | `HC_INPUT_HOME_DEFAULT_DEG` | `20°` | HOME 键专用前倾角（20–85°） |
| `guard` | `HC_INPUT_GUARD_DEFAULT_DEG` | `10°` | 左右倾抗误触门限（5–45°，`\|pitch\|` 达此角即抑制 HOME） |
| `home_long_ms` | `HC_INPUT_HOME_LONG_DEFAULT_MS` | `2500 ms` | 前倾保持触发 HOME 长按退出 |
| `tap_g` / `tap_count` | `HC_INPUT_TAP_G_DEFAULT` / `HC_INPUT_TAP_COUNT_DEFAULT` | `0.25 g` / `2` | 1.5 s 内轻敲 2 下合成 HOME 短按 |
| `flip` | `HC_INPUT_FLIP_DEFAULT` | `true` | 仅取反 roll 使前倾为正，pitch 保持左倾为正 |

这样左右摇选图标带出的前倾分量不会误触发 HOME 短按直接启动 App；想让 HOME 更保守可把 `home` 调高（如 30°）。倾斜超过回正角期间不识别敲击，避免摇动误投食。固件后台「系统 → ClocTeck 输入等效层」提供七个角度输入框与「保存阈值 / 恢复默认」按钮，也可通过 `GET/POST /api/input?fwd=&back=&left=&right=&exit=&home=&guard=`（或 `*_deg`）设置；`enter=` 作为兼容参数一次设置四个方向，`reset=1` 恢复默认。所有阈值与长按/敲击参数写入 NVS `"hc_input"`，重启保留。

**方向约定**：`flip` 只修正微雪板 QMI8658 前后轴（`roll` 前倾为正），`pitch` 保持左倾为正，与官方 CyberAquarium 的水面倾角、主页面左右选 App 一致；NVS `"hc_input"/"flip"` 持久化。
**轻敲投食**：`hc_event.c` 在 50 Hz 采样中检测 20 ms 加速度突变，仅在板子接近水平（`|roll|,|pitch| <= exit_deg`）时，1.5 s 内累计 `tap_count` 次（默认 2，`tap_g=0.25g`）就合成一次 HOME 短按；官方 CyberAquarium 已本地补丁为「观赏模式 HOME 短=投食，钓鱼模式 HOME 短=拉杆」（`sim/sd/apps/CyberAquarium/main.lua`），因此**敲两下板子或短前倾都能投食**。

可选 `dpad` 模式（`POST /api/input?profile=dpad`）：前/后/左/右倾 = UP/DOWN/LEFT/RIGHT，强前倾 >70° = HOME。
`GET/POST /api/input` 可在线调 `profile/fwd/back/left/right/exit/home/guard/flip/long_ms/tap_g/tap_count/reset` 并注入测试按键（`inject=HOME:LONG_START`），无需重烧。
「一键注入」即 `POST /api/input?inject=...`：跳过手势直接向当前 App 投递一次模拟按键，仅用于验证映射。
`GET/POST /api/imu?flip=1|0|toggle` 可即时翻转前后方向，结果持久化在 NVS `"hc_input"/"flip"`（重启/重烧不丢）。

**内置图标选择界面（`firmware/main/hc_launcher.c`）**：纯 C + LVGL，不依赖 Lua VM / SD 卡。
前台 App 退出后自动显示（替代黑屏），并自动定位到**刚退出 App 的图标**；左/右倾切换其他 App 图标，短按 HOME（前倾轻点）启动选中 App。配网屏仅在真正需要配网时出现（见 §4）；已连网（含 AP 常开）或 App 退出时直接回图标轮播，不会永久停在连网二维码界面。
交互约定：App 内前倾保持 ≥2.5s（HOME 长按）→ 退回图标选择界面（定位当前 App 图标）→ 左右摇切图标 → 短按 HOME 启动。**App 运行期间左/右倾仅投递 LEFT/RIGHT 给 App 本身，绝不切 App**（避免鱼缸水面倾斜与 2048 方向操作误切）。也可在网页控制台「应用」页直接点启动。

**可部署的官方 App（`sim/sd/apps/`，均为官方 320×240 源码改 240×240）**：
- `CyberAquarium`：官方赛博鱼缸 1.3.36（观赏/钓鱼、霓虹线稿、投食）
- `MatrixRain`：代码雨屏保（纯视觉，零依赖）
- `ConwayLife`：生命游戏屏保（纯视觉，零依赖）
- `2048`：四向倾斜直接对应 UP/DOWN/LEFT/RIGHT，最适合检验输入等效层
- `clock` / `hello`：基础时钟与输入测试
- 备选 `tools/optional_apps/FluidPendant`：FLIP 风格流体挂件，IMU 倾斜驱动；`HC_MAX_LUA_SOURCE` 已放宽至 96KB，待部署。
- `weather`：精简 240×240 天气卡片（官方 320×240 原版保留为 `sim/sd/apps/weather/main.upstream.lua`），复用官方背景与图标资源。固件 `http.get/post` 已基于 `esp_http_client` 实装，天气 App **由板子直接发起真实 HTTP 请求**：默认走 Open-Meteo（免费无 Key、支持中文城市名，先 geocoding 按城市名取经纬度，再拉实况并映射 WMO code 到官方背景/图标），后台只需填城市名（如「武汉」）；`weather.json` 的 `api_url` 可配置自定义接口（占位符 `{city}/{lat}/{lon}`，返回 `{"code":"200","now":{...}}`），`refresh_s` 控刷新周期（默认 600s），实况缓存写回 `weather.json` 供离线显示。天气后台由 `weather/main.lua` 自己用 `httpd.dynamic` 注册在 `/weather/`（含 `admin.html`、`/config`、`/refresh`），固件不内置天气后台。

**App 后台管理页（全部由 App Lua 提供）**：遵循 ClocTeck 契约 `app.route_base()` = `/<app-id>`，各 App 用 `httpd.dynamic()` 注册自己的 WebUI（如官方鱼缸 `/CyberAquarium/` 的 `control.html`、天气 `/weather/` 的 `admin.html`），App 退出时路由自动注销。固件控制台「应用」页操作区固定为「启动 / 退出 / 管理」三列对齐，「管理」在第三列；无 WebUI 的 App 第三列留空。对 `app.info` 声明 `allow_webui = true` 或已注册 Lua 路由的 App 显示可点「管理」按钮（不再因未运行而置灰）：点击先查 `GET /api/webui?id=<app>`，若 `live=false` 则自动 `POST /api/launch?id=<app>` 并轮询至就绪，随后直达 `/<app-id>/`（无 admin 前缀）；当前 `CyberAquarium`、`weather` 有 WebUI 路由，`MatrixRain` / `ConwayLife` / `2048` 等无路由 App 第三列留空。固件 `GET /api/webui` 在保留 `ok/foreground/routes` 的基础上扩展 `webui_apps`/`live_apps` 及 `?id=<app>` 查询（详见 [`CLOCTECK-HTTP-COMPAT.md`](CLOCTECK-HTTP-COMPAT.md) §3.1）。

托管组件依赖（`firmware/main/idf_component.yml`）：`espressif/lua ^5.5.1`、`lvgl/lvgl ~8.3.11`、`espressif/esp_lcd_sh8601 ^1.0.0`（已不用于真机显示）、`espressif/led_strip ^3.0.0`。

## 2. 已落地的板级适配

- **显示**：照抄官方 `ST7789_Init.h` (INIT_SEQUENCE_3) 命令表（含 `TFT_INVERSION_ON` / `0x21`），
  直接用 `esp_lcd_panel_io_tx_param` / `tx_color` 驱动，`LV_COLOR_16_SWAP=1`；
  棱镜版 `MADCTL=0x88`（MY|BGR）+ `Y_OFFSET=80`（rowstart=80），无棱镜版 `0xC0` + `Y_OFFSET=80`
  （`hc_hal.h` 的 `HC_LCD_PRISM` 可切换，真机也可通过 `GET /api/panel?madctl=0x88&yoff=80&inv=1` 运行时调屏）。
  LVGL 双缓冲 `240×40×2`（各 19.2 KB）位于内部 DMA RAM（真机 BSS 外移 PSRAM 后内部动态 DMA 区仅约 86 KiB，120 行会导致第二块分配失败）。
- **存储**：优先挂载 TF 卡到 `/sd`（不自动格式化用户卡）；无卡时回退片上 `storage` FATFS 分区（6 MB），挂载后自动建 `/sd/apps`。两者 Mount point 一致，ClocTeck 契约不变。
- **IMU**：`hc_hal_imu_read()` 读 QMI8658（±8g / ±1024dps），换算 roll/pitch（首帧姿态为零点）与 gx/gy/gz；`hc_event.c` 用独立 50 Hz FreeRTOS 任务采样并按 25 Hz 投递 `HC_EV_IMU`（带真实毫秒时间戳），不受重渲染导致的主循环降帧影响，官方 `fishing_input.lua` 的后倾 2.5 s 切钓鱼模式得以成立。
- **Wi-Fi / HTTP**：`hc_hal_wifi_init()` 优先 NVS `"hc_wifi"` 的 STA 凭据（8 s 超时），否则开 SoftAP `HoloCubic-XXXX` / `192.168.4.1`；管理 HTTP 11 条路由监听 `:80`，大缓冲改堆分配、`stack_size=8192`。
- **Console**：`CONFIG_ESP_CONSOLE_UART_DEFAULT=y`（UART0，115200），因为微雪板 Type-C 经 CH343P 接 UART0，未引出原生 USB Serial/JTAG。
- **分区 / 内存**：16 MB 布局，双 OTA 各 4 MB + storage 6 MB + coredump 512 KB；八线 PSRAM（CLK30/CS26，80 MHz）、`dio` 80m 烧录 + 运行时 QIO。

## 3. 编译与验证结果（从零干净重建）

```bash
. $HOME/esp/esp-idf/export.sh
cd holocubic-fw/clocteck-compat/firmware
idf.py set-target esp32s3 && idf.py build
```

- 固件：`build/holocubic_clocteck_compat.bin` = `0x1ad100`（1.76 MB），ota_0（4 MB）还剩 58%；`esptool image_info` Checksum / Validation Hash 有效。
- 分区表：`gen_esp32part.py --verify --flash-size 16MB` 通过，末址 `0xEA0000 ≤ 0x1000000`，无重叠越界。
- 关键配置：`CONFIG_LV_CONF_SKIP=n`（`main/lv_conf.h` 生效，ELF 含 Montserrat 字体）、`LV_COLOR_16_SWAP=1`、`SPIRAM_MODE_OCT`、`ESP_CONSOLE_UART_NUM=0`。
- Python 回归：`selftest 9/9`、`unittest 20/20 OK`、`loop demo PASS`、`contract_check 5/5`、`compat_scan 19/20`（BTC 为上游参考 App 语法问题，与基线一致）。模拟器与固件逻辑分辨率均已统一 **240×240**。

## 4. 开箱烧录与上电自检

```bash
# macOS：CH343P 通常是 /dev/cu.usbserial-* 或 /dev/cu.wchusbserial*（VID 0x1A86）
ls /dev/cu.usbserial* /dev/cu.wchusbserial* 2>/dev/null
system_profiler SPUSBDataType | grep -A3 -i "1A86\|CH343"

# 一键烧录 + 监视
idf.py -p /dev/cu.usbserialXXXX flash monitor

# 或跳过 IDF 环境直接用 esptool：
python -m esptool --chip esp32s3 -b 460800 --before default_reset --after hard_reset \
  --flash_mode dio --flash_size 16MB --flash_freq 80m \
  write_flash 0x0 build/bootloader/bootloader.bin 0x8000 build/partition_table/partition-table.bin \
  0xf000 build/ota_data_initial.bin 0x20000 build/holocubic_clocteck_compat.bin
```

正常启动日志顺序：

1. bootloader：`SPI Flash Size: 16MB`、`PSRAM ... Octal / 8MB`、`PSRAM memtest ... passed`
2. `hc_hal`：`TF card mounted at /sd` 或 `FATFS mounted at /sd (internal storage)`
3. `hc_hal`：`display ready 240x240 RGB565 (ST7789V2 prism, madctl=0x88, yoff=80, inv=1)`
4. `hc_hal`：`QMI8658 ready (I2C=0x6b)`（未焊/未找到时只警告不阻断）
5. `hc_hal` Wi-Fi：首次为 SoftAP `HoloCubic-XXXX`（`192.168.4.1`），已配 STA 则打印 STA IP
6. `hc_http`：`admin HTTP server listening on :80`；`hc_appmgr`：扫描 `/sd/apps` 结果

**首板上电连网（手机向导，参考 ClocTeck 闭环）**：无 NVS 凭据时屏幕自动显示 **SETUP WIFI** 配网卡片（热点名 `HoloCubic-XXXX`、地址 `192.168.4.1`、二维码）。手机扫码或连热点后打开 `http://192.168.4.1/`，在「系统」页点**扫描网络** → 点选家庭 SSID → 输密码 → 异步连接（轮询进度）→ 配网成功一次性显示 **CONNECTED** + 新 IP + 二维码（12 s 后回图标轮播，任意倾斜可跳过，App 退出不再重弹），手机切回原 Wi-Fi 扫码/点「打开控制台」即可进入 `http://<设备IP>/`；亦可访问 `http://holocubic-XXXX.local`。凭据存 NVS `"hc_wifi"`，默认 STA 连上 30 s 后关闭 SoftAP（控制台可开「AP 常开」）；输错密码或路由器断电退避 6 次后自动回退 SoftAP 并进入 `HC_WIFI_STATE_REPROVISION`（真正需要用户重配时才显示 `SETUP WIFI`），不会卡在离线态。

**控制台自助重配**：「重新配网」进入 APSTA 配网态（保留原凭据），「忘记网络」清凭据回 `UNPROVISIONED` 配网态；也支持 SmartConfig（EspTouch）。命令行等价接口：`GET /api/wifi/scan`、`POST /api/wifi`（JSON `{"ssid":"...","pass":"...","async":1}`）、`POST /api/wifi/provision`、`POST /api/wifi/forget`、`POST /api/wifi/smartconfig`、`POST /api/wifi/ap`；详见 [`WIFI-PROVISIONING-PLAN.md`](WIFI-PROVISIONING-PLAN.md)。

**显示方向若不对**：无需重烧，直接调 `GET /api/panel?madctl=0x88&yoff=80&inv=1`（棱镜版官方值；
红蓝反色可试 `madctl=0x80` 或 `0x00`，上下镜像试 `0xC8`，全反色试 `inv=0`）。
要固化到固件则在 `hc_hal.h` 改 `HC_LCD_MADCTL` / `HC_LCD_Y_OFFSET` / `HC_LCD_PRISM`；
RGB565 字节序在 `main/lv_conf.h` 的 `LV_COLOR_16_SWAP`（1 ↔ 0）。

## 5. 部署第一个 Lua App（HTTP）

固件与模拟器的 11 条路由完全同构（`tools/contract_check.py` 5/5）：

```bash
BOARD=http://192.168.4.1

curl -s $BOARD/api/info          # 查看固件版本、heap_internal/heap_psram、last_error
curl -s $BOARD/api/apps          # 查看 App 列表

# 上传 hello（自带 240x240 示例；上传接口自动建父目录）
curl -s -X POST "$BOARD/api/system/fs/upload?path=/sd/apps/hello/app.info" \
     -H "Content-Type: application/octet-stream" --data-binary @sim/sd/apps/hello/app.info
curl -s -X POST "$BOARD/api/system/fs/upload?path=/sd/apps/hello/main.lua" \
     -H "Content-Type: application/octet-stream" --data-binary @sim/sd/apps/hello/main.lua
curl -s -X POST "$BOARD/api/rescan"
curl -s -X POST "$BOARD/api/launch?id=hello"

# 整包部署（含 assets/、font/）与停止
python tools/loop.py cycle sim/sd/apps/hello --id hello --base $BOARD
curl -s -X POST "$BOARD/api/stop"
```

`413 bad size` 表示单文件 >8 MB；`400 path escapes /sd` 表示路径被沙箱拒绝。按一下 BOOT 键即可触发 `key.HOME` 让 `hello` 退出。

## 6. 官方 ClocTeck App 上板顺序

均在 240×240 模拟器下通过 `compat_scan`（19/20）：

| 顺序 | App | 依赖能力 | 观察点 |
| --- | --- | --- | --- |
| 1 | `hello` | label/tmr/key | 文字出现，按 BOOT 退出 |
| 2 | `clock` | `lv_img` + PNG + 字体 + `time` | 240×240 面板与时钟刷新 |
| 3 | `MatrixRain` / `ConwayLife` | `lv_canvas` 真实像素缓冲 | 绿色字符雨 / 生命游戏 |
| 4 | `NixieClock` | 多张 PNG + 布局 | 辉光管数字 |
| 5 | `spectrum` / `2048` | canvas 连续绘制 + 按键/IMU | 频谱环 / 倾斜操控游戏 |
| 6 | `weather` | `lv_font_load` + `http`（STUB） | 字体加载成功，无网络停在占位界面属正常 |
| 7 | `settings` | 样式丰富 + wifi STUB | 列表项样式正常 |
| 8 | `devtools`（service） | `httpd` STUB | 不上屏，日志出现 ready 即可 |

> `BTC` 上游 `main.lua` 首行是 78 个 `+`，模拟器与真机都会报语法错误，属上游文件问题，跳过即可。

## 7. 每次改动后的一致性验证

```bash
.venv/bin/python tools/contract_check.py            # 5/5 in sync
.venv/bin/python tools/compat_scan.py --frames 3    # 19/20 launched cleanly
.venv/bin/python -m sim.main selftest               # 9/9
.venv/bin/python -m unittest discover -s sim/tests  # 20 tests OK
.venv/bin/python tools/loop.py demo                 # PASS (240x240)
```

## 8. 故障排查表

| 症状 | 可能原因 | 定位 |
| --- | --- | --- |
| 看不到任何日志 | 串口选错（应接 CH343P 的 Type-C）或波特率非 115200 | `sdkconfig.defaults` 的 `ESP_CONSOLE_UART_DEFAULT` |
| 黑屏 | 背光 GPIO20 未拉高、ST7789 初始化失败、MADCTL/偏移错 | `hc_hal_display_init()`、`/api/panel`、`HC_LCD_MADCTL` / `HC_LCD_Y_OFFSET` |
| 红蓝反色 / 花屏 | RGB565 字节序 | `main/lv_conf.h` 的 `LV_COLOR_16_SWAP` |
| 串口 `SD mount failed` | TF 卡未插且片上 `storage` 分区未烧 | `partitions.csv`、`hc_hal_sd_mount()` |
| `QMI8658 not found` | IMU 未焊或 I2C 引脚错；不阻断启动 | `HC_I2C_SCL/SDA_GPIO`、`hc_hal_imu_init()` |
| HTTP 连不上 | 未连 `HoloCubic-XXXX` 或已配 STA 但 IP 变化 | 看串口 `hc_hal` 打印的 IP |
| `lv_img_set_src` 图片不显示 | PNG 未启用或 `S:` 盘符未映射 | `lv_conf.h` 的 `LV_USE_PNG`、`LV_FS_STDIO_*` |
| `lv_font_load` 返回 nil | `.bin` 非 LVGL 字体格式 | `LV_USE_FONT_COMPRESSED`、官方 App 的 `font/` |
| 内存不足 / 上传失败 | 单文件 >8 MB 或 PSRAM 未启用 | `HC_HTTP_UPLOAD_MAX`、`sdkconfig.defaults` 八线 PSRAM |
| `mDNS ready` 后 `LoadProhibited (sys_sem_signal)` | STA 连上后内部 RAM 耗尽，lwIP 信号量分配失败 | 确认 `CONFIG_MDNS_TASK_CREATE_FROM_SPIRAM=y`、`CONFIG_MDNS_MEMORY_ALLOC_SPIRAM=y`；`HC_HTTP_MALLOC` 与扫描记录不强求 `MALLOC_CAP_INTERNAL` |
| `POST /api/wifi/provision` 后 `wifi:alloc eb len=752 fail` 崩溃 | APSTA SoftAP beacon 所需内部 DMA RAM 不足（`ieee80211_hostap_attach`） | `HC_SCREEN_BUF_LINES=24`（LCD 双缓冲 23 KB）、`CONFIG_SPIRAM_MALLOC_RESERVE_INTERNAL=98304`（96 KB DMA 池） |

## 9. 仍待实装的 P1/P2 清单

- `hc_hal`：I2S 音频（ES8311/ES7210）与电池 ADC（GPIO6）；
- `hc_lua`：I2S 硬件实装、`viper.compile_c`（Xtensa 运行时编译，当前显式不可用）、`websocket` 的 `wss://` TLS；
- 多板 profile / 逻辑 320×240 缩放层（见 `MULTI-BOARD-R16N8.md`）；
- DevTools `/devtools/api/*` 官方 16 条路由、应用中心（Cubic Store）与 OTA 协议；
- `hc_dynapp`：`.so` 动态加载与 Host ABI v1（P2，ABI 表已就绪）。
