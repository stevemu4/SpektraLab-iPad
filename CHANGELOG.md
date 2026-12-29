# Still iPad 历史改动

## 2026-12-28 · Build 21 设备评审
延续 Build 20 的评审分支，加入印样圈片、九宫试片、配方对比、组照编排和本机定影版本。GitHub 仓库已更名为 Still，iPad 升级沿用原 Bundle ID。见[试用说明](./docs/Still-iPad-21.md)。

## 2026-12-04 · Build 17 设备评审
`ui/ipad-touch-review-20261204` 的 `144beed` 包含新照片默认无胶片、点选胶片即应用，以及已有照片保留原选择的行为。此版本在设备上安装和测试，仍处于评审阶段。Build 16 的界面在评审分支中撤回。
## 2026-12-03 · 图库和回收站
提交 `04c6c64` 简化图库分类。分支 `fix/ipad-library-trash-20261203` 的 `48b0d91` 修复回收站中编辑记录的保留，补充删除范围确认。
## 2026-12-01 至 12-02 · iPad 导入导出
`c21d523` 接入系统导入与导出面板，后续修订排版、未测文件大小显示和界面截图。开发约定与上游关系见 [STILL.md](./STILL.md)。

## 本机并行开发记录

- `archive/local-ipad-mini7-20261207` · 40 份本机改动，以 `6d61e3a` 为基础。
- `archive/local-build9-20261207` · 2 份本机改动，以 `b0967d3` 为基础。
- `archive/local-photo-workspace-20261207` · 13 份本机改动，以 `c5371ff` 为基础。

以上分支用于追溯本机工作副本。Build 17 评审仍使用 `ui/ipad-touch-review-20261204`。
