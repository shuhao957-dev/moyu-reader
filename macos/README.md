# 摸鱼阅读器 3.2.7 · macOS

基于原项目 v3.2.7 的阅读界面和虚拟滚动逻辑，使用 Swift、AppKit 和 WebKit 实现 macOS 窗口、电子书读取、快捷键和进度保存。项目采用 [MIT 许可证](../LICENSE)。

## 下载和运行

[下载 Apple 芯片版](./MoyuReader-3.2.7-Mac.zip)（macOS 12 或更新版本）。解压后打开 MoyuReader.app。应用使用本地签名，未经过 Apple 公证。

右键点击阅读区域或按 ⌘O 选择 TXT 或 EPUB 文件。阅读设置和进度保存在 `~/Library/Application Support/MoyuReader/`。

| 操作 | 默认快捷键 |
| --- | --- |
| 搜索全书 | ⌘F |
| 打开目录 | ⌘T |
| 打开设置 | ⌘, |
| 切换鼠标感应 | ⌘H |
| 隐藏或恢复按键面板 | ⌘B |
| 切换自动和手动翻页 | M |
| 全局显示或隐藏窗口 | ⌘⌥M |
| 全局保存并退出 | ⌘⌥Q |

## 本地构建

安装兼容的 Xcode 或 Command Line Tools，在此目录执行 `./build.sh`。构建结果位于 `dist/MoyuReader-3.2.7-Mac.zip`。可通过 `SDKROOT` 指定与 Swift 编译器匹配的 macOS SDK。本次在 Apple 芯片上使用 Swift 6.3.3 和 macOS 26.5 SDK 验证。

已测试 TXT、EPUB、进度恢复、搜索、目录、设置和自定义快捷键。已验证两组全局热键的注册，跨应用触发尚待实测。
