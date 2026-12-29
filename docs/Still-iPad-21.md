# Still 2.4.2 · Build 21

这是 iPad 评审版源码，基于 Build 20 评审代码 `03c899b`。产品名为 Still，GitHub 仓库为 [stevemu4/Still](https://github.com/stevemu4/Still)。构建目录、可执行文件和部分工程名沿用 SpektraLab，保留上游署名和原安装标识。

## 在 iPad 上试用

请保留旧版。保存当前调整，再把 iPad 用数据线接上 Mac，解锁并完成信任提示。若你持有本机签名的评审包，在 Mac 双击和安装包放在同一目录的 `安装 Still 21.command`，核对版本后按回车。需要本机 Xcode 的开发者工具。安装脚本只对签名中登记的单台设备执行安装，不卸载旧程序。安装后先检查「设置」中的版本，再打开几张旧照片检查图库与编辑。

- 在图库点「印样」。打开「红笔」，依次点按可圈选、剔除或清除标记。也可以直接在图库多选后点「编排」。
- 在印样中点一张，再点「试片」。或从原编辑器底部进入「试片」。点胶片后它移到正中，周围重新排列。可选大小步幅、独立黑白组、相纸、光和色。正片用曝光试条。放大镜支持按名称搜索、最近使用和收藏。
- 「看大图」里可按住查看原片。选「光」或「色」后，在大图拖动，松手生成试片。双击或捏合放大，拖移查看细节。调整只进候选，按「应用到照片」才写入原图库的编辑记录。
- 「夹住」可保存 A 至 D 四个候选。两份以上点「比一比」。并排可点高光、暗部、色彩，也可点「选一点」手动指定肤色等区域。读数来自屏幕预览的小区域采样，仅供比较。在「三张」里用叠片按钮换样片，最多同时看三张照片与三个配方。
- 「作品」里拖动印样或点前移、后移。可设跨页、对开、留白、一大两小。锁定照片不跟随批量套用。「保留明暗与色偏」会按上次组配方保留单张偏移。整组试印后要确认才会写入。每次新套用会替换上一次的撤销记录，发生编辑冲突时停止撤销。
- 「定影」按已应用的效果逐张保存，使用原生全尺寸 JPEG 导出设置，尺寸受设备内存和源照片限制。画册菜单可保存印样页和版式 PDF。导出全组可取独立照片。点击「关灯再改」回到当前草稿，每次定影都会创建新版本。版本和配方保存在本机应用数据中，建议另外导出重要作品。

## 实现范围

iPad 新界面位于 `app/SpektraLab/Sources/Pad/Studio/`。挂接点是 `PadLibraryWorkspace` 和 `PadTouchEditor`。胶片位置沿用所给原型的坐标，图像使用原生引擎。图库的导入、细调、图层、裁剪、蒙版和导出仍走原流程。作品索引使用独立的 `StillStudio/works.json`。每次定影会保存独立目录、JPEG、配方和版式元数据、引擎版本、印样及画册。应用内的作品记录不替代图库备份。

试片优先展示快速样片。单张与放大的对比图在原片可用时另做长边最多 1,600 像素的精细预览，实际输出以定影或导出为准。相纸按兼容性列出。节奏点参考图像的明暗与均色。人脸和拍摄距离不做自动推断。双重曝光和拼接画幅继续用原有编辑器。这一轮未重写导入存储、全局备份及底层引擎。

## 从源码构建

在装有 Xcode、iOS SDK 和 Metal 编译器的 Mac 上，从仓库根目录运行以下命令。缺少 Metal 时先运行 `xcodebuild -downloadComponent MetalToolchain`。构建脚本自带所需的 spklib 源码包。压缩包不含签名凭证、描述文件、用户照片、构建缓存或 Git 历史。

```sh
cd app/SpektraLab
bash tools/build_engine_ios.sh iphoneos
bash tools/build_engine_ios.sh iphonesimulator
python3 gen_project.py --build 21 --run-config Release
open SpektraLab.xcodeproj
```

上面的命令生成通用工程。真机签名时，请在 Xcode 中选择自己的开发团队并填写 Bundle ID。要覆盖原有安装，请使用原开发团队与同一个 Bundle ID。也可以在生成命令中追加 `--team "$DEVELOPMENT_TEAM" --bundle-id "$PRODUCT_BUNDLE_IDENTIFIER"`，从本机环境读取这两个值。不要卸载旧 App 或改变安装标识来解决签名问题。模拟器测试使用独立的 `com.spektralab.mac.local`。界面测试在 `tools/ipad_io_ui/PadSmokeUITests.swift`，在单独的 iPad mini 模拟器准备三张测试照片，导入后运行 `testStillEntrance`、`testStillPrintRoom`、`testStillDirect` 和 `testStillSelectionAndPrint`。完整流程用例须从没有印样记录和候选的测试图库开始。不要在个人图库上运行这些修改测试。
