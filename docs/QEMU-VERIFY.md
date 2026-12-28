# QEMU 硬件级模拟验证（esp32s3 + 虚拟 RGB 屏 + open_eth）

记录在 **QEMU 9.2.2（Espressif 自定义版）** 上启动 `HC_QEMU=1` 固件、运行官方
`CyberAquarium` App（v1.3.36，240×240 适配）并验证 HTTP/App WebUI 生态闭环的完整流程。
真机（微雪 ESP32-S3-LCD-1.3-C 棱镜版）固件不受这些 QEMU 专用改动影响。

## 1. 构建 QEMU 镜像

```bash
cd firmware
source ~/esp/esp-idf/export.sh
idf.py -B build_qemu -DHC_QEMU=1 \
  -DSDKCONFIG=$PWD/build_qemu/sdkconfig \
  -DSDKCONFIG_DEFAULTS="$PWD/sdkconfig.defaults;$PWD/sdkconfig.defaults.qemu" build
cd build_qemu
python -m esptool --chip=esp32s3 merge_bin --output=qemu_flash.bin \
  --fill-flash-size=16MB --flash_mode dio --flash_freq 80m --flash_size 16MB \
  0x0 bootloader/bootloader.bin 0x8000 partition_table/partition-table.bin \
  0xf000 ota_data_initial.bin 0x20000 holocubic_clocteck_compat.bin
```

每次重编后 **必须手动 merge**（`idf.py flash` 产物不能直接喂给 QEMU）。若要保留已安装
的 `/sd` 数据，可先把旧 `qemu_flash.bin` 的 `0x820000..0xF20000` 区间拷回新镜像；
首次格式化 FATFS + 写入内嵌的 90 个 App 文件（3.3MB）在 QEMU 下约需 85 秒。

关键配置（`sdkconfig.defaults.qemu` + `partitions_qemu.csv`）：

- `CONFIG_ETH_USE_OPENETH=y`：启用 QEMU 内置 OpenCores MAC（`main/hc_qemu_net.c`）。
- `CONFIG_PARTITION_TABLE_CUSTOM_FILENAME="partitions_qemu.csv"`：ota_0 8MB @0x20000、
  storage 7MB @0x820000，以容纳内嵌官方 App 资源（CSV 不可带 UTF-8 BOM）。
- `CONFIG_SPIRAM=n`：QEMU 的 PSRAM 初始化会 ID read error，改由 `hc_hal.c` 把虚拟
  RGB VRAM 尾段 `0x20020000..0x201D4C00` 注册为「准 PSRAM」堆（声明 SPIRAM/DEFAULT，
  不声明 INTERNAL/DMA，避免任务栈落入非法地址）。

## 2. 启动 QEMU（带 HTTP 端口转发）

```bash
cd firmware/build_qemu
QEMU=~/.espressif/tools/qemu-xtensa/esp_develop_9.2.2_20261109/bin/qemu-system-xtensa
$QEMU -M esp32s3 \
  -drive file=qemu_flash.bin,if=mtd,format=raw \
  -drive file=qemu_efuse.bin,if=none,format=raw,id=efuse \
  -global driver=nvram.esp32c3.efuse,property=drive,value=efuse \
  -global driver=timer.esp32s3.timg,property=wdt_disable,value=true \
  -display sdl \
  -serial file:/tmp/qemu_serial.log \
  -monitor unix:/tmp/qemu_mon.sock,server,nowait \
  -nic user,hostfwd=tcp::8080-:80
```

启动成功关键行：

```
I (xxxx) hc_hal: QEMU VRAM tail registered as heap: 0x20020000..0x201D4C00
I (xxxx) hc_hal: FATFS mounted at /sd (internal storage)
I (xxxx) hc_hal: display ready 240x240 RGB565 (QEMU virtual RGB panel)
I (xxxx) hc_qemu_apps: app store ready: 0 files written, 90 already present
I (xxxx) hc_appmgr: rescan: 4 apps, 0 errors
I (xxxx) hc_qemu_net: QEMU open_eth up (SLIRP guest 10.0.2.15; host forward -hostfwd tcp::8080-:80)
I (xxxx) hc_http: admin HTTP server listening on :80 (ClocTeck fs API + web console)
I (xxxx) hc_lua: Lua VM created for CyberAquarium
I (xxxx) hc_appmgr: launched CyberAquarium (foreground)
```

