# 多板适配与分辨率兼容层设计（ESP32-S3 R16N8 通用目标）

> 目标：**同一套源码 / 同一份 Lua App 契约**，既能跑在微雪 ESP32-S3-LCD-1.3-C（240×240 ST7789V2），
> 也能跑在 ClocTeck HoloCubic（320×240）以及任意 ESP32-S3 R16N8（16MB Flash + 8MB PSRAM）板子上。
> 状态：本文是设计与实施计划（2026-12-26 立项），代码尚未落地，实施顺序见 §6。

## 1. 现状盘点（已具备的 R16N8 能力）

- 编译目标本身就是 R16N8 规格：`dio 80m` 烧录、运行期 QIO、`SPIRAM_MODE_OCT`（8MB PSRAM）、16MB 分区表（末址 0xEA0000 无越界）。
- `hc_hal` 是唯一板级出口（`hc_hal.h` 里的 `HC_SCREEN_W/H`、引脚宏、`hc_hal_display_*`、`hc_hal_imu_*`、按键表），上层 `hc_core/hc_lua/hc_appmgr/hc_http` 不直接碰引脚。
- 已有两套板级实现：真机 ST7789V2（官方 `ST7789_Init.h` 命令表 + `esp_lcd_panel_io_spi` 直接驱动，`/api/panel` 可运行时调 MADCTL/行偏移/反色）+ QEMU 虚拟 RGB 屏（`qemu_components/esp_lcd_qemu_rgb`，尺寸/ bpp 可配）。
- 交互：微雪板无物理按键，QMI8658 → `HC_EV_IMU` → Lua `imu.on()`；ClocTeck 板另有 Home 键映射到 `key.HOME`。
- 存储：TF 卡优先挂 `/sd`，无卡回退内部 FATFS —— 两种板都能用。

## 2. 需要参数化的硬编码（全部在 5 处）

| 位置 | 现状 | 改造 |
|---|---|---|
| `components/hc_hal/include/hc_hal.h:33-34` | `HC_SCREEN_W/H = 240` | 由板级 profile 提供 |
| `hc_hal.h` 其余引脚宏（LCD 40/41/38/42/39/20、I2C 48/47、KEY -1、WS2812 15、`HC_LCD_PRISM`、`HC_LCD_MADCTL`、`HC_LCD_Y_OFFSET`） | 微雪专用值 | 移入各板 profile 头文件 |
| `hc_hal.c` 的 `hc_hal_display_init` | ST7789V2 init 命令表 + SPI 配置写死 | 按 profile 的 `lcd_ctrl` 分派（ST7789 / SH8601 / QEMU RGB） |
| `hc_hal.h` `HC_SCREEN_BUF_LINES 40`、`hc_hal.c` draw buffer 分配 | 按 240 宽写死 19.2KB/块 | 由 `width * lines * 2` 计算，并受内部 DMA RAM 上限约束（320 宽 × 30 行 ≈ 19.2KB/块） |
| `hc_lua_bindings.c:1173`（`lua_pushinteger(L, 240)`）、`main/lv_conf.h:21-22` `LV_HOR_RES_MAX/VER_RES_MAX` | 240×240 | 用板级逻辑分辨率（见 §4 兼容层），`lv_conf.h` 取最大值 320×240 |

## 3. 板级 profile（建议新增组件 `hc_board` 或并入 `hc_hal`）

