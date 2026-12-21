# live 发布工具

`ios/live/Release/` 放两套发布脚本，各自独立、不共享模块。

| 脚本 | 产品 | 路线 |
|---|---|---|
| `release_tuilivekit.py` | `TUILiveKit` | 源码 zip → external podspec + SwiftPM 源码壳仓库 |
| `release_tcgiftplayerkit.py` | `TCGiftPlayerKit` | 现成 xcframework zip → external podspec（二进制）+ SwiftPM `binaryTarget(url:checksum:)` |

核心约定：**脚本只负责发布流程，产品信息全在配置目录里**。改依赖、平台、资源、
产物命名都不需要动 `.py`。

---

## 1. 目录结构

```text
ios/live/Release/
├── README.md
├── release_tuilivekit.py
├── TUILiveKit/
│   ├── release.json
│   ├── podspec.tpl
│   └── Package.swift.tpl
├── release_tcgiftplayerkit.py
└── TCGiftPlayerKit/
    ├── release.json
    ├── podspec.tpl
    └── Package.swift.tpl
```

- `TUILiveKit` 源码在 `../TUILiveKit/`（`Sources/TUILiveKit/` + `Resources/`），由 `release.json`
  的 `source_dir` 指定。
- `TCGiftPlayerKit` 的发布输入是 `Packaging/build_xcframework.sh` 产出的
  `build/ios/TCGiftPlayerKit/TCGiftPlayerKit.xcframework.zip`，**不是源码目录**。
- 发布产物（zip / podspec / Package.swift / result.json）生成到工作目录，不入仓。

## 2. 前置条件

| 项 | 说明 |
|---|---|
| 构建机 | macOS 执行机，需 `python3`（仅标准库）、`git`、`curl`、`coscli`；`coscli` 默认没有，需先下载并加进 PATH |
| GiftPlayer 构建 | 还需 Xcode 工具链：`xcrun`、`xcodebuild`、`lipo`、`ditto`、`shasum`、`plutil` |
| COS | 桶 `sdk-liteav-1252463788` / `ap-hongkong`，前缀 `app/tuikit/download/release` |
| 壳仓库 | 通过 `--spm-repo` 传入，仓库内不写死地址 |

### 环境变量

| 变量 | 用途 |
|---|---|
| `COS_SECRET_ID` / `COS_SECRET_KEY` | COS 上传凭证；写 0600 临时文件，用完即删 |
| `GITHUB_TOKEN` | 推壳仓库与 tag；经 `GIT_CONFIG_*` 传给 git 子进程，不进命令行、不写 `.git/config`、不进日志 |
| `LIVE_SPM_REPO_URL` / `GIFT_SPM_REPO_URL` | 各自的 SwiftPM 壳仓库地址（`--spm-repo` 默认值） |
| `LIVE_VERSION` / `GIFT_VERSION` | 各自的产品版本号，三段 ASCII 数字 |

**不要设置 `COS_BUCKET` / `COS_REGION`**：桶与区域以 `release.json` 为准；真实发布时若环境变量
与配置不一致会直接失败，防止发错桶。该防呆只在非 dry-run 下生效。

`spm_repo` 在两份 `release.json` 里都留空，必须由 `--spm-repo` 或对应环境变量传入；
没传且要走 SwiftPM 通道时脚本直接报错。

## 3. 怎么用

### 3.1 TUILiveKit

命令示例：

```bash
python3 release_tuilivekit.py \
  --version "${LIVE_VERSION}" \
  --spm-repo "${LIVE_SPM_REPO_URL}"
```

本地先跑 dry-run（不触网、不上传、不推送，只生成本地产物）：

```bash
python3 release_tuilivekit.py \
  --version 1.0.5 \
  --spm-repo https://example.invalid/live-shell.git \
  --dry-run --work /tmp/live-dryrun
```

### 3.2 TCGiftPlayerKit

先用构建脚本产出 zip，再发布。构建脚本默认输出到仓库根的
`build/ios/TCGiftPlayerKit/`，正好是 `release.json` 里 `artifact_zip` 的默认值：

```bash
./Packaging/build_xcframework.sh

python3 release_tcgiftplayerkit.py \
  --version "${GIFT_VERSION}" \
  --spm-repo "${GIFT_SPM_REPO_URL}"
```

`--version` 决定 COS 目录（版本号前两段）、产物文件名与壳仓库 tag，三者同号。
发布前必须选一个未占用的版本号，见「版本号体系」。

