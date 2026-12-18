# 刘海界面与真实频谱可行性验证

本次为独立实验，未接入应用，应用版本保持 0.1.4（构建 7）。拟议功能版本为 0.2.0，尚未实施产品功能。

## 结论

本机已打通原生 NSPanel 刘海浮层、Core Audio 指定进程采集、Accelerate 频谱计算与约 20 帧/秒的五段柱状频谱绘制。用户已明确要求只使用真实音频驱动的频谱，本次实验没有使用随机动画。

使用该采集路径需要 macOS 14.2 及以上，以及独立的系统音频录制授权。应用现有最低 macOS 13 要求可以保留，但需要为频谱设置版本检查。老系统、拒绝授权或无法采集时，可以回退到已有的可信音质标识。

## 环境和刘海窗口

本机为 macOS 15.3（24D2059），内置屏幕逻辑尺寸 1470 × 956 点，缩放为 2 倍。NSScreen.safeAreaInsets.top 为 32，左右安全矩形之间的摄像头区域为 x=646、y=924、宽 179、高 32 点。

测试 NSPanel 为 x=594、y=924、宽 283、高 32 点，两翼各 52 点，level 为 statusBar，启用 nonactivatingPanel 和鼠标穿透。约 8 秒后自动撤下。起止前台应用相同。该结果证明可以在物理刘海两边绘制内容，不证明不会覆盖某个应用的菜单项。

音频可视化原型用音乐符号代替左侧专辑封面。尚未验证正式专辑图片、交互展开、多显示器、全屏和桌面切换、菜单栏自动隐藏，以及鼠标实际点击下层菜单项的行为。canJoinAllSpaces 和 fullScreenAuxiliary 已设置，但没有对这些场景作实际验证。

## 音频验证

使用 CATapDescription(stereoMixdownOfProcesses:) 只选择当前 Music 进程，未使用全系统混音采集，也未采集麦克风。Tap 配置为 private、unmuted，不静音原播放器。系统权限说明通过独立测试应用的 NSAudioCaptureUsageDescription 提供。

采集数据为 48000 Hz、双声道、32 位浮点。只计算输入第一声道的统计和频谱，未保存音频。窗口原型读取最近 1024 个样本，加 Hann 窗后用 Accelerate 的复数 DFT 计算五段频率能量，并按对数幅值绘制。

第一轮大部分时间等待系统授权，不能用于性能结论。授权后的第二轮 15 秒测试中，播放有非零 RMS，短暂暂停时出现连续零值，恢复后再次出现非零信号。窗口原型随后绘制 200 帧，每帧的频段值均变化，采集回调计数达到 961。清理日志确认停止设备、销毁 IOProc、聚合设备和 Tap 的 OSStatus 均为 0。原播放器恢复到实验前的播放状态。

原型使用 Float32 输入格式检查。其他输入格式未覆盖。200 帧测试约 10 秒，不能用来断言长期稳定性或精确刷新率。采集和绘制均使用公开 API，但尚未测量端到端延迟。

## 短时资源采样

优化构建的可视化原型在排除启动瞬间后，RSS 为 27808–28256 KiB，ps CPU 样本为 0.3–0.8%，累计 CPU 时间从约 0.04 秒到 0.15 秒。该数据只描述独立原型，不能视为集成后的开销或长期能耗保证。

当前实现为验证原型，回调中仍有逐样本处理和数组移动，正式实现应使用预分配环形缓冲区并减少实时音频回调中的分配工作。图形绘制与频谱分析应限制刷新频率，暂停或隐藏时释放不必要的任务。

## 仍需覆盖

- Spotify 未进行实测。
- 只验证当前 Music 曲目，不据此保证所有在线、下载或受保护内容均可采集。
- 当前按主进程 PID 定向采集。播放器使用其他音频进程、切换输出设备、重新启动或 PID 变化时需要重建绑定。
- 拒绝或撤销授权、休眠唤醒、设备切换、长时间运行尚未验证。
- 当前没有无刘海外接屏，需后续验证降级布局。
- 真实频谱反映播放器输出信号的频率能量，不能用来证明音源无损或 Hi-Res 规格。

## 复现

独立源码位于 Experiments/NotchAudio。运行以下命令只编译，不自动开始采集。

```bash
bash Experiments/NotchAudio/build.sh
```

在项目根目录运行 `.build/notch-audio/notch` 可显示约 8 秒的布局测试。让播放器播放后，将其 PID 作为参数传给 `.build/notch-audio/AudioProbe.app/Contents/MacOS/AudioProbe`，会触发授权并运行约 10 秒。测试需要桌面和系统音频录制权限。统计写入 .build/notch-audio/audio-result.txt，资源采样和暂停验证的原始结果也保留在该目录。

[Apple 的 Core Audio Tap 示例](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)说明了按进程采集、系统授权及 14.2 最低版本。本机 SDK 的 AudioHardwareTapping.h 同样标记 API_AVAILABLE(macos(14.2))。[NSScreen.auxiliaryTopLeftArea](https://developer.apple.com/documentation/AppKit/NSScreen/auxiliaryTopLeftArea-uglc)提供屏幕全局坐标中的刘海左侧可见区域。
