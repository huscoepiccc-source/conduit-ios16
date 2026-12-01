# iOS 16 兼容清单

每一个 iOS 17+（及以上）API 的处理方式。**新增处理时必须在这里登记。**

处理方式：
- **Shim**：iOS 17+ 行为不变，iOS 16 有等价实现
- **降级**：iOS 16 能用，但效果差一些
- **禁用**：iOS 16 上不出现

## A. codemod 自动改写（`scripts/ios16/codemod.py`）

| 原 API（最低系统） | 改写为 | 处理 | iOS 16 行为 | 首次改写数 |
|---|---|---|---|---|
| `.onChange(of:initial:) { old, new in }` / `{ }`（17） | `.onChangeCompat(of:…)` | Shim | 用 iOS 14 的单参数版本，旧值靠 `[value]` 捕获取得 | 444 |
| `ContentUnavailableView`（17） | `ContentUnavailableViewCompat` | Shim | 图标 + 标题 + 描述 + 操作的仿制样式 | 41 |
| `.topBarTrailing` / `.topBarLeading`（17） | `…Compat` | Shim | `.navigationBarTrailing/Leading` | 45 |
| `.safeAreaPadding`（17） | `.safeAreaPaddingCompat` | 降级 | 普通 `padding` | 3 |
| `.scrollClipDisabled`（17） | `…Compat` | 降级 | 不生效（内容在滚动边缘被裁剪） | 2 |
| `.defaultScrollAnchor`（17） | `…Compat` | 降级 | 不生效（列表从顶部开始，聊天另有滚动逻辑） | 4 |
| `.scrollIndicatorsFlash`（17） | `…Compat` | 降级 | 不生效 | 1 |
| `.scrollTargetLayout`（17） | `…Compat` | 降级 | 不生效 | 3 |
| `.navigationDestination(item:)`（17） | `…Compat(item:)` | Shim | 用 `navigationDestination(isPresented:)` 实现 | 1 |
| `UnevenRoundedRectangle`（17） | `UnevenRoundedRectangleCompat` | Shim | 自绘 Path，效果相同 | 2 |
| `AVAudioApplication.*`（17） | `AudioApplicationCompat.*` | Shim / 降级 | 录音权限走 `AVAudioSession`；系统级输入静音不可用（通话内静音仍然有效） | 23 |
| `.onChange(` 跨行写法 `of:` 在下一行（17） | `.onChangeCompat(` | Shim | 同上 | 1 |
| `AccessibilityNotification.Announcement(…).post()`（17） | `AccessibilityAnnouncementCompat(…)` | Shim | `UIAccessibility.post(.announcement)`，效果相同 | 34 |
| `@Environment(\.dismissWindow)`（17） | `\.dismissWindowCompat` | 降级 | 调用时什么也不做（iPhone 只有一个窗口） | 2 |
| `CASpringAnimation(perceptualDuration:bounce:)`（17） | `CASpringAnimation.compat(…)` | Shim | 按同样公式换算刚度和阻尼 | 1 |

## B. 手工处理（带 `conduit-ios16:` 注释）

