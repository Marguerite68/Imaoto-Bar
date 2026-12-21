# ImaotoBar（macOS 菜单栏媒体信息工具）

[![Platform](https://img.shields.io/badge/Platform-macOS-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Language](https://img.shields.io/badge/Language-Swift-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![UI](https://img.shields.io/badge/UI-SwiftUI-0A84FF?logo=swift&logoColor=white)](https://developer.apple.com/xcode/swiftui/)
[![License](https://img.shields.io/badge/License-PolyForm_Noncommercial_1.0.0-E57373)](https://polyformproject.org/licenses/noncommercial/1.0.0/)

<p align="center">
  <img src="./Resources/Assets/AppIcon.png" width="128" height="128" alt="ImaotoBar App Icon"/>
</p>

<p align="center">
  一个原生、轻量的 macOS 菜单栏应用，用于显示当前正在播放的歌曲信息，让你无需切换到播放器即可快速查看曲目与歌手。
</p>

---

## 简介

**ImaotoBar** 是一款基于 SwiftUI 开发的 macOS 菜单栏媒体信息工具。它可以从 Apple Music 与 Spotify 读取当前播放状态，并将曲目、歌手和可选的音质信息直接显示在菜单栏中。

本项目仍处于积极开发阶段，功能、界面、支持的播放器及构建方式都可能调整。

---

## 特性

- **经典**模式在菜单栏显示曲目、歌手或两者组合。
- **沉浸**模式在刘海左侧显示封面，右侧显示随封面取色的实时频谱，暂停时显示暂停图标。点击展开后可查看完整曲目信息及已识别的音质。刘海所在屏幕进入全屏时自动隐藏，退出后恢复；其他屏幕全屏不影响刘海。
- **多播放器支持**：支持 Apple Music 与 Spotify，并优先显示正在播放的内容。
- **可调整优先级**：可在设置中拖动调整多个播放器之间的识别优先级。
- **灵活滚动显示**：长文本可选择省略或滚动显示，支持循环与往返两种滚动方式。
- **显示选项丰富**：可调整菜单栏显示长度、滚动速度与字体粗细。
- 设置页只展示当前模式相关的选项，并在模式栏目下提供效果预览。沉浸预览可直接点击刘海展开或收起。
- 左键打开歌曲详情，右键切换「经典」与「沉浸」、打开设置或退出应用。没有刘海屏幕时自动使用经典模式。
- **Apple Music 音质识别**：显示 Lossless 或 Hi-Res Lossless 标识。

---

## 当前支持范围

由于 macOS 目前没有面向第三方应用的统一公开 Now Playing 接口，本项目通过 Apple Events / AppleScript 分别读取 Apple Music 和 Spotify 的播放状态。

- **支持**：Apple Music、Spotify
- **暂不支持**：Safari、YouTube 以及其他网页或应用内播放器
- **同时运行多个播放器时**：优先显示正在播放的播放器。多个播放器都在播放或都已暂停时，按设置中的优先级选择，默认 Apple Music 在前

首次读取播放器信息时，macOS 可能要求授予“自动化”权限。拒绝该权限不会影响应用运行，但应用无法读取相应播放器的媒体信息。

沉浸模式自动启用实时频谱，需要系统音频录制权限。应用仅分析当前播放器输出，不保存音频。暂停、展开详情、全屏隐藏或切回经典时停止采集。播放状态下频谱持续显示，无信号时收为五个点，切歌时颜色平滑过渡。可在设置中查看异常提示并重试。

Apple Music 音质识别默认关闭。启用后，还需要在“系统设置 → 隐私与安全性 → 辅助功能”中授权 ImaotoBar。该功能读取播放控制区公开的音质标识，不读取音频内容。若播放时主窗口已关闭，ImaotoBar 可能会重新打开并最小化 Music 窗口。关闭识别、退出应用或离开 Music 来源时，会尝试清理仍处于最小化状态的受管窗口。同一首歌暂停时保留已验证的音质，切歌后重新识别。

---

## 预览

<p align="center">
  <img src="./Resources/Preview/main.png" width="560" alt="ImaotoBar Main Preview"/>
  <br/>
  <img src="./Resources/Preview/settings.png" width="380" alt="ImaotoBar Settings Preview"/>
</p>

---

## 安装

可在 [Releases](https://github.com/Marguerite68/Imaoto-Bar/releases) 页面下载对应版本的应用。

最低系统版本：macOS 14.2

首次使用时，请根据系统提示授予 ImaotoBar 所需的“自动化”权限；如启用 Apple Music 音质识别，还需授予“辅助功能”权限。

测试版尚无 Apple 开发者签名，首次打开会被系统拦截：到「系统设置 → 隐私与安全性」，在底部点「仍要打开」，再安装一次。

---

## 开发

需要 macOS 14.2 或更高版本，以及 Apple Swift 工具链。

构建并启动应用：

```bash
./scripts/run-poc.sh
```

生成的应用位于：

```text
build/debug/ImaotoBar.app
```

仅构建应用：

```bash
./scripts/build-app.sh debug
```

---

### 工程结构与验证

应用入口为 `Sources/ImaotoBar/App/ImaotoBarApp.swift`。同一目录树下，`Core` 存放媒体模型，`Media` 负责来源选择、调度和播放器适配，`AudioQuality` 负责音质识别及 Music 窗口监听。`Infrastructure` 封装脚本执行和开机启动，`Settings` 管理偏好与本地化，`UI` 按菜单栏、详情和偏好设置分组。

Swift 测试程序放在 `Tests/`。在已登录桌面会话的 Mac 上运行以下命令，可依次构建 Debug 和 Release、核对签名和脚本资源，并运行全部回归测试。测试会短暂显示测试菜单栏项与详情面板、切换测试窗口的全屏状态，并使用随机名称发送本机测试通知。

```bash
./scripts/check-all.sh
```

媒体采集的调度策略、测试方法及性能对比见[媒体采集回归记录](docs/media-performance.md)。

沉浸模式的频谱分析与弹簧动画使用 [apple-like-waves](https://github.com/kmgcc/apple-like-waves/tree/84ba18a0107828235a236640e53730124762b7c2) 的 Swift 源码，按 [MIT 许可证](Sources/ImaotoBar/ThirdParty/AppleLikeWaves/LICENSE) 分发。

## 反馈

欢迎通过 [Issue](https://github.com/Marguerite68/Imaoto-Bar/issues) 提交问题、功能建议或兼容性反馈。

Imaoto-Bar © 2026 by [Marguerite](https://github.com/Marguerite68)，基于 [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0/) 发布。