产物在别处时用 `--artifact /path/to/TCGiftPlayerKit.xcframework.zip` 指定。
脚本会核对 zip 顶层是不是 `.xcframework` 目录，并把 zip 的 sha256 与构建脚本写下的
`.checksum.txt` 比对；不一致直接中止。发布后不要替换同版本号的 zip：podspec 与
`Package.swift` 里的 checksum 都指向这份字节，换了客户就装不上。

### 3.3 命令参数

| 参数 | 适用 | 说明 |
|---|---|---|
| `--version` | 两者 | 必填，三段 ASCII 数字；四段号、全角数字会被拒绝 |
| `--channel all\|pod\|spm` | 两者 | 默认 `all` |
| `--spm-repo` | 两者 | 壳仓库 URL，覆盖 `release.json` 的 `spm_repo` |
| `--config` / `--var KEY=VALUE` | 两者 | 覆盖配置目录 / `template_vars`，后者可重复 |
| `--src` | 仅 TUILiveKit | 覆盖源码目录 |
| `--artifact` | 仅 GiftPlayer | 覆盖 xcframework zip 路径 |
| `--branch` / `--cos-prefix` / `--base-url` / `--work` | 两者 | 覆盖分支、COS 前缀、下载链接前缀、工作目录 |
| `--skip-latest` / `--force-latest` | 两者 | 跳过 / 强制回退 latest 别名 |
| `--dry-run` | 两者 | 只生成本地产物，不触网、不上传、不推送、不做远端检查 |

## 4. 脚本做了什么

### TUILiveKit（源码路线）

1. 校验三段版本号、源码目录、`required_resources`（空目录会报错）。
2. 组发布副本：只取 `Sources/` 与 `Resources/`，不带本地 podspec / README / 缓存。
3. 扫描硬编码密钥，覆盖纯字母数字、base64 / UserSig、纯数字 SDKAppID。
4. 确定性打 zip（固定时间戳、文件名排序），算 sha256；同输入必得同字节。
5. 渲染 podspec 与壳仓库 `Package.swift`。
6. **远端前置检查**（仅真实发布，排在任何远端写入之前）：`ls-remote` 确认壳仓库可达、
   同名 tag 不存在；COS 上同名 zip / podspec 必须是 404。
7. `pod` 通道上传 zip + podspec；`spm` 通道把分支与 tag 用一次 `--atomic` push 推上去。
8. 验收：`curl -I` 确认 COS 对象可匿名读取、`ls-remote` 确认 tag 远端可见。
9. 收尾：验收通过后按版本递增更新 latest 别名 podspec（仅 `pod` 通道）；两条通道都写 `result.json`。

源码在 `Sources/TUILiveKit/` 下，所以 `release.json` 的 `spm_source_subdir` 是 `TUILiveKit`；
壳仓库里源码落到 `Sources/TUILiveKit/`，资源落到 `Sources/Resources/`，
`Package.swift.tpl` 的 `path: "Sources"` 与 `resources` 相对该目录解析。

### TCGiftPlayerKit（二进制路线）

1. 校验版本号、zip 完整性（顶层 `.xcframework`）与 checksum sidecar，算本地 sha256。
2. 远端前置检查：壳仓库可达且无同名 tag；podspec 必须 404。
3. **确定本次用的 zip 与 checksum**（两条通道共用同一个 COS 对象）：
   - 远端 404 → 上传本地 zip，checksum 用本地值。
   - 远端 200 → 下载远端 zip 算 sha256。与本地一致就复用；不一致则以 COS 上已有
     的那份为准，替换本地产物、改用远端 checksum，并在日志与 `result.json` 的
     `zip_checksum_source` 中记为 `remote`。
   - 其它状态中止。
4. 用最终 checksum 渲染 podspec 与主壳仓库 `Package.swift`
   （`binaryTarget(url:checksum:)`），并生成 `Sources/Deps/` 的占位源码。
5. 上传 zip（仅 404 时）；`pod` 通道额外上传 podspec；`spm` 通道把主壳仓库
   （`Package.swift` 加 `Sources/Deps/`）推上去打 tag。
6. 验收：下载远端 zip 复核 sha256 与本次 checksum 一致；podspec 可匿名读（pod）、
   tag 远端可见（spm）。
7. 收尾：仅 `pod` 通道更新 latest 别名；两条通道都写 `result.json`。

