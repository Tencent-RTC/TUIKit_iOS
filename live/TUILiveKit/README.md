# TUILiveKit for iOS

UIKit live streaming components backed directly by AtomicXCore.

## Requirements

- iOS 14+
- Swift 5
- AtomicXCore 5.2.0 (or a compatible local source build)
- Host app must declare the `audio` background mode (`UIBackgroundModes` → `audio`, i.e. Target → Signing & Capabilities → Background Modes → Audio, AirPlay, and Picture in Picture). Without it iOS suspends the app and its audio session when the app leaves the foreground, so the audience stops hearing the room even though the component never stops playback. This applies to plain viewing and to being on a CoGuest seat; while on a seat the component still mutes the local microphone on background and restores it on foreground, which is independent of the downlink.

## Public entry points

```swift
let listView = LiveListView(liveID: "live_001")
let pusherView = PusherView(liveID: "live_001")
listView.onClose = {
    // Pop or dismiss the audience view controller.
}
pusherView.onExit = {
    // Pop or dismiss the host view controller.
}
```

`LiveListView` is the public audience entry: a vertical paging feed container aligned with the Android `livelistview`. Each feed cell renders a single live room through the internal `PlayerView`, aligned with the Android `playerview`. The two-column grid selection list lives in the `ios/application` host app, not in the component library.

`FloatingPlayerManager` provides the iOS hybrid mini-player (scheme C): in the foreground it shows an in-app 120×180 floating `UIWindow` and rebinds the same `AtomicPlayer` to a dedicated `AtomicLiveView`; when the app enters the background it hides that window and enables SDK system Picture-in-Picture through `enableAdvancedFeature(key: "enablePictureInPicture", value: ...)`. Host apps call `bindNavigation(_:makePlayerViewController:isAvailable:)` once, use `enterPlayerPage(_:autoEnterRoom:)` for list entry, and can query `isFloating(liveID:)` or register `addFloatingDismissListener` to suppress and later resume preview playback for the same `liveID`. `enterFloatingView(player:liveID:hostUserID:isPlaying:isJoinedChannel:onHandedOver:)` is public like Android's `FloatingPlayerManager.enterFloatingView`. It retains the `AtomicPlayer` and playback/channel state in a module-internal `FloatingSession`, invokes `onHandedOver` synchronously before popping the original page, and does not retain the original controller, render view or UI callbacks. The old controller and its view tree can therefore deallocate after the pop transition. Tapping the mini-window invokes the page factory with a new `PlayerPageRoute` carrying `restoreID`, creating a new controller. Player initialization calls `getAtomicPlayer(liveID:onRestored:)` to claim the same player once after validating the live ID, restoring phase and account. Like Android, the Feed does not pass restoration tokens or retain floating room snapshots, and cells use the normal preview mute/start and room-entry flow; restored playing/joined state prevents duplicate SDK start/join. Rendering is rebound to the new `videoView.coreView` on window attachment. The route's `restoreID` is only used to isolate unclaimed-cleanup callbacks, not to claim the player. `PlayerView` gains no public floating API. Clicking a grid or homepage preview item for the floating live ID uses the normal `enterPlayerPage` path: the host first pauses preview playback, the manager releases the mini-window session, and a new auto-entering page starts playback normally. This is distinct from tapping the mini-window itself, which claims the existing player. Dismiss notifications are dispatched asynchronously on the main queue so navigation can deactivate the preview before listeners attempt to resume it. `releaseUnclaimed(restoreID:)` stops an unclaimed restoration on page exit or transition completion; successful claims do not emit a dismiss event. The session observes live end/kick-out and account invalidation independently of the old page. `PlayerViewController(route:)` lives in `Player/Floating` and mirrors Android `PlayerActivity`: it owns `LiveListView(liveID:autoEnterRoom:)`, fetches data through `LiveListStore.shared`, handles close/login/screen-awake state. The in-room bottom bar places a “More” button before Like; it opens `MorePanel`, a `BottomSheetView` with the Android-aligned quality and mini-player items. The mini-player item dismisses that panel before `enterFloatingView(...)` transfers rendering; only closing the mini-window or `release()` stops playback and leaves the room. The SDK PiP canvas uses the provided 1280×720 configuration and the host live owner user ID as `regions[].userId`; device behavior of SDK PiP is owned by the SDK and is not claimed by this component.

