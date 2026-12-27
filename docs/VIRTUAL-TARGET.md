# 虚拟目标板与闭环迭代工作流

本文说明一个关键工程问题：**为什么不能把 C 固件「烧录」进桌面模拟器，以及本工程如何用「虚拟目标板 + 契约门禁」实现等价、可自动化、不漂移的闭环迭代。**

## 1. 先厘清概念：烧录、模拟器、同源双编译

| 概念 | 本质 | 本机可行性 |
| --- | --- | --- |
| 烧录（flash） | 把编译后的二进制写入 ESP32-S3 的 flash；目标必须有 MCU 和 flash | ❌ 模拟器是纯软件进程，没有 MCU/flash，物理上不存在「烧录到模拟器」 |
| 编译固件为桌面可执行（AmoledOS 范式） | 同一套 C 源码，板级 HAL 换成 `hal_sim.c`，用 mingw/SDL2/LVGL 编出桌面程序 | ❌ 本机无 gcc/clang/MSVC、无 cmake、无 ESP-IDF、无 SDL2 |
| **虚拟目标板（本工程方案）** | 用 Python + Lua 5.5 实现与固件同契约的可执行等效体，走同一套 HTTP 部署协议 | ✅ 已落地并闭环 |

AmoledOS 之所以能让「同一份固件跑在桌面」，靠的是 `sim/CMakeLists.txt` 把 `components/aos_*.c` 与 `sim/hal_sim.c` 一起编译。这条路的代价是必须安装一整套 C 工具链与图形/音频依赖；在本机不具备的条件下，本工程选择**契约等效 + 协议同构**的路线，把模拟器做成固件的「数字孪生目标板」。

## 2. 双实现同源的保证：契约门禁

`firmware/`（C / ESP-IDF）与 `sim/`（Python / Lua 5.5）是 `CONTRACT.md` 的两种实现。为防止在模拟器里迭代时与固件悄悄漂移，提供自动化门禁：

```bash
python tools/contract_check.py
```

它从两侧源码提取并逐项比对 5 类契约要素：

| 维度 | 固件来源 | 模拟器来源 | 当前状态 |
| --- | --- | --- | --- |
| 管理 HTTP 路由表 | `hc_http.c::s_uris[]`（11 条） | `sim/admin_http.py::ROUTES`（11 条） | 11/11 全同步 |
| 核心数值常量 | `HC_SCREEN_W/H`、`HC_FRAME_MS`、`HC_LUA_BUDGET_MS`、`HC_LUA_HOOK_COUNT`、`HC_MAX_SERVICES` | `sim/constants.py` | 全同步 |
| 全局 Lua 模块 | `hc_lua_bindings.c::register_module` | `sim/lua_api.py::g[...]` | 无缺失 |
| `app.info` 必填字段 | `hc_appmgr.c`（`has_name`/`has_entry`） | `sim/constants.py::REQUIRED_APPINFO_FIELDS` | 一致 |
| LVGL 绑定符号面 | `hc_lv_bindings.c` + `hc_lua_bindings.c`（核心表 + `hc_style_names[]` 展开 + no-op 表） | 启动 `SimRuntime` 取 Lua 全局 `lv_*`/`LV_*` | 官方 App 用到的 110 个符号双侧 0 缺失 |

第 5 项的数据源是官方 20 个 App 的 Lua 源码：提取其中出现的全部 `lv_*` 调用与 `LV_*` 常量，断言固件绑定与模拟器环境都能找到对应符号。这样"模拟器能跑"与"固件有实现"被同一个门禁锁在一起。

不一致时脚本返回非零退出码，可作为 CI 门禁（见 `docs/ROADMAP.md`）。

## 3. 协议同构：模拟器的管理 HTTP 面

`sim/admin_http.py` 是 `firmware/components/hc_http/src/hc_http.c` 的桌面孪生，路由、查询参数、JSON 响应形状完全一致：

