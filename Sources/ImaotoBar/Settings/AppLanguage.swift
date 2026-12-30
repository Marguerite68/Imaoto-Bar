import Foundation

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case english = "en"
    case japanese = "ja"

    var id: String { rawValue }

    /// Keep language names in their own language so the picker remains usable
    /// even when the current interface language is unfamiliar to the user.
    var displayName: String {
        switch self {
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .english: "English"
        case .japanese: "日本語"
        }
    }

    var locale: Locale { Locale(identifier: rawValue) }

    static var current: AppLanguage {
        UserDefaults.standard.string(forKey: "appLanguage")
            .flatMap(AppLanguage.init(rawValue:)) ?? .simplifiedChinese
    }
}

enum L10n {
    enum Key: Hashable {
        case displays, notchStyle, transparentStyle, announceTrack
        case spectrumSilent, spectrumUnavailable, retrySpectrum
        case classic, immersive, displayMode, displayBehavior, restoreSpotifyHint, installPlayer
        case preferences, settings, quit, general, display, about, language
        case menuBarDisplay, displayContent, hideWhenNoMedia, fontWeight
        case scrollingDisplay, maximumCharacters, characterRange, autoScroll
        case scrollingMode, scrollingSpeed, qualityRecognition, showAppleMusicQuality
        case qualityRecognitionHint, openAccessibilitySettings
        case launchAtLogin
        case expandPreview, collapsePreview, previewSample
        case favorite, unfavorite, favoriteFailed
        case mediaPriority, mediaPriorityHint, unknownArtist
        case noReadableMedia, noQualityInfo, highQuality, whyNoQualityInfo
        case qualityInfoTitle, openSystemSettings, appDescription, openRepository
        case artworkAccessibility, loop, pingPong, regular, medium, semibold, bold
        case iconOnly, iconAndTitle, iconAndTitleAndArtist, playing, paused, stopped, unknown
        case lossless, hiResLossless, dolbyAtmos, accessibilityPermissionExplanation
        case pausedQualityExplanation, noCurrentMediaExplanation, unsupportedSourceExplanation, noPlaybackEvidenceExplanation
        case automationDenied, readTimeout, invalidMedia, readFailed, openAutomation
        case doNotShowAgain
        case providerUnavailableExplanation
        case launchAtLoginApproval, enableLaunchAtLoginFailed, disableLaunchAtLoginFailed
    }

    static func text(_ key: Key, language: AppLanguage = .current) -> String {
        (translations[language]?[key] ?? translations[.simplifiedChinese]?[key])!
    }