## 3. 抓屏

monitor 是 unix socket，发送 HMP 命令（路径要带双引号）：

```
screendump "/tmp/screen.ppm"
pmemsave 0x20000000 115200 "/tmp/fb.bin"
```

PPM 为 240×240 P6，可用任意工具转 PNG。官方 App 截图：
`docs/screenshots/qemu-official-cyberaquarium-line.png`（默认 style=1 线稿）、
`qemu-official-cyberaquarium-neon.png`（style=4 霓虹）。

## 4. HTTP 生态闭环验证

```bash
B=http://127.0.0.1:8080
curl $B/CyberAquarium/state                     # frames/fps/fish/token/config
curl $B/CyberAquarium/                          # App 控制页 control.html (41KB)
curl $B/CyberAquarium/labels.js                 # 静态资源
curl $B/devtools/ ; curl $B/api/info ; curl $B/api/apps
TOKEN=$(python3 -c "import json,urllib.request;print(json.load(urllib.request.urlopen('$B/CyberAquarium/state'))['token'])")
curl -X POST -d "{\"token\":\"$TOKEN\"}" $B/CyberAquarium/feed   # {"fed":true}
```

实测结果（2026-12-26）：14 条 `/CyberAquarium/...` Lua 动态路由全部注册成功；
`feed` 无/错 token 返回 403 `{"error":"expired"}`，正确 token 返回 200 且 `feeds+1`、
`food+2`；`POST /CyberAquarium/settings` 可切换 style 1↔4、revision 校验正常；
默认 style=1 连续运行 >970 帧（约 70 秒）无报错、无 OOM，帧率约 14 FPS。

霓虹 style=4 长跑已稳定：连续 2278 帧（>200 秒，约 10–12 FPS）零 Lua 报错、零 OOM，
堆在 530–760KB 间往复无单调下降；截图 `docs/screenshots/qemu-official-cyberaquarium-neon-stable.png`。
此前在 ~1195 帧出现的 `inflate failed` 源于 miniz `mem_to_heap` 从 128B 起反复倍增
`realloc` 切碎 QEMU 1.7MB 准 PSRAM；改为静态 32KB LZ 字典 + Lua 缓冲后彻底消除（真机同样减少堆抖动）。

## 5. QEMU 专用适配一览（均只作用于 `HC_QEMU` 路径，真机不变）

| 问题 | 处理 |
|---|---|
| 无 PSRAM，内部堆仅 ~200KB，240×240 画布（115200B）OOM | `hc_hal.c` 注册 VRAM 尾段 1.7MB 为准 PSRAM；Lua 分代 GC（`LUA_GCGEN`）+ 低内存触发完整 GC；`hc_lv_bindings.c` 画布缓冲在 `lv_obj_del` 时释放 |
| LVGL 帧未上屏 / 画面偏色 | `hc_hal_display_flush` 调 `esp_lcd_panel_draw_bitmap`；`esp_lcd_qemu_rgb.c` 对 RGB565 做字节交换 |
| `while (ena==1)` 忙等耗尽 Lua 400ms 预算 | 改为 `vTaskDelay(1)` 轮询、最多 6 tick；QEMU 单次 Lua 预算放宽到 3000ms、入口启动 10000ms |
| 虚拟 GPIO0 恒低误报 HOME 长按致 App 退出 | `HC_QEMU` 下 `hc_hal_keys_init()`/`hc_hal_key_poll()` 直接返回 |
| 无 SD 卡 / 无 Wi-Fi / 无外挂 App 文件 | 回退片上 FATFS、跳过 Wi-Fi、`hc_qemu_apps` 内嵌 90 个 App 文件；`hc_qemu_net.c` 用 open_eth 提供网络 |
| `miniz` 编译与解压失败 | 补齐 `miniz_export.h` 与 `miniz_tinfl.c`，并把本地 tinfl 符号加 `hc_` 前缀绕开 ESP32-S3 ROM 旧版绝对符号 |
| 分区表 BOM | 手写 CSV 时不得带 UTF-8 BOM，否则 `gen_esp32part` 报 `Field 'type' can't be left empty` |