| 方法与路径 | 作用 | 固件 / 模拟器 |
| --- | --- | --- |
| `GET /api/system/fs/list?dir=/sd` | 列目录 | 一致 |
| `GET /api/system/fs/stat?path=/sd/...` | 文件/目录状态 | 一致 |
| `POST /api/system/fs/upload?path=/sd/apps/<id>/<file>` | 上传文件（含路径逃逸防护） | 一致 |
| `POST /api/launch?id=<id>` | 启动 App（延迟投递，非空调用） | 一致 |
| `POST /api/rescan` | 重扫 `/sd/apps` | 一致 |
| `POST /api/stop?id=<id>[&service=1]` | 退出前台 / 停后台 service | 一致 |
| `GET /api/info`、`GET /api/apps` | 设备状态与 App 列表 | 一致 |

**并发模型也一致**：HTTP handler 运行在后台线程，绝不直接触碰 Lua/LVGL；`launch/stop/rescan` 只在 `SimRuntime` 上设置延迟请求，由主循环 `step()` 消费——对应固件里 httpd 通过 `hc_core` 事件总线间接影响 App。

启动常驻虚拟目标：

```bash
python -m sim.main serve --host 127.0.0.1 --port 8080
```

即可用与真机完全相同的 HTTP 调用部署 App（例如 `curl` 或上位机上传脚本）。

## 4. 一键闭环迭代

`tools/loop.py` 驱动完整闭环，全部走真实 HTTP：

```text
生成/修改 App（app.info + main.lua）
        │
        ▼
POST /api/system/fs/upload?path=/sd/apps/<id>/<file>   （逐文件上传）
        │
        ▼
POST /api/rescan  →  GET /api/apps                      （确认已扫描）
        │
        ▼
POST /api/launch?id=<id>                                （延迟启动）
        │
        ▼
主循环 step() × N 帧  →  导出 320×240 PNG
        │
        ▼
GET /api/info + 帧缓冲断言（非背景像素>0、last_error 为空）→ PASS / FAIL
```

常用命令：

```bash
# 内置 ClocTeck 风格综合示例：用 tmr + sjson + lv_* + key，走完整闭环
python tools/loop.py demo

# 部署本地任意 App 目录并闭环验证
python tools/loop.py cycle sim/sd/apps/hello --id hello --frames 5
python tools/loop.py cycle sim/sd/apps/clock --id clock --frames 5

# 仅上传（不运行）
python tools/loop.py deploy <app_dir> --id <id>
```

当前实测：内置 `loop_demo`、`hello`、`clock` 三个 App 均 **PASS**（真实 HTTP 上传 → rescan → launch → 5 帧渲染 → 断言通过），每帧导出 PNG。

## 5. 这条路线能覆盖什么、不能覆盖什么（诚实边界）

**能闭环验证**：App 包格式与校验、`app.info` 解析、Lua 5.5 脚本执行、ClocTeck API 语义、定时器/按键/退出生命周期、错误隔离与死循环防护、HTTP 部署协议、渲染输出、固件↔模拟器契约一致性。

**不能在本机验证（需真机 + IDF 工具链）**：ESP32-S3 的 C 代码编译、ST7789 SPI/DMA 屏驱、FATFS 实际挂载、`.so` 动态加载与 MMU/PSRAM、Wi-Fi/BLE/I2S/IMU 物理外设、LVGL 8.3 C 绑定。这些在 `firmware/` 中以完整实现或 `TODO(P1/P2)` 标注，见 `firmware/README.md` 与 `docs/ROADMAP.md`。

## 6. 迁移到真机的衔接点

当具备 ESP-IDF 环境后：

1. 在 `firmware/` 目录执行 `idf.py set-target esp32s3 && idf.py build`，按 `firmware/README.md` 核对引脚。
2. 用 `tools/contract_check.py` 继续守住固件与模拟器的契约一致性。
3. 用与 `POST /api/system/fs/upload` 同构的部署脚本，把模拟器里验证过的 App 直接推到设备 `http://<device-ip>/api/...`——**App 包与部署协议无需改动**。
4. `.so` 原生扩展（P2）按 `hc_dynapp` 的 Host ABI 契约补齐，对应 AmoledOS 的 `elf_loader`。