`ditto -c -k` 带时间戳，同一版本的多次构建可能得到字节不同的 zip，所以脚本不能只看
HTTP 200 就复用：以 COS 上已有的 zip 为唯一真源，才能让 podspec 和 `Package.swift` 里的
checksum 与客户实际下载的内容一致。若上传后远端 zip 被覆盖、checksum 对不上，脚本会失败
并写 `status: "partial"`，不会静默发布坏产物；此时按 `pending` 人工核对，或改用
`--channel all` 一次发完两条通道。COS 已上传但后续失败时同样写 `partial`，列出已上传
URL 与待处理事项，**不要直接重跑同版本号**。

## 5. latest 别名 podspec

三份 `release.json` 都配了固定别名：

| 产品 | 对象键 |
|---|---|
| `TUILiveKit` | `app/tuikit/download/latest/TUILiveKit.podspec` |
| `TCGiftPlayerKit` | `app/tuikit/download/latest/TCGiftPlayerKit.podspec` |
| `TUICallKit_Swift`（见 `call/Release`） | `app/tuikit/download/latest/TUICallKit_Swift.podspec` |

别名与按版本归档的 podspec 内容完全相同，只是路径固定，客户 Podfile 不必随版本更新。
2026-11-19 核对：`TUILiveKit` 与 `TUICallKit_Swift` 的别名为 404；
`TCGiftPlayerKit` 的别名已存在（对应已发布的 1.0.1），后续只有版本号递增才覆盖。

- 只由 `pod` 通道在**验收通过后**收尾上传；`spm` 通道不碰它。
- 默认只在版本号递增时覆盖（按三段数字逐段比较）；别名 404 视为首次发布直接写入。
  补发历史版本要显式加 `--force-latest`。
- 不参与发布前的「同名对象必须是 404」检查；`coscli cp` 默认覆盖同名对象。
- 上传失败会写 `status: "partial"` 并提示人工补传，**不要重跑同版本号**。
- `result.json` 的 `latest_podspec_action` 记录 `updated` / `forced` / `skipped` / `dry-run`。

## 6. 与既有产物的差异

**TUILiveKit 模板以当前仓库源码为准**，与 COS 上已发布的 `1.0.4` 不是同一套形态：

| | 线上 `TUILiveKit_1.0.4.podspec` | 本仓库模板 |
|---|---|---|
| `source_files` | `Sources/**/*.swift` | `Sources/TUILiveKit/**/*.swift` |
| 依赖 | 含 `TCEffectPlayer`，无 `TUICore` / `TCGiftPlayerKit` | 含 `TUICore`、`TCGiftPlayerKit`，无 `TCEffectPlayer` |
| 资源 | 4 项，无 `VoiceBackgroundGif` | 5 项，含 `VoiceBackgroundGif` |

**TCGiftPlayerKit 发布产物只有一个 spec，MP4 / 美颜能力由宿主 App 按需引入**：

- CocoaPods：`podspec.tpl` 没有 subspec，根 spec 直接声明 `vendored_frameworks`、
  `UIKit` / `Metal` / `MetalKit`、`z` 和 `TUICore`，不声明 `TCEffectPlayerKit` 或任何
  MediaX 依赖。`TUILiveKit/podspec.tpl` 相应写 `s.dependency 'TCGiftPlayerKit'`
  （不带 `/Core`），否则去掉子规范后依赖会解析失败。公共 trunk 上**没有**
  `TCGiftPlayerKit`，客户 Podfile 必须平铺本次发布的 external podspec。
  源组件 `TUILiveKit/TUILiveKit.podspec` 仍写 `TCGiftPlayerKit/Core`，它是本地
  Development Pod，面向有 `Core` / `Default` / `Beauty` 子规范的源组件
  `TCGiftPlayerKit.podspec`，不参与对外发布。
- SwiftPM：`Package.swift.tpl` 只有 `TCGiftPlayerKit` 一个 library product，依赖仅
  `TUICore_SwiftPM from 9.0.7656`，由 `TCGiftPlayerKitDeps` 承载（二进制的
  `.swiftinterface` 里有 `import TUICore`，缺了会报 `no such module 'TUICore'`），
  并补回 1.0.0 已有的 `linkerSettings`。不声明任何 MP4 依赖。

**可拔插**：MP4 播放与美颜通过 TUICore 的服务发现接入。宿主 App 需要这两项能力时，
自己在主工程引入 `TCEffectPlayerKit` / `TEBeautyKit`（及对应的 MediaX、
`YTCommonXMagic`）。按源组件 README，不引入也能运行，SVGA 礼物照常可用，MP4 请求
通过事件 API 返回失败；本仓库未做去掉这些依赖后的编译实测。

