# ImaotoBar

<p align="center">
  <img src="./Resources/Assets/AppIcon.png?v=0.3.0" width="128" height="128" alt="ImaotoBar"/>
</p>

一个原生macOS音乐信息工具，在菜单栏或屏幕顶部查看Apple Music与Spotify正在播放的歌曲。

## 功能

- **经典模式**在菜单栏显示随封面取色的实时频谱、歌曲与歌手，支持长文本滚动、字体和显示长度调整。
- **沉浸模式**在刘海两侧显示封面与实时频谱。无刘海屏幕使用菜单栏中央的透明组件，切歌时默认显示歌名3秒。点击可展开曲目和音质详情。
- 多屏时可在沉浸模式下选择显示器。断开所有已选显示器后，组件会临时移至主屏。经典模式由系统统一管理。
- Apple Music 支持在详情中点击星标添加或取消喜爱，也可按住 ⌥ Option 单击菜单栏图标或收起的沉浸组件。
- 音频频谱随封面取色。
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

<div align="center">
  <table>
    <thead>
      <tr>
        <th>经典模式</th>
        <th>沉浸模式 · 刘海屏幕 · 收起</th>
        <th>沉浸模式 · 无刘海屏幕 · 收起</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td width="33%" height="88" align="center" valign="middle">
          <img src="./Resources/Preview/classic.png?v=0.3.0" height="32" alt="菜单栏中的实时频谱与无损音质标识"/>
        </td>
        <td width="33%" height="88" align="center" valign="middle">
          <img src="./Resources/Preview/immersive-compact.png?v=0.3.0" height="32" alt="刘海两侧的专辑封面与实时频谱"/>
        </td>
        <td width="33%" height="88" align="center" valign="middle">
          <img src="./Resources/Preview/transparent-compact.png?v=0.3.0" height="32" alt="无刘海屏幕上的透明封面与实时频谱组件"/>
        </td>
      </tr>
    </tbody>
  </table>
  <table>
    <thead>
      <tr>
        <th>沉浸模式 · 刘海屏幕 · 展开</th>
        <th>沉浸模式 · 无刘海屏幕 · 展开</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td width="50%" height="200" align="center" valign="middle">
          <img src="./Resources/Preview/immersive-expanded.png?v=0.3.0" width="360" alt="展开后的专辑封面、曲目、歌手与音质详情"/>
        </td>
        <td width="50%" height="200" align="center" valign="middle">
          <img src="./Resources/Preview/transparent-expanded.png?v=0.3.0" width="360" alt="无刘海屏幕展开后的专辑封面、曲目、歌手与音质详情"/>
        </td>
      </tr>
    </tbody>
  </table>
</div>

## 安装

从[Releases](https://github.com/Marguerite68/Imaoto-Bar/releases)下载ZIP，解压后将`ImaotoBar.app`拖入“应用程序”并打开。

需要macOS 14.2或更高版本。两种模式均支持有刘海和无刘海的屏幕。

## 权限与支持范围

- **自动化**用于读取 Apple Music 或 Spotify 的歌曲信息，并在你点击星标或使用快捷操作时更新 Music 中的喜爱状态。
- **系统音频录制**用于实时频谱，分析当前播放器输出。
- **辅助功能**用于可选的Apple Music音质识别，默认关闭。开启后可能重新打开并最小化Music窗口，窗口可能短暂出现。

## 开发与测试

[开发指南](docs/DEVELOPMENT.md) · [架构说明](docs/ARCHITECTURE.md) · [回归检查](docs/TESTING.md)

## 致谢

感谢[kmgcc/apple-like-waves](https://github.com/kmgcc/apple-like-waves)提供频谱分析与胶囊柱弹簧动画组件。相关代码按[MIT许可证](Sources/ImaotoBar/ThirdParty/AppleLikeWaves/LICENSE)使用和分发，应用内保留完整许可声明。

## 反馈与许可

欢迎通过[Issues](https://github.com/Marguerite68/Imaoto-Bar/issues)反馈问题或建议。

© 2026 [Marguerite](https://github.com/Marguerite68)。本项目采用[PolyForm Noncommercial 1.0.0](LICENSE)许可证。
