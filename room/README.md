# TUIRoomKit

UIKit 会议组件 Pod。当前包含 `Base/` 基础组件分区，结构参考 Android `tuiroomkit` 的 `base/`（详见 `android/room/docs/base/BASE_SPEC.md`）；颜色 Token 以 `room-next` 设计稿 CSS 语义名和数值为准。

## Base 组件

对齐 Android 最新精简后的 base（`feat(base): base精简组件，支持浅色模式和蓝色皮肤`）：**只收「原生无平替的行为组件」**，Button / Input / Switch / Icon / Badge / Loading / Popover / Tooltip 用平台原生件（UIKit 控件）+ 颜色常量自绘，不再抽组件。

| 组件 | 文件 | 说明 |
|---|---|---|
| RoomDialog | `Base/Dialog/RoomDialog.swift` | Builder 链式、`Variant`（primary / ghost / danger）、`contentView`、`closable`。遮罩 `bg-overlay`，卡片 `bg-surface` 圆角 12。 |
| RoomPopup | `Base/Popup/RoomPopup.swift` | 底部抽屉外壳（原稿 `.h5-popup`）：贴底面板 + 拖拽条、点遮罩 / 下拉关闭（`onDismiss(reason)`）、内容高度上限 90%、键盘让位。所有底部面板都用它。 |
| RoomToast | `Base/Toast/RoomToast.swift` | 挂窗口居中、自动顶掉上一条、任意线程转主线程、最多 3 行。 |
| RoomAvatar | `Base/Avatar/RoomAvatar.swift` | url 异步加载 + 首字母兜底 + 圆形裁剪。 |
| ErrorLocalized | `Base/Error/ErrorLocalized.swift` | 统一错误提示（当前直接展示 code + message）。 |
| RoomKitColors | `Base/Theme/RoomKitColors.swift` | `UIColor.roomKitXxx` 语义色，对齐 `room-next/base/tokens.css` 与 native 覆盖值；支持动态浅色 / 深色和蓝色品牌色，派生色为预计算 ARGB，不做运行时混色。 |
| RoomKitThemeController | `Base/Theme/RoomKitTheme.swift` | 内部三态控制器，默认 `system`；`light` / `dark` 只覆盖 RoomKit 根控制器、根视图和浮层，不主动修改宿主全局外观。普通 UIView 通过 keyed 关联绑定刷新，页面 / 模块根与独立浮层弱引用注册并统一遍历子树；嵌套独立根跳过，不重复刷新或重建会议状态。内部 `RoomKitThemeDidChange` 通知携带 `interfaceStyle`，供综合 App 自主刷新会议宿主；不暴露公开主题 API。 |
| RoomImageLoader / RoomKitResources / RoomParticipant+DisplayName / RoomRandomUtils / RoomLocalMediaUtils / RouterContext | `Base/Util/` | 工具与导航协议。 |

## 使用

```swift
import TUIRoomKit

let avatar = RoomAvatar()
avatar.url = "https://example.com/avatar.png"

RoomToast.show("已开启麦克风")
```

## 页面

页面遵循 `ios/room/PAGE_ARCHITECTURE.md`：VC + View 成对、View 业务闭环、SnapKit 布局、文案走 `RoomKitResources.localizedString`。

| 页面 | 文件 | 说明 |
|---|---|---|
| RoomHomeViewController / RoomHomeView | `Home/` | 会前首页（对应交互稿 room-next native `pre-home`）：Hi 行（头像 / 昵称 / 登录 chip）+ 双入口（快速会议 / 加入会议，点按经 `routerContext` push 对应页面）。登录态与昵称 / 头像由 View 订阅 `LoginStore.shared.state` 自闭环；动作出口 `onAvatarTapped` / `onLoginTapped`。本期不做日程与预定会议。 |
| HomeEntryCard | `Home/HomeEntryCard.swift` | 首页入口卡片（圆形渐变图标 + 标题），`Tone.create / .join` 自含图标与渐变配色。 |
| QuickStartViewController / QuickStartView | `QuickStart/` | 快速会议（交互稿 `data-sub="create"`）：会议名称（placeholder 取 `LoginStore` 昵称）+ 麦克风 / 扬声器 / 视频开关，提交调 `RoomStore.createAndJoinRoom`（随机 6 位 roomID），成功后按开关应用 `DeviceStore` 本地媒体并回传 `onEnterRoom(roomID)`；`isSubmitting` 防重 + 按钮 loading。 |
| JoinMeetingViewController / JoinMeetingView | `Join/` | 加入会议（交互稿 `data-sub="join"`）：会议号码（数字键盘、回车提交）+ 三开关，空号 toast 拦截，提交调 `RoomStore.joinRoom(.standard)`，成功后同上回传 `onEnterRoom(roomID)`。 |

