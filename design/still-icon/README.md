# Still｜定格 图标怎么用

## 推荐：Icon Composer（Xcode 26 自带）
1. 打开 Icon Composer，新建图标。
2. 按顺序拖入 `IconComposer-layers` 里的三层：`1-background`（纸面）、`2-window`（拱窗里的天和海）、`3-sun`（太阳与倒影）。
3. 玻璃高光、深色、着色、透明四种外观都由它自动生成。觉得哪一层太亮或太暗，可以在 Icon Composer 里单独调。
4. 存成 `.icon` 文件，拖进 Xcode 工程，在 Target ▸ General ▸ App Icons 里选它。

## 备选：传统的 Asset Catalog
在 `AppIcon` 里把 Appearances 设成 Any, Dark, Tinted，把 `AppIcon` 文件夹里的三张 1024 PNG 分别放进去（都没有透明通道）。

## 显示名（Bundle ID 不要改）
- 英文 InfoPlist.strings：`"CFBundleDisplayName" = "Still";`
- 简体中文 InfoPlist.strings：`"CFBundleDisplayName" = "定格";`
