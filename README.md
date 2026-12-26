# 海盐阅读 · EnjoyBook iOS

SwiftUI、TextKit 和 URLSession 实现的 iPhone / iPad 客户端，支持 iOS 17 及以上。单一 App Target，无第三方依赖。iOS 26 的悬浮工具栏、搜索、筛选和底栏使用系统 Liquid Glass。

- 游客浏览、书单、分类、作者与书名搜索，支持邀请注册。
- 登录后按章阅读文字书，按页查看绘本。支持分页、滚动、选文摘录、双指缩放、夜间纸色和字号调整。
- 自动同步书架、书签、笔记、阅读时长和进度。未提交的记录按服务和用户隔离暂存。文字排版、阅读模式、纸色、纹理和头像与网页共用账号偏好。
- 通过系统 Cookie 存储保持会话。阅读需要联网，正文不会写入本地书库。

## 构建

在 Mac 上用 Xcode 16 或更高版本打开 EnjoyBook.xcodeproj，可直接选择模拟器运行。使用 Xcode 26 或更高版本可启用玻璃效果。真机运行需选择自己的签名团队。

```sh
./scripts/test.sh
./scripts/build-ipa.sh 1.0.5 1
```

产物为 `build/EnjoyBook.ipa`，安装前需自行签名。通过应用源分发的版本自动连接内置服务，启动页至少显示 1 秒。无预设的通用构建才需要输入 HTTPS 服务根地址或带 `/enjoy-book/` 的地址。可选构建变量 `ENJOYBOOK_API_BASE_URL` 会写入安装包，公开构建请留空。切换服务器前先退出当前账号。

## GitHub Actions

推送到 `codex/**` 分支可验证编译并下载 14 天内保留的构建产物。推送到 `main` 或在该分支手动运行 Build Unsigned iOS IPA 还会发布 GitHub Release。版本号默认 1.0.5，构建号默认使用 Actions 运行编号。同一版本会覆盖对应 Release 中的 IPA。发布新版本时同步更新工作流默认值和工程的 MARKETING_VERSION。

应用内检查更新读取服务地址下的 `ios/source.json`。本仓库只包含客户端、合成测试数据与构建配置。

导航、登录和阅读工具沿用 Web 版 Lucide 图标。见 [图标许可](EnjoyBook/Lucide-LICENSE.txt)。

正文由 TextKit 按实际可用宽高分页。拖动翻页时可以预览相邻页，轻点中间区域显示或隐藏操作栏。开启减弱动态效果后取消滑动动画。内置宋体沿用网页的 Noto Serif CJK SC 字符子集，见 [字体许可](EnjoyBook/OFL.txt)。

在安装了 iOS 模拟器的 Mac 上运行 `bash scripts/simulator.sh` 可生成合成数据的页面截图，检查小屏、常用手机和横屏下的正文尺寸、页间连续性与字体加载。预览脚本仅修改临时构建目录。

在「阅读主题 → 纸色 → 墨水屏」中启用模拟电子纸。正文使用炭黑描边，素色和书纸使用网页同源的细颗粒纹理，插图与绘本以 16 级灰度显示。恢复其他主题后显示原图。墨水屏翻页默认不闪屏，可在本机选择每 6 页或每页短暂反色。开启减弱动态效果或降低闪烁亮度时不会反色，快速翻页也有限频保护。