    private static let translations: [AppLanguage: [Key: String]] = [
        .simplifiedChinese: [
            .displayMode: "显示模式", .displayBehavior: "显示行为",
            .restoreSpotifyHint: "恢复 Spotify 音质提示", .installPlayer: "安装 Apple Music 或 Spotify 后即可显示播放信息。",
            .expandPreview: "展开预览", .collapsePreview: "收起预览", .previewSample: "示例",
            .retrySpectrum: "重试", .spectrumSilent: "未检测到音频信号。请检查播放器输出或系统音频录制权限。",
            .spectrumUnavailable: "频谱采集不可用。请检查播放器和系统音频录制权限后重试。",
            .automationDenied: "未允许自动化", .readTimeout: "读取超时，稍后重试", .invalidMedia: "媒体信息格式异常", .readFailed: "读取失败，稍后重试", .openAutomation: "打开自动化设置",
            .classic: "经典", .immersive: "沉浸",
            .displays: "显示器",
            .notchStyle: "刘海",
            .transparentStyle: "透明",
            .announceTrack: "切歌时显示歌名 3 秒",
            .preferences: "ImaotoBar 偏好设置", .settings: "设置…", .quit: "退出 ImaotoBar",
            .general: "通用", .display: "显示", .about: "关于", .language: "语言",
            .menuBarDisplay: "菜单栏显示", .displayContent: "显示内容", .hideWhenNoMedia: "无媒体时隐藏", .fontWeight: "字体粗细",
            .scrollingDisplay: "文字滚动", .maximumCharacters: "显示字符上限", .characterRange: "可设置范围：%d–%d 个字符", .autoScroll: "自动滚动",
            .scrollingMode: "滚动方式", .scrollingSpeed: "滚动速度", .qualityRecognition: "音质识别", .showAppleMusicQuality: "显示 Apple Music 音质",
            .qualityRecognitionHint: "播放时可能会重新打开并最小化 Music 窗口。", .openAccessibilitySettings: "打开辅助功能设置",
            .launchAtLogin: "登录时启动", .mediaPriority: "播放器优先级", .mediaPriorityHint: "拖动排序。播放状态相同时，优先显示上方的播放器。",
            .favorite: "喜爱", .unfavorite: "取消喜爱", .favoriteFailed: "未能更新喜爱状态", .unknownArtist: "未知艺术家", .noReadableMedia: "当前没有可读取的媒体", .noQualityInfo: "未获得音质信息", .highQuality: "高质量", .whyNoQualityInfo: "为什么没有音质信息",
            .qualityInfoTitle: "关于“高质量”", .openSystemSettings: "打开系统设置", .appDescription: "原生、轻量的 macOS 菜单栏媒体信息工具", .openRepository: "在 GitHub 中打开 ImaotoBar 仓库",
            .artworkAccessibility: "%@ 的歌曲封面", .loop: "循环", .pingPong: "来回", .regular: "常规", .medium: "中等", .semibold: "半粗", .bold: "粗体",
            .iconOnly: "仅频谱", .iconAndTitle: "频谱 + 歌名", .iconAndTitleAndArtist: "频谱 + 歌名 + 歌手", .playing: "播放中", .paused: "已暂停", .stopped: "已停止", .unknown: "未知",
            .lossless: "无损", .hiResLossless: "高解析无损", .dolbyAtmos: "杜比全景声",
            .launchAtLoginApproval: "请在“系统设置 → 通用 → 登录项”中允许 ImaotoBar 登录时启动。", .enableLaunchAtLoginFailed: "无法开启登录时启动：%@", .disableLaunchAtLoginFailed: "无法关闭登录时启动：%@",
            .accessibilityPermissionExplanation: "ImaotoBar 需要“辅助功能”权限，才能只读检查 Music 当前播放控件中的音质标识。", .pausedQualityExplanation: "已暂停，恢复播放后识别音质", .noCurrentMediaExplanation: "当前没有正在播放、可用于识别音质的 Apple Music 曲目。", .doNotShowAgain: "不再提示", .unsupportedSourceExplanation: "Spotify暂不支持音质识别", .noPlaybackEvidenceExplanation: "未识别到音质信息时，通常意味着当前以高质量（AAC 256 kbps）播放。", .providerUnavailableExplanation: "暂时无法读取 Music 的播放控件。ImaotoBar 会尝试维持一个最小化的 Music 窗口用于后台识别；若仍失败，可重新打开 Music 后再试。"
        ],
        .traditionalChinese: [
            .displayMode: "顯示模式", .displayBehavior: "顯示行為",
            .restoreSpotifyHint: "恢復 Spotify 音質提示", .installPlayer: "安裝 Apple Music 或 Spotify 後即可顯示播放資訊。",
            .expandPreview: "展開預覽", .collapsePreview: "收起預覽", .previewSample: "範例",
            .retrySpectrum: "重試", .spectrumSilent: "未偵測到音訊訊號。請檢查播放器輸出或系統音訊錄製權限。",
            .spectrumUnavailable: "無法擷取頻譜。請檢查播放器和系統音訊錄製權限後重試。",
            .automationDenied: "未允許自動化", .readTimeout: "讀取逾時，稍後重試", .invalidMedia: "媒體資訊格式異常", .readFailed: "讀取失敗，稍後重試", .openAutomation: "開啟自動化設定",
            .classic: "經典", .immersive: "沉浸",
            .displays: "顯示器",
            .notchStyle: "瀏海",
            .transparentStyle: "透明",
            .announceTrack: "切歌時顯示歌名 3 秒",
            .preferences: "ImaotoBar 偏好設定", .settings: "設定…", .quit: "結束 ImaotoBar", .general: "一般", .display: "顯示", .about: "關於", .language: "語言", .launchAtLoginApproval: "請在「系統設定 → 一般 → 登入項目」中允許 ImaotoBar 在登入時啟動。", .enableLaunchAtLoginFailed: "無法啟用登入時啟動：%@", .disableLaunchAtLoginFailed: "無法關閉登入時啟動：%@",
            .menuBarDisplay: "選單列顯示", .displayContent: "顯示內容", .hideWhenNoMedia: "無媒體時隱藏選單列項目", .fontWeight: "字體粗細", .scrollingDisplay: "捲動顯示", .maximumCharacters: "顯示字元數限制", .characterRange: "可設定範圍：%d–%d 個字元", .autoScroll: "自動捲動", .scrollingMode: "捲動模式", .scrollingSpeed: "捲動速度", .qualityRecognition: "音質辨識", .showAppleMusicQuality: "顯示 Apple Music 音質", .qualityRecognitionHint: "播放時可能會重新開啟並最小化 Music 視窗。", .openAccessibilitySettings: "開啟輔助使用設定", .launchAtLogin: "登入時啟動", .mediaPriority: "播放器優先順序", .mediaPriorityHint: "拖移排序。播放狀態相同時，優先顯示上方的播放器。", .favorite: "喜愛", .unfavorite: "取消喜愛", .favoriteFailed: "無法更新喜愛狀態", .unknownArtist: "未知演出者", .noReadableMedia: "目前沒有可讀取的媒體", .noQualityInfo: "未取得音質資訊", .highQuality: "高品質", .whyNoQualityInfo: "為什麼沒有音質資訊", .qualityInfoTitle: "關於「高品質」", .openSystemSettings: "開啟系統設定", .appDescription: "原生、輕量的 macOS 選單列媒體資訊工具", .openRepository: "在 GitHub 開啟 ImaotoBar 儲存庫", .artworkAccessibility: "%@ 的歌曲封面", .loop: "循環", .pingPong: "來回", .regular: "一般", .medium: "中等", .semibold: "半粗體", .bold: "粗體", .iconOnly: "僅頻譜", .iconAndTitle: "頻譜 + 歌名", .iconAndTitleAndArtist: "頻譜 + 歌名 + 演出者", .playing: "播放中", .paused: "已暫停", .stopped: "已停止", .unknown: "未知", .lossless: "無損", .hiResLossless: "高解析無損", .dolbyAtmos: "杜比全景聲", .accessibilityPermissionExplanation: "ImaotoBar 需要「輔助使用」權限，才能以唯讀方式檢查 Music 目前播放控制項中的音質標示。", .pausedQualityExplanation: "已暫停，恢復播放後辨識音質", .noCurrentMediaExplanation: "目前沒有正在播放、可供辨識音質的 Apple Music 曲目。", .doNotShowAgain: "不再提示", .unsupportedSourceExplanation: "Spotify暫不支援音質辨識", .noPlaybackEvidenceExplanation: "未辨識到音質資訊時，通常表示目前以高品質（AAC 256 kbps）播放。", .providerUnavailableExplanation: "暫時無法讀取 Music 的播放控制項。ImaotoBar 會嘗試維持最小化的 Music 視窗以供背景辨識；若仍失敗，請重新開啟 Music 後再試。"
        ],
        .english: [
            .displayMode: "Display Mode", .displayBehavior: "Display Behavior",
            .restoreSpotifyHint: "Restore Spotify quality notice", .installPlayer: "Install Apple Music or Spotify to see playback information.",
            .expandPreview: "Expand preview", .collapsePreview: "Collapse preview", .previewSample: "Sample",
            .retrySpectrum: "Retry", .spectrumSilent: "No audio signal detected. Check player output and system audio recording permission.",
            .spectrumUnavailable: "Spectrum unavailable. Check the player and system audio recording permission, then retry.",
            .automationDenied: "Automation denied", .readTimeout: "Timeout, retrying", .invalidMedia: "Invalid media data", .readFailed: "Read failed, retrying", .openAutomation: "Open Automation Settings",
            .classic: "Classic", .immersive: "Immersive",
            .displays: "Displays",
            .notchStyle: "Notch",
            .transparentStyle: "Transparent",
            .announceTrack: "Show the song title for 3 seconds on track change",
            .preferences: "ImaotoBar Preferences", .settings: "Settings…", .quit: "Quit ImaotoBar", .general: "General", .display: "Display", .about: "About", .language: "Language", .launchAtLoginApproval: "Allow ImaotoBar to launch at login in System Settings → General → Login Items.", .enableLaunchAtLoginFailed: "Could not enable launch at login: %@", .disableLaunchAtLoginFailed: "Could not disable launch at login: %@",
            .menuBarDisplay: "Menu Bar Display", .displayContent: "Show", .hideWhenNoMedia: "Hide menu bar item when no media is detected", .fontWeight: "Font Weight", .scrollingDisplay: "Scrolling", .maximumCharacters: "Character limit", .characterRange: "Range: %d–%d characters", .autoScroll: "Auto-scroll", .scrollingMode: "Scrolling mode", .scrollingSpeed: "Scrolling speed", .qualityRecognition: "Audio Quality Detection", .showAppleMusicQuality: "Show Apple Music audio quality", .qualityRecognitionHint: "Music’s window may reopen and minimize during playback.", .openAccessibilitySettings: "Open Accessibility Settings", .launchAtLogin: "Launch at login", .mediaPriority: "Player Priority", .mediaPriorityHint: "Drag to reorder. When playback states match, the top player takes priority.", .favorite: "Favorite", .unfavorite: "Undo Favorite", .favoriteFailed: "Could not update favorite", .unknownArtist: "Unknown artist", .noReadableMedia: "No readable media", .noQualityInfo: "Audio quality unavailable", .highQuality: "High quality", .whyNoQualityInfo: "Why is audio quality unavailable?", .qualityInfoTitle: "About “High quality”", .openSystemSettings: "Open System Settings", .appDescription: "A native, lightweight macOS menu bar media utility", .openRepository: "Open ImaotoBar repository on GitHub", .artworkAccessibility: "Artwork for %@", .loop: "Loop", .pingPong: "Back and forth", .regular: "Regular", .medium: "Medium", .semibold: "Semibold", .bold: "Bold", .iconOnly: "Spectrum only", .iconAndTitle: "Spectrum + title", .iconAndTitleAndArtist: "Spectrum + title + artist", .playing: "Playing", .paused: "Paused", .stopped: "Stopped", .unknown: "Unknown", .lossless: "Lossless", .hiResLossless: "Hi-Res Lossless", .dolbyAtmos: "Dolby Atmos", .accessibilityPermissionExplanation: "ImaotoBar needs Accessibility permission to read the audio-quality label in Music’s Now Playing controls.", .pausedQualityExplanation: "Audio quality will be detected when playback resumes.", .noCurrentMediaExplanation: "There is no currently playing Apple Music track whose audio quality can be detected.", .doNotShowAgain: "Don’t show again", .unsupportedSourceExplanation: "Spotify quality detection unavailable", .noPlaybackEvidenceExplanation: "When audio quality cannot be detected, playback is usually High Quality (AAC 256 kbps).", .providerUnavailableExplanation: "Music’s Now Playing controls are temporarily unavailable. ImaotoBar will try to keep a minimized Music window for background detection; if this continues, reopen Music and try again."
        ],
        .japanese: [
            .displayMode: "表示モード", .displayBehavior: "表示動作",
            .restoreSpotifyHint: "Spotifyの音質に関する通知を再表示", .installPlayer: "Apple MusicまたはSpotifyをインストールすると再生情報が表示されます。",
            .expandPreview: "プレビューを展開", .collapsePreview: "プレビューを閉じる", .previewSample: "サンプル",
            .retrySpectrum: "再試行", .spectrumSilent: "音声信号がありません。再生出力とシステムオーディオの録音許可を確認してください。",
            .spectrumUnavailable: "スペクトラムを取得できません。プレイヤーと録音許可を確認して再試行してください。",
            .automationDenied: "操作の許可が必要です", .readTimeout: "タイムアウト、再試行します", .invalidMedia: "メディア情報が無効です", .readFailed: "読取失敗、再試行します", .openAutomation: "オートメーション設定を開く",
            .classic: "クラシック", .immersive: "没入",
            .displays: "ディスプレイ",
            .notchStyle: "ノッチ",
            .transparentStyle: "透明",
            .announceTrack: "曲が変わったら曲名を3秒間表示",
            .preferences: "ImaotoBar 環境設定", .settings: "設定…", .quit: "ImaotoBar を終了", .general: "一般", .display: "表示", .about: "情報", .language: "言語", .launchAtLoginApproval: "「システム設定 → 一般 → ログイン項目」で ImaotoBar のログイン時起動を許可してください。", .enableLaunchAtLoginFailed: "ログイン時起動を有効にできませんでした：%@", .disableLaunchAtLoginFailed: "ログイン時起動を無効にできませんでした：%@", .menuBarDisplay: "メニューバー表示", .displayContent: "表示内容", .hideWhenNoMedia: "メディアが検出されないときはメニューバー項目を隠す", .fontWeight: "フォントの太さ", .scrollingDisplay: "スクロール表示", .maximumCharacters: "文字数の上限", .characterRange: "設定範囲：%d～%d 文字", .autoScroll: "自動スクロール", .scrollingMode: "スクロール方式", .scrollingSpeed: "スクロール速度", .qualityRecognition: "音質の検出", .showAppleMusicQuality: "Apple Music の音質を表示", .qualityRecognitionHint: "再生中にミュージックのウインドウが再度開き、最小化される場合があります。", .openAccessibilitySettings: "アクセシビリティ設定を開く", .launchAtLogin: "ログイン時に起動", .mediaPriority: "メディア検出の優先順位", .mediaPriorityHint: "ドラッグで並べ替えます。再生状態が同じ場合は上のプレーヤーが優先されます。", .favorite: "お気に入りに追加", .unfavorite: "お気に入りから削除", .favoriteFailed: "お気に入りを変更できませんでした", .unknownArtist: "不明なアーティスト", .noReadableMedia: "読み取れるメディアがありません", .noQualityInfo: "音質情報を取得できません", .highQuality: "高音質", .whyNoQualityInfo: "音質情報がない理由", .qualityInfoTitle: "「高音質」について", .openSystemSettings: "システム設定を開く", .appDescription: "ネイティブで軽量な macOS メニューバー用メディア情報ツール", .openRepository: "GitHub で ImaotoBar リポジトリを開く", .artworkAccessibility: "%@ のアートワーク", .loop: "ループ", .pingPong: "往復", .regular: "標準", .medium: "中", .semibold: "セミボールド", .bold: "太字", .iconOnly: "スペクトラムのみ", .iconAndTitle: "スペクトラム + 曲名", .iconAndTitleAndArtist: "スペクトラム + 曲名 + アーティスト", .playing: "再生中", .paused: "一時停止", .stopped: "停止", .unknown: "不明", .lossless: "ロスレス", .hiResLossless: "ハイレゾロスレス", .dolbyAtmos: "ドルビーアトモス", .accessibilityPermissionExplanation: "ImaotoBar が Music の再生コントロールにある音質ラベルを読み取るには、アクセシビリティのアクセス許可が必要です。", .pausedQualityExplanation: "再生を再開すると音質を検出します。", .noCurrentMediaExplanation: "音質を検出できる再生中の Apple Music トラックはありません。", .doNotShowAgain: "今後表示しない", .unsupportedSourceExplanation: "Spotifyの音質検出は未対応です", .noPlaybackEvidenceExplanation: "音質情報を検出できない場合、通常は高音質（AAC 256 kbps）で再生されています。", .providerUnavailableExplanation: "Music の再生コントロールを一時的に読み取れません。ImaotoBar はバックグラウンド検出のため最小化した Music ウィンドウを維持しようとします。解決しない場合は Music を再起動してください。"
        ]
    ]
}
