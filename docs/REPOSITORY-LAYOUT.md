# 代码库目录结构

> 最后同步：2026-12-27。目录增减时必须同步本文件（见 [`CONTRIBUTING.md`](CONTRIBUTING.md)）。

## 顶层

```text
clocteck-compat/
├── README.md                  # 项目首页：定位、快速开始、文档索引
├── CONTRACT.md                # 历史三方共用接口契约基线 v1
├── HANDOFF.md                 # 换机交接说明
├── requirements.txt           # Python 辅助工具依赖
├── .gitignore                 # 忽略 build/、.venv/、managed_components/ 等生成物
├── docs/                      # 文档体系（见下）
├── firmware/                  # ESP-IDF 真机/QEMU 固件（主工程）
├── sim/                       # SD 卡 App 内容与历史桌面契约门禁
├── tools/                     # 构建、生成、检查脚本
└── website/                   # Apple 官网风格的产品展示站（纯静态，含真机实拍素材）
```

## `website/` — 产品网站

**线上发布**：https://github.com/zed2015/holocubic-os（GitHub Pages，自定义域 `holocubic.zcwxt.com`，见该仓库 `CNAME`）；发布目录 = 本目录内容 + `docs/*.md` 镜像 + `CNAME` + `.nojekyll`。

纯静态展示站，无外部依赖；`index.html` + `styles.css` + `app.js` + `assets/`（真机 240×240 屏幕实拍）。**所有 `assets/` 截图均按棱镜观察方向做过垂直翻转补偿**（`/api/screenshot` 原始帧缓冲上下颠倒，重抓请用 `tools/capture_prism_shots.py`，勿直接转存 BMP565）。信息架构参考 ClocTeck 官网（产品 Hero → 显示 → 交互 → 应用 → 开发者 → 规格），视觉遵循 Apple 官网规范（系统字体、大留白、深浅分段、毛玻璃导航、滚动淡入、响应式），本机构建/预览直接打开 `website/index.html` 即可。

## `docs/` — 文档体系

| 文件 | 职责 |
|---|---|
| `STATUS.md` | **实现状态单一真源**：HTTP 契约、Lua 模块、板级、交互定稿、STUB 评估与变更记录 |
| `ECOSYSTEM-VISION.md` | 生态级分层架构、兼容等级、API 兼容原则 |
| `CONTRIBUTING.md` | 文档同步铁律、代码/提交/验证/生态扩展规范 |
| `REPOSITORY-LAYOUT.md` | 本文件，目录结构与职责 |
| `BRINGUP.md` | 真机上板、烧录、部署、交互与排障一页指南 |
| `CLOCTECK-HTTP-COMPAT.md` | ClocTeck 公开 HTTP 契约与本固件逐条对照 |
| `LUA-API.md` | Lua 全局模块与函数覆盖清单（对照官方 `README_LUA.md`） |
| `LVGL-API.md` | `lv_*` / `LV_*` 绑定覆盖与固件对照 |
| `APP-PACKAGE.md` | `app.info` 包结构与生命周期 |
| `ARCHITECTURE.md` | 系统 / 代码 / 交互架构与固件映射 |
| `MULTI-BOARD-R16N8.md` | 多板 profile 与逻辑 320×240 缩放兼容层方案 |
| `WIFI-PROVISIONING-PLAN.md` | 新设备 Wi-Fi 配网闭环方案（对照 ClocTeck 官方指南，P0/P1/P2 分期，待确认） |
| `QEMU-VERIFY.md` | QEMU 硬件级模拟完整命令、适配表与抓屏方法 |
| `ROADMAP.md` | 阶段路线与验收标准 |
| `COMPATIBILITY.md`、`REFERENCE-AUDIT.md`、`COMPLIANCE.md` | 官方 App 兼容矩阵、参考库审计、许可合规 |
| `SIMULATOR-GUIDE.md`、`VIRTUAL-TARGET.md`、`compat-report.json` | 历史桌面门禁资料（**固件/App 验收已弃用 Python 模拟器**） |
| `screenshots/` | 真机与 QEMU 验证截图 |

## `firmware/` — ESP-IDF 固件

