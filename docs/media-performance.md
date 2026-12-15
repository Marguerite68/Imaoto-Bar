# 媒体采集回归记录

运行 `bash scripts/build-app.sh release` 后，关闭 Music、Spotify 和其他 ImaotoBar 实例，运行 `bash scripts/measure-idle.sh`。预热 3 秒后每秒采样一次，共 10 秒。列依次为累计 CPU 时间、RSS（KiB）、CPU 百分比。脚本只关闭自己启动的实例。

| 版本 | 累计 CPU 时间变化 | RSS 范围 | CPU 采样范围 |
| --- | --- | --- | --- |
| ae59e05 | 0.08 s | 65456–66288 KiB | 0.1–0.7% |

短时采样只用于观察回归。旧版无播放器时每轮检查两个进程，完成后等待 1 秒，不调用 osascript。单独运行 Music 并持续播放有封面的歌曲时，每次读取都启动一次 osascript、删除旧封面并重新导出。此处按源码统计每轮工作量，未测真实播放功耗。

运行 `bash scripts/test-media.sh` 检查播放器优先级和状态组合。