## 6. 在 QEMU 上暴露并修复的通用运行时问题（真机同样受益）

- `file:read(n)` 原硬限 65536B，导致官方 neon 模式读 145711B 姿态索引失败 → 上限提到 4MB 并补齐短读循环；`file.getcontents` 改 16KB 增量扩容。
- `zlib.inflate` 由 `tinfl_decompress_mem_to_heap`（128B 起倍增 realloc）改为静态 32KB LZ 字典 +
  `luaL_Buffer` 零 C 堆分配，支持 zlib/raw deflate 回退并保留 Adler-32 校验；消除长跑碎片化失败。
- `sjson.decode` 由 stub 补为递归下降 JSON 解析器（POST `/feed`、`/settings` 必需）。
- `i2s` 由万能 stub 表改为仅常量的纯表，官方 `microphone.lua` 正确降级为 `unavailable`。
- `keys` 全局别名补齐（官方 `fishing_input.lua` 使用 `keys.*`）。
- `hc_lua_bindings.c` / `hc_lv_bindings.c` 补齐官方 App 全部 LVGL 新绑定（canvas
  draw_arc/draw_img/transform/blit_rgb565、img_load_bmp565、snapshot_take/free、
  font_handle 字段、RGB565/BMP 位操作等）。
- 历史修复：Lua 5.5 `lua_resume` 需 `&nres`、`luaL_checkinteger` 浮点截断兼容、
  `lua_pushglobaltable` 后再注册、`lv_conf.h` 定义 `LV_CONF_H`、`lv_init()` 前置。
- 模拟器 Python 版已弃用（用户要求），后续验证只用 QEMU / 真机。

## 7. iOS 式分层与 320×240 逻辑缩放验证（2026-12-28）

默认 `build_qemu` 为 240×240 直通；另有独立 `build_qemu_scale` 验证 320×240 逻辑画布缩放到 240×240 物理面板：

```bash
printf 'CONFIG_HC_DISPLAY_SCALE_DEMO=y\n' > /tmp/scale_demo.defaults
idf.py -B build_qemu_scale -DHC_QEMU=1 \
  -DSDKCONFIG=$PWD/build_qemu_scale/sdkconfig \
  -DSDKCONFIG_DEFAULTS="$PWD/sdkconfig.defaults;$PWD/sdkconfig.defaults.qemu;/tmp/scale_demo.defaults" \
  reconfigure build
# 随后按 §1 merge_bin，并可从直通镜像拷回 0x820000..0xF20000 的 /sd 分区加速启动
```

验收结果（QEMU `esp_develop_9.2.2_20261109`）：

| 项 | 240×240 直通 | 320×240 letterbox 缩放 |
|---|---|---|
| 启动日志 | `display ready logic 240x240 -> phys 240x240` | `display ready logic 320x240 -> phys 240x240 fit=0` |
| `/api/traits` | scale 1.0、passthrough=true、viewport 240×240 @0,0 | `logic 320x240`、`physical 240x240`、`viewport 240x180 @0,30`、`scale 0.75`、`passthrough=false` |
| `AdaptiveLayout` | `b=15.0`，`hero 216x148 @12,50`，零 `last_error` | `b=15.0`，按 320 逻辑解算，零 `last_error`，实拍上下 30px 黑边 + 缩放画面正确 |
| `api_level` | `clocteck-superset-1` | `clocteck-superset-1` |

QEMU 虚拟 RGB 的 `draw_bitmap` 为整窗口单次更新（全局 `update_content`），逐行写会互相覆盖；`hc_hal.c` 对 `HC_QEMU && !passthrough` 使用整帧聚合缓冲 `s_scale_frame` 再一次性提交，真机 ST7789 SPI 逐行写不受影响。

本轮在 QEMU 上定位并修复的 3 处通用缺陷：Amoeba `am_addconstant` 在 `am_setrelation` 之后为右手项（`hc_layout_eq` 多取负号）、`hc_layout_anchor_terms` 对 `safe/env` 目标漏构造 LHS 且漏传表达式 offset、`hc_board.h` 未包含 `sdkconfig.h` 致 Kconfig 选项编译期不可见。