```text
firmware/
├── CMakeLists.txt             # 顶层工程定义
├── dependencies.lock          # ESP-IDF 组件依赖锁文件
├── main/
│   ├── main.c                 # app_main：初始化、主循环、HTTP/Lua/事件泵
│   ├── hc_event.c/.h          # QMI8658 50Hz 采样、虚拟键、敲击与 HOME 防误触
│   ├── hc_launcher.c/.h       # LVGL C 层图标轮播主页面（选 App / 启动）
│   ├── hc_qemu_net.c/.h       # QEMU open_eth 网络适配（#ifdef HC_QEMU）
│   ├── lv_conf.h              # LVGL 8.3 配置（中文字体/PNG/文件系统）
│   └── idf_component.yml      # 托管组件依赖（Lua、LVGL、led_strip、sh8601）
├── components/
│   ├── hc_core/               # 核心事件/常量/JSON 公共定义
│   ├── hc_board/              # L1.5 板级 profile 契约与 Kconfig（单一真源，含 hc_board.h/Kconfig）
│   ├── hc_display/            # L2.5 逻辑/物理 traits、safeArea、正逆映射与缩放 flush
│   ├── hc_layout/             # L3.5 Amoeba Cassowary 约束求解器 + hc/layout Lua 超集 API
│   │   └── src/vendor/        # Amoeba MIT 单文件源码（amoeba.h、lua_amoeba.c、LICENSE）
│   ├── hc_hal/                # 板级 HAL：SPI LCD、QMI8658、WS2812、Wi-Fi、存储、NVS
│   ├── hc_appmgr/             # App 扫描、app.info 解析、生命周期、HOME 长按全局退出
│   ├── hc_dynapp/             # 动态 App 装载辅助
│   ├── hc_lua/                # Lua 5.5 VM、事件派发、Lua 绑定
│   │   ├── src/hc_lua.c                 # VM 创建/运行/恢复/停止/事件投递
│   │   ├── src/hc_lua_bindings.c        # app/key/tmr/sjson/time/file/sys/http/... 绑定
│   │   ├── src/hc_lv_bindings.c         # LVGL 8.3 绑定（句柄表、样式、常量）
│   │   └── src/miniz/                   # miniz 单文件 zlib 解压（静态字典优化）
│   └── hc_http/               # HTTP 服务与 Lua httpd 桥
│       ├── src/hc_http.c                # 固件原生路由、/api/*、控制台、通配路由
│       ├── src/hc_http_lua.c            # Lua httpd 模块与主线程 handler 队列
│       ├── src/hc_http_web_html.h       # 由 gen_http_web.py 生成的内嵌控制台
│       └── web/index.html               # 控制台源码（改完必须重新生成头文件）
└── managed_components/        # IDF 组件管理器下载（.gitignore，不入库）
```

## `sim/sd/apps/` — App 包与 SD 卡内容

```text
sim/sd/apps/
├── CyberAquarium/             # 官方赛博鱼缸（240×240 适配 + 投食补丁 + web.lua 后台）
├── weather/                   # 真实 HTTP 天气卡片（main.lua + admin.html + weather.json）
├── MatrixRain/ ConwayLife/ 2048/ clock/ hello/ cyber_aquarium/
└── <每个 App>/app.info + main.lua + 图标/资源
```

部署方式：`PUT /api/system/fs/upload?path=/sd/apps/<id>/<file>` 上传真机，`POST /api/rescan` 重扫。

## `tools/` — 脚本

| 脚本 | 职责 |
|---|---|
| `gen_http_web.py` | 把 `hc_http/web/index.html` 转成 C 头文件 `hc_http_web_html.h` |
| `capture_prism_shots.py` | 从真机 `/api/screenshot` 抓取整套 App 画面，垂直翻转补偿棱镜后输出 PNG（可选同时保存未翻转原始帧） |
| `gen_app_icons.py` | 生成 App 图标资源 |
| `contract_check.py` | 历史固件↔桌面契约门禁 |
| `compat_scan.py` | 官方 App 兼容扫描（历史） |
| `loop.py` | 历史一键闭环脚本 |
| `optional_apps/` | 可选 App 样例 |

## 外部参考（不在本仓库）

`../ref/`：ClocTeck 公开 `holocubic-apps`、`README_LUA.md` / `README_LVGL.md`、AmoledOS 分层参考。API 有疑问时以官方 `README_LUA.md` 为准，并以 [`LUA-API.md`](LUA-API.md) 记录对齐差异。