## 组件

| 组件 | 文件 | 说明 |
|---|---|---|
| RouterContext | `Base/Util/RouterContext.swift` | View 唯一依赖的导航协议；`RouterContext where Self: UIViewController` 提供 push / pop / popToRoot 默认实现，VC 声明遵循即可。 |
| RoomFormCard / RoomFormRow / RoomFormSubmit | `PreRoom/` | 会前场景组件（场景件不放 base）。 会前表单组件：圆角 12 卡片（`bg-surface`，内边距 4/16）；56 高行（label 固定 88，输入框 15px / `fgSecondary` / 右对齐 / placeholder `fgTertiary`，开关行右对齐）；提交按钮 48 高、圆角 8、accent 底、15px 居中，按下 alpha 0.88。 |
| RoomRandomUtils | `Base/Util/RoomRandomUtils.swift` | 会议号生成（`generateRoomID(completion:)`：随机 6 位 + `getRoomInfo` 查重，重试 5 次仍重复则 `roomID-时间戳前6位`），页面不得各自写随机实现。 |
| RoomScreenShareButton | `InRoom/Features/ScreenShare/RoomScreenShareButton.swift` | 点击开始共享时依次检查房间权限、其他共享者、`screen_share` 功能黑名单与反诈确认；命中黑名单时提供联系我们入口。 |
| RoomLocalMediaUtils | `Base/Util/RoomLocalMediaUtils.swift` | 本地设备开启统一入口：`apply(roomID:isMicrophoneOn:isSpeakerOn:isCameraOn:)` 进房成功后把进房前开关同步到会中；`openMicrophone(roomID:completion:)`（权限 → `DeviceStore.openLocalMicrophone` → `unmuteMicrophone`）/ `openCamera(completion:)`（权限 → `openLocalCamera`）回传 `RoomDeviceOpenResult`（`.opened` / `.permissionDenied` / `.failed`，仅 `.failed` 由工具 toast）；`isPermissionDenied(_:)` 查系统权限是否被拒。`setAudioOutput(_:)` 切换声音输出（`.speaker` / `.earpiece` / `.mute`，SDK 无静音路由，静音 = 输出音量置 0 并记住原音量，状态见 `isAudioOutputMuted`），进房前扬声器开关「关」即静音。每次开启尝试结束发 `deviceOpenDidFinishNotification`，会中底栏据此刷新「无权限」角标。 |

## 主题

- 颜色跟随系统浅色 / 深色外观，品牌色固定为蓝色（`#0071E3`），不支持多品牌色切换；设置页不提供单独的「深色模式」开关。
- 颜色全部落在 `Base/Theme/RoomKitColors.swift` 的 `UIColor.roomKitXxx`，命名由设计稿 CSS 语义名转换为 `roomKit` + UpperCamelCase；动态色使用 `UIColor(dynamicProvider:)`，派生色（浅底、描边等）为预计算 ARGB，禁止在页面里写裸色值或运行时混色。
- `CALayer` / `CAGradientLayer` 使用颜色时按当前 trait 解析，并在 trait 变化时重新应用；固定媒体色与品牌色保持静态。
- 普通 View 使用 `RoomKitThemeController.bind` 保存弱引用刷新闭包；`MeetingView`、预约列表 / 编辑 / 详情 / 参会人、设置根以及 `RoomDialog`、`RoomPopup`、`RoomPopover`、`MeetingPasswordDialog` 只在挂载或显示期间注册。父根遍历跳过独立浮层根，离窗或关闭时注销；所有绑定闭包弱捕获，避免 ARC 持有环。
- 预约与设置刷新只更新快照、可见 Cell / Picker 行和复制成功态；字幕列表只更新可见 Cell 与空态样式，不通过 `reloadData()` 重建可见 Cell，也不触发滚动到底部。`MeetingView` 离窗时清理密码弹窗、字幕浮层及其订阅。