| 位置 | API | 处理 | iOS 16 行为 |
|---|---|---|---|
| `Conduit/Services/ChatState.swift` 等 6 个类 | `@Observable`（Observation，17） | 架构替换 | `ObservableObject` + `@Published`（D-005） |
| `Conduit/Services/AppState.swift` | — | 新增 `shownChatChanges` | 聊天状态的每次变化都作为 AppState 的变化发布 |
| `Conduit/Views/Components/ComposerUpdates.swift` | `withObservationTracking`（17） | 移除 | 依靠 AppState 的 objectWillChange 订阅 |
| `Conduit/Views/ProfilePickerSheet.swift` `ProfileAvatarView` | 隐式观察 `BotFaceDirectory.shared` | `@ObservedObject` | 一样 |
| Kanban、Capabilities、Login、HostedApps 视图 | `@Environment(X.self)`、`@Bindable`、`@State` 持有对象 | `@EnvironmentObject` / `@ObservedObject` / `@StateObject` | 一样 |
| `Conduit/Views/V2/V2BotsHome.swift` `BotsHomeGesturesTip` | TipKit（17） | 禁用 | 不显示 Bots 首页手势提示（`project.yml` 弱链接 TipKit） |
| `Conduit/ConduitApp.swift` | `Tips.configure()` | 禁用 | 不调用 |
| `Conduit/Location/LocationBackgroundMonitor.swift` | `CLMonitor`（17） | Shim | 已保存地点改用 `CLCircularRegion` 区域监控（进入/离开事件） |
| `Conduit/Location/PulseSpotWatcher.swift` | `CLMonitor`（17） | 禁用 | Pulse 的“路过商店”提醒不工作（测试版功能） |
| `Conduit/Cards/RichCardViews.swift` 地点地图 | `Map(initialPosition:selection:)`、`Marker`、`MapPolyline`、`mapControls`（17） | 降级 | 旧版 `Map` + 可点选的图钉；**没有路线线条和地图控件** |
| `Conduit/Cards/RichCardViews.swift` 地点横滑 | `.scrollTargetBehavior(.viewAligned)`（17） | 降级 | 没有吸附 |
| `Conduit/Views/LocationSettingsViews.swift` 地点编辑 | `Map(position:)`、`MapCircle`、`MapCameraPosition`（17） | 降级 | 旧版 `Map` + 红色图钉，**不画半径圆** |
| `Conduit/Views/KanbanViews.swift` | `.scrollTargetBehavior(.paging/.viewAligned)`、`.scrollPosition(id:)`（17） | 降级 | 列不吸附；折叠/展开时不自动保持当前列 |
| `ComposerBar.swift`、`GroupRoomComposer.swift`、`ChatCards.swift`、`V2BotsHome.swift` | `.symbolEffect`、`.contentTransition(.symbolEffect)`（17） | 禁用 | 图标没有脉冲/弹跳/替换动画 |
| `Conduit/Views/ModelPickerView.swift` | `.onKeyPress`、`KeyPress.Result`（17） | 禁用 | 外接键盘的方向键/Esc 不能操作模型搜索 |
| `ConduitWidgets/LauncherWidgets.swift` | `AppIntentConfiguration`、`AppIntentTimelineProvider`、`WidgetConfigurationIntent`（17） | 禁用 | 启动器小组件（Native / Conduit-chan）不提供（M4 计划做静态版） |
| `ConduitWidgets/PulseWidget.swift` | `Button(intent:)`（17） | 降级 | Pulse 小组件只读；点击打开 Conduit |
| `ConduitWidgets/*` | `.containerBackground(for: .widget)`（17） | Shim | `.widgetBackgroundCompat()` → 系统背景色 |
| `Shared/Widgets/PulseWidgetIntents.swift` | `LiveActivityIntent`（17） | 禁用 | 见上 |
| `Shared/Widgets/WidgetConfiguration.swift` | `WidgetConfigurationIntent`、`IntentParameterDependency`（17） | 禁用 | 见上 |
| `Conduit/Theme.swift` | 自定义 UIKit trait `ConduitAccentTrait`、`traitOverrides`、`UITraitBridgedEnvironmentKey`、`registerForTraitChanges`（17） | Shim / 降级 | 主题色从全局 `ConduitAccentFallback.current` 读取；切换主题色后，已画好的界面要到下次重绘才更新 |
| `Conduit/Views/Components/MarkdownText.swift`、`SelectableTextCanvas.swift` | `registerForTraitChanges`（17） | Shim | 覆写 `traitCollectionDidChange`（只在 iOS 16 上处理） |
| `ConduitWidgets/PulseWidget.swift` | `.invalidatableContent()`（17） | 禁用 | 不生效 |
| `Conduit/Cards/RichCardViews.swift` | `LookAroundPreview`（17） | 禁用 | 地点卡片不显示街景预览 |
| `Conduit/Cards/RichInfoCardViews.swift` | Charts `SectorMark`（17） | Shim | 用 Canvas 画相同的环形图 |
| `Conduit/CarPlay/CarPlayVoiceCoordinator.swift` | `CPTabBarTemplate.select`（17） | 降级 | CarPlay 不会自动切换标签 |
| `Conduit/Phone/EventKitPhoneSource.swift` | `requestFullAccessToEvents` 等、`.fullAccess`/`.writeOnly`（17） | Shim | 用 `requestAccess(to:)`；iOS 16 只有“完全访问”一种，没有“仅写入” |
| `Conduit/Services/DashboardTicketBridge.swift` | `WKWebsiteDataStore(forIdentifier:)`（17） | 降级 | 所有面板共用默认的网页数据存储；退出一个面板会清掉全部面板的网页 Cookie |
| `Conduit/Services/LivingPortrait.swift` | `VNGenerateForegroundInstanceMaskRequest`（17） | 禁用 | “让静态头像动起来”不能抠出主体 |
| `Conduit/Views/BotRosterView.swift` | `withAnimation(…completion:)`（17） | Shim | `withAnimationCompat`：0.5 秒后调用完成回调 |
| `Conduit/Views/Components/MarkdownText.swift` | `URL(string:encodingInvalidCharacters:)`（17） | Shim | iOS 16 的 `URL(string:)` 本来就是严格的 |
| `Conduit/Views/Components/ReturnKeyTextView.swift` | `inlinePredictionType`（17） | 禁用 | 没有行内输入预测（iOS 16 本来就没有） |
| `Conduit/Voice/IPhoneVoices.swift` 等 | `availableVoicesDidChangeNotification`、`voiceTraits`（17） | 降级 | 新装的语音要重新打开设置页才出现；不过滤“趣味语音” |
| `ConduitWidgets/HermesTurnLiveActivity.swift` | `Text` 拼接里的 `.foregroundStyle`（17） | Shim | `.foregroundColor` |
| `Conduit/AppShortcuts.xcstrings` | App Shortcuts 用 String Catalog（17） | Shim | `project.yml` 排除；`scripts/ios16/appshortcuts_strings.py` 生成 `Conduit/AppShortcutsLegacy/*.lproj/AppShortcuts.strings`（14 种语言），**上游改了 Siri 短语后要重跑** |
| `project.yml` | Watch 应用 | 禁用 | 不嵌入（D-003） |

## C. 已由上游自己做了 `#available` 判断的（无需改动）

上游原本最低是 17，所以 18/26/27 的 API 已经带了 `#available(iOS 18/26/27, *)`。iOS 16 会自然走 `else` 分支。例如：`onScrollGeometryChange`、`onScrollPhaseChange`、Image Playground、Liquid Glass、ControlWidget、AlarmKit、FoundationModels。

## D. 待编译器确认（M1）

`grep` 扫描找不全的类别，第一次云端编译后补进上表：

- `Text` 拼接里的 `.foregroundStyle`（返回 `Text` 的版本是 17+）
- `Image(.资源名)` / `Color(.资源名)` 生成的资源符号（`ImageResource` 是 17+）
- `.animation(_:body:)`、`withAnimation(…completion:)`
- `@Entry`、`#Preview` 宏（编译期，通常没问题）
- AppIntents 在 17 新增的协议和属性
- `String(localized:)` 的新重载、`LocalizedStringResource` 用法
- Swift 并发 API（`AsyncStream.makeStream` 等，多数已回移植）
- 其他 `@available(iOS 17` 注解的上游类型

运行 `python scripts/ios16/scan_ios17.py` 可以得到一份候选列表供人工复核。
