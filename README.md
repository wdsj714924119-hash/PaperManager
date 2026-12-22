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
v0.1 骨架：文库 / 发现 / 图谱三栏 + 示例论文。后续按路线图加 SwiftData 文库、PDFKit 阅读、Translation 划词翻译、arXiv 最新论文、Semantic Scholar 引用图谱。