### Optional preparation header and title

`PusherView` and `VoiceLoungeView(mode: .create(liveID:))` accept an optional `prepareAccessoryView: UIView?` and an editable `prepareTitle: String`. Both properties are main-thread UI inputs; they do not apply to the voice audience `.join` mode. The accessory defaults to `nil`; it occupies a 48-point-high area beside the existing close button, with 60-point horizontal safe-area insets. The component lays it out inside its preparation content, below settings overlays, and hides it with the preparation controls (including the video countdown). The host owns the view's content and actions; TUILiveKit does not define broadcast-type options or routing.

```swift
let video = PusherView(liveID: "live_001")
video.prepareAccessoryView = hostTypeSelector
video.prepareTitle = sharedTitle
video.onExit = { /* Pop or dismiss the host controller. */ }
```

To switch components, end editing, read `prepareTitle`, then unmount and discard the old component before creating the new one. Assign the shared title and accessory before mounting the replacement. The title follows the existing 100 UTF-8 byte limit; setters apply only in editable preparation, not while counting down, living, or after release. `VoiceLoungeView` uses `onClose` for exit. Removed host components release their sessions and must not be reused. Keep only one mounted host at a time; do not cache two active camera/microphone sessions. Beauty preferences and other settings retain their component-owned behavior; no host-side settings snapshot is required. These embedding APIs currently apply to iOS; other platform entry points are unchanged.

LiveList and Pusher have their first AtomicXCore call chains connected. LiveList and Player share a cancellable, memory-cached image loader for live covers and avatars. The iOS test integration app is `ios/application`, aligned with the other platforms' `application` directory.

Pusher provides the local UI flow Prepare (including its internal 3 / 2 / 1 Countdown) → Living → Summary. Entering Pusher requests camera and microphone access and opens local devices through `DeviceStore`. Countdown completion advances the UI to Living and calls `AtomicPusher.startPush`. If the start request fails before the first successful connection, Pusher returns to Prepare, shows the error, and retains the title draft, cover, settings, and existing preview without stopping or releasing the SDK again. Errors after a successful connection do not trigger this rollback. Empty live IDs or IDs exceeding 48 UTF-8 bytes stay in Prepare with an error. Ending calls `AtomicPusher.stopPush`, waits for `liveEnded`, then displays Summary and cleans up. Safe retries while an old SDK destroy request is still pending require the [SDK session isolation fix](../../../docs/live/ATOMIC_PUSHER_START_FAILURE_SDK_FIX.md).

The root view binds `AtomicLiveView` to `AtomicPusher.shared`. Push statistics come from `PusherState`; audio sample rate still comes from `LiveSeatStore`. Once connected, the host sets application-based seating and applies the selected CoGuest layout. Server endings and kick events stop local activity and display a localized reason in Summary; repeated or late events cannot settle the same session twice. Summary reads the current session’s `AtomicPusher.liveEnded.summary`. After a local stop, the event subscription stays active until final statistics arrive or the view exits. Missing statistics display `--`; local time is not used as a fallback.

Account kick notifications also end an active host session. The access app defers its login navigation while the host reads Summary and returns to login through the existing `onExit` callback. Other host apps should coordinate their account navigation similarly. A kick during Prepare exits through `onExit` immediately.

In Prepare, tapping the cover opens a built-in picker for five fixed network covers (`live_cover1.png` through `live_cover5.png`). The selected URL is kept for the current `PusherView` instance and supplied as both `PusherInfo.coverURL` and `PusherInfo.backgroundURL` when starting the live stream. This flow does not access the photo library, upload media, persist a selection, or require host configuration.