`TUILiveKit` 源码包、发布壳仓库与 `ios/application` 都通过 `from: "1.0.0"` /
`upToNextMajorVersion` 解析到主壳仓库。主壳仓库只提供单一 product、不声明 MP4 依赖，才不会把
`GfitAR_SwiftPM` 的 `TCEffectPlayer` / `libtcpag` / `TCMediaX` / `YTCommonXMagic`
带进它们的依赖图、与 `ios/application` 本地同名包冲突（模块名重复的推断，未做解析实测）。

`TUILiveKit` 的 podspec 写 iOS 14.0、`Package.swift` 写 iOS 15（源仓库本来就不一致）。
`TCGiftPlayerKit` 的 podspec 与壳仓库清单都写 iOS 13，对齐已发布的 1.0.0 基线；
源组件 `TCGiftPlayerKit/Package.swift` 写的是 iOS 15，只用于本地工程，不参与发布。

### 版本号体系

GiftPlayer 的 `--version` 同时写进 podspec 的 `s.version` 和 SwiftPM 主壳仓库的 tag，两者同号。
**当前只修模板、不发布，版本号待定。**

`GIFT_VERSION` 的默认值暂保持 `1.0.1`，但 2026-11-19 核对时远端
`Tencent-RTC/TCGiftPlayerKit_SwiftPM` 已有 `1.0.0` 和 `1.0.1` 两个 tag，COS 上
`TCGiftPlayerKit_1.0.1.xcframework.zip`、`TCGiftPlayerKit_1.0.1.podspec`、
`latest/TCGiftPlayerKit.podspec` 也都已存在。发布前**必须换成未占用的三段版本号**：
脚本的 `require_absent` 与 tag 守卫会拦住重复版本，不要移动已发布 tag。

仓库里另外两套数字与对外版本不同，先保持原样：

- `TCGiftPlayerKit.podspec` 与 `Packaging/build_xcframework.sh` 的 `VERSION` 是 `3.0.0`，
  属于组件源码和构建产物的内部版本，会写进 xcframework 的 Info.plist。
- 线上 `1.0.0` 的壳仓库清单带 `TUICore_SwiftPM from 9.0.7656` 与完整 linkerSettings；
  `1.0.1` 是简化版（无依赖、无 Deps target）。本次主壳仓库模板按 1.0.0 对齐，
  避免继续回退。

## 7. 改什么、动哪里

| 要改的东西 | 改哪个文件 |
|---|---|
| pod 依赖、平台、`static_framework`、资源声明 | 对应 `podspec.tpl` |
| SwiftPM 依赖 / 版本下限 / product / target / resources | 对应 `Package.swift.tpl` |
| 产物命名、COS 桶与前缀、分支、latest 别名 | 对应 `release.json` |
| 源码/资源目录、壳仓库源码子目录 | `TUILiveKit/release.json` 的 `source_dir` / `source_files_dir` / `resource_dir` / `spm_source_subdir` |
| GiftPlayer 构建产物路径 | `TCGiftPlayerKit/release.json` 的 `artifact_zip`，或用 `--artifact` |
| 壳仓库 Deps target 目录 | `TCGiftPlayerKit/release.json` 的 `spm_dep_targets`，与主壳仓库 `Package.swift.tpl` 的 `path` 对应 |
| 模板里的可变值 | `release.json` 的 `template_vars` 或 `--var` |
| 打包 / 上传 / 打 tag / 验收流程 | 才需要改 `.py` |

模板出现未提供的占位符、或渲染后仍有 `{{` 残留，脚本直接报错。
`{{VERSION}}` / `{{SHA256}}` / `{{ZIP_URL}}` 由脚本注入，不要手填。

## 8. 发布前检查清单

- [ ] 版本号三段且**未发布过**：脚本会核对 COS 同名对象为 404、壳仓库无同名 tag。
  不要复用已发布版本，也不要移动已发布 tag；换壳仓库后要重新确认 tag 列表。
- [ ] 发布前把 `GIFT_VERSION` 换成未占用的三段版本号；`1.0.1` 的 tag 与 COS 产物
  已存在，直接发会被脚本拦下。新版本需落在 `>=1.0.0 <2.0.0` 内，现有 TUILiveKit
  依赖才能解析到；发布后不要重打 tag。
