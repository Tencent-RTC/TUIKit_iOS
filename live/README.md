# TUILiveKit iOS

`ios/live` 包含 UIKit 直播组件、Live 礼物播放器 Kit，以及用于登录、导航、SDK 冒烟的接入验证 App。组件 podspec 最低支持 iOS 14；接入 App 为适配 Xcode 27，构建下限为 iOS 15。接入验证 App 通过 SwiftPM 集成，组件同时保留 CocoaPods 接入；直播业务能力由 AtomicXCore 提供。

## 工程组成

```text
ios/
├── TCEffectPlayerKit/ # 独立 MP4 SDK 适配与 TUICore 播放服务
├── TEBeautyKit/       # 参考工程的 TEBeautyKitWrapper，可选高级美颜服务
└── live/
    ├── TCGiftPlayerKit/ # Live 礼物播放器，Core / Default / Beauty
    ├── TUILiveKit/    # 组件 Pod：产品源码、资源和 podspec
    └── LiveKitAccess/ # 接入验证 App：登录、导航和三个公开入口
```

组件库对外提供：

```swift
LiveListView()
PlayerView(liveID: "")
PusherView(liveID: "live_001")
```

公开接口与宿主接入说明见 [TUILiveKit/README.md](TUILiveKit/README.md)，接入 App 的登录配置见 [LiveKitAccess/README.md](LiveKitAccess/README.md)。代码位置、调用链和状态边界见 [CODE_MAP.md](CODE_MAP.md)。

## 本地接入

综合壳 [App-UIKit](../application/README.md) 通过本地 Swift packages 接入同一份 Live 产品源码，使用 Xcode 27、最低 iOS 15.0。两个宿主的 AtomicXCore 统一使用官方远程 `Tencent-RTC/AtomicXCore_SwiftPM`，其余 SDK 也由官方远程 SwiftPM 包（TUICore_SwiftPM、Chat_SDK_SwiftPM、Professional_SwiftPM、GfitAR_SwiftPM 等）提供，无需本地准备脚本。

接入验证 App 已随 master 切换到 SwiftPM。打开 `LiveKitAccess/LiveKitAccess.xcodeproj`，选择 `LiveKitAccess` scheme；原来的 `LiveKitAccess.xcworkspace` 已从版本管理中移除，本地残留的空目录不能作为工程入口。不要再对这个 App 执行 `pod install`，以免重新混入 Pods 集成。

```bash
open ios/live/LiveKitAccess/LiveKitAccess.xcodeproj
```

SwiftPM 本地包为 `TUILiveKit`、`TCGiftPlayerKit` 和 `TCEffectPlayerKit`。`TUILiveKit/Package.swift` 直接声明对 `../TCGiftPlayerKit` 的依赖；只在 App target 引入 Gift 包不能替代组件 target 自身的依赖。`TCGiftPlayerKit/Package.swift` 使用 `binaryTarget` 引用包内 `Binaries/TCGiftPlayerKit.xcframework`，不再编译该包的 `Sources/`；该包自身无远程依赖，TUICore 由 `TUILiveKit` 直接声明。SDK 版本由官方远程 SwiftPM 包的 tag 与各工程的 `Package.resolved` 锁定。

美颜 SDK 二进制和模型资源由 SwiftPM 自动下载并校验，面板固定源码随本地包提供，无需执行依赖准备脚本。高级美颜资源和依赖说明见 [TEBeautyKit](../TEBeautyKit/README.md)。

首次打开或修改包依赖后，可在 Xcode 使用 File → Packages → Resolve Package Versions。具体版本、命令及宿主配置见 [接入 App 说明](LiveKitAccess/README.md)。组件的 CocoaPods 集成方式仍见 [TUILiveKit](TUILiveKit/README.md) 和 [TCGiftPlayerKit](TCGiftPlayerKit/README.md)，不要与 SwiftPM 宿主混装同名 SDK。

### SDK 调试与依赖边界

AtomicXCore 源码调试统一按 [切换、运行与常见问题](../application/README.md#atomicxcore-本地依赖与源码调试) 操作，
同时适用于 App-UIKit 和 LiveKitAccess。请使用该统一入口，避免混用各 Kit 的独立切换脚本。

Gift Kit 的统一入口处理 SVGA / MP4，Live 的展示层负责队列和展示生命周期；包管理方式不改变这些职责。SwiftPM 的 Gift Kit 为二进制包，自身不声明远程依赖，但二进制的 `.swiftinterface` 仍 `import TUICore`，由 `TUILiveKit` 声明 `TUICore_SwiftPM` 提供；MP4 由宿主按需添加并链接 TCEffectPlayerKit 产品，保留 `$(inherited) -ObjC` 后由插件 `+load` 自动注册；AppDelegate 无需导入或手动注册插件，当前两个示例 App 均选择集成且已有此链接配置。插件引入固定版本 MediaX 二进制，并与 TEBeautyKit 共用一份许可证 framework。未集成插件时 MP4 不播放，通过失败事件推进下一份礼物，SVGA 不受影响。CocoaPods 默认 Core，宿主可显式选择 Default / Beauty 增加 MP4。具体接入代码见 [Gift Kit](TCGiftPlayerKit/README.md#swiftpm)。实际特效授权、播放和可选高级美颜服务需在对应宿主上运行验证，不能仅以编译通过认定可用。

## 构建与验证

仓库根脚本的 Live 目标使用 SwiftPM 解析依赖并编译 `.xcodeproj`；Room 目标继续使用其现有 CocoaPods workspace。Live 的依赖缓存位于被忽略的 `build/ios/SourcePackages/live`，产物统一输出到 `build/ios/`。

```bash
scripts/build_ipa.sh debug
scripts/build_ipa.sh release
```

也可直接编译：

```bash
xcodebuild \
  -project ios/live/LiveKitAccess/LiveKitAccess.xcodeproj \
  -scheme LiveKitAccess \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/TUILiveKitDerived \
  CODE_SIGNING_ALLOWED=NO build
```

上述命令只验证真机架构编译，不验证签名、安装、授权或实际推流与播放。模拟器构建将 SDK 和 destination 分别改为 `iphonesimulator`、`generic/platform=iOS Simulator`；官方 SwiftPM 模型资源仅随真机切片提供，模拟器缺模型时回退基础美颜。真机运行需使用 Xcode 中既有的 Bundle ID、Signing 和 Capabilities，并完成 AtomicXCore 登录及摄像头、麦克风权限授权。

礼物播放器可单独发布闭源二进制，不经过接入 App 工程：

```bash
ios/live/TCGiftPlayerKit/Packaging/build_xcframework.sh
```

产物为 `build/ios/TCGiftPlayerKit/TCGiftPlayerKit.xcframework`、同名 zip 与 SHA-256 校验文件；脚本离线编译真机与模拟器静态切片，内置架构、模块接口与宿主类型检查，并把 xcframework 发布到 `TCGiftPlayerKit/Binaries/` 供 SwiftPM `binaryTarget` 引用，`Binaries/` 需随仓库提交。二进制仍依赖宿主提供 TUICore，MP4 仍由宿主按需集成 TCEffectPlayerKit。接入方式见 [TCGiftPlayerKit README](TCGiftPlayerKit/README.md#binary-xcframework)。

## 文档

- [跨端总览](../../docs/live/README.md)
- [跨端职责映射](../../docs/live/CROSS_PLATFORM_MAP.md)
- [iOS Code Map](CODE_MAP.md)
- [仓库开发规则](../../AGENTS.md)

Pusher 模拟控制台已移除；接入方需删除原有 `PusherView.isDebugSimulationEnabled` 的使用。
