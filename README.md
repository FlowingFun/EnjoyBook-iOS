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
./scripts/build-ipa.sh 1.0.34 1
```

产物为 `build/EnjoyBook.ipa`，安装前需自行签名。通过应用源分发的版本自动连接内置服务，启动页至少显示 1 秒。无预设的通用构建才需要输入 HTTPS 服务根地址或带 `/enjoy-book/` 的地址。可选构建变量 `ENJOYBOOK_API_BASE_URL` 会写入安装包，公开构建请留空。切换服务器前先退出当前账号。

## GitHub Actions

推送到 `codex/**` 分支可验证编译并下载 14 天内保留的构建产物。推送到 `main` 或在该分支手动运行 Build Unsigned iOS IPA 还会发布 GitHub Release。版本号默认 1.0.34，构建号默认使用 Actions 运行编号。同一版本会覆盖对应 Release 中的 IPA。发布新版本时同步更新工作流默认值和工程的 MARKETING_VERSION。

应用内检查更新读取服务地址下的 `ios/source.json`。本仓库只包含客户端、合成测试数据与构建配置。

导航、登录和阅读工具沿用 Web 版 Lucide 图标。见 [图标许可](EnjoyBook/Lucide-LICENSE.txt)。

正文由 TextKit 按实际可用宽高分页。拖动翻页时可以预览相邻页，轻点中间区域显示或隐藏操作栏。开启减弱动态效果后取消滑动动画。排版默认跟随 iOS 系统字体，另可选择[思源黑体 CN Regular](https://github.com/adobe-fonts/source-han-sans/tree/release/SubsetOTF/CN)、[思源宋体 CN Medium](https://github.com/adobe-fonts/source-han-serif/tree/release/SubsetOTF/CN)、[霞鹜文楷 Regular](https://github.com/lxgw/LxgwWenKai/releases/tag/v1.530) 和 [站酷小薇](https://github.com/google/fonts/tree/main/ofl/zcoolxiaowei)，均可离线使用。长按正文选择文字，在系统菜单中点「写笔记」即可带入摘录。内置字体未经修改，见 [字体许可](EnjoyBook/OFL.txt)。

在安装了 iOS 模拟器的 Mac 上运行 `bash scripts/simulator.sh` 可生成合成数据的页面截图，检查小屏、常用手机和横屏下的正文尺寸、页间连续性与字体加载。预览脚本仅修改临时构建目录。

在「阅读主题 → 纸色 → 墨水屏」中启用模拟电子纸。正文使用炭黑色，系统字体采用原生中等字重，内置字体保留细描边，素色和书纸使用网页同源的细颗粒纹理，插图与绘本以 16 级灰度显示。恢复其他主题后显示原图。墨水屏翻页固定为不闪屏，旧版的刷新偏好不再生效。

应用内弹窗统一在右上角关闭，隐藏顶部拖动条，保留下滑关闭手势。笔记编辑器的保存按钮位于左上角。

## 阅读与性能验证

- 阅读器仅在内存中预读相邻章节，后台执行排版。文字书跨章始终保留上一页到新内容可用，跨章不触发模拟反色。收到内存警告后优先释放预读内容。
- 模拟器脚本中的 `readTurn` 在下一章加载时注入 450 毫秒延迟并断言原页仍然存在，`readWarm` 验证预读结果复用。两者都检查第二章起始页。
- 书库索引在解码时建立。封面按 URL 合并请求，后台解码到最长边 480 像素，内存缓存成本上限设为 40 MiB。
- 适配 ProMotion 的 iPhone 允许系统调度高刷新率。实机帧时间应使用 Instruments 的 Animation Hitches 检查。
- 普通分页模式在章节边界沿用同一组纸页和滑动动画。模拟器的 `readBack` 从第二章回到第一章末页。三个跨章场景都会检查动画插值，系统减弱动态效果和墨水屏模式仍使用直接切换。
- `scripts/check-contrast.py` 读取源码中的配色，检查常用文字在静态背景上的对比度至少为 4.5∶1。透明材质、封面图片与系统控件需要结合模拟器截图检查。主分支按应用界面和阅读器两组生成截图，覆盖直接夜读、面板内切换、深海纹理、目录、进度、排版、笔记和错误状态。

## 流畅度复测

在装有 Xcode 和 iOS 模拟器的 Mac 上执行 `bash scripts/motion.sh <对照提交>`。测试将对照版本和当前 HEAD 临时编译为独立的 Release 模拟器应用，使用合成书目、封面和章节，在同一模拟器按交错顺序各测三次。合成资源和采样代码仅存在于临时构建。输出包括 12 次切换、连续滚动、18 次翻页期间 CADisplayLink 的回调间隔与切换后的滚动位置偏差。模拟器回调受宿主机调度影响，真机掉帧需用 Instruments 另测。

### 连续翻页与跨章

在 Mac 上运行 `bash scripts/reader-turns.sh <对照提交>`。同一台模拟器交替运行两个 Release 版本，每个版本采样三轮，另录一轮视频。脚本每次从 Git 提交导出工程，结果保存在 `build/reader-turns/`。

- 每轮以 85 毫秒和 245 毫秒两种间隔各翻 36 次，共跨章 24 次。每次核对目标章、页码、保存的阅读位置和动画结束后的落点。
- 清除相邻章节缓存并注入 450 毫秒请求延迟。检查加载期间同向连翻只提交一次，立即、80 毫秒和 330 毫秒后反向都能撤回。等待原请求返回，再核对画面和阅读进度。
- `rapid`、`normal` 和 `cold` 记录 60 Hz 下 CADisplayLink 相邻时间戳的间隔（毫秒）。视频单独采集，避免将录屏时间算入帧耗时。视频用于检查正文是否消失、整屏闪白或反色。
- 安装 Ruby 的 xcodeproj 后，运行 `GESTURES=1 bash scripts/reader-turns.sh`。XCUITest 实际滑动、轻点正文和页边，检查正反向跨章、纵向手势和短拖取消。临时测试目标不进入 IPA。
