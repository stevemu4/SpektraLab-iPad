# Still 开发约定

## 分支与协作

`still` 指向私有仓库 `stevemu4/SpektraLab-iPad`。本地 `main` 跟踪 `still/main`。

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
