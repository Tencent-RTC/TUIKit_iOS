# iOS Live Code Map

本文只回答四个问题：代码在哪、谁持有、怎么调用、何时释放。其他内容按下表查阅：

| 想了解 | 去哪里 |
|---|---|
| 跨端范围、职责映射、已确认的跨端规则 | [跨端总览](../../docs/live/README.md)、[跨端职责映射](../../docs/live/CROSS_PLATFORM_MAP.md) |
| 开发约束、目录准入规则 | [AGENTS.md](../../AGENTS.md) |
| 构建、SwiftPM / CocoaPods、SDK 调试 | [iOS README](README.md)、[TCGiftPlayerKit](TCGiftPlayerKit/README.md)、[TEBeautyKit](../TEBeautyKit/README.md) |
| 公开接口用法、本地化覆盖、统一 Toast、后台音频 | [TUILiveKit README](TUILiveKit/README.md) |
| 视觉尺寸、颜色、Ardot 节点 | 源码中各文件的 `*Style` 与 Ardot，本文不记录 |
| 代码变更历史 | `git log` |

`VoiceLounge/` 主要记录 App-UIKit 共享开播准备所用的主播接入边界、部分语聊房功能和 AI 变声交互；接入工程的 `VoiceLoungeViewController` 不在本文范围。

## 工程与模块

| 模块 | 路径 | 职责 |
|---|---|---|
| TUILiveKit | `ios/live/TUILiveKit` | 产品源码（`Sources/TUILiveKit`）、资源、podspec 与 `Package.swift` |
| TCGiftPlayerKit | `ios/live/TCGiftPlayerKit` | 礼物播放器：统一 `prepare / play / stop`，SVGA（Swift + Metal）与 MP4 后端选择、下载缓存 |
| TCEffectPlayerKit | `ios/TCEffectPlayerKit` | 可选 MP4 插件，`Classes/TUIExtension/` 适配 TCEffectPlayer 并注册 TUICore 服务 |
| TEBeautyKitWrapper | `ios/TEBeautyKit` | 可选高级美颜面板与帧处理服务 |
| App-UIKit | `ios/application` | 综合 App 壳，登录、导航与直播测试接入统一在此，见 [application Code Map](../application/CODE_MAP.md) |

```text
App-UIKit
└── TUILiveKit ──→ AtomicXCore（业务事实来源）
    ├──→ TCGiftPlayerKit ┄┄ TUICore 服务 ┄┄> TCEffectPlayerKit（可选，MP4）
    └┄┄ TUICore 服务 ┄┄> TEBeautyKitWrapper（可选，高级美颜）
```

TUILiveKit 不直接依赖两个可选插件，只按 TUICore 服务是否存在启用对应能力。

## 公开入口