```c
typedef enum { HC_LCD_SH8601_SPI, HC_LCD_ST7789_SPI, HC_LCD_QEMU_RGB } hc_lcd_ctrl_t;
typedef enum { HC_IMU_NONE, HC_IMU_QMI8658 } hc_imu_kind_t;

typedef struct {
    const char *name;            /* "waveshare-lcd13-prism" / "clocteck-holocubic" / ... */
    uint16_t phys_w, phys_h;     /* 物理屏分辨率：240x240 / 320x240 */
    uint16_t logic_w, logic_h;   /* 暴露给 App 的逻辑分辨率：统一 320x240（兼容层） */
    hc_lcd_ctrl_t lcd;
    struct { int sck, mosi, dc, cs, rst, bl; int host; } lcd_pins;
    uint8_t madctl; int8_t y_offset; uint8_t bpp; bool data_endian_big;
    struct { int scl, sda; hc_imu_kind_t kind; uint8_t addr; } imu;
    struct { int home, left, right, up, down; } keys;
    int led_gpio;                /* WS2812，-1 表示无 */
    int tf_clk, tf_cmd, tf_d0;   /* -1 表示无卡槽 */
    bool tilt_switch_apps;       /* ClocTeck 语义：左右倾斜切 App，后倾 ~2s 打开 */
} hc_board_desc_t;
```

选择方式：ESP-IDF Kconfig（menuconfig）

```
CONFIG_HC_BOARD_WAVESHARE_LCD13_PRISM   (当前默认，已验证)
CONFIG_HC_BOARD_CLOCTECK_HOLOCUBIC      (占位 profile，待实物/原理图核对)
CONFIG_HC_BOARD_QEMU                    (HC_QEMU=1 时自动选中)
CONFIG_HC_BOARD_GENERIC_R16N8           (通用 R16N8：引脚经 menuconfig 填，默认同微雪)
```

一个代码库编出多个 bin；`hc_board_current()` 返回所选 profile，`hc_hal` 内部只读 profile，不再出现板级宏散落。

### ClocTeck HoloCubic 的公开信息与缺口

- 已确认（官网/文档/hackaday）：ESP32-S3、**320×240**、8 MiB PSRAM、Wi-Fi/BT、SD 卡 App、Home + 倾斜、无触控、无电池、Lua + LVGL 8.3 + C++ Host。
- **未公开**：原理图、GPIO 表、屏幕驱动 IC（ST7789 还是别的）、IMU 型号、LED/背光引脚。
- 因此 profile 先按「ESP32-S3-R16N8 + 320×240 SPI 屏 + 倾斜 + Home + SD」写占位字段（标 `UNVERIFIED`），拿到实物或拆解照片/万用表测量/官方 App 外设行为后再填；原版 `peng-zhihui/HoloCubic` 的开源硬件（ESP32-PICO-D4 + 240×240 ST7789 + MPU6050）只作形态参考，不能直接套引脚。

## 4. 分辨率兼容层（核心）

**原则：App 永远看到 320×240 逻辑屏（ClocTeck 契约），物理屏差异在 `hc_hal` 的 flush 通路里消化。**

```
Lua App (写死/自适应 320x240)
        │  LVGL 8.3, LV_COLOR_DEPTH=16, LV_HOR_RES_MAX=320, LV_VER_RES_MAX=240
        ▼
LVGL 逻辑显示驱动：hor_res=320, ver_res=240（所有板一致）
        ▼  flush_cb(area, color_p)
hc_hal 兼容层  ── phys == logic? ──► 直通 draw_bitmap
        │否
        ▼  缩放/映射（fixed-point 最近邻，写入面板 draw buffer）
物理面板 draw_bitmap（240x240 SH8601 / 320x240 ClocTeck / QEMU RGB 任意尺寸）
```

- **模式 A（默认，微雪 240×240）**：等比缩放到 240×180 居中 + 上下各 30px 黑边（`scale = 3/4`）。
  最近邻整数/定点缩放：`src_x = dst_x * 320 / 240`，一行 240 像素、180 行，纯整数运算，S3 上 <5ms/帧级别，无额外 PSRAM 占用（用 2 行临时行缓冲 + 面板 draw buffer）。
  备选：铺满裁切（中心裁 240×240 逻辑区域，看两侧信息会丢）或 320→240 非等比压扁（不变比，但 UI 变形）。默认等比留黑边，可在设置里切换。