- [ ] 壳仓库已创建、`GITHUB_TOKEN` 有 push 权限；`coscli` 在构建机 PATH 里。
- [ ] 所有凭据都从加密环境变量读取，不写进 Podfile、脚本或日志。
- [ ] TUILiveKit 源码里没有硬编码 SDKAPPID / SECRETKEY（脚本会扫，源头仓库也要修）。
- [ ] GiftPlayer 的 zip 由 `build_xcframework.sh` 当次构建产出，`.checksum.txt` 与 zip 配套。
- [ ] 改动模板或配置后先跑一次 `--dry-run`，检查渲染出的 podspec 与 `Package.swift`。
- [ ] 接入文档已写明：客户需平铺 `TCGiftPlayerKit` 与 `AtomicXCore` external
      podspec（CocoaPods 不沿 external podspec 找传递依赖）；MP4 / 美颜能力由宿主
      App 按需引入，不引时的行为以源组件说明为准（未做集成实测）。
- [ ] 模板依赖基线：TUILiveKit 用 `AtomicXCore_SwiftPM from 5.3.0`、
  `TUICore_SwiftPM from 9.0.7652`、`TCGiftPlayerKit_SwiftPM from 1.0.0`、
  `Kingfisher 7.12.0..<9.0.0`；改资源名时 `Package.swift.tpl`、`podspec.tpl`、
  `release.json` 的 `required_resources` 三处要一起改。
- [ ] 发布后确认 `result.json` 的 `latest_podspec_action`；补发历史版本需加 `--force-latest`。

## 9. 验收

脚本在非 dry-run 下会自己确认 COS 对象可匿名读取、壳仓库 tag 远端可见，另外建议人工核一遍：

```bash
ruby -c /tmp/live-dryrun/TUILiveKit_1.0.5.podspec
(cd /tmp/live-dryrun/spm-repo && swift package dump-package)

curl -sI https://sdk-liteav-1252463788.cos.ap-hongkong.myqcloud.com/app/tuikit/download/latest/TUILiveKit.podspec
git ls-remote --tags "${LIVE_SPM_REPO_URL}"

# 集成验证：空白工程分别用 pod install 与 SwiftPM 引入并编译，不要混装同名 Pod
```

`result.json` 里有 `status`、`channel`、`branch`、`source_commit`、`checksum`、
桶/区域、产物文件名，以及本次实际发布的内容；GiftPlayer 另有 `zip_action`
（`upload` / `reuse` / `dry-run`）和 `zip_checksum_source`（`local` / `remote`）。
`status` 为 `ok` / `dry-run` / `partial`；
出现 `partial` 时按 `pending` 字段人工处理，不要直接重跑同版本号。

## 10. 常见报错

| 报错 | 原因 / 处理 |
|---|---|
| `版本号必须是三段 ASCII 数字` | `--version` 给了四段构建号或全角数字 |
| `资源缺失：...` / `资源目录为空：...` | `required_resources` 与 `Resources/` 不一致；按源清单同步三处配置 |
| `SwiftPM 通道需要配置 spm_repo ...` | 未设置环境变量 `LIVE_SPM_REPO_URL` / `GIFT_SPM_REPO_URL`，也没传 `--spm-repo` |
| `找不到构建产物 zip：...` | 先跑 `Packaging/build_xcframework.sh`，或用 `--artifact` 指向实际产物 |
| `zip 顶层没有 .xcframework 目录` | 拿错 zip；`binaryTarget(url:)` 要求顶层是 xcframework |
| `构建脚本记录的 checksum 与 zip 实际内容不一致` | zip 与 `.checksum.txt` 不是同一次构建产出，重新构建 |
| `COS_BUCKET=... 与配置里的 ... 不一致` | 环境变量残留旧桶配置，删掉即可；dry-run 不检查 |
| `壳仓库已有 tag X` | 升版本号重发，不要覆盖已发布 tag |
| `COS 上已有 xxx（...）` | 该版本已发布，升版本号重发，不要覆盖 |
| `检查 zip 状态异常（HTTP ...）` | 网络 / CDN / 桶权限问题，先排查再发；此时尚未写入 |
| `命令失败: git ls-remote ...` | 壳仓库地址或 `GITHUB_TOKEN` 权限不对；此时 COS 还没动 |
| `latest 别名上传失败：...` | 版本化产物已发布，仅别名未更新；按 `pending` 提示人工补传 |
| `PATH 里没有 coscli` | 构建机是干净 VM，需先下载 coscli |
| `源码目录缺少 Sources/` | `source_dir` 指错，或组件源码没拉到构建机 |

