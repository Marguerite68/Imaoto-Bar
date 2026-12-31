# 回归检查

在已登录的 macOS 桌面，从仓库根目录执行 `bash scripts/check-all.sh`。环境要求见[开发指南](DEVELOPMENT.md)。窗口测试期间避免其他窗口遮挡测试区域。查看输出中的跳过项，尤其是没有刘海屏幕时的窗口用例。

## 自动化覆盖

脚本构建 Debug 和 Release，验证签名，逐项比对 Info.plist、图标、GitHub 图像、许可文件和 AppleScript。随后执行全部 `test-*.sh`。单独排查时可运行以下命令。

| 命令 | 检查范围 |
| --- | --- |
| `bash scripts/tests/test-media.sh --distributed` | 播放器优先级、调度、通知、封面缓存和收藏反馈 |
| `bash scripts/tests/test-menu-label-size.sh` | 菜单栏宽度、滚动、设置持久化、音质解析和异步状态 |
| `bash scripts/tests/test-notch.sh` | 频谱、封面、显示器选择、面板交互和提示 |
| `bash scripts/tests/test-notch-fullscreen.sh` | 全屏判定与恢复 |
| `bash scripts/tests/test-resource-lifecycle.sh` | 详情面板反复开关后的资源释放 |

部分检查使用模拟播放器、注入信号、离屏渲染或静态源码检查。真实播放、系统授权和物理屏幕切换需另行验收。

## 手动验收

- **播放器**　分别播放 Music 和 Spotify，再同时打开并切换优先级。检查暂停、退出、无封面、快速切歌和睡眠唤醒。切歌时操作 Music 收藏，确认反馈不会落在下一首。
- **经典模式**　检查图标、短标题和超长双行文本。展开详情确认锚点、圆角、阴影、长文本滚动和点击外部关闭。切换本地和远程封面检查边缘与翻转。
- **设置**　切换模式与语言，检查字符数输入框不抢焦点、无多余占位文字、标签与控件同排。重启核对设置、关于页图标与版本。
- **沉浸模式**　分别测试刘海屏和普通屏，展开途中反向收起。检查浅色及深色背景、点击区域、空闲隐藏。在副屏全屏，确认只隐藏对应面板，退出后恢复。切换桌面、拔插显示器、合盖后核对主屏回退和原选择。
- **音质**　核对未授权、授权、关闭和重新开启。Music 窗口关闭时检查自动恢复和最小化，暂停或切歌时检查徽标。两种详情界面都应能隐藏 Spotify 提示，并在通用设置恢复。
- **频谱**　拒绝及允许系统音频录制，检查播放器切换、暂停、恢复和最后一个可见面板关闭时的采集状态。

## 性能复测

记录硬件、系统、屏幕布局、播放器和权限状态，使用相同场景比较。先构建 Release，退出其他 ImaotoBar 实例。

- 关闭两个播放器后运行 `bash scripts/performance/measure-idle.sh`。预热 3 秒，观察 10 秒累计 CPU 时间和 RSS。历史样本 0.1.4（7）的 RSS 为 57504–59936 KiB，CPU 为 0.0–0.1%。短时采样仅供参考。
- 播放时运行 `bash scripts/performance/measure-notch.sh 180`。通过环境变量 `IMAOTOBAR_NOTCH_METRICS=1` 启用诊断，结合面板宽度、非零频谱帧数和采集错误分析开销。
- 在刘海屏运行 `bash scripts/performance/measure-notch-motion.sh` 测试展开、收起和中途反向。可追加 `--fullscreen` 临时切换全屏。
- `bash scripts/performance/memory-smoke.sh` 会构建并启动 Debug。按提示操作菜单后回车，检查 15 秒内的内存峰值和增长，完成后手动退出。
