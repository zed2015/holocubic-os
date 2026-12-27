# 贡献与维护规范（开源标准）

> 生效日期：2026-12-27。本规范对任何修改（含 AI 辅助改动）同样生效。

## 1. 文档同步铁律（最高优先级）

**每次修改代码、后台、交互、配置或 App 后，必须在同一轮内同步文档，不等用户询问：**

| 改动类型 | 必同步文档 |
|---|---|
| 任何实质性改动 | `docs/STATUS.md`（实现状态单一真源 + 变更记录） |
| Lua 绑定 / 模块 / 签名 | `docs/LUA-API.md`、`docs/STATUS.md` |
| HTTP 路由 / 控制台 | `docs/CLOCTECK-HTTP-COMPAT.md`、`docs/BRINGUP.md`（如涉及用户操作） |
| 板级参数 / 引脚 / 烧录 | `docs/BRINGUP.md`、`.workbuddy/memory/MEMORY.md` |
| 目录结构变化 | `docs/REPOSITORY-LAYOUT.md`、`README.md` |
| 架构 / 分层决策 | `docs/ECOSYSTEM-VISION.md`、`docs/ARCHITECTURE.md` |

过时的文档比没有文档更危险：删除或修正旧说法，不要只追加新段落。

## 2. 长期记忆同步

项目级长期约定在 `.workbuddy/memory/MEMORY.md`，每日工作日志在 `.workbuddy/memory/YYYY-MM-DD.md`（追加写）。硬件参数、烧录方式、验证方式、用户交互定稿、协作铁律必须沉淀到记忆；临时排障与一次性路径不写入。

## 3. 代码规范

- **分层边界**：App 与 HTTP 契约层不直接依赖引脚/驱动常量；板级差异收敛在 `hc_hal` / board profile。
- **C 代码**：C99，ESP-IDF 组件按 `include/` + `src/` 分区；公共头文件只暴露稳定 API；内部辅助函数 `static`；日志统一 `ESP_LOGI/W/E` 带 `TAG`。
- **Lua 绑定**：优先对齐 `README_LUA.md` 签名；不做「假成功」桩；新增函数同步更新 `docs/LUA-API.md`。
- **后台网页**：源在 `hc_http/web/index.html`，改完必须运行 `python3 tools/gen_http_web.py` 重新生成 `src/hc_http_web_html.h`；改完用 `node --check` 校验内嵌 JS 语法。
- **App 后台**：写在各 App 自己的 Lua 中，固件不内置特定 App 后台；无 WebUI 的 App 不显示管理按钮。

## 4. 提交规范

- 每个功能/修复一个独立 commit，不留脏工作区（`git status --short` 为空）。
- 提交信息用 `feat: / fix: / refactor: / docs: / chore:` + 中文简述，例如 `feat: http 模块对齐 ClocTeck 官方签名`。
- 提交前执行 `git diff --check`，确认无空白错误与临时文件。

## 5. 验证规范

- **禁止 Python 模拟器作为固件/App 验收手段**；验证走 QEMU 硬件级模拟（`docs/QEMU-VERIFY.md`）或真机。
- 真机编译：在 `firmware/` 下 `source ~/esp/esp-idf/export.sh && idf.py build`。
- 真机烧录：CH343P 必须节流：`python /tmp/slow_flash.py 128 0.012 0.3 ... --flash_mode dio --flash_size 16MB --flash_freq 80m`（放在 `write_flash` 之后）。
- QEMU 构建：`idf.py -B build_qemu -DHC_QEMU=1 build` 后手动 `esptool merge_bin` 出 `qemu_flash.bin`。
- 批量改动先汇总、一次编译一次烧录；烧录耗时长时后台运行并并行做其他工作，定期主动汇报进度。

## 6. 扩展生态指南

### 新增板级 profile
1. 在 `hc_hal` 中增加板级参数（分辨率、屏驱动、棱镜、引脚、IMU、LED、存储）；
2. 在 `docs/MULTI-BOARD-R16N8.md` 与 `docs/STATUS.md` 登记；
3. 用 QEMU + 真机双验证，不破坏现有 profile。

### 新增 App
1. 在 `sim/sd/apps/<id>/` 提供 `app.info`、`main.lua`、图标与可选 `admin.html`；
2. 需要 Web 后台时自行 `httpd.dynamic(self.base .. "/", ...)` 并在 `app.info` 声明 `allow_webui = true`；
3. 通过 `PUT /api/system/fs/upload` 部署到真机 `/sd/apps/<id>/`，`POST /api/rescan` 后启动验证。

### 新增对外 API
先查公开契约（`docs/CLOCTECK-HTTP-COMPAT.md`、官方 `README_LUA.md`）；若属固件扩展，在 `docs/STATUS.md` 明确标注「本固件扩展」，避免与 ClocTeck 契约混淆。
