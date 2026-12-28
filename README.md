# ImaotoBar

<p align="center">
  <img src="./Resources/Assets/AppIcon.png" width="128" height="128" alt="ImaotoBar"/>
</p>

一个原生macOS音乐信息工具，在菜单栏或屏幕刘海旁查看Apple Music与Spotify正在播放的歌曲。

## 功能

- **经典模式**在菜单栏显示随封面取色的实时频谱、歌曲与歌手，支持长文本滚动、字体和显示长度调整。
- **沉浸模式**在刘海两侧显示封面与实时频谱，点击展开曲目和音质详情。
- 两种模式展开后，歌名和歌手各占一行，超长时同步滚动。菜单栏和详情中的滚动文字每轮开始前停留 2 秒。经典和沉浸模式可分别设置滚动速度。
- Apple Music 支持在详情中点击星标添加或取消喜爱，也可按住 ⌥ Option 单击菜单栏图标或收起的刘海。
- 封面展开采用失焦过渡，频谱随封面取色，切歌时平滑变色。
- 支持播放器优先级、开机自启，以及简体中文、繁体中文、英语和日语。

<div align="center">
  <table border="1" cellspacing="0" cellpadding="6">
    <thead>
      <tr><th>功能</th><th>Apple Music</th><th>Spotify</th></tr>
    </thead>
    <tbody>
      <tr><td>歌曲、歌手与专辑信息</td><td align="center">✅</td><td align="center">✅</td></tr>
      <tr><td>专辑封面显示与切换动效</td><td align="center">✅</td><td align="center">✅</td></tr>
      <tr><td>经典模式与沉浸模式</td><td align="center">✅</td><td align="center">✅</td></tr>
      <tr><td>实时频谱与封面配色</td><td align="center">✅</td><td align="center">✅</td></tr>
      <tr><td>收藏与取消收藏歌曲</td><td align="center">✅</td><td align="center">—</td></tr>
      <tr><td>无损与杜比全景声音质识别</td><td align="center">✅</td><td align="center">—</td></tr>
    </tbody>
  </table>
</div>

## 界面预览

<p align="center">
  <img src="./Resources/Preview/classic.png" width="196" alt="菜单栏中的实时频谱、歌名与无损音质标识"/>
  <br/>
  <sub>经典模式</sub>
</p>

<p align="center">
  <img src="./Resources/Preview/immersive-compact.png" width="263" alt="刘海两侧的专辑封面与实时频谱"/>
  <br/>
  <sub>沉浸模式 · 收起</sub>
</p>

<p align="center">
  <img src="./Resources/Preview/immersive-expanded.png" width="433" alt="展开后的专辑封面、曲目、歌手与音质详情"/>
  <br/>
  <sub>沉浸模式 · 展开</sub>
</p>

## 安装

从[Releases](https://github.com/Marguerite68/Imaoto-Bar/releases)下载ZIP，解压后将`ImaotoBar.app`拖入“应用程序”并打开。

需要macOS 14.2或更高版本。沉浸模式需要带刘海的屏幕，其他屏幕使用经典模式。

## 权限与支持范围

- **自动化**用于读取 Apple Music 或 Spotify 的歌曲信息，并在你点击星标或使用快捷操作时更新 Music 中的喜爱状态。
- **系统音频录制**用于实时频谱，分析当前播放器输出。
- **辅助功能**用于可选的Apple Music音质识别，默认关闭。开启后可能重新打开并最小化Music窗口，窗口可能短暂出现。

## 致谢

感谢[kmgcc/apple-like-waves](https://github.com/kmgcc/apple-like-waves)提供频谱分析与胶囊柱弹簧动画组件。相关代码按[MIT许可证](Sources/ImaotoBar/ThirdParty/AppleLikeWaves/LICENSE)使用和分发，应用内保留完整许可声明。

## 反馈与许可

欢迎通过[Issues](https://github.com/Marguerite68/Imaoto-Bar/issues)反馈问题或建议。

© 2026 [Marguerite](https://github.com/Marguerite68)。本项目采用[PolyForm Noncommercial 1.0.0](LICENSE)许可证。
