# Still 2.4.2 · Build 22

iPad 评审版基于 Build 21 的 `bbd3e7c`。iPad 界面和共用编辑逻辑在一份工程中交付。应用仍叫 Still，工程名和引擎目录沿用 SpektraLab。覆盖安装时保留同一开发团队和 Bundle ID。不要先卸载旧版。

## 使用变化

| 场景 | Build 22 的行为 |
| --- | --- |
| A1 批量套用 | 试印时先核对照片，按实际会变的张数显示。锁定、打叉和未圈中且已单独上片的照片受保护。每个作品按照片版本记上次实际套用的结果。没有记录的旧照片按保守规则处理。确认后再核对一次，范围变化时停止。 |
| A2 未应用的试片 | 每个照片版本单独存草稿。印样页显示标记，大图下方显示“未应用”。应用后清除。原片后来有新调整时，以最新调整为准。旧作品缺少新字段仍能打开。 |
| A3 定影 | 每个新版本保留完整编辑快照和需要的蒙版、水印文件。未完成的版本不进列表。回到对应作品可以续做或删除。续做按快照渲染，旧版本仍可浏览和导出。本版没有开放从旧版本继续编辑的界面。 |
| A4 保存失败时退出 | 可重试、留在当前页面、确认放弃上次成功保存之后的作品改动。已应用到图库的调整不会随退出撤销。 |
| B1 粘贴和预设 | 来源有胶片且包含胶片与相纸时，目标自动启用胶片。来源无胶片时跳过这组。清理后没有可保存内容时给出提示。旧预设沿用原意。 |
| B2 首选胶片 | 样张副本开启胶片模拟。原片仍为无胶片，点选后才写入。相纸继续等待上片。 |
| B3 图库存盘 | 延迟写入与立即写入串行执行。任一必需文件失败时回滚并显示提示，可手动重试，后续变更和回到前台也会重试。设置 → 储存空间 → 恢复编辑备份，仅恢复当前图库中仍匹配的照片。每天保留一份，最多七天，恢复前另留安全副本。 |
| B4 普通导出 | 定影与普通导出共用前台防自动锁屏逻辑。切到后台暂停，回前台继续。重启后按任务记录、目标文件夹书签、文件摘要和相册写入结果继续。仅有添加权限且上次写入的结果不明确时会提示核对，不自动重复添加。 |
| B5 直接导入 | 准备和导入时都可以停止。开始复制到图库前先核对文件总大小，额外预留 1 GB。每批最多 20 张，已提交的批次保留，停止或出错时列出新增、已有、失败、未处理的张数。 |

## 复核重点

- 先保存并退出旧版正在进行的编辑。覆盖安装后核对照片数量、最近编辑的胶片、裁剪、蒙版、候选配方和已定影作品。
- 选一组含已调、锁定和新照片的样片，在印样页试印，核对“套到全部”的数量和确认提示，再试一次撤销。
- 导出与定影时分别试切后台、锁屏和终止应用。完成后核对文件数、相册和自动锁屏设置。
- 编辑备份用于同一图库。它不包含原片，删除应用仍可能同时失去本机数据。新版本中的完整编辑和蒙版快照也需要可访问的原片才能续做。

## 构建和检查

签名和构建产物单独保留。安装包不在源码树中。在配置好 Xcode 和 Metal 编译器的 Mac 上，从仓库根目录运行以下命令。

```sh
cd app/SpektraLab
bash tools/build_engine_ios.sh iphoneos
bash tools/build_engine_ios.sh iphonesimulator
python3 gen_project.py --build 22 --run-config Release
python3 tools/gate.py self-test
python3 tools/gate.py selftest --only develop_selftest,stock_previews_selftest,export_selftest,edit_archive_selftest,history_store_selftest,library_browser_selftest,lighttable_selftest,pad_settings_words,pad_io_words
python3 tools/localization_check.py
bash tools/platform_folders_check.sh
open SpektraLab.xcodeproj
```

工程默认使用本地开发标识。覆盖安装要在构建时指定原团队和同一个 Bundle ID。开发签名过期后，重新签名即可继续测试。

## 回归测试

- `tools/edit_archive_selftest.swift` 依次在五个发布位置注入失败，检查原内容、按天轮换、独立安全副本、蒙版恢复和损坏文件排除。
- `tools/develop_selftest.swift` 和 `tools/stock_previews_selftest.swift` 覆盖无胶片的新照片、粘贴、预设、白平衡以及样张副本。旧的无胶片样张检查已改为确认副本上片并保留原始状态。
- `tools/ipad_io_ui/PadSmokeUITests.swift` 包含重启找回草稿、直接导入和批量导出测试。中断和故障测试需要专用模拟器与相应测试数据，默认跳过。测试环境变量 `STILL_QUEUE_FIXTURE` 只供测试进程选择用例。不要在个人图库上运行故障注入。

`print` 需要待完成的 12 张版本，`export` 需要待完成的 50 条导出记录，`protected` 需要一张可改、一张未圈中且已上片和一张锁定照片。`legacy` 读取有三个定影版本的旧作品。`readonly` 在只读作品目录上检查退出。`library` 在应用调整前后切换测试图库目录写入权限。`restore` 使用含同一张照片旧调整的每日备份，并确认可以用恢复前的副本还原。