The Living CoGuest panel subscribes to AtomicXCore `CoGuestStore` and supports seat-layout updates, accepting applications, inviting or cancelling invitations, ending an audience connection, and rendering CoGuest seats through `AtomicLiveViewChangeAdapter` creation/update callbacks.

The Pusher audience list and its management drawer live under `Pusher/Living/Audience`. `PusherLivingView` owns the room-scoped audience feature store, so viewer state, refresh, IM follow/unfollow, AtomicXCore comment mute/unmute, and removal stay inside the Living feature instead of passing through the root Pusher state. These are Pusher-only capabilities; Player keeps its separate audience list implementation.

Pusher Living receives gifts from AtomicXCore `GiftStore`. `BarrageStreamView` privately owns `BarrageUIStore` and `BarrageGiftNoticeView`. The notice view subscribes directly to gift events and displays a two-channel normal entry keyed by sender ID, gift ID, and the applicable receiver. `iconURL` supplies the gift image; supported `.svga` and `.mp4` values in `resourceURL` additionally play through one serial effect channel. SVGA and packed Alpha MP4 share a canvas filling the gift overlay; the Kit preserves AspectFit for SVGA and AspectFill with right-side Alpha for MP4. The private Store settles one local `LiveGiftBarrage` per combo two seconds after the last event and appends it to the comment timeline. Pending combos are discarded on pause, clean screen, backgrounding or leaving; restoring collection only accepts new events. Gift barrages are never encoded or sent as custom messages. Local and remote gifts are both presented only after an AtomicXCore receive event; a successful send callback does not produce an immediate or fallback local presentation. The live status panel and Summary use SDK statistics; no separate gift statistics are accumulated in the UI. Pusher does not expose a gift-sending panel.

