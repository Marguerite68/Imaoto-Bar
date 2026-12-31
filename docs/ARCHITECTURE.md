# ImaotoBar 架构

源码位于 `Sources/ImaotoBar/`。从 `App/ImaotoBarApp.swift` 查看对象的创建过程，从 `UI/StatusBar/StatusBarController.swift` 跟踪界面切换和窗口生命周期。

## 播放状态

1. `Media/Players` 中的播放器适配器通过 `Infrastructure/AppleScriptRunner` 执行包内脚本，返回 `Core/MediaInfo`。修改脚本返回字段时，同时检查 Swift 解析器和媒体测试。
2. `MediaCoordinator` 按用户设置的优先级读取播放器，优先展示正在播放的来源。读取失败时清空该来源的候选状态，允许其他播放器接替。
3. `RefreshSchedule` 为每个播放器单独安排下次读取。播放、暂停、无内容的默认间隔分别为 1、3、5 秒。通知触发重读，确认曲目或状态变化后，播放时每 10 秒、其他状态每 15 秒校准。漏报或信任期到期后恢复默认间隔。失败时逐步退避，权限被拒时等待 60 秒。
4. `NowPlayingManager` 发布媒体、错误和收藏反馈。Music 收藏写入前核对曲目，异步返回时再次检查，避免切歌后把结果显示给下一首。Spotify 不提供此写入。

## 窗口与设置

- 经典模式通过 `StatusBarPresentation` 计算菜单栏内容和宽度，详情面板按状态按钮所在屏幕定位。长文本滚动由 `MarqueeMetrics` 和 `MarqueeTextView` 管理。
- 沉浸模式在 `UI/Notch` 中按屏幕管理面板。有刘海时按安全区域布局，无刘海时使用透明组件。断开屏幕保留选择，当前没有已启用屏幕时临时使用主屏。
- 全屏检测按屏幕比较窗口图层、透明度和几何信息。普通窗口最大化、其他屏幕全屏和本屏全屏需分别验证。隐藏面板时释放其频谱请求。
- 两种模式共用封面渲染。修改缩略图、边缘平滑或翻转动画时，同时检查本地封面和远程图片。
- `Settings/AppSettings` 保存偏好，`AppLanguage` 管理文案。切换显示模式应保留另一模式的设置。调整持久化键时需考虑已有用户配置。

## 音质与频谱

Music 脚本元数据不足以确认在线流的实际音质。用户开启识别后，`AudioQuality` 通过辅助功能读取 Music 播放区域的音质信息。缺少授权、无法确认或窗口结构变化时，不根据设备采样率或偏好设置猜测音质。恢复并最小化 Music 窗口时可能短暂闪现。Spotify 的音质说明可隐藏，也可从通用设置恢复。

`SpectrumSession` 汇总各面板的请求，`PlayerSpectrum` 通过 Core Audio 捕获播放器输出。系统音频录制权限与音质识别的辅助功能权限相互独立。频谱组件及其许可证位于 `ThirdParty/AppleLikeWaves`，打包时保留许可证。