- **模式 B（ClocTeck 320×240）**：`phys == logic`，直通，零开销。
- **模式 C（未来 480×320 等）**：等比放大（整数 1.5×）同样走兼容层。
- **抵消的副作用**：LVGL 以 320×240 渲染后，微雪板上每帧写 240×180 区域，SH8601 局部刷新用 `esp_lcd_panel_draw_bitmap` 的窗口坐标带 y 偏移 30；面板本身支持任意窗口，无需整屏刷。
- **与现有 `cyber_aquarium` 的衔接**：它的 `W,H = 240,240` 与 `lv_canvas_create(240,240)` 改为 `LV_HOR_RES/LV_VER_RES`（或保持 240 自适应：`math.min(LV_HOR_RES, LV_VER_RES)`），就能两种屏都跑；官方 320×240 App 无需修改即可在微雪板以缩放方式显示。
- **QEMU 验证**：`esp_lcd_rgb_qemu_config_t` 的 `width/height` 可设 320×240（验证模式 B 与直通）和 240×240（验证模式 A 缩放输出），同一套 QEMU 流程即可覆盖两种板型。

### 倾斜交互兼容（与分辨率解耦，可独立做）

- 微雪板：GPIO0 HOME + QMI8658；ClocTeck：Home + 倾斜。
- 在 `hc_appmgr` 前加内建 launcher（固件级或 Lua 级）：左/右倾斜超过阈值切 App，后倾持续 ~2s 打开，Home 退出 —— 语义对齐 ClocTeck 官网描述；IMU 事件链 `QMI8658 → HC_EV_IMU → imu.on()` 已存在。

## 5. 不做 / 风险

- 不做「一个 bin 自动识别两块板」的运行时探测（IMU WHO_AM_I / LCD ID 探测可行但收益低，先按 Kconfig 出两个 bin；后续有余力再加）。
- ClocTeck 板引脚未知：未拿到实物前，ClocTeck profile 只能保证编译与 QEMU 320×240 逻辑验证，**不代表上电可用**。
- 微雪 240×240 缩放后文字边缘非整数倍最近邻会有锯齿；可后续加 2-tap 水平双线性（成本可控）。

## 6. 实施顺序

1. **板级 profile 抽取**（`hc_board.h` + Kconfig，微雪/QEMU 迁入，行为不变；真机 `build/` 与 `build_qemu/` 均需回归通过）。
2. **逻辑/物理分辨率解耦 + 模式 A 缩放 flush**（`hc_hal` flush 通路），QEMU 设 240×240 物理屏看 320×240 逻辑输出。
3. **QEMU 320×240 直通验证** + `cyber_aquarium` 改 `LV_HOR_RES/LV_VER_RES` 自适应。
4. **ClocTeck profile 占位 + ST7789 驱动分支**（若届时确认屏型号；esp_lcd ST7789 为标准组件 `espressif/esp_lcd_st7789`）。
5. **内建 Launcher（倾斜 + Home）** 与 ClocTeck 交互对齐。

## 240×240 官方 App 适配现状（2026-12-26）

`sim/sd/apps/CyberAquarium` 已直接适配 240×240（改 `Aquarium.left/right=14,226`、中心 x=120、水波节点 38、背景 BMP 与
玻璃块裁剪至 240 宽、`neon.lua` 快照 LRU 上限 48），在 QEMU 与 240×240 真机上可原生运行
（默认 style=1 线稿，style=4 霓虹亦可渲染）。

**2026-12-28 更新：模式 A 缩放兼容层已落地并通过 QEMU 实测。** 板级 profile 收敛到 `hc_board`，
逻辑/物理映射与 safeArea 收敛到 `hc_display`，Kconfig `CONFIG_HC_DISPLAY_SCALE_DEMO=y` 下 QEMU
以 320×240 逻辑画布 + 240×240 物理面板运行（0.75× 等比缩放、上下各 30px letterbox），
`AdaptiveLayout` 示例 App 按 `hc.traits()` 与 `layout.solve()` 自适应并实拍通过（见
[`QEMU-VERIFY.md`](QEMU-VERIFY.md) §7）。ClocTeck 实物引脚与 SH8601 驱动仍待硬件验证；
真机微雪板默认 `Kconfig` 逻辑尺寸 240×240 直通，零开销不受影响。