Portrait and landscape each own a reusable `GiftSendPanelView`. Video rooms call `show` to mount it in the caller’s window and `dismiss` to detach it. VoiceLounge keeps its embedded panel and calls `present`. The panel manages the catalog, sends and floating combos. Closing the sheet for an advanced gift keeps the combo active until dismissal or expiry. Both video roles rely on SDK receipt events for display. `BarrageStreamView` positions `AudienceWelcomeView` and the two `BarrageGiftNoticeView` lanes above the scrolling messages. Only the message list follows the keyboard. `AudienceWelcomeView` subscribes directly to `LiveAudienceStore`, `BarrageGiftNoticeView` subscribes directly to `GiftStore`, and `Common/Gift/Display/GiftDisplayView` only creates and manages the full-screen advanced-effect player. See [gift file responsibilities](../CODE_MAP.md#礼物).

The active Player feed item joins its live room and leaves it when switching items or leaving the screen. It provides the first complete audience flow skeleton: vertical paging between live rooms, comments, gifts, likes, audience count, a More entry, interactive right-swipe clean screen with left-swipe restore, and `onClose` for returning to the host list. Comment, gift, like, and audience data use AtomicXCore stores; the current skeleton intentionally does not claim final Ardot visual parity. Its CoGuest flow supports voice/video applications, cancelling an application, accepting or rejecting a host invitation, microphone and camera control, collapsing the control bar, disconnecting, and cleanup after kicks or live-room termination. The next feed item is muted-preloaded through the playback layer; a product Preview page is not implemented yet.

Player and Pusher comment composers include a light 62-emoji panel with keyboard switching, mixed text/image editing, and whole-emoji deletion. The Player comment capsule also provides a direct emoji entry that opens the panel without first presenting the system keyboard. The panel provides page-down, delete, and send controls. Its bottom gradient covers the safe area and prevents touches in the control background from reaching the emoji list. Received messages render the same built-in emoji. Emoji continue through the existing AtomicXCore text-message API and require no additional host API or integration; unknown encoded values remain visible as text.

The current Prepare and Countdown visuals follow the structured nodes in the Ardot file “LiveKit视觉交互”. Countdown is an internal Prepare subflow, so its visual component lives under `Pusher/Prepare`; the other Pusher-specific phase views live under `Pusher/Living` and `Pusher/Summary`, while the cross-phase video layer lives under `Pusher/Video`. Content shared by the Prepare and Living "more" drawers lives under `Pusher/Settings`. Directory names must match what they actually hold, so capabilities with a single owner normally stay in the owner's directory; `Common/Gift/Send` is the explicit temporary exception described above. Bottom drawers using `Common/Theme/BottomSheetView` share its dimming layer, sheet background, height constraint and slide animations; the gift-sending panel retains its existing presentation implementation.

The Pusher interaction entry opens the host connection candidate list. It supports directed invitations, cancellation, accepting or declining incoming invitations, additional invitations during a connection, and leaving a connection. Incoming invitations show a 10-second response countdown. Candidate groups use IM follow relationships, while connection state and video layouts come from AtomicXCore `CoHostStore` and `AtomicLiveView`. Follow queries require the corresponding IM capability. Current validation status is tracked in the [iOS task plan](../../../docs/task/ios/pusher-cohost-plan.md).

Pusher CoGuest and CoHost entries are mutually exclusive. Connected audience seats disable new CoHost requests and automatically reject incoming CoHost invitations; an active host connection disables CoGuest and automatically rejects pending and newly received CoGuest applications. If both connection states occur abnormally, the CoHost management and exit entry remains available.

The initial candidate list also displays a random connection card with an animated radar preview. Tapping its button shows a toast saying that random connection is under development; matchmaking is not connected. Its animation stops when the card is out of view, the drawer closes, or the app enters the background, and uses static avatars when Reduce Motion is enabled. During a host connection, the duration appears in a full-width fading scrim immediately above the SDK video seats.

## Landscape gift animation configuration

`GiftDisplayConfig.isLandscapeGiftAnimationEnabled` defaults to `false`. After importing `TUILiveKit`, set it to `true` on the main actor to enable SVGA and MP4 effects while the audience player is in landscape. The setting is process-wide and changes apply to mounted gift displays; disabling in landscape hides gift receipt notices, stops the current effect and clears both notice and effect queues, including prepared effects. Re-enabling or returning to portrait accepts only new gifts and invalidates old queued callbacks. Portrait playback and gift barrage comments are unaffected. The three entry point APIs remain unchanged. MP4 still requires the optional plugin and a valid license described below.

## Optional MP4 plugin (SwiftPM)

TUILiveKit and TCGiftPlayerKit do not depend on TCEffectPlayerKit. Apps that need transparent MP4 gifts explicitly add and link the `TCEffectPlayerKit` product, keep `$(inherited) -ObjC` in Other Linker Flags for Debug and Release, and configure the license. The plugin registers automatically through Objective-C `+load`; AppDelegate needs no plugin import or registration call. See [Gift Kit integration](../TCGiftPlayerKit/README.md#swiftpm). Without the plugin, MP4 effects do not play and Live advances to the next queued gift; SVGA and gift receipt notices remain available. The sample apps explicitly integrate the plugin.

## Local CocoaPods integration

```ruby
pod 'AtomicXCore', '5.2.0'
pod 'TEBeautyKit/S1-07', :podspec => 'https://mediacloud-76607.gzc.vod.tencent-cloud.com/TencentEffect/iOS/TEBeautyKit/4.2.0.21/TEBeautyKit.podspec'
pod 'TencentEffect_S1-07', '4.3.0.25'
pod 'TEBeautyKitWrapper', :path => '/path/to/atomic_uikit/ios/TEBeautyKit'
pod 'TCGiftPlayerKit/Beauty', :path => '/path/to/atomic_uikit/ios/live/TCGiftPlayerKit'
pod 'TCEffectPlayerKit/Beauty', :path => '/path/to/atomic_uikit/ios/TCEffectPlayerKit'
pod 'TCMediaX', :podspec => 'https://mediacloud-76607.gzc.vod.tencent-cloud.com/MediaX/iOS/podspec/release/3.3/3.3.256/TCMediaX.podspec'
pod 'TCEffectPlayer', :podspec => 'https://mediacloud-76607.gzc.vod.tencent-cloud.com/MediaX/iOS/podspec/release/3.3/3.3.256/TCEffectPlayer.podspec'
pod 'TUILiveKit', :path => '/path/to/atomic_uikit/ios/live/TUILiveKit'
```

`TCGiftPlayerKit` lives under `ios/live/TCGiftPlayerKit`, alongside `TUILiveKit`, because it serves the Live product; test integration lives in `ios/application`. `TUILiveKit` depends on `TCGiftPlayerKit/Core` and calls one typed gift player for both formats. Select one integration:

- `TCGiftPlayerKit/Beauty` (shown above for CocoaPods hosts): SVGA plus MP4 through `TCEffectPlayerKit/Beauty`, with `TEBeautyKit/S1-07` 4.2.0.21 and `TEBeautyKitWrapper`. TencentEffect supplies the license framework; do not also install the standalone `YTCommonXMagic` Pod or the Default subspec. The wrapper remains at `ios/TEBeautyKit`.
- `TCGiftPlayerKit/Default`: SVGA plus MP4 through `TCEffectPlayerKit/Default` for hosts without the advanced beauty SDK. Select Default for both player Kit Pods, omit both beauty Pods and specify the standalone MediaX `YTCommonXMagic` 1.3.1 podspec: `https://mediacloud-76607.gzc.vod.tencent-cloud.com/MediaX/iOS/podspec/release/YTCommonXMagic_1.3.1/YTCommonXMagic.podspec`. The public package with the same name lacks the required `TELicenseCheck` symbol. Never select both Default and Beauty.
- `TCGiftPlayerKit/Core`: SVGA only, without the MP4 SDK or its license package. MP4 playback reports failure and Live continues to the next gift.

`TCEffectPlayerKit` retains its independent MP4 SDK adapter and TUICore services under `ios/TCEffectPlayerKit`; it does not depend on the Gift Kit. `TCGiftPlayerKit` delegates MP4 playback to those services. With local Pods, declare both Kit paths and match their Default or Beauty subspecs, as shown above. Core-only integrations omit `TCEffectPlayerKit` and the MP4 SDK/license Pods.

Initialize the selected beauty and gift-player integrations in the host before playback; keep credentials in the host application:

```swift
import TCGiftPlayerKit
import TEBeautyKitWrapper // Only for the Beauty combination.

TUIBeautyKit.initialize(licenseUrl: effectLicenseURL, licenseKey: effectLicenseKey)
TCGiftPlayer.configureLicense(url: effectLicenseURL, key: effectLicenseKey)
```

The same `giftPlayer.play` / `stop` interface handles SVGA and MP4. Preparation, download caching, format selection and MP4 authorization retries are internal to the Kit; Live owns gift order, next-item prefetch and its 30-second preparation/playback deadlines. There is no pause/resume API. Host-live pause, clean screen, backgrounding and leaving the room stop the current effect and discard pending effects; restoring presentation does not resume old animations. See the [Kit API](../TCGiftPlayerKit/README.md) for direct use and cancellable prefetch.

Hosts using the Beauty combination initialize `TUIBeautyKit` and `TCGiftPlayer` with their own credentials; hosts choosing Default or Core without beauty omit the wrapper import and initialization. `TEBeautyKitWrapper` supplies the SDK panel and frame-processing services. Live uses `TRTCCloud.sharedInstance()` internally for camera preprocessing while AtomicXCore retains camera and streaming ownership. The panel uses a 250pt layout, unretained pixelBuffer service and SDK default comparison/segmentation content. Advanced parameters are not persisted per sdkAppID/userID. Base beauty is disabled after advanced processing becomes ready and restored when the service or callback registration is unavailable. See [advanced beauty integration](../../TEBeautyKit/README.md) for CocoaPods dependencies and required main-bundle resources.

SVGA uses the Kit’s Swift + Metal renderer; CocoaPods builds read shaders from `TCGiftPlayerKitBundle`, while the SwiftPM `binaryTarget` embeds them in the binary. No SVGAPlayer Pod is required. It supports SVGA 2.x bitmap animation and matte masks, but not SVGA 1.x JSON, embedded audio, vector shapes or clipPath.

The host application must provide camera and microphone usage descriptions and complete AtomicXCore login before creating live components. `ios/application` uses the same local `GenerateTestUserSig` pattern as the Android host app and automatically logs in with locally filled debug values. Client-side SECRETKEY is for SDK smoke testing only and must not be shipped in production.

## Localization

TUILiveKit currently provides English and Simplified Chinese in its own `TUILiveKitBundle`. Component text follows the system language or the per-app language selected in iOS Settings; the host application does not need to copy TUILiveKit strings into `Bundle.main`. Unsupported languages fall back to the bundle's English development localization. Runtime language switching is not part of the current public API.

### Override component text

Add `TUILiveKitLocalized.strings` to the host **App target**, localized in directories such as `en.lproj` and `zh-Hans.lproj`. Ensure the file is included in the App's resources. Only include keys you want to replace; existing keys are listed in [English resources](Resources/en.lproj/Localizable.strings) and [Simplified Chinese resources](Resources/zh-Hans.lproj/Localizable.strings).

For example, `en.lproj/TUILiveKitLocalized.strings` can contain:

```strings
"tuilivekit.player.coguest.apply" = "Request to join";
"tuilivekit.player.coguest.voice" = "Join with audio";
"tuilivekit.player.coguest.video" = "Join with video";
```

For each key, TUILiveKit first reads the host App's `TUILiveKitLocalized` table using iOS Bundle localization rules. If that table does not resolve the key, it falls back to the component's `Localizable` table, then to the key itself. An explicitly empty string is a valid override. Without an override file, built-in text remains unchanged. Configure the override file for the languages supported by your App; language selection and language fallback follow each bundle's standard rules.

`localizedFormat` uses the same lookup. Preserve the number and types of format arguments such as `%@` and `%ld` in replacement text. Overrides apply to component text routed through `LiveKitResources`; SDK-provided gift names and error messages are outside this mechanism. No initialization call or Pod resource edits are needed. This does not add runtime language switching or refresh text already displayed on screen.

Gift catalog names still come from AtomicXCore. The internal `LiveKitResources.giftLanguageCode` centralizes the existing App-language mapping to `zh-Hans`, `zh-Hant` or `en` for gift sending, display and barrage subscriptions; this does not add translated gift-name resources or a host configuration API.

See `../CODE_MAP.md` for the current directory map, entry call chains, state ownership, and unfinished boundaries.

The Pusher simulation console and `isDebugSimulationEnabled` extension have been removed. Remove that configuration from host applications.

## Unified Toast

All iOS component and `ios/application` Toast messages use the same window-centered presentation:

```swift
import TUILiveKit

LiveToast.show("提示文案")
LiveToast.show("需要更长时间阅读的提示", duration: 3)
```

The method accepts calls from any thread and performs UIKit work on the main queue. It uses the sole foreground-active scene's visible normal key window, centers the brand-blue Toast, wraps long text within safe-area margins, replaces the existing Toast in that window, and dismisses it after two seconds by default. Empty text is ignored; invalid durations fall back to two seconds. The Toast does not intercept touches and is removed when its scene becomes inactive. No window or an ambiguous foreground scene causes the message to be discarded rather than queued for another page.

Multi-window hosts should explicitly select their scene with `LiveToast.show("提示", in: windowScene)`. This argument selects a scene, never a layout container. Business code remains responsible for ignoring stale callbacks. If a message must disappear when its originating flow ends, retain the optional presentation handle and call `dismiss()`; this only removes that presentation and cannot remove a newer replacement:

```swift
let toast = LiveToast.show("提示文案")
// When leaving the flow:
toast.dismiss()
```

`LiveToastView` is a private drawing implementation. Callers must not create separate Toast labels, layout constraints, animations, or dismissal timers.
