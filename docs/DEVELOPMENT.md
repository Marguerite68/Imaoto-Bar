# 本地开发

在 macOS 14.2 或更高版本的仓库根目录执行命令。需要可用的 Swift 编译器、macOS SDK 和命令行开发工具。完整检查还会用到 Node.js、ripgrep 和已登录的图形桌面。

## 构建与运行

```bash
bash scripts/build-app.sh debug
bash scripts/run-debug.sh
bash scripts/build-app.sh release
```

第一条只构建，第二条会自行构建并启动 Debug。两种配置分别输出到 `build/debug/` 和 `build/release/`。编译中间文件在 `.build/`。脚本自动收集 `Sources/ImaotoBar` 下的 Swift 文件。新增资源时同步更新构建脚本和[回归检查](TESTING.md)。

修改图标原画 `Resources/Assets/AppIconArtwork.png` 后运行 `bash scripts/icons/generate-app-icon.sh`，检查生成的 PNG 和 ICNS 差异。

## 分发包

运行 `bash scripts/check-all.sh` 通过后，使用 `bash scripts/package-release.sh` 构建 arm64 和 x86_64 通用包。脚本从 `Resources/Info.plist` 读取版本，校验架构、签名和许可文件，生成 ZIP 与校验值。

```bash
(cd build/distribution && shasum -a 256 -c SHA256SUMS.txt)
```

脚本使用本地临时签名，不执行 Developer ID 签名、公证或上传。检查对外分发包时需另行确认签名、公证状态及首次启动体验。

参阅[架构说明](ARCHITECTURE.md)了解播放器、窗口和权限相关代码的位置。
