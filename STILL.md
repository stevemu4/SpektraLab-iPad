# Still 开发约定

## 分支与协作

`still` 指向 [stevemu4/Still](https://github.com/stevemu4/Still)。本地 `main` 跟踪 `still/main`。

**所有新工作一律从最新的 `still/main` 切分支。** 先运行 `git fetch still`，再为任务创建独立的分支和 worktree。例如：

```sh
git fetch still
git worktree add --no-track -b ui/photo-import .claude/worktrees/photo-import still/main
```

`upstream` 指向原作者仓库 `JamesQiu2005/SpektraLab`，只用于对照代码或拉取原作者的更新。需要查看上游变化时，可运行 `git fetch upstream`，再用 `git log --oneline still/main..upstream/main` 查看上游独有的提交。

Claude 负责审查代码、编写任务单、做小幅修改，并将工作分支推到 `still`。Codex 负责编译、测试、截图和合并。**合并到 `still/main` 前，必须由项目所有者在 iPad 真机上确认本次改动。**

## 名称与界面文案

- App 在所有语言中的显示名称统一为 **Still**。保留现有 Bundle ID。iPad 不提供观片台（Light Table）入口。
- iPad 界面不显示「Mac」「macOS」「访达」「Capture One」或「SpektraLab」字样。设置页和导入、导出页的文案由 `pad_settings_words` 和 `pad_io_words` 检查。
- 设置页「版本」下面一行的开源署名必须保留。

## 配色与照片背景

- Aurora Blend 渐变依次使用 `#FFE3E8`、`#E7D6FF`、`#C6CFFF`、`#8EB7FF`，正文色为 `#2E2546`。选中状态用浅紫色，操作按钮用蓝色 `accentFill`。
- Aurora 渐变只用于图库、设置、导入三个页面。冲洗、编辑、裁剪、导出页一律强制深色，包括系统处于浅色模式时。
- 照片四周只用中性灰。画布（`canvas`）用 `#1E1E1E`，浅色图库的照片留边用 `#E9E9E9`。渐变和选中状态都不能给照片留边染色。

## iPad 实现

iPad 页面使用 iOS 26 原生控件，包括 `NavigationSplitView`、`Form` 和玻璃按钮。文字跟随系统字号，不使用 `MacMetric`。`app/SpektraLab/Sources/Still/` 放 Mac 和 iPad 共用、Still 自己写的代码；`app/SpektraLab/Sources/Pad/` 只放 iPad 专属的壳子，不改 Mac 分支。

## 日志与网络

日志共享永久关闭。Still 不向原作者的服务器发送任何数据。

## 平台分工

每个任务开头先写明平台：**iPad**、**Mac** 或 **两边**。改动只能落在这个平台的文件里。

| 放在哪 | 归谁 | 规则 |
|---|---|---|
| `Sources/Pad/` | 只属于 iPad | 在第一个 `import` 之前，要有一个排除 Mac 的 `#if`（含 `!targetEnvironment(macCatalyst)`）包住整个文件 |
| `Sources/Still/Mac/` | 只属于 Mac | 在第一个 `import` 之前，要有 `#if targetEnvironment(macCatalyst)` 包住整个文件 |
| `Sources/Still/` 的其他部分 | 两边共用 | 改了就要两边都编译、都测 |
| `engine/`、胶片目录 | 两边共用 | 同上 |

- 分支名带平台：`still/ipad-…`、`still/mac-…`、`still/shared-…`。
- 提交信息开头带平台：`Still on the iPad:`、`Still on the Mac:`、`Still (both):`。
- **每次推送前，iPad 和 Mac Catalyst 两个版本都要编译通过**，不管这次改的是哪边。
- 任务写的是「iPad」，却必须改共用文件或 Mac 文件时，先停下来问 Weizai，不要顺手改。
- 合并前的真机确认：改 iPad 的，在 iPad mini 7 上确认；改 Mac 的，在 Mac 上确认；改共用部分的，两边都确认。
