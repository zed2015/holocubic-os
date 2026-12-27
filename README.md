# HoloCubic OS 官网

面向棱镜透明显示的开源桌面生态 · ClocTeck-Compat Runtime 产品展示站。

- 域名：`https://holocubic.zcwxt.com`
- 站点形态：纯静态 HTML / CSS / JS，无构建依赖、无外部资源
- 截图：全部为真机 240×240 屏幕实拍，已做棱镜视角垂直翻转校正
- `docs/`：工程文档镜像（实现状态单一真源为 `docs/STATUS.md`）

## 更新方式

站点源码维护在主线固件工程 `holocubic-fw/clocteck-compat/website/`，
真机截图请用 `tools/capture_prism_shots.py` 重抓（自动补偿棱镜上下翻转）。
同步到本仓库时把 `website/` 内容复制到本仓库根目录，并把主线 `docs/*.md`
同步到 `docs/`，保留 `CNAME` 与 `.nojekyll` 后提交。
