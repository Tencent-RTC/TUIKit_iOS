# TUILiveKit iOS

`ios/live` 包含 UIKit 直播组件与 Live 礼物播放器 Kit；登录、导航、SDK 冒烟与直播测试接入统一在 [`ios/application`](../application/README.md) 综合 App。组件 podspec 最低支持 iOS 14；综合 App 为适配 Xcode 27，构建下限为 iOS 15。综合 App 使用 SwiftPM，组件仍支持 CocoaPods 接入；直播业务能力由 AtomicXCore 提供。

## 工程组成

```text
ios/
├── TCEffectPlayerKit/ # 独立 MP4 SDK 适配与 TUICore 播放服务
├── TEBeautyKit/       # TEBeautyKitWrapper，可选高级美颜适配层
├── application/       # 综合 App：登录、导航与直播测试接入
└── live/
    ├── TCGiftPlayerKit/ # Live 礼物播放器，Core / Default / Beauty
    └── TUILiveKit/    # 组件 Pod：产品源码、资源和 podspec
```

组件库对外提供：

```swift
LiveListView()
PlayerView(liveID: "")
PusherView(liveID: "live_001")
```

公开接口与宿主接入说明见 [TUILiveKit/README.md](TUILiveKit/README.md)，综合 App 的登录配置与测试接入见 [application/README.md](../application/README.md)。代码位置、调用链和状态边界见 [CODE_MAP.md](CODE_MAP.md)。

## 本地接入

综合壳 [App-UIKit](../application/README.md) 通过本地 Swift packages 接入同一份 Live 产品源码，使用 Xcode 27、最低 iOS 15.0；直播测试接入统一在此工程，直接打开 `ios/application/App-UIKit.xcodeproj`。需要高级美颜时可链接本地 `TEBeautyKitWrapper`，并通过 `Beauty resources` 阶段复制模块资源；`TCEffectPlayerKit` 可复用同一 Package 的 `TencentEffectLicense`。Package 导出与 CocoaPods 相同的 Wrapper 模块、上游源码和业务资源。App-UIKit 通过 TUILiveKit 声明的官方 SwiftPM 标签 `13.6.21602` 使用 LiteAV，不需要仓库内 LiteAV ZIP。美颜和礼物依赖与资源见 [综合 App 说明](../application/README.md) 和 [TEBeautyKit](../TEBeautyKit/README.md)。

### SDK 调试与依赖边界

AtomicXCore 源码调试统一按 [切换、运行与常见问题](../application/README.md#atomicxcore-本地依赖与源码调试) 操作，
适用于 App-UIKit。请使用该统一入口，避免混用各 Kit 的独立切换脚本。

Gift Kit 的统一入口处理 SVGA / MP4，Live 的展示层负责队列和展示生命周期；包管理方式不改变这些职责。SwiftPM 的 Gift Kit 为二进制包，自身不声明远程依赖，但二进制的 `.swiftinterface` 仍 `import TUICore`，由 `TUILiveKit` 声明 `TUICore_SwiftPM` 提供；MP4 由宿主按需添加并链接 TCEffectPlayerKit 产品，保留 `$(inherited) -ObjC` 后由插件 `+load` 自动注册；AppDelegate 无需导入或手动注册插件，当前两个示例 App 均选择集成且已有此链接配置。插件引入固定版本 MediaX 二进制，并与 TEBeautyKit 共用一份许可证 framework。未集成插件时 MP4 不播放，通过失败事件推进下一份礼物，SVGA 不受影响。CocoaPods 默认 Core，宿主可显式选择 Default / Beauty 增加 MP4。具体接入代码见 [Gift Kit](TCGiftPlayerKit/README.md#swiftpm)。实际特效授权、播放和可选高级美颜服务需在对应宿主上运行验证，不能仅以编译通过认定可用。

## 构建与验证

仓库根脚本的 `application` 目标构建 `ios/application` 综合 App，源码模式下临时对齐 Atomic-engine 的 LiteAV 版本约束、退出时恢复清单；产物统一输出到 `build/ios/`。各环境参数与源码调试步骤见 [application README](../application/README.md)。

```bash
scripts/build_ipa.sh application debug
scripts/build_ipa.sh application release
```

也可直接编译：

```bash
xcodebuild \
  -project ios/application/App-UIKit.xcodeproj \
  -scheme App-UIKit \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/TUILiveKitDerived \
  CODE_SIGNING_ALLOWED=NO build
```

上述命令只验证真机架构编译，不验证签名、安装、授权或实际推流与播放。模拟器构建将 SDK 和 destination 分别改为 `iphonesimulator`、`generic/platform=iOS Simulator`。真机运行需使用 Xcode 中既有的 Bundle ID、Signing 和 Capabilities，并完成 AtomicXCore 登录、特效 License 及摄像头、麦克风权限授权。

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