| 入口 | 根文件 | 公开 API | 根持有 |
|---|---|---|---|
| `LiveListView` | `LiveList/LiveListView.swift` | `init(liveID:)`、`setData(_:)`、`appendData(_:)`、`onLoadMore` | `PagerView` |
| `PlayerView` | `Player/PlayerView.swift` | `setLiveInfo`、`startPlay` / `stopPlay`、`joinChannel` / `leaveChannel`、`setVolume`、`status`、`liveID`、`contentSafeAreaInsets`、`joinLiveEntranceEnabled`、`onJoinLiveClicked`、`onCloseClicked`、入房结果通知键 `eventKey*` | `PlayerViewImpl` |
| `PusherView` | `Pusher/PusherView.swift` | `init(liveID:)`、`onExit`、`prepareAccessoryView`、`prepareTitle` | 见 [Pusher](#pusher) |

其他公开类型：`PlayerStatus`（`idle / playing / inRoom / coGuest / end`）、`LiveToast`（`Common/Theme/LiveToastView.swift`）、`KeyMetrics`（`Common/KeyMetrics.swift`）。

`LiveListView` 当前没有公开关闭回调：`PagerView.onClose` 存在，但未经 `LiveListView` 转发。

## 目录总览

```text
Sources/TUILiveKit/
├── Common/                     # 两个以上入口复用
│   ├── Barrage/                # 评论 Store、列表、输入、入场横幅、即时礼物动画及排布
│   ├── Beauty/                 # 美颜面板、用户偏好、高级美颜会话
│   ├── Gift/                   # Send/ 送礼；Display/ 高级礼物特效
│   ├── Like/                   # 点赞动画（bind/unbind 闭环）
│   ├── Log/                    # LiveKitLog
│   ├── Theme/                  # Token、文本、Slider、Toast、BottomSheet、LiveSeat、徽章、多行输入
│   ├── DebouncedClick.swift
│   ├── KeyMetrics.swift
│   ├── LandscapeManager.swift
│   ├── LiveKitErrorText.swift
│   └── LiveKitResources.swift
├── LiveList/                   # 纵向 Feed
│   ├── LiveListView.swift
│   └── viewpager/              # PagerView、PageCell
├── Player/                     # 单房间观众端
│   ├── PlayerView.swift
│   ├── PlayerViewImpl.swift
│   ├── Video/                  # 播放画布与席位挂件
│   ├── Preview/                # 房外进房入口卡
│   ├── Living/                 # 房内浮层：PortraitLivingView、LandscapeLivingView；audience/、coguest/、hostinfo/
│   └── Summary/                # 结束提示（不含主播统计）
└── Pusher/                     # 主播端
    ├── PusherView.swift
    ├── Video/                  # 跨阶段推流画布
    ├── Prepare/                # 准备页，含 Countdown 子流程
    ├── Settings/               # Prepare 与 Living「更多」共用
    ├── Living/                 # 直播中；Audience/、CoGuest/、CoHost/、EndConfirm/、Music/、Pause/、Status/
    └── Summary/                # 主播总结
```

目录准入规则见 [AGENTS.md 目录与职责](../../AGENTS.md#目录与职责)。当前例外：`Common/Gift/Send` 只有 Player 使用，按项目决定暂留 Common。

## LiveList

### 文件职责

| 文件 | 职责 |
|---|---|
| `LiveList/LiveListView.swift` | 公开薄壳，创建 `PagerView` 并转发数据、`onLoadMore` 与 `onClose`；首屏激活由内部自行闭环，不再对外提供激活入口 |
| `LiveList/viewpager/PagerView.swift` | 去重与首屏合并、分页状态机、`SwipeBehavior`、当前页 Player 状态订阅、首屏激活就绪判定与调度；文件私有 `InnerAdapter`（按 liveID 缓存 `PageCell`）与 `PageContainerCell`（UICollectionView 复用容器） |
| `LiveList/viewpager/PageCell.swift` | 持有单页 `PlayerView`，执行 Preview、进退房与资料更新 |

三个文件逐职责对齐 Android `LiveListView.kt`、`viewpager/PagerView.kt`、`viewpager/PageCell.kt`。

### 调用链

```text
接入层 LiveSelectListStore.refresh / loadMore → LiveListStore.fetchLiveList
→ LiveListView.setData / appendData → PagerView → InnerAdapter → PageCell
→ 页面就绪：PageCell.startPreview（setVolume(0) + startPlay）
→ 滑入：PageCell.joinChannel（setVolume(100)；autoEnterRoom 时 PlayerView.joinChannel）
→ 滑出：PageCell.leaveChannel（stopPlay；autoEnterRoom 时 leaveChannel）
→ 剩余 ≤ 2 项：PagerView.onLoadMore → LiveListView.onLoadMore → 接入层加载下一页
```

### 状态与生命周期

- 首屏：`init(liveID:autoEnterRoom:)` 非空 liveID 先放入占位 `LiveInfo`；`setData` 经 `mergeWithInitialLiveID` 保证该 liveID 排第一。`PagerView` 自行完成首屏激活闭环：以已挂窗、可见、自身与 `collectionView` 布局有效为就绪条件，由 `didMoveToWindow`、`layoutSubviews`、`performReloadData` 触发一次性调度；调度先延后一拍读取宿主 `transitionCoordinator`，有转场则挂其完成回调，无转场则立即延后触发，激活时二次复核就绪条件。激活恢复构造时的自动进房策略、下发进房入口并强制激活当前页；此前 `willDisplay` 与布局只完成装载，不提前拉流或进房，避免 push 转场与来源预览页释放互相抢时序。激活后 `performReloadData`、挂窗布局仍按当前可见容器、liveID 与 PageCell 身份补齐，不依赖 `willDisplay` 再次触发。`onDetached` 重置调度标记，重新挂窗仍可激活。
- `SwipeBehavior` 初值由 `autoEnterRoom` 决定，默认 `previewOnly`；`PlayerView.onJoinLiveClicked` 切到 `autoEnterRoom`，`onCloseClicked` 复位。变化时向所有缓存页下发 `joinLiveEntranceEnabled`；内部首屏激活重新下发一次，确保首屏页的进房入口与自动入房策略一致。
- 当前页 `PlayerView.status` 为 `coGuest`、进房请求进行中，或 `PlayerView.isLandscape` 为 `true` 时，锁定分页手势。方向状态由 `PlayerViewImpl.isLandscapePublisher` 在 `applyOrientation` 发布，`observeCurrentPlayerStatus` 与 status 一并订阅为 `swipeDisabledByLandscape`，离屏与换页时复位。重载旧容器的迟到退屏回调不停止仍在可见新容器显示的同房间。
- `didMoveToWindow` 仅在已挂窗后真正离开 Window 时对全部缓存页 `stopAndLeaveChannel`，清空当前页、在途滑入和手势锁并复位策略；初始化时的 nil Window 不复位自动进房。`safeAreaInsetsDidChange` 向各页下发 `contentSafeAreaInsets`。

## Player

### 文件职责

| 文件 | 职责 |
|---|---|
| `Player/PlayerView.swift` | 公开壳，转发到 `PlayerViewImpl`；定义 `PlayerStatus` |
| `Player/PlayerViewImpl.swift` | 持有 `AtomicPlayer`；播放、进退房、状态显示收口、前后台设备、屏幕常亮、结束与被踢 |
| `Player/Video/PlayerVideoView.swift` | `AtomicLiveView(.playView)`、模糊背景图与连线舞台背景；私有 `LiveVideoViewAdapter` 弱引用席位、广播状态、汇总几何与音量 |
| `Player/Video/PlayerUnitView.swift` | `PlayerUnitView` 为 `LiveSeat` 子类；`inRoom` / `coGuest` 时显示非主播席位挂件，跨房连线期间同时显示本房主播挂件 |
| `Player/Preview/PreviewView.swift` | 房外进房入口卡（含 `EntranceAnimationView`），点击经 `onTapEnter` 上报 |
| `Player/Living/PortraitLivingView.swift` | 房内装配：底栏评论胶囊含独立文字/表情入口，表情入口直接打开面板；底栏「更多」入口（礼物与点赞之间）；清屏手势、评论、礼物、点赞、入场横幅；持有房内功能 Store 与 `MorePanel`（清晰度可见，小窗入口隐藏） |
| `Player/Living/LandscapeLivingView.swift` | 横屏画布：导航条、弹幕流、评论/礼物/点赞三条交互链路与自持 Store，见[观众横屏适配](#观众横屏适配物理横屏) |
| `Player/Living/more/` | 观众端「更多」（清晰度可见，小窗入口隐藏），见[更多与清晰度](#更多与清晰度) |
| `Player/Living/hostinfo/HostInfoView.swift` | 主播信息、点赞数展示、关注 |
| `Player/Living/audience/` | `AudienceView`（顶部观众、入场与禁言事件）、`AudienceListPanel`、`AudienceProfilePanel` |
| `Player/Living/coguest/` | 观众连麦，见[观众连麦](#观众连麦) |
| `Player/Summary/SummaryView.swift` | 结束 / 被踢覆盖层；不含主播统计 |
| `Player/Floating/PlayerViewController.swift` | 完整页控制器；负责列表数据注入、关闭、登录态、屏幕常亮与未认领会话清理，不再决定首屏拉流时机 |

`Common/SwipeCleanScreenView.swift` 是 `UIView` 基类，闭环横滑 UI 手势、`isCleanMode`、`consumesDownEvent` 默认门禁、无参 `onSwipeRight()` / `onSwipeLeft()` 业务钩子与 0.3s 一次性动画：`UIPanGestureRecognizer`、1.15 倍速度门禁、阈值 `min(54pt, 14% 宽)` 与消费标记，手势默认实现为私有 `handleSwipeRight()` / `handleSwipeLeft()`；`setCleanAnimationViews` 注入 `movableContentView`、`audienceView` 进度闭包与 `cleanScreenButton`，`applyCleanScreenProgress` 在基类内统一投影，动画完成回调交回 Living，`setCleanMode` 在动画前按方向调用钩子。`PortraitLivingView` 只覆写 `swipeEnabled` 与两个方向钩子（共用 `applyCleanModePresentation`：浮层收起、连点计时重置、交互禁用、礼物展示状态），`refresh` 承担平台可见性策略，舞台点赞 tap 与 delegate 过滤保留在 Living；基类不引用 Store 或房间状态。

`QualityPanel` 的 `landscape` 模式横屏时靠屏幕右侧、宽 250pt、高撑满屏幕（`sheetWillPresent` 重排 `contentView` 与档位列表约束并加标题，top/bottom 撑满，`dimsBackground = false`，无关闭按钮），竖屏保持底部抽屉；两形态共用 `fetchQualities` / `QualityFormatter.displayName` / `switchStream`。横屏清晰度按钮改为 `openQualityPanel()`，`LandscapeLivingView.player` 由 `PlayerViewImpl` 注入，`closePanel` 收起。`MorePanel` 的 qualityItem 文案固定为 `tuilivekit.player.more.resolution`，删除 `onSwitched` 与 `show()` 里的档名刷新。`QualityPanel.swift` 同文件 `@MainActor QualitySelection` 单槽位（key 为 player 身份 + liveID）闭环选中档位，`refresh()` / `handleSelect()` 读写同一值；`hasMultipleQualities` 已删除，MorePanel 的清晰度入口常显且不再按档位数门禁。

### 房间调用链

```text
PageCell → PlayerView.setLiveInfo → PlayerViewImpl.setLiveInfo
  liveID 变化时：stopPlay、静默离房、PortraitLivingView.prepareForReuse、状态回 idle
→ startPlay → AtomicPlayer.setView(coreView) → startPlay(url: "livekit://liveid=<id>") → playing
→ joinChannel → AtomicPlayer.joinChannel(liveID:)
→ handleJoinSuccess → CoGuestStore.disConnect → PortraitLivingView.activateRoomFeatures → inRoom
→ leaveChannel → performLeave → 停用连麦与房内功能 → AtomicPlayer.leaveChannel → playing / idle
AtomicPlayer.playerEvent：liveEnded / kickedOut → finishRoom → SummaryView（带结束原因）→ end
小窗态：PlayerViewImpl 移交后 isPlayerHandedOver 忽略事件；FloatingPlayerManager.setupSessionObservers 订阅 .liveEnded / .kickedOut → release() 关闭浮窗
```

`handleJoinFailure` 当前对所有入房失败先显示结束提示、发布 `.end`，再回调失败；`liveEnded` 事件则先由 `finishRoom` 失效并完成在途入房请求，再显示结束提示。接入层 Pager 只解除进房手势锁，不额外弹失败 Toast。宿主若自定义入房回调，需在该回调链完成后读取最终 Player 展示状态，避免遮住组件的结束页；`.end` 是组件当前展示语义，不代表宿主已完成具体错误码分类。

`applyStatusPresentation()` 按 `PlayerStatus` 唯一收口显示：

| 状态 | 显示 |
|---|---|
| `idle` / `playing` | 视频层；`joinLiveEntranceEnabled` 为真时显示 `PreviewView` |
| `inRoom` / `coGuest` | 视频层、`PortraitLivingView`、关闭按钮 |
| `end` | 仅 `SummaryView`；只能由 `startPlay` 解除 |

同时调用 `PlayerVideoView.setPlayerStatus` 把状态广播给所有 `PlayerUnitView`。

视频 Adapter 从当前已挂载的跨房 `UnitInfo.liveID` 投影连线展示状态，经 `PlayerViewImpl` 驱动 Living 的「连线中」状态行，位置取实际席位上缘。当前 SDK 不提供真实连线起始时间，因此不展示时长，不建立本地计时器；断线、离房和离屏清除状态展示。连线舞台背景与主播端使用同一资源，SDK 视频容器透明，无视频席位继续使用共享 `LiveSeat` 渐变和头像。

### 房内功能持有方

| 功能 | 持有方 | AtomicXCore |
|---|---|---|
| 评论 | `PortraitLivingView` 驱动 `BarrageStreamView`，Store 由组件私有持有 | `BarrageStore` |
| 礼物评论结算 | `BarrageStreamView` 私有 `BarrageUIStore` 直接订阅并结算 | `GiftStore` |
| 送礼 | 横竖屏各持有一个 `GiftSendPanelView`，调用 `show(from:liveID:landscape:onDismiss:)` 和 `dismiss()` | `GiftStore` |
| 收礼展示 | `BarrageStreamView` 激活私有 `BarrageGiftNoticeView`；进房后创建 `GiftDisplayView(liveID:)` 播放高级特效。横屏配置仍同时控制即时横幅与高级特效 | `GiftStore` |
| 点赞 | `Common/Like/LikeAnimationView` 内 `bind(liveID)` 闭环；`HostInfoView.activateLikeCount(liveID)` 消费总数 | `LikeStore` |
| 观众数与列表 | `AudienceView` / `AudienceListPanel` 只保存 liveID，每次用 `LiveAudienceStore.create(liveID:)` 现取 | `LiveAudienceStore` |
| 连麦 | `CoGuestIcon` | `CoGuestStore`、`LiveSeatStore`、`DeviceStore` |

`activateRoomFeatures` / `deactivateRoomFeatures` 统一启停上述能力，同一 liveID 重复激活会被拦截。房间级 Store 由 AtomicXCore 按 roomID 缓存，离房后整组移除，因此不得把房间级 Store 或其 State 长期存为成员。

### 更多与清晰度

`Player/Living/more/` 两个文件，均为 `BottomSheetView` 子类，挂到 window：`MorePanel`（观众端「更多」，仅清晰度入口可见，小窗播放入口隐藏）与 `QualityPanel`（清晰度二级面板）。

- 清晰度逻辑闭环：`PlayerViewImpl` 把 `AtomicPlayer` 注入 `PortraitLivingView.player`；`PortraitLivingView.presentMorePanel` 在 `show()` 前经 `morePanel.configure(player:liveID:)`（`liveID` 取 `activatedRoomLiveID`）注入，`MorePanel` 的清晰度入口再把 `player`+`liveID` 透传给 `QualityPanel`。取档/解析/切流全部收敛在 `QualityPanel` 的静态与实例方法。
- `MorePanel.swift`：观众端「更多」面板（含私有 `MoreItemView` 项视图），两个入口——清晰度 `qualityItem` + 小窗播放 `floatingItem`（`livekit_float_window` 图标，点击经 `requestFloatingWindow` 防重后回调 `onFloatingWindowRequested` → `PlayerViewImpl.requestFloatingView`）。`floatingItem` 当前隐藏且禁用交互与读屏，仍占五列网格第二列；小窗能力、`MorePanel` 回调与 `PlayerViewImpl` 请求链保留，仅用户不可达。`show()` 前 `refreshQualities` 调 `QualityPanel.fetchQualities(player:)`；清晰度入口常显、文案固定为「分辨率」；点击 `qualityItem` 关闭自身后打开 `QualityPanel`，选中档位由同文件 `QualitySelection` 闭环。`MoreItemView` 为 44pt 圆底 8% 白 + 22pt 图标 + 11pt 75% 白文案、按压 0.65 透明度，与 Android 对齐。
- `QualityPanel.swift`：清晰度二级面板，透传持有 `player`+`liveID`，取档/切流闭环在本面板：静态 `fetchQualities(player:)`（`AtomicPlayer.getStreamList()` 返回 `[VideoStream]`，取 `quality`、去重、按分辨率降序）、`parseStreamQualities`（入参 `[VideoStream]`）、`switchStream` 均为本类方法。标题「清晰度」，每档为 `QualityRow`（`UIControl`），12pt 圆角、文字左对齐；选中态复用音效面板样式——`CAGradientLayer` 竖直蓝色渐变填充（`PusherSettingsSelectionStyle.selectedTop`→`selectedBottom`）、1.5pt `LiveTheme.Color.brandBlue` 描边、白色加粗文字，未选中为音效 idle 背景/描边 + 75% 白常规文字；不显示勾选标记，与音效面板一致。点选后 `dismissWithCompletion` 内闭环调 `switchStream` 切流并回调同步入口文案。`QualityFormatter.displayName` 按分辨率数值映射为清晰度名称（≥1080 `超清`/Full HD、≥720 `高清`/HD、其余 `标清`/SD，兜底按数值就近归档），文案走 `tuilivekit.player.more.quality_fhd`/`_hd`/`_sd` 词条，两面板共用。`switchStream` 调 `AtomicPlayer.switchStream(url: "livekit://liveid=<id>?quality=<q>")`。退房、换房、清屏、关闭经 `dismissInteractionOverlays` 与 `BottomSheetView.dismissAll()` 收起面板。

### 观众连麦

```text
CoGuestIcon（入口）→ RequestingPanel.applyForSeat → CoGuestStore.applyForSeat
等待中 → RequestingPanel.cancelApplication → CoGuestStore.cancelApplication
CoGuestIcon 订阅 guestEventPublisher.onGuestApplicationResponded(accept)
→ DeviceStore.openLocalMicrophone，按用户选择 openLocalCamera
连麦中 → CoGuestingPanel.toggleMic → LiveSeatStore.muteMicrophone / unmuteMicrophone
       → CoGuestingPanel.toggleCamera → DeviceStore.openLocalCamera / closeLocalCamera
       → 下麦 → CoGuestStore.disConnect
onKickedOffSeat → 关闭本地麦克风与摄像头
```

- 生命周期：`PortraitLivingView.bind / updateLiveInfo` 调用 `CoGuestIcon.activate`；`PlayerViewImpl.performLeave / finishRoom` 调用 `deactivateCoGuest`。
- `CoGuestIcon` 把连麦 UI 状态上报 `PlayerViewImpl.handleCoGuestUiState`，驱动 `coGuest` / `inRoom` 切换。
- `SettingsPanel` 持有上麦前摄像头测试（`requestMediaAccess` 后 `DeviceStore.startCameraTest`）、镜像、翻转和独立 `BeautyPanel`；按钮经 `DebouncedClick` 防连点。翻转镜头切到后置前用面板私有 `frontMirrorBeforeFlip` 记下当前 `localMirrorType`（完整 `MirrorType`），仅非 `.disable` 时写 `.disable`；切回前置时写回记录值并清空。`startPreview` 的强制前置 + `.enable` 重置记录，`stopPreview` 不清空以便 `preview → connected` 复用后面板仍能复原。此处是观众侧策略，与 Pusher 的「切回前置强制 `enable`」不同。
- `CoGuestIcon.applyCoGuestState` 比较前后席位的 `allowOpenMicrophone` 并提示禁麦 / 解禁，不自动恢复设备。
- 当前未处理主播邀请：代码中没有 `acceptInvitation` / `rejectInvitation` 调用。

### 生命周期

- 前后台：`didEnterBackground` 时 `suspendCapture` 记录本人连麦中的摄像头和开麦意愿，关闭摄像头并 `LiveSeatStore.muteMicrophone`；`didBecomeActive` 时 `restoreCaptureIfNeeded` / `restoreMicrophoneIfNeeded` 经房间、麦位与许可校验后恢复。不停止播放、不离房。
- 移出 Window、换房、离房时清空恢复意图并 `invalidateCoGuestCameraRequests`。
- 屏幕常亮：`updateScreenAwake` 在挂载、`playing / inRoom / coGuest`、非后台时持有 `LiveScreenAwake` 租约。
- 被踢 / 结束：`finishRoom` 停播、停用连麦与房内功能、`BottomSheetView.dismissAll()`，并以 `roomEnded` 失效进行中的入房回调。

### iOS 平台偏离

Player 以 Android 为同步基准，以下为 iOS 专有处理，代码均在 `Player/Living/coguest/CoGuestIcon.swift`：

- 系统弹窗会让 App 短暂进入 `.inactive`。开摄像头完成回调只在 `shouldStopCaptureForHostUnavailable(window:)` 为真（真正进后台或宿主不在窗口）时放弃，前台按 `canContinueCoGuestCapture` 判定，不检查成员列表是否已包含自己。
- 主播同意但成员列表尚未补齐时置 `awaitingAcceptedSeat`，补齐前 `applyCoGuestState` 不回落 idle。
- 开摄期间进后台时，`PlayerViewImpl.suspendCapture` 通过 `PortraitLivingView.isCoGuestOpeningCamera` 记录待恢复摄像头，必须在 `invalidateCoGuestCameraRequests` 之前读取。

## Pusher

### 文件职责

| 文件 | 职责 |
|---|---|
| `Pusher/PusherView.swift` | 根入口：阶段、计时、`AtomicPusher.shared` 会话、预览与权限、设备 / 设置投影、CoGuest / CoHost 舞台、唯一 `BeautyPanel`、系统生命周期；同文件 extension 按 UI、Preview、Settings、Live Session、Device Presentation、Lifecycle 分区 |
| `Video/PusherVideoView.swift` | `AtomicLiveView(.pushView)`，Prepare 预览与 Living 推流共用，Summary 隐藏；转发连麦几何与命中查询 |
| `Prepare/PusherPrepareView.swift` | 准备页宿主；私有持有 Countdown 计时与取消，编辑层与 Countdown 互斥 |
| `Prepare/PusherLiveInfoEditorView.swift` | 标题编辑（`LiveTextInputView`，UTF-8 字节限长）与封面入口 |
| `Prepare/PusherCoverPickerView.swift` | 从 `LiveKitResources.presetCoverURLs` 选择封面 |
| `Prepare/PrepareMoreSettingsView.swift` | Prepare「更多」：镜像、音效 |
| `Prepare/CountdownView.swift`、`PusherPrepareGradientOverlayView.swift` | 倒计时展示、编辑态渐变压暗 |
| `Settings/PusherMoreSettingsView.swift` | `PusherMoreSettingsSheet`（两个「更多」抽屉基类，含音效子页切换）、`PusherSettingsItemView`（`.prepare` / `.panel` / `.soundOption`） |
| `Settings/AudioEffectView.swift` | 耳返、变声、混响；直接读写 `AudioEffectStore.shared`，只在显示期间订阅 |
| `Settings/PusherSettingsActionHandling.swift` | `PusherSettingsState`、`PusherSettingsActionHandling`（`toggleMirror`、`setCaptureVolume`） |
| `Living/PusherLivingView.swift` | Living 宿主；持有 Living 专属功能，见[Living 功能持有方](#living-功能持有方)；同文件 extension 按渲染、各功能生命周期、根协调、UI 装配、布局分区 |
| `Summary/PusherSummaryView.swift` | 主播总结；`show(context:)` 接收时间上下文，`updateSummary(_:)` 接收最终统计；接管导航返回手势 |

### 阶段与会话

```text
PusherView.didMoveToWindow → AtomicPusher.shared.setView(coreView) → startPreviewIfNeeded
startPreviewIfNeeded（每会话首次：AudioEffectView.resetForNewSession、setCaptureVolume(100)）
→ 相机权限 → 首次及摄像头关闭后重开且无前置镜像记录时设置自动镜像（前置镜像、后置不镜像） → BeautyPreferences.restore → DeviceStore.openLocalCamera
→ 麦克风权限 → DeviceStore.openLocalMicrophone

前置手动镜像记录仅当次摄像头开启期间有效。翻转镜头时切后置强制 `disable`，切回前置按记录恢复；未记录时默认 `enable`。后置镜像按钮保留但置灰禁用，前置恢复可操作，根 `toggleMirror` 同样禁止后置调用。`stopPreview` 清除记录，暂停、后台恢复及退房后重新开启均恢复默认；开播失败返回 Prepare 不关闭预览，记录保留。

Countdown 完成 → PusherPrepareView.onCountdownFinished(title) → PusherView.startLive
→ enterLivingPhase：依次调用 livingView.activateAudience / activateLikes / activateComments / activateMusic，再激活 PusherCoGuestStore，启动计时，phase = .living
→ requestStartLive：订阅 AtomicPusher.state / pusherEvent → AtomicPusher.startPush(PusherInfo)
→ 首次 CONNECTED：Barrage 组件按构造参数展示系统公告；根继续执行 LiveSeatStore.setSeatMode(.apply)、coGuestStore.didConnect、refreshAudience
→ 首次连接前 ERROR_START_PUSH_REQUEST_FAILED：returnToPrepareAfterStartFailure（保留资料、设置与预览）

结束确认 → PusherView.endLive（isEndingLive 防重，显示等待遮罩）→ AtomicPusher.stopPush
→ pusherEvent.liveEnded(reason, summary) → summaryView.updateSummary → settleLive
→ phase = .summary → render → PusherSummaryView.show(context:) → cleanupSession
服务端结束 / kickedOut → 记录结束原因 → settleLive（不再 stopPush）
LoginStore 账号被踢：Living 中设置原因后走 endLive；Prepare 中直接 exitPage
Summary 返回 → exitPage → cleanupSession → onExit
```

- `PusherInfo`：`liveName` 为 trim 后的标题（为空回退默认标题），`coverURL` 为所选封面，`backgroundURL` 固定为连麦背景图（与 `LiveKitResources.defaultBackgroundURL` 相同）。
- `pushSessionID` 过滤旧会话的状态与事件；`pusherError` 只提示，除上面的开播失败外不改变阶段。
- `cleanupSession` 由 `didReleaseSession` 保证只执行一次：停用 Living 功能与 `PusherCoGuestStore`，移除 Living 与视频子树，`stopPreview(closeMicrophone: true)`，`releasePusher`（仅会话进行中且非主动结束时补 `stopPush`，随后 `release`），失效计时器。页面不支持清理后重启会话。

### 根输入分发

准备页嵌入：`PusherView.prepareAccessoryView` 将宿主提供的普通 UIView 挂入 `PusherPrepareView.editingContentView`；关闭按钮使用两种准备页共用的 Ardot 资源与 `LivePrepareHeaderStyle`，Countdown 隐藏编辑层，封面 / 更多 / 美颜浮层沿用原遮挡关系。组件不定义视频、语音、游戏类型或切换路由。`prepareTitle` 读取当前输入；赋值仅在未释放、非倒计时的 Prepare 生效，复用原输入字节限制。宿主切换前结束输入法编辑，再读标题、移出旧组件、创建下一组件；不缓存设备和美颜设置。

| 入口 | 触发 | 更新 |
|---|---|---|
| `render()` | 初始化、阶段切换 | 三阶段显隐、常亮、CoGuest 舞台，并完整下发当前输入 |
| `updateSettings()` | 镜像、静音、采集音量变化 | 当前阶段的 `prepareView.bind(settings:)` 或 `livingView.updateSettings` |
| `updateDeviceStatus()` | `DeviceStore`、推流统计、`LiveSeatStore.avStatistics`、`ProcessInfo.thermalState` 变化 | 仅 Living：`livingView.updateDeviceStatus` |
| `updateHostProfile` | `LoginStore.loginUserInfo` 变化 | Living 时 `livingView.updateHost` |
| 计时器 | 每秒 | `livingView.updateElapsedSeconds` / `updatePause` |
| `coGuestStore.onStateChanged` | 连麦状态变化 | 布局或人数变化时 `updateCoGuestPresentation`（视频层、全屏底图、舞台态）；每次 `livingView.updateCoGuest` |

`presentationState` 只保存展示投影，不作为业务事实来源。

### Living 功能持有方

| 功能 | 文件 | 持有方 | AtomicXCore |
|---|---|---|---|
| 页头 | `Living/LiveHeaderView.swift` | Living 下发主播、观众、点赞、计时、网络输入 | — |
| 底栏 | `Living/LiveBottomToolbarView.swift` | 上报主播连线、连麦、翻转、音乐、更多 | — |
| 更多设置 | `Living/PusherLivingSettingsView.swift` | 镜像、采集音量经 `PusherSettingsActionHandling` 回根；静音、暂停、美颜、评论交 Living 协调 | — |
| 观众 | `Living/Audience/`：`PusherAudienceStore`、`LiveAudiencePresenceView`、`PusherAudienceListView`、`PusherAudienceManageView` | Living 持有 `PusherAudienceStore` | `LiveAudienceStore`；关注走 IM |
| 点赞 | `LikeAnimationView` 内 `bind(liveID)` + 发送器；Living 保留 `LikeStore` 总数订阅 | Living | `LikeStore` |
| 评论 | `Common/Barrage` | `BarrageStreamView` 私有持有 `BarrageUIStore`；评论身份为当前登录用户，Living 只驱动组件生命周期 | `BarrageStore`、`GiftStore` |
| 收礼展示 | `Common/Barrage/BarrageGiftNoticeView`、`Common/Gift/Display/GiftDisplayView` | 即时横幅由 Barrage 私有闭环；`activateComments` 创建并挂载高级特效层，`deactivateComments` 移除。首次收到高级礼物时创建全屏播放器 | `GiftStore` |
| 音乐 | `Living/Music/PusherMusicView.swift` | 自闭环；Living 驱动 `activate` / `deactivate` / `setSuspended` | `MusicStore` |
| 暂停遮罩 | `Living/Pause/PusherPauseOverlayView.swift` | Living 下发暂停输入 | — |
| 结束确认 | `Living/EndConfirm/PusherEndConfirmationView.swift` | 确认后 `onEnd` → 根 `endLive` | — |
| 直播状态 | `Living/Status/` | 见下 | `LiveSummaryStore` |
| 主播连麦 | `Living/CoGuest/`，席位渲染在 `Video/PusherUnitView.swift` 与 `Video/PusherVideoView.swift` | 根持有 `PusherCoGuestStore`，见[主播连麦](#主播连麦) | `CoGuestStore`、`LiveSeatStore` |

直播状态抽屉分三个文件：

- `PusherLiveStatusView.swift`：抽屉宿主；`show` 到 `sheetWillDismiss` 或移出 Window 之间只读订阅 `LiveSummaryStore`；在线数、点赞、计时由 Living 传入，设备状态由根投影后传入。
- `PusherLiveStatisticsView.swift`：实时数据页，只渲染宿主传入的统计。
- `PusherDeviceStatusView.swift`：设备状态页，含 `PusherDeviceStatusState`；采集音量经 `PusherLiveStatusView → PusherLivingView → PusherView.setCaptureVolume → DeviceStore.setCaptureVolume` 写回。

### 主播连线

- `Living/CoHost/PusherCoHostStore.swift` 由根 `PusherView` 持有，首次推流 CONNECTED 后激活，结束、失败回退、退出时停用。内部按 liveID 获取 `CoHostStore`，SDK 订阅与 IM 关注查询统一回主线程，使用会话和操作代次过滤迟到回调。
- `PusherCoHostCandidateListView.swift` 复用首次邀请与追加邀请列表，分别分为关注 / 推荐、互关 / 推荐；由 `getCoHostCandidates` 分页，合并 connected / invitees，按 liveID 去重，按 userID 批量查询关注关系。
- 首次邀请列表的 `tableHeaderView` 持有 `PusherCoHostRandomConnectionView.swift`，随候选和分组标题一起滚动；追加邀请不显示。随机入口展示卡片与雷达动画，按钮点击由该 View 调用 LiveToast 提示「随机连线正在开发中」，没有随机匹配写操作。本人头像由 Living 转发，周边头像消费真实候选，动画只保存展示状态。
- CandidateList 在头部加入 UITableView 前显式预留卡片高度与下方间距，并在 contentView 完成布局后同步头部宽度；卡片上下约束与该高度闭合，首次打开也不依赖外层额外布局才能为主播列表腾出空间。
- 雷达按卡片可见范围、抽屉显示、Window 与前后台状态启停；每次打开重新布置周边头像，同次展示不因候选更新重新随机。减少动态效果时显示静态头像。
- `PusherCoHostActionsView.swift` 显示已连线主播、寻找更多主播、结束连线。结束操作先取消未答复外邀，再调用 `exitHostConnection`。该调用语义是当前主播退出连线。
- `PusherLivingView` 装配抽屉并接收 Store 投影，候选返回和追加邀请在前一个抽屉关闭后显示。根已有计时 tick 更新连线时长与来邀倒计时，本地连接起点属于 UI 上下文。连线计时位于 SDK 席位上缘的全宽渐隐压暗行，位置随实际席位几何更新。
- SDK 的 `.hostDynamicGrid` 决定双人及多人席位几何。`PusherVideoView` 在 CoHost 期间启用席位挂件、宫格评论避让，远端主播不会进入 CoGuest 成员操作。
- `PlayerVideoView` 接收当前 `AtomicLiveView` 的跨房 UnitInfo，SDK 负责当前房间事件过滤，Adapter 用 representedLiveID 隔离旧播放会话。
- `PusherCoHostIncomingInviteView.swift` 展示邀请者头像、昵称、连麦徽标、拒绝倒计时与接受按钮。Living 先关闭当前浮层，再根据有效 applicant 显示来邀；进入前台时重新检查有效期。
- 定向请求超时为 10 秒。Store 持有本次申请截止时间与定时任务，SDK 取消 / 超时事件清理来邀；接受或拒绝开始后取消本地超时任务，回调按请求代次对齐。来邀关注标题依据真实 IM 关系。

### 主播连麦

| 层 | 文件 | 职责 |
|---|---|---|
| Store | `CoGuest/PusherCoGuestStore.swift` | 订阅 `CoGuestStore` 与 `LiveSeatStore`；实现 `PusherCoGuestActionHandling` 写动作；布局模板扩展、未读申请、布局错误文案 |
| Video | `Video/PusherVideoView.swift`（含私有 `LiveVideoViewAdapter`）、`Video/PusherUnitView.swift` | `AtomicLiveViewChangeAdapter`；`PusherUnitView: LiveSeat`；命中测试、小窗 / 宫格几何、音量 |
| ControlPanel | `PusherCoGuestSettingsView`、`PusherCoGuestUserSectionView`、`PusherCoGuestAudienceManageView` | 布局选择与成员列表、成员操作窗；只弱引用 `PusherCoGuestActionHandling` |

```text
enterLivingPhase → PusherCoGuestStore.activate → 订阅 CoGuestStore.state、LiveSeatStore.state
首次 CONNECTED → didConnect → 同步当前布局
布局选择 → CoGuestStore.setLayoutTemplate（成功后才更新选中态）
接受申请 / 邀请 / 取消邀请 → CoGuestStore.acceptApplication / inviteToSeat / cancelInvitation
断开 / 全部断开 → LiveSeatStore.kickUserOutOfSeat
远端麦克风 → LiveSeatStore.openRemoteMicrophone(.unlockOnly) / closeRemoteMicrophone
席位创建 / 更新 → AtomicLiveViewChangeAdapter.onCreateUnitView / onUpdateUnitView → LiveVideoViewAdapter
点击席位 → PusherView.onCoGuestStageTap → PusherVideoView.coGuestUserID → PusherLivingView.showCoGuestActions
```

- 布局模板直接使用 SDK `CoGuestLayoutTemplate`：`.floatLayout`（601）、`.dynamicLayout`（600，默认）、`.columnLayout`（801）、`.gridLayout`（800）；空麦位由 `pusherShowsEmptySeats` 决定。
- 主播席位摄像头状态取自 `DeviceStore`：`PusherView.subscribeDeviceStatus → PusherVideoView.updateLocalCameraStatus → Provider`，不读取主播 `UnitInfo`。
- 连麦入口未读：`seenApplicantIDs` 与 SDK `applicants` 求差得出 `hasUnreadApplicant`，打开抽屉时 `markApplicantsSeen`。
- 连麦与连线入口保持原样式且可点击，由 `PusherLivingView` 在点击时互斥：连线中点击连麦仅 Toast「请先结束主播连线」，有观众连麦且未连线时点击连线仅 Toast「请先结束观众连麦」，不打开另一功能面板；异常双连接时仍保留 CoHost 管理和结束入口。根 `PusherView` 只在 CoHost / CoGuest 连接跃迁时读取另一 Store 的 state 拒绝存量申请；新增申请分别通过 `PusherCoGuestStore.onApplicationReceived`、`PusherCoHostStore.onApplicantReceived` 事件触发，连线时拒绝连麦申请，有观众连麦时拒绝连线申请，不维护已拒绝 ID 集合。观众连麦中收到连线邀请时，`showPendingCoHostInvitation` 在确认 `applicant` 非空后直接返回，不关闭其他面板或展示被邀请面板，自动拒绝及 `applicant` 清空后的关闭逻辑保持不变。入口互斥同步 ID：`IOS-LIVE-20261208-01`；来邀面板互斥同步 ID：`IOS-LIVE-20261208-02`。
- 主播侧不提供远端摄像头控制；主播侧申请模型不含语音 / 视频类型。

### 生命周期

- 前后台：`didEnterBackground` 时 `suspendCapture` 记录设备意图后 `stopPreview`（关摄像头、`LiveSeatStore.muteMicrophone`）；`didBecomeActive` 时 `startPreviewIfNeeded`，受 `canCapture`（挂载、active、未释放、非结束中、非 Summary、未暂停）约束。不调用 `stopPush`。
- 手动暂停由 `pauseLive` 停止预览，`updatePause` 在暂停状态变化时分别挂起 Barrage 的时间线礼物结算、即时横幅和 `GiftDisplayView` 高级特效。音乐按暂停及前后台状态挂起，直播时长扣除暂停时间。
- 静音：`toggleMute` 先改展示再调用 `LiveSeatStore.mute/unmuteMicrophone`；`unmuteOperationID` 防重，失败回滚并提示。
- 屏幕常亮：`updateIdleTimer` 在挂载、Living、未释放、非后台时持有 `LiveScreenAwake` 租约。
- 美颜：根持有唯一 `BeautyPanel`，Prepare / Living 经 `onShowBeauty` 请求；Prepare 期间展示美颜时隐藏 `PusherPrepareView`，`onDidDismiss` 后恢复。
- 固定画质：每实例首次真正启动摄像头时（`startPreviewIfNeeded` 中 `openLocalCamera` 前），以 `didInitializeVideoQuality` 保证仅一次，先 `AtomicPusher.shared.enableAdvancedFeature(key: "enableMultiVideoQuality", value: true)` 开启多分辨率，再 `DeviceStore.shared.updateVideoQuality(.quality1080P)` 设为 1080P；不提供手动切换，与 Android 对齐。

## App 复用的语音主播入口

`VoiceLounge/VoiceLoungeView.swift` 是已有语音根，`.create(liveID:)` 模式持有 Prepare / Living / Summary、`AtomicPusher.shared` 与麦克风会话，`.join(liveID:)` 模式沿用观众流程。`Prepare/VoiceLoungePrepareView.swift` 持有房名、主题、背景、麦位等准备资料与设置面板；这些设置继续由组件维护。

`VoiceLounge/Living/VoiceLoungeLivingView.coreView` 按首次使用延迟创建：主播在 `startPush` 绑定画布时创建，观众在原 `startPlay` 入口设置 liveID 时创建。语音 Prepare 不创建或挂载隐藏的 SDK 推流画布，避免该画布销毁时解除其他组件的全局推流渲染绑定。原自定义席位、背景层级和 SDK 调用入口保持不变。

`VoiceLoungeView.prepareAccessoryView` 和 `prepareTitle` 仅在 `.create` 的准备阶段采用与视频入口相同的宿主接入方式，准备页关闭按钮也复用 `LivePrepareHeaderStyle` 与同一图标；附加视图位于准备内容中、设置面板下方，进入 Living 后随 Prepare 隐藏。App 只传递公共标题并决定创建哪种组件，不访问语音内部设置对象。主播组件移出 Window 后释放本组件持有的会话，清理和 deinit 防重复；迟到权限 / SDK 回调不得重启已移出的组件。首次连接前的开播失败返回原 Prepare，准备期账号失效关闭页面；组件原有语音开播和房内交互仍由根入口编排。

`VoiceLoungeView.handlePusherEvent` 的开播 / 配置请求错误按视频 Pusher 同一规则取样：只匹配 `pusherError` 的 SSO `message` 中 `error_code: 100026` 字段并选用 `tuilivekit.pusher.error.content_rejected`，其余仍用 `start_failed` / `update_failed` / `operation_failed`；不解析消息正文，不新增语聊专属词条。

`VoiceLoungeSummaryData` 只携带起止时间与 `endSummary`（`PusherEvent.PusherSummary?`）；`enterSummary` 直接传入 `liveEnded` 的最终统计，被踢或未返回统计时为 `nil`。`VoiceLoungeSummaryView` 六卡依次映射 `totalGiftsSent`、`totalGiftCoins`、`totalViewers`、`totalMessageCount`、`totalUniqueGiftSenders`、`totalLikesReceived`，时长按 `liveDuration` 秒格式化；统计缺失时时长与六卡显示 `--`，不回退本地观众数或点赞数。SDK 不提供新增粉丝与粉丝观看，二次卡片改用礼物收益与评论数，复用 `tuilivekit.pusher.summary.*` 词条；`tuilivekit.voiceroom.summary.followers` / `fan_viewers` 已删除。

观众入房失败与 Player `handleJoinFailure` 对齐：`lounge.join(loungeID:)` 不带回调，SDK 在连接失败时通过 `loungeEvent` 的 `.loungeError(.ERROR_JOIN_FAILED, _)` 上报并已在引擎内部离开；观众订阅在 `hasJoinedLive` 为 `false` 时调用 `showAudienceEnd()`，复用 `VoiceLoungeAudienceEndView` / `SummaryView` 展示「直播已结束」全屏页，其他错误码只记日志。进入已结束房间时 `latestLoungeInfo` 尚无主播资料，`endPageLoungeInfo` 回退到 `LiveListStore.shared.state.value.liveList` 中同 `liveID` 条目的 `liveOwner`，仍缺失时只带 `loungeID`；该回退只用于结束页展示。同步 ID：`IOS-LIVE-20261127-01`。观众 `livingView` 默认隐藏、仅在 `connectState == .CONNECTED` 显示，结束页 `showAudienceEnd` 再次隐藏，避免已停止房间先闪空直播页，与 Player 可见性顺序一致，见 `IOS-LIVE-20261127-02`。观众结束页不设左上角返回箭头，返回由宿主 `navigationController` 的系统右滑手势处理，两个宿主 VC 均启用该手势并在栈深大于 1 时放行；`onSwipeUp` 上滑切下一房间保留，`onClose` 仍服务其他退出路径，见 `IOS-LIVE-20261127-03`。

语聊房麦位锁定与成员来自 SDK `LiveSeatStore.seatList`，连麦状态来自 `CoGuestStore.connected`。观众空麦位和未上麦底栏经 `VoiceLoungeLivingView.showApplicationPanel`：待处理邀请优先；无申请时打开 `VoiceLoungeApplicationPanel` 确认所选麦位，底栏为 `-1`。申请中点底栏或任意麦位打开同一面板的「取消申请」态，只有确认才撤回，不切换目标；申请结束时关闭已显示的取消面板。不自动显示申请横幅，主播邀请横幅保留。见 `IOS-LIVE-20261215-04`。接受主播邀请后，`VoiceLoungeCoGuestStore` 在 SDK `connected` 确认上麦前阻止再次申请，失败或离房时解除门禁。见 `IOS-LIVE-20261215-02`。观众上麦后点本人头像或底栏连麦，均经 `showSelfSeatPanel` 打开 `VoiceLoungeSelfSeatPanel`。面板与 Android 一样只显示等宽的「静音／取消静音」和红色「结束连麦」圆形按钮，不展示本人资料。静音由设备和座位状态刷新，不关闭面板；结束连麦先关闭面板，再调用 `VoiceLoungeCoGuestStore.leaveSeat`；失去麦位时自动收起。静音、开麦和房主管控仍由 `VoiceLoungeSeatStore` 处理。见 `IOS-LIVE-20261215-11`。

主播拒绝申请入口在 `VoiceLoungeCoGuestManagePanel` 申请行，成员面板只处理已上麦用户。`twoV8` 的 index 1 称 FeaturedHost（`VoiceLoungeSeat.Role.featuredHost`，界面「主咖」），与主播连线 CoHost 区分；`VoiceLoungeSeatUserPanel.handleFeaturedHost` 「设为主咖」行由 `render()` 按 `VoiceLoungeSeatStore.seats` 中主咖位的 `.locked` 投影（与麦位锁图标同一来源）设置 `ToggleRow.isLocked`：锁定时整行 0.4 透明度灰显、开关禁用，点击整行只 Toast `tuilivekit.voiceroom.featured_host.locked`，不进入 `handleFeaturedHost`；取消主咖时普通麦位已满则直接 `kickUserOutOfSeat`；替换确认框由 `VoiceLoungeAlertView.show` 返回的 dismiss 句柄经 `VoiceLoungeLivingActions.confirm` 回传，面板订阅麦位变化，主咖位原用户离开即关闭；设为主咖或取消主咖一经操作即关闭麦位成员面板再发起移麦 / 抱下麦，面板不再保留主咖的待定状态。主播 `acceptApplication` 遇 `100210` 时自动调用 SDK 拒绝；观众被拒且申请目标已被他人占用时提示「麦位已被占用，请重新发起申请」。同步 ID：`IOS-LIVE-20261130-01`～`IOS-LIVE-20261130-09`。

`Living/CoGuest/VoiceLoungeCoGuestStore.swift` 由 `VoiceLoungeView` 以房间 ID、角色构造，主动操作按房间取得 SDK Store。`audienceSentApplicationSeatIndex` 只记录本端申请目标（`nil` 无申请、`-1` 自动分配）；`applyForSeat` 在权限前后检查邀请、上麦状态和 `VoiceLoungeSeatStore.validateApplicationTarget`，已锁定或占用时不再改投其他麦位。权限和操作回执按会话过滤；被抱下麦后，未完成的开麦请求失效。`VoiceLoungeView` 新建观众会话前同步释放旧观众会话及房间 SDK 对象；App-UIKit 在确认退出页面或切房时调用 `release()`，不把临时遮挡视为退房。主动退出清理申请、占麦和邀请；结束页不重复写入已结束房间，两者均在当前观众会话停用时关麦。

主播 `inviteToSeat`、`acceptApplication`、`rejectApplication` 经 `runHostAction` 防重，面板用 `isHostActionInFlight` 读取。`hostSentInvitationSeats` 关联邀请和目标麦位；麦位或邀请列表更新时核对 SDK，目标麦位被他人占用则自动撤销仍待响应的邀请，跳过占位者、空麦位和自动分配；自动撤销防重，失败只记日志。

`VoiceLoungeSeatInvitePanel` 在主播普通空麦位的锁麦行下显示可移观众和来源麦位，保留原邀请入口。`VoiceLoungeSeatStore` 从 SDK 当前 `seatList` 校验源用户和目标空位，调用 `moveUserToSeat` 的仅空位策略；涉及主咖位仍走现有成员面板，观众端不提供换位入口。见 `IOS-LIVE-20261216-05`。

### 开场提示的主播等级

`VoiceLounge/Living/Barrage/VoiceLoungeBarrage.swift` 等待当前房间有主播资料，再依次追加文明、广告和非空话题提示。主播资料优先用匹配的 `LoginStore`，否则用 IM `getUsersInfo` 补等级，查询失败保留房间资料；结果在主线程校验会话、房间和主播 ID。话题依次取当前房间 `vl_topic`（显式空值不补）、房间公告、激活时的备用话题。魔音卡的本地提示复用 `showLocalBarrageTip`，保留 iOS 弹幕精确排序时间。

### 变声面板与底栏

`VoiceTalkPreviewView` 在波形卡内显示录音与回放倒计时。录音按单调时钟倒数，`VoiceLoungeTalkRecorder` 将含补尾的 PCM 限制在 10 秒内；松手或达到上限后本机回放，倒计时取实际录音时长和 TRTC 播放位置。见 `IOS-LIVE-20261216-07`。

`VoiceTalkPreviewView` 安装 `VoiceLoungeTalkRecorder` 的可写处理帧回调后立即应用试听音色，不等首帧；松手补录后走 TRTC 本机回放。AI 角色卡和魔音卡共用 `VoiceChangerPreviewClip`，停止时复位卡面并延迟还原采集音量，不操作房间静音状态。`VoiceLoungeSeatInvitePanel` 为来源麦位标签增加四周留白。见 `IOS-LIVE-20261216-06`。

`VoiceChangerBasicTabView` 将预设和调音盘位置作为待应用选择；只有主按钮改变已应用音色，恢复原声同时复位调音盘。`VoiceCoverFlow` 在卡片居中后提交选中角色，单次滑动或侧卡点按至多切一格。模型下载横幅占用 AI 页自己的舞台空间，不改变变声面板高度。变声麦位头像的描边和柔光从当前房间皮肤读取。见 `IOS-LIVE-20261216-03`。

`VoiceLounge/Living/VoiceChanger/VoiceChangerTabViews.swift` 的 AI 轮播只显示七张角色卡，不再接会员或试用。`VoiceChangerModels.swift` 保留魔音卡礼物分档。主播底栏静音继续读取专属渐变图。`VoiceLoungeBottomBar` 的观众操作区上麦前为连麦、礼物、更多，上麦后首位增加变声，连麦图标叠右下角离开角标并打开本人连麦控制面板。`VoiceLoungeLivingMorePanel` 对观众同一行等宽显示音效设置和礼物设置。麦下点击音效设置提示上麦，不打开编辑面板；下麦只关闭音效编辑，不关闭更多。耳返归音效面板，面板写入实时检查麦位；礼物设置只调整本机全屏动效，主播仍独占房间魔音卡开关。见 `IOS-LIVE-20261215-09`。

魔音卡：`VoiceLounge/Living/VoiceChanger/VoiceLoungeCardStore.swift` 订阅 `GiftStore.giftEventPublisher`（已知主播时只认收礼人为空或主播的 `onReceiveGiftWithReceiver`），按 `VoiceChangerModels.swift` 的 `AIVoice.cardRoleIndex` 与 `VoiceCardQueue` 排队计时，上抛 `onCardEvent / onAllCardsEnded / changes`。`VoiceLoungeLivingView.swift` 在 `activateInteractions` 中为主播和观众激活：主播经 `VoiceChangerStore.applyCard / setCardSecondsLeft / restoreCard` 切换和还原变声，驱动 `VoiceLoungeCardOverlay.swift` 浮窗与 `VoiceLoungeBottomBar.setCardCountdown` 外圈，名牌秒数由 `VoiceLoungeSeatAreaView.syncVoiceAvatar` 读取 `cardSecondsLeft`；各端都经 `VoiceLoungeCardEffectView.swift` 播放送出 / 排队特效并经 `VoiceLoungeBarrage.showLocalBarrageTip` 以送礼人身份追加本地弹幕。礼物面板经 `Common/Gift/Send/GiftSendPanelView.swift` 的可选 `GiftPanelExtraPage` 插入 `VoiceLoungeGiftCardPage.swift`，未设置扩展页时面板行为不变。卡礼物的普通礼物弹幕与展示动画由 `activateInteractions` / `installGiftPlayView` 分别给 `BarrageStreamView` 与 `GiftDisplayView` 设置的 `giftNameFilter` 过滤（未设置时不过滤）；`VoiceChangerStore.isCardVoice` 防止开通会员覆盖卡音色；设备分数不足时保留卡面与计时，但不应用 AI 音色；浮窗底部由 `updateCardOverlayLayout` 依据 `VoiceLoungeSeatAreaView.firstSeatRowBottom` 计算。浮窗经 `VoiceLoungeCardOverlay.dragRange / clampDrag` 纵向拖动，范围由 `VoiceLoungeLivingView.cardOverlayDragRange` 按头部与底栏给出；倒计时圈经 `CAShapeLayer.animateCardCountdown` 连续转动，卡生效时 `VoiceLoungeBottomBar` 隐藏蓝色选中圈；名牌出现时 `VoiceLoungeSeatAreaView.updateTopicTopOffset` 下移话题栏；扩展页送出后 `GiftSendPanelView` 收起面板；卡页按钮渐变由 `GradientPillButton` 随自身布局。至尊徽章由 `VoiceLoungeCardStore.handle` 按 `AIVoice.access == .member` 给出 `premium`，`VoiceLoungeCardEffectView.CardTagPill` 绘制；浮窗提示行经 `hintBelowHeader / hintBelowNext` 按有无排队卡切换锚点；轮播试听音浪由 `VoiceChangerTabViews.swift` 的 `PreviewWaveView` 与 `VoiceCoverFlow.setPreviewing(slot:)` 驱动；礼物弹幕顺序由语聊房给 `Common/Barrage/BarrageStore.swift` 设置的 `ordersByArrival` 与 `LiveGiftBarrage.receivedAt` 决定，开启时文本弹幕经 `textArrivals` 在同一整秒内按本地首次出现时间细化（未设置时按合并结束时间，直播行为不变）；轮播排布由 `VoiceCoverFlow.updateTransforms` 按 Android `CoverFlowStage.layoutCards` 同一套参数计算。卡页 `GiftCardView.setChosen` 切换立绘选中态与「名字 / 金币价 / 赠送」两行位置，`VoiceLoungeGiftCardPage.select` 保证单选；分类 Tab 选中色由语聊房在 `setupBindings / applySettings` 给 `GiftSendPanelView.selectedTabColor` 传入 `VoiceLoungeSkin.textStrong`（未设置时保持白字 + 下划线）；默认主题由 `VoiceLoungeTheme.swift` 的 `VoiceLoungeSkin.defaultID` / `VoiceLoungeBackground.defaultID` 决定。见 `IOS-LIVE-20261208-09`、`IOS-LIVE-20261208-10`、`IOS-LIVE-20261208-11`、`IOS-LIVE-20261208-12`、`IOS-LIVE-20261208-13`。

语聊房魔音卡页从 `applySettings` 接收当前皮肤并刷新试听和普通卡赠送颜色；`GiftCardView.setChosen` 仅在立绘切换灰 / 白描边与底部紫色柔光，价格和赠送布局不变。准备页 `StartLiveButton` 只绘制填充渐变。`activateInteractions` 通过 `BarrageStreamView.giftNoticeShowsAvatarBorder` 关闭语聊房 `BarrageGiftNoticeView` 的 `showsAvatarBorder`，其他入口保持默认开启。`VoiceLoungeBarrage.showLocalBarrageTip` 给 SDK 传整数秒，并在文本扩展中保留本地精确时间；启用 `ordersByArrival` 的 `BarrageUIStore` 用该时间与礼物 `receivedAt` 排序。见 `IOS-LIVE-20261209-01`。

`VoiceLoungeCardOverlay` 自持展开和收起状态；收起时右侧胶囊与完整浮窗读取同一份快照。换卡不自动展开；队列清空或切房由 `reset()` 复位，不影响变声或计时。见 `IOS-LIVE-20261209-02`。

`VoiceLoungeLivingView` 以当前房间校验魔音卡赠送，并以房间和激活代次校验动效开关的超时提示。`VoiceLoungeCardStore` 订阅由激活代次守卫，超时另校验开关请求代次。`GiftPanelExtraPage.canSendGift` 在发送前经 `VoiceLoungeCardStore.sendBlock()` 校验：元数据未就绪或显式收礼人不是主播时不放行，普通礼物不走此门禁。等待秒数取本地队列与房间元数据 `voice_card_queue_deadline_v1`，远端非零截止时间即使已过仍等主播显式清零。已收卡继续排队；首卡应用前关闭变声面板并收起试说，卡生效期间点击变声仅显示提示。见 `IOS-LIVE-20261209-03`。

主播与观众从 `VoiceLoungeLivingMorePanel` 的礼物入口打开 `VoiceLoungeGiftSettingsPanel`；房间魔音卡开关仅主播可操作。`VoiceLoungeCardStore` 消费同房 `voice_card_effects_disabled_v1`：`1` 关闭、`0` 开启，缺键或非法值时维持最近值。`VoiceLoungeLivingView` 隐藏当前魔音卡动效，首份同房动效设置或含主播名的兼容快照到达前跳过动效，之后只在房间开关与本机全屏动效均开启时播放新动效，不重播既往事件。关闭后保留魔音卡分类与试听，选中卡显示灰色禁用的「主播暂停接收」，`sendBlock()` 同时拦截新赠送。重新开启后按活动卡恢复「排队」或「赠送」，仍受收礼人、房间就绪与队列门禁约束。主播仅在待处理关闭请求观察到同房目标值后通过 `messageListView.sendComment` 发送一条停收弹幕；重复快照、开启、超时和换房不发送。观察到目标值或超时后补写等待期间最新的队列截止时间。见 `IOS-LIVE-20261209-10`。

`VoiceLoungeLivingView` 持有本机当前会话的全屏动效偏好，关闭只停止 `VoiceLoungeCardEffectView` 与 `GiftDisplayView` 的高能全屏动画，不影响浮窗、变声、飘条和弹幕。房内音效面板使用 `VoiceLoungeAudioEffectPanel(showsVoiceChanger: false)`，五项混响等宽，准备页继续使用默认配置。见 `IOS-LIVE-20261209-07`。

`VoiceLoungeApplicationPanel` 由当前 `skin` 派生「开始语音连麦」的柔和渐变和头像描边。根 `VoiceLoungeAlertView` 在礼物设置之上拦截触摸；取消不写入也不关闭抽屉，`VoiceLoungeLivingView.toggleCardEffects` 在有效确认后收起抽屉并按确定的目标值写入。录音和回放共用 `VoiceTalkPreviewView` 的波形卡与固定灰紫弧形，不读取房间主题。见 `IOS-LIVE-20261216-02`。

动效开关状态来自 SDK 本地房间状态，不是与该写入绑定的回执；同房元数据并发写入时可能误确认。队列清零目前无独立失败重试，清零未送达时，观众仍保持拦截。

`VoiceCoverFlow` 以最终居中槽更新角色，侧卡点按和滑动各最多移动一格。AI 页统一显示「按住试听」与「使用这个声音」；已应用的卡显示「使用中」，主按钮改为「恢复原声」。居中卡右下角的预录入口使用 `vc_preview/` 样音，不再走 TTS 回退；基础预设仅显示音色名，普通应用仍为「使用」。见 `IOS-LIVE-20261216-01`。

`VoiceTalkPreviewView` 编排按住录音、松开自动播放和结束收起。`VoiceLoungeTalkRecorder` 在 TRTC 处理后帧回调中复制变声 PCM、清零上行，并通过独立音乐 ID 和 `publish = false` 本地回放 WAV，不使用房间伴奏 Store。结束或取消时释放播放和录音资源；保护建立失败时不开始试听。SDK 的处理后帧可能已含本地发布的房间伴奏，整帧清零不会改变伴奏播放器状态，但可能暂时静音该混音的上行。见 `IOS-LIVE-20261216-01`。

### AI 变声模型下载、License 与设备能力

`VoiceLoungeVoiceChangerPanel` 只在进入 AI Tab 时调用 `VoiceChangerAIEngine.prepareModel()`（默认 AI 同理），离开 Tab 或面板关闭时解除下载状态订阅。检查磁盘缓存时不显示进度；实际下载时，描边从左侧中点沿上下圆角边缘同步推进，在右侧中点汇合，保留百分比；最终失败时清空描边并显示错误文案。`VoiceLoungeLivingView.applySettings()` 更新描边的房间皮肤渐变；绘制复用 `Common/Theme/BottomSheetBackgroundView.swift` 的内部 `BidirectionalProgressOutline`，不依赖下载和房间状态。AI 角色卡的「进阶」「旗舰」「使用中」共用 16pt 高、最小宽 42pt 的胶囊，文字可撑宽；「使用中」为轻微绿色渐变。见 `IOS-LIVE-20261217-02`。基础变声和角色预录试听仍可用。重开面板或切回 AI Tab 才能重启失败的下载。

`VoiceLounge/Living/VoiceChanger/VoiceChangerAIEngine.swift` 内的 `VoiceChangerModelDownload` 合并进程内任务；重开复用内存中的就绪模型，跨进程先校验磁盘清单与 ZIP 的 MD5，命中时直接就绪且不请求远端。下载 ZIP 后先校验、再落盘并原子发布清单，按文件名保留刚发布的清单和 ZIP，清理失败临时文件及旧版。每轮最多四次尝试。SwiftPM 和 CocoaPods 均不再打包模型。

`VoiceChangerAIEngine` 把真实 ZIP 路径和清单版本传给 `setAIVoiceChanger`，不自行解压。空同步回包或 `errorCode == 0` 允许继续应用音色或开始试说，不代表实际音频效果已验证；非零错误码或无法解析的非空回包仍失败。魔音卡可独立按需请求同一模型，不改变礼物队列；待处理角色和本次回调只保留最新一次，退房、恢复原声和卡结束通过 `reset()` 取消，下载或 License 回调不会重放已取消的角色；`LicenceObserver` 保留原 delegate 转发。

`VoiceChangerAIEngine` 在底栏首次创建时同步读取并按进程缓存 LiteAV `queryDeviceScore`，与当前 SDK 的 CPU 门槛一致：有效分数 1～42 不支持。`0` 是 SDK 可能返回的查分失败值，不触发置灰；其他无效结果同样不置灰。应用失败只走通用提示。主播和上麦观众的变声入口灰而可点，`VoiceLoungeLivingView` 只显示房间内的原提示，不打开面板或下载模型。勾选「下次不再显示」并确认后仅当前进房生效；重进或切房恢复提示。低分只拦截魔音卡的 AI SDK 请求，不改变卡面和队列。切标签、关闭面板、下麦或离房会让未完成的请求失效；只有上行保护生效、SDK 应用成功且手势仍有效时才开始录音。见 `IOS-LIVE-20261215-10`。

## Common 共用能力

### 评论

| 文件 | 类型与职责 |
|---|---|
| `Barrage/BarrageStore.swift` | `BarrageUIStore` 是 Barrage 组件私有实现：订阅并发送 `BarrageStore` 消息，订阅 `LiveAudienceStore.adminList` 产出评论 `role`，直接订阅 `GiftStore` 完成两秒连击结算并合并最近 100 条时间线；禁言检查、发送错误文案、会话 UUID 与订阅代次过滤迟到回调。`LiveGiftBarrage` 同文件定义；语聊房可启用 `ordersByArrival`，以 `receivedAt` 和 `textArrivals` 细化到达顺序，并通过 `giftNameFilter` 过滤卡片礼物 |
| `Barrage/BarrageStreamView.swift` | 私有持有 Store、`BarrageGiftNoticeView` 与 `AudienceWelcomeView`，通过 `bind(composer:scene:messageTransform:)` 绑定输入与展示适配，内部按绑定状态过滤发送错误，通过 `bind(liveID:...)` / `unbind(keepingMessages:)` 统一驱动房间、礼物和欢迎生命周期及展示重置。`pin` 绑定工具栏、输入框、视频区域查询及可选礼物面板，`layoutStream()` 统一处理避让和通知排布。语音房使用展示变换保留昵称覆盖和空文本过滤，并保持麦位锚点、评论半高上限及头部以下的双礼物飘条预留空间 |
| `Barrage/AudienceWelcomeView.swift` | 按 liveID 自订阅 `LiveAudienceStore.liveAudienceEventPublisher`，事件到达时执行组件内的场景门禁，再规范化等级并入队播放。Player 竖屏、Pusher、VoiceLounge 分别由 Barrage 组件绑定；横屏不启用 |
| `Barrage/BarrageGiftNoticeView.swift` | 私有于 `BarrageStreamView`，自订阅 `GiftStore` 并管理双通道即时礼物动画、连击合并、占位与裁剪。单独挂载在评论滚动区外，避免跟随滚动和键盘移动；暂停、后台和横屏配置由 Barrage 统一驱动，支持礼物名过滤与可配置头像描边 |
| `Barrage/BarrageInputView.swift` | `show(emoji:)` 按入口选择表情或系统键盘，展开后由输入栏按钮切换。`dismiss` 保留草稿，`reset` 清除草稿。竖屏观众打开前检查禁言，所有场景发送时由 Store 复查。键盘和安全区跟随由输入框管理 |
| `Barrage/Emoji/` | `BarrageEmoji` 62 项目录；`BarrageEmojiPanelView` 浅色面板含标题、向下翻页、删除、发送及覆盖安全区的底部渐变，只抛表情选择、删除、发送事件；`BarrageEmojiConverter` 静态统一附件创建、序列化、解析和可见长度截断 |

四套 Living 只持有 `BarrageStreamView`，通过组件接口启停房间能力并设置 `onSendError`，不再创建或读取 UIStore。主播 Store 默认使用 `LoginStore` 的登录用户，观众沿用本页 `LiveInfo.liveOwner`。弹幕、管理员和礼物订阅随房间一起释放，发送时按 liveID 获取 AtomicXCore Store。输入框由组件内部绑定私有 Store，列表消费其状态投影。Pusher 与 VoiceLounge 随 Barrage `bind` 启用欢迎；Pusher 的暂停由统一 `setSuspended` 处理，Living 隐藏状态由组件内门禁读取，VoiceLounge 不增加隐藏过滤；Player 竖屏在绑定时传入已进房且非清屏门禁。观众绑定时显示公告；主播公告由 PusherLivingView 在构造时向 BarrageStreamView 传递开关，Barrage 内部订阅当前 liveID 的首次 `CONNECTED` 并展示，评论解绑或组件重置时自行取消订阅并复位。主播结束过渡时 `unbind(keepingMessages: true)` 保留列表，最终清理时清空。

视频区域和礼物面板变化仍由原有链路触发宿主重排。主播和竖屏观众的 `layoutSubviews` 只通过 UIKit 的 `messageListView.setNeedsLayout()` 标记弹幕需要布局。列表在 `pin` 时绑定区域查询，实际排版时再取最新坐标。

- 主播按小窗与弹幕的相交区域缩窄列表。未取得有效宫格坐标时，`BarrageUIStore.isGridActive` 按 liveID 读取 `CoHostStore`、`LiveSeatStore.canvas.templateID` 和 `CoGuestStore.connected`，判断是否先预留舞台。只读取当前值，不增加订阅。
- 竖屏观众可用空间不足 184pt 时沿用常规布局。键盘只推动评论，礼物面板按实际顶部位置避让。

```text
Pusher：LiveVideoViewAdapter.smallWindowRegions / gridRegions → PusherVideoView → PusherView → PusherLivingView
Player：PlayerUnitView → LiveVideoViewAdapter.visibleSeatRegions → PlayerViewImpl → PortraitLivingView.videoSeatRegions
```

### 礼物

| 相对 `Common/Gift` 的文件 | 职责与同文件类型 |
|---|---|
| `Send/GiftSendPanelView.swift` | 直播用 `show` 挂载到调用方窗口，完整关闭或连击到期后移出窗口，面板实例由 LivingView 复用。语音房保留嵌入式面板，调用 `present` |
| `Send/GiftGridPageView.swift` | 分类礼物网格；私有 `GiftItemView` |
| `Send/GiftSendComboButton.swift` | 连击 / 长按发送与倒计时 |
| `Display/GiftDisplayView.swift` | 挂窗订阅收礼，只播放 `resourceURL` 非空的高级特效。暂停、后台、离窗和横屏关闭动画时清空特效队列；同文件 `GiftDisplayItem` 供即时横幅投影使用 |
| `Display/GiftAnimationView.swift` | 高级特效串行队列、下一项预取、准备与播放各 30 秒超时；播放交给 TCGiftPlayerKit |

```text
GiftStore.giftEventPublisher
├── BarrageGiftNoticeView → 双通道即时礼物横幅（支持礼物名过滤）
├── GiftDisplayView → GiftAnimationView（resourceURL 非空且允许全屏特效）
└── BarrageUIStore → 两秒连击结算（支持礼物名过滤）→ LiveGiftBarrage → GiftBarrageRow
```

- 视频直播处理 `onReceiveGift`，按发送者和礼物 ID 合并。语音房设置 `hostUserID` 后处理 `onReceiveGiftWithReceiver`，向非房主送礼时还按接收人区分连击。时间线结算由私有 `BarrageUIStore` 闭环。
- 礼物评论只在本地合成，不编码、不发送自定义消息，也不回写 AtomicXCore。
- 订阅或刷新前统一用 `LiveKitResources.giftLanguageCode` 调用 `GiftStore.setLanguage`；礼物名称来自 SDK。
- 本地与远端礼物均以 SDK 收礼事件驱动即时横幅、高级特效和弹幕结算，发送成功回调不提供本地即时或补偿展示。
- 状态页与总结页使用 SDK 汇总，UI 层不累计礼物统计。

### 点赞

- `Like/LikeAnimationView.swift`：点赞动画与发送器闭环，`bind(liveID:)` 期间订阅 `likeEventPublisher`、`unbind()` 丢弃窗口余量；`showButtonLike(from:)` / `showStageLike(at:)` 内完成动画与发送，收赞原点由 `defaultAuxiliaryOrigin()` 计算。
- 发送器 6 秒窗口、`generation`、`flushTask` 由 `LikeAnimationView` 内部持有；`HostInfoView.activateLikeCount(liveID:)` / `deactivateLikeCount()` 自订阅 `likeState.totalLikeCount`，不再有 `LiveUIStore` / `LikeSender` 文件。

### 美颜

`Beauty/BeautyPanel.swift` 同文件三个类型：

- `BeautyPanel`：美颜面板。高级美颜可用时展示 TEBeautyKit 面板，否则回退基础美颜（`BaseBeautyStore`）。Pusher 根与 Player `SettingsPanel` 各持一个。
- `BeautyPreferences`：开关与三项参数，按 SDKAppID + userID 存入 UserDefaults；`restore()` 在每次开启摄像头前调用（`PusherView.startPreviewIfNeeded`，Player `SettingsPanel`、`CoGuestIcon`、`CoGuestingPanel`、`PlayerViewImpl` 恢复摄像头时）。
- `AdvancedBeautySession`：共享单例，`PusherView` / `PlayerViewImpl` 按 Window 挂载 `acquire` / `release`；通过 `TRTCCloud.sharedInstance()` 注册 BGRA 帧预处理，经 TUICore 服务调用 TEBeautyKitWrapper。

### 主题与基础控件

| 文件 | 类型与职责 |
|---|---|
| `Theme/LiveTheme.swift` | `LiveTheme`（Color / Typography / TextRole / TextTone）、`LiveLayoutScale`、`LiveVideoOverlayStyle`、`LiveHeaderStyle`、`LiveAudienceRowStyle` |
| `Theme/LiveText.swift` | 消费文字语义的 `UILabel` |
| `Theme/LiveSlider.swift` | 统一数值滑块 |
| `Theme/LiveToastView.swift` | 公开 `LiveToast.show(_:duration:in:)` 与 `dismiss()`；私有 `LiveToastView` 绘制 |
| `Theme/BottomSheetView.swift` | 抽屉基类：遮罩、高度约束、动画、外部点击关闭、可选 `sheetTitle`、`dismissAll()`；子类覆写 `sheetHeight` 并把内容加入 `contentView` |
| `Theme/BottomSheetBackgroundView.swift` | 抽屉纯绘制底图 |
| `Theme/LiveSeat.swift` | 两端共用 `LivingScrimView` 压暗层；席位展示基类：`updateContent`、`updateVisibility`、`updateVolume`；私有空位、无视频、昵称挂件子视图；不读取 AtomicXCore |
| `Theme/LevelBadgeView.swift` | 等级徽章 |
| `Theme/LiveTextInputView.swift` | 多行输入：Character / UTF-8 字节计数、候选词与粘贴限长、最多可见行数 |

`LiveSeat` 子类：Player `PlayerUnitView`、Pusher `PusherUnitView`。头像尺寸规则见[跨端职责映射](../../docs/live/CROSS_PLATFORM_MAP.md#连麦席位头像)。页面专属配色和字体保留在各文件私有的 `*Style` / `*Typography` 中，不提升为全局 Token。

### 基础设施

| 文件 | 职责 |
|---|---|
| `LiveKitResources.swift` | `LiveKitResources`：组件 Bundle、`image(named:)`、`localizedString` / `localizedFormat`（先查宿主 `TUILiveKitLocalized` 表，再回退组件表）、预置封面、默认背景、`giftLanguageCode`；同文件 `LiveScreenAwake`（按 UUID 租约管理 `isIdleTimerDisabled`，最后一个租约释放时恢复原值） |
| `LiveKitErrorText.swift` | SDK `ErrorInfo` 转用户文案，`PusherView` 与 `PusherCoGuestStore` 使用 |
| `DebouncedClick.swift` | 按控件独立防连点，Player `SettingsPanel` 使用 |
| `LandscapeManager.swift` | `PlayerOrientation` 枚举、`LandscapeOrientationHosting` 与 `LandscapeManager.apply(_:from:)`，按宿主 windowScene 切换物理方向 |
| `KeyMetrics.swift` | 公开类型；入房 / 开播时上报组件使用 |
| `Log/LiveKitLog.swift` | `info / warn / error`，模块固定 `TUILiveKit`，携带文件与行号 |

头像、封面和礼物静态图直接使用 Kingfisher `UIImageView.kf.setImage`，由调用方传入默认图；复用时 Kingfisher 丢弃过期结果。

## SDK 依赖边界

除 AtomicXCore 外，以下文件直接使用其他 SDK，均为内部实现，不进入公开 UI API：

| 文件 | 依赖 | 用途 |
|---|---|---|
| `Common/Log/LiveKitLog.swift` | LiteAV `TuikitLog` 实验接口 | 组件日志 |
| `Common/KeyMetrics.swift` | IM `reportTUIFeatureUsage` 实验接口 | 组件使用上报 |
| `Common/Beauty/BeautyPanel.swift` | TUICore 服务、`TRTCCloud` 帧预处理 | 高级美颜 |
| `Common/Gift/Display/GiftAnimationView.swift` | TCGiftPlayerKit | 礼物特效播放 |
| `Player/Living/hostinfo/HostInfoView.swift`、`Player/Living/audience/AudienceProfilePanel.swift`、`Pusher/Living/Audience/PusherAudienceStore.swift` | IM `V2TIMManager` | 关注 / 取消关注 |

## 状态归属总表

| 状态 | 所有者 | 建立 | 释放 |
|---|---|---|---|
| 直播列表、设备、成员、消息、点赞、礼物、连麦等业务事实 | AtomicXCore Store | — | — |
| 评论草稿、键盘/表情模式、键盘与面板高度 | `BarrageInputView` | `show` / 编辑 / 键盘通知 | `dismiss` 复位模式并保留草稿；`reset` 清草稿；移出 Window 关闭 |
| 列表加载、分页游标、防重、错误展示 | 接入层 `LiveSelectListStore` | 宿主出现 / 接近尾部 | 宿主释放 |
| Feed 当前页、PageCell 缓存、`SwipeBehavior`、分页手势锁 | `PagerView` | `setData` / `appendData` | 离开 Window |
| 单房间播放、进退房、`PlayerStatus`、待处理回调 | `PlayerViewImpl` | `setLiveInfo` / `startPlay` / `joinChannel` | `stopPlay` / `leaveChannel` / 换房 |
| Player 房内浮层、清屏、评论 / 礼物 / 点赞启停 | `PortraitLivingView` | `activateRoomFeatures` | `deactivateRoomFeatures` / `prepareForReuse` |
| Player 连麦状态、设备开启编排 | `CoGuestIcon`（面板：`RequestingPanel` / `CoGuestingPanel` / `SettingsPanel`） | `activate` | `deactivate` |
| Pusher 阶段、计时、直播起止、请求防重、迟到回调 | `PusherView` | `init` / `startLive` | `cleanupSession` |
| Pusher 设备 / 设置 / 主播资料展示投影 | `PusherView.presentationState` | `init` | `cleanupSession` |
| Pusher 前置镜像恢复记录 | `PusherView.frontCameraMirrorEnabled` | `toggleMirror` | `stopPreview`（含暂停、后台与 `cleanupSession`） |
| Pusher 连麦布局、操作防重、未读申请 | `PusherCoGuestStore`（根持有） | `enterLivingPhase` | `finishLivePresentation` / `cleanupSession` |
| Pusher 观众与点赞 | `PusherLivingView` 及其持有的功能 Store | `enterLivingPhase` | `finishLivePresentation` / `cleanupSession` |
| Pusher 评论时间线、礼物评论结算、即时横幅与欢迎订阅 | `BarrageStreamView` 私有组件状态 | `enterLivingPhase` | `finishLivePresentation` / `cleanupSession` |
| Pusher 音乐播放与挂起意图 | `PusherMusicView` | `activateMusic` | `deactivateMusic` |
| Pusher 状态页累计统计 | `PusherLiveStatusView` | `show` | `sheetWillDismiss` / 移出 Window |
| Pusher 总结页最终统计 | `PusherView` 转交 `PusherSummaryView` | `liveEnded` | 页面退出 |
| 视频直播即时礼物动画与全屏特效队列 | `BarrageStreamView` 私有 `BarrageGiftNoticeView`、`GiftDisplayView` 与 `GiftAnimationView` | Barrage `bind` / 高级特效层挂窗或显式 `bind` | Barrage `unbind` / 高级特效层移出 Window 或显式 `unbind` |
| 美颜用户偏好 | `BeautyPreferences`（UserDefaults） | 用户调整 | — |
| 屏幕常亮 | `LiveScreenAwake` 租约（`PusherView`、`PlayerViewImpl` 各持一个） | 满足条件时 | 条件不满足 / `deinit` |

UIKit 更新必须回到主线程；SDK 回调先 `receive(on: DispatchQueue.main)` 或 `Task { @MainActor }` 再更新界面。

## 接入验证工程

登录、导航与直播测试接入统一在 [`ios/application`](../application/README.md) 综合 App；`ios/live` 下不再保留独立接入验证 App。接入层的入口、导航与状态边界见 [application Code Map](../application/CODE_MAP.md)，构建与源码调试见 [application README](../application/README.md)。

接入层只负责测试登录、导航与列表数据拉取，不保存直播业务状态；客户端 `SECRETKEY` 只用于本地 SDK 冒烟。

## 维护规则

- 文件移动、入口调用链、状态归属或当前边界变化时，同次修改更新本文；新增公共接口时同步更新 [TUILiveKit README](TUILiveKit/README.md)。
- 每个类型只在一处详细描述，其他位置只引用名称或链接。
- 不记录视觉参数、变更历史、任务进度和一次性验证结果。
- 本文与代码冲突时以代码为准，并在同次修改中修正本文。

## 观众横屏适配（物理横屏）

`LandscapeLivingView` 的画布点击手势由 `UIGestureRecognizerDelegate` 过滤：`shouldReceive` 先重置 4 秒隐藏计时，再沿触点视图祖先链排除 `UIControl`、上下导航条与输入抽屉；弹幕列表只在导航条显示时排除，导航条隐藏时点击该区域同样恢复导航。`cancelsTouchesInView` 和 `delaysTouchesEnded` 均为 false，按钮通过原 `UIAction` 响应，不会先被画布手势隐藏并禁用。计时不再由 `hitTest` 查询驱动；礼物展示期间隐藏导航，此时画布点击会先关闭礼物面板再恢复导航并重启隐藏计时，面板关闭回调同样直接恢复导航，显隐切换按导航条实际透明度判断；弹幕开关逻辑保持不变。横屏 `BarrageInputView` 作为 `UIControl` 直接靠右、宽 360pt、全高。关闭时自身退出命中测试。发送失败由 `LandscapeLivingView` 通过 `messageListView.onSendError` 在当前直播窗口显示 Toast，即使输入框已收起也可见。

`Player/Floating/PlayerViewController` 通过内部 `LandscapeOrientationHosting` 保存本页 `playerInterfaceOrientationMask`，默认 portrait，用户手动进入横屏后只允许 landscape。`LandscapeManager.apply(_:from:)` 先更新所属宿主 mask，再刷新宿主/导航/根控制器方向支持并请求 sourceView.window.windowScene 的 geometry update；不是只执行一次旋转请求，竖持设备也不会自动选回 portrait。application 的根导航控制器转发顶层控制器方向策略。`PlayerViewImpl.update` 忽略宽高为 0 的暂缺统计，实际有效竖向码流及退出/换房/结束仍复位方向。`LiveList/viewpager/PagerView` 尺寸变化时按当前 liveID 重定位 offset，过渡期抑制分页进退房回调，防止旋转被误认成切房进而 stopPlay/resetOrientation。此为 iOS 平台适配，不改变其他端方向契约。

`Player/Living/LandscapeLivingView.swift` 通过 `BarrageStreamView` 私有 Store 接收评论与礼物事件。`bind` 绑定评论、点赞动画和点赞总数，`isHidden` / `didMoveToWindow` 通过 `bindGiftBarrage` / `unbindGiftBarrage` 单独启停时间线礼物结算；隐藏或移出窗口时释放未结算连击，前后台由 Store 管理。移出窗口同步释放评论、点赞与点赞总数订阅，重挂载重新绑定。`messageListView.isBarrageEnabled` 只控制显示，隐藏期间继续合并普通评论和礼物消息。

横屏点赞对齐 Android `LandscapeLivingView.sendLike`：横屏页独立持有 `LikeAnimationView` 与 `likeView` 按钮，动画层铺满画布并位于导航控件下方，不参与触摸测试。`sendLike` 将按钮顶部中心转换到动画层坐标，先调用 `showButtonLike(from:)` 即时显示既有点赞图片的弹出上浮动画，`showButtonLike(from:)` 内部完成 SDK 点赞发送；横屏 `bind(liveInfo)` 时调 `likeAnimationView.bind(liveID:)`，移出窗口调 `unbind()`；不依赖竖屏 `PortraitLivingView`。换房、退出横屏或移出窗口清理动画，导航条自动隐藏不清理正在播放的动画。

通过 `LandscapeManager` 真正切换物理屏幕方向，系统会把所有视图（含 `AtomicLiveView`、礼物面板、弹幕发送面板、点赞动画）一起旋转并重新布局，组件层不做任何 `rotate(90°)` 变换；横屏画布占满屏幕宽高，设计稿占满宽/高的元素按实际占满，其余常量直接用 dp/pt/vp、不做整屏缩放（Android 经 `ScreenUtil.dip2px` 转 px）。方向切换由 `Common/LandscapeManager.swift` 的 `LandscapeManager`（同文件 `PlayerOrientation` 枚举）闭环，横屏画布 `Player/Living/LandscapeLivingView.swift` 与竖屏房内浮层 `Player/Living/PortraitLivingView.swift` 同在 `Player/Living`；能力位 `isLandscapeAvailable` / `update` / `reset` 由 `PlayerViewImpl` 闭环；竖屏态切换按钮由 `PlayerViewImpl` 用原生控件内联闭环，不设独立文件。`statistics.videoWidth/videoHeight` 经 `PlayerViewImpl.update` 单次 `width > height` 即产出「可进入横屏」能力位，控制竖屏态切换按钮可见性；方向由用户手动切换，换房 / `stopPlay` / `end` / 能力位消失时复位。横屏态隐藏 `closeButton`，返回竖屏后随状态呈现恢复；切换按钮不进清屏可移动控件集合；按钮改用四端同名静态图片 `livekit_landscape_switch`，显示尺寸 28dp，位置为屏幕垂直中心向下 70dp、right 20dp。竖屏弹幕发送面板呈现期间，`PortraitLivingView` 经 `onCommentComposerPresentationChanged` 上报状态，`PlayerViewImpl` 在 `applyOrientationPresentation` 中隐藏切换按钮，避免其浮在弹幕面板与键盘之上，面板收起后按原条件恢复。

`PlayerViewImpl` 负责订阅 statistics、切换物理方向、挂载与复位横屏画布和按钮。切到横屏时，`PortraitLivingView` 隐藏竖屏控件，保留收礼展示层。`LandscapeLivingView` 独立处理评论、点赞和送礼。横屏礼物面板通过 `show` 挂到窗口右侧，宽 360pt、高度占满窗口，关闭后保留实例供复用。清晰度按钮打开 `QualityPanel`，弹幕开关控制列表显隐，弹幕设置仍提示「敬请期待」。物理横屏下系统键盘方向正常，但各端接入层方向白名单与真机效果需验收。完整「职责 → 四端文件」映射表见 `docs/live/CROSS_PLATFORM_MAP.md`。
