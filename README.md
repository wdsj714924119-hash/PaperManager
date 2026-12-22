# PaperManager

iOS + Mac 论文管理 App：文库 / PDF 阅读 / 划词翻译 / 最新论文收录 / 引用图谱脑图。

## 怎么编译（不用本地 Xcode）
代码推到 GitHub 后，`.github/workflows/build.yml` 会在 GitHub 的 macOS 云机器上：
1. 用 XcodeGen 按 `project.yml` 生成 Xcode 工程
2. 无签名编译 iOS 版，打包成 `PaperManager-unsigned.ipa`
3. 无签名编译 Mac 版，打包成 `PaperManager-macOS.zip`
4. 产物在 Actions 运行页的 Artifacts 里下载（保留 14 天）

## 怎么安装
- iPhone：下载 IPA，用 Sideloadly 以免费 Apple ID 签名安装（7 天过期，重签续上；免费账号同时最多 3 个自签 App）
- Mac：解压 zip，把 PaperManager.app 拖进「应用程序」；首次打开若被拦，右键选「打开」

## 状态
v1.0 功能版：
- 文库：导入 PDF（可多选）、搜索、收藏、标签、删除、阅读进度
- 阅读：PDFKit 阅读、记住页码、选中文字底部出现「翻译 / 高亮」，高亮写回 PDF
- 划词翻译：Apple 系统翻译浮层（iOS 17.4+ / macOS 14.4+，首次用需下载语言包）
- 发现：arXiv 按关键词拉最新论文（默认稀疏低秩恢复方向），一键入库并下载 PDF
- 图谱：Semantic Scholar 引用/被引关系脑图，拖动节点、捏合缩放，文库内论文标绿
- 信息与笔记：标题/作者/年份/标签/arXiv ID/DOI 可编辑，摘要与个人笔记
