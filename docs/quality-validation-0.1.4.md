# 0.1.4 音质识别技术验证

目标版本已获用户确认。本记录保留技术验证结果。用户随后确认在 0.1.4 中保留自动恢复并最小化窗口的行为，继续完成第二轮重构。

## 0.1.3 发布包

发布包在实验开始前由提交 814b339 的干净工作区重新编译并归档。

- 路径为 build/release/ImaotoBar-0.1.3-arm64.zip。
- 架构为 arm64，最低 macOS 13。
- 源码和解压应用的版本均为 0.1.3，构建号均为 5。
- 原始应用和解压应用均通过 codesign --verify --deep --strict。
- 使用 ad-hoc 签名，无 Developer ID 和 Apple 公证。
- SHA-256 为 4ee4f5b56e22e6c920bc867d6c3ae1cbd17c6a496e2446b26bd3bee0361ab633。

## 实验环境

2026-12-15，本机 macOS 15.3（24D2059），Music 1.5.2。用户已同意窗口实验，并授权辅助功能探针及短暂播放和切歌。探针和原始结果保存在 Git 忽略的 .build/quality-probe 下。

探针遍历应用根节点而非只依赖 AXWindows，最多访问 3000 个元素、深度 18、总计 8 秒。记录音质文字、角色和祖先类型，不记录曲目标题。音质命中项为播放区内 AXButton。系统窗口列表约每秒采样 44～45 次，不构成对所有短暂闪现的保证。

## 实测结果

| 条件 | 结果 |
| --- | --- |
| Music 最小化，暂停或播放 | AXWindows 为 1，能读到播放控件中的“无损” |
| 从正常窗口执行 close 后继续播放 | 脚本仍有一个窗口对象，visible=false、collapsed=false，但 AXWindows 为 0，应用根节点没有音质证据 |
| 关窗后切换下一首 | 确认歌曲标识变化，应用根节点依然无音质证据 |
| 对已有最小化窗口直接 close | 未得到真正关窗状态，不能用于验证无窗口识别 |
| 设置 visible=false | 本机未稳定保持隐藏，窗口恢复为 visible=true |
| make new browser window with properties {visible:false, collapsed:true} | 已显示窗口时返回 -2710。关窗后返回窗口 ID，但最终 visible=true、collapsed=false，采样检测到屏幕窗口 |
| NSWorkspace.OpenConfiguration，activates=false、hides=true | 对已运行且关窗的 Music 返回成功，采样未见屏幕窗口，也未读到音质控件。此结果只覆盖已运行实例 |
| 脚本曲目元数据 | 返回 Apple Music AAC音频文件、256 kbps、44100 Hz，而播放控件有“无损”，不能替代实际播放格式验证 |
| MusicKit.SystemMusicPlayer | 当前 macOS SDK 编译器明确报 unavailable in macOS |

播放实验重复两次，第二次通过 SIGSTOP 暂停 ImaotoBar，避免其窗口恢复逻辑干扰，结束后通过 finally 中的 SIGCONT 恢复。两次结果一致。实验确认恢复了原曲，设置了保存的播放位置，并恢复实验开始时的 playing 状态及最小化窗口。未验证网络切换、系统升级或所有音质类型。

## 建议的实施方向

当前公开接口和实测路径尚未找到同时满足完全关窗、持续读取新歌真实音质、没有窗口显示这三个条件的方案。

用户评估识别完整性后，确认保留自动恢复并最小化窗口的行为。0.1.4 将通过窗口变化通知触发重新识别，保留低频复查和恢复失败退避，并在设置中明确提示可能短暂显示窗口。不采用本次不可靠的隐藏创建方法。

“隐藏窗口里可能仍有控件”的假设未在真正关窗状态下得到支持。不能把歌曲目录中的可用音质、采样率或历史缓存作为当前播放格式的证据。

MusicKit Song.audioVariants 描述歌曲可用的音质，MusicPlayer.State.audioVariant 描述该播放器当前条目。ApplicationMusicPlayer 不等于外部 Music 应用的播放状态。SystemMusicPlayer 在本机 macOS SDK 不可用，因此没有验证出通往外部 Music 实际播放音质的 MusicKit 路径。

参考资料包括 [NSWorkspace.OpenConfiguration](https://developer.apple.com/documentation/appkit/nsworkspace/openconfiguration)、[Song.audioVariants](https://developer.apple.com/documentation/musickit/song/audiovariants)、[MusicPlayer.State](https://developer.apple.com/documentation/musickit/musicplayer/state-swift.class)、[SystemMusicPlayer](https://developer.apple.com/documentation/musickit/systemmusicplayer)。脚本接口依据本机 Music.app/Contents/Resources/com.apple.Music.sdef。

## 收尾实现验证

实际 Provider 接入窗口通知后，在相同环境下进行独立测试，暂停已有 ImaotoBar 进程以避免交叉干扰。关闭 Music 窗口收到 2 条窗口事件，调用实际恢复脚本后窗口状态为 visible=false、collapsed=true，再次扫描成功验证 lossless。解除监听后，改变窗口最小化状态不再增加回调计数。最后恢复了已有应用进程及 Music 最小化状态，测试没有切歌。

该测试证实保留恢复行为的识别链路可用，不证明窗口恢复过程完全静默。测试代码及输出保存在 .build/quality-recovery。
