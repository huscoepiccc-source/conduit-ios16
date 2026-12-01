# iOS 16 移植手册：把上游 Hermes Conduit 改成能在 iOS 16.6.1 上运行

> **适用场景**：上游（kaishi00/hermes-conduit）更新以后，你要把新代码继续改成 iOS 16.4+ 能编译、能运行的版本。
> **配套文件**：[iOS16兼容清单.md](iOS16兼容清单.md)（已处理的每一处，“账本”）· [上游同步.md](上游同步.md)（git 操作步骤）· [工具链.md](工具链.md)（编译打包）。
> 本手册讲**为什么**和**怎么判断、怎么改**；兼容清单记**改了哪里**。

---

## 目录

1. [先懂原理：iOS 版本兼容到底在兼容什么](#1-先懂原理)
2. [总体方法：三层策略与决策树](#2-总体方法)
3. [API 改法大全（按类别）](#3-api-改法大全)
4. [代码模式库（可直接套用的写法）](#4-代码模式库)
5. [Observation 迁移详解（最难的一块）](#5-observation-迁移详解)
6. [工程配置（project.yml）](#6-工程配置)
7. [编译错误诊断手册](#7-编译错误诊断手册)
8. [运行时问题诊断](#8-运行时问题诊断)
9. [上游更新后的完整工作流](#9-上游更新后的完整工作流)
10. [如何新增 codemod 规则](#10-如何新增-codemod-规则)
11. [自查清单](#11-自查清单)
12. [附录：iOS 17/18 常见 API 速查](#12-附录)

---

## 1. 先懂原理

### 1.1 三个“版本”

| 概念 | 在哪设置 | 本项目取值 | 含义 |
|---|---|---|---|
| **SDK 版本** | 由 Xcode 决定 | iOS 27（Xcode 27） | 编译时“能看见”哪些 API |
| **部署目标**（Deployment Target） | `project.yml` 的 `deploymentTarget` | **16.4** | 应用承诺能运行的最低系统 |
| **运行系统** | 手机 | 16.6.1 | 实际运行环境 |

关键：**用新 SDK 编译、部署到旧系统，是 Apple 官方支持的做法。** 上游本来就是用 iOS 27 SDK 部署到 iOS 17。我们只是把部署目标从 17 降到 16.4。

### 1.2 编译器怎么帮你找问题

每个系统 API 在 SDK 里都标了 `@available(iOS 17.0, *)` 这样的注解。部署目标降到 16.4 以后，编译器会检查每次调用：

- 如果调用的 API 要求 17.0，而调用处不在 `if #available(iOS 17.0, *)` 里，也不在一个标了 `@available(iOS 17.0, *)` 的函数或类型里，**就报编译错误**：
  `'X' is only available in iOS 17.0 or newer`

所以**编译器是最可靠的检查工具**。`grep` 和 `scan_ios17.py` 只能估个大概，最终以编译结果为准。

### 1.3 编译期之外的三类坑（编译器查不出来）

1. **框架链接**：`import TipKit` 会让二进制强链接 `TipKit.framework`。iOS 16 上没有这个框架，**一启动就闪退**（dyld: Library not loaded）。通常链接器发现用到的符号全都需要更高系统时，会自动改成弱链接；保险起见，iOS 17+ 才有的框架都在 `project.yml` 里显式写 `weak: true`。
2. **行为差异**：同一个 API 在 16 和 17 上行为不同（比如 `onChange` 的触发时机、`ScrollView` 的布局细节）。只能靠真机测试发现。
3. **隐式依赖新框架的机制**：比如 `@Observable`。SwiftUI 17 会**自动**追踪 body 里读过的属性；iOS 16 的 SwiftUI 不认识它，**编译能过（如果框架可用），但界面不会刷新**。所以 Observation 必须整体替换，见第 5 节。

### 1.4 `#available` 与 `@available`

```swift
// 运行时判断：分支里可以调用 17+ API
if #available(iOS 17.0, *) {
    view.symbolEffect(.pulse)
} else {
    view            // iOS 16 的降级
}

// 反向判断（Swift 5.6+）
if #unavailable(iOS 17.0) { /* 只在 iOS 16 执行 */ }

// 声明级：整个函数或类型只在 17+ 存在，调用方必须先判断
@available(iOS 17.0, *)
func makeTip() -> some Tip { … }
```

`guard #available(iOS 17.0, *) else { 降级; return }` 也很常用。

---

## 2. 总体方法

### 2.1 三层策略

| 层 | 什么时候用 | 做法 | 维护成本 |
|---|---|---|---|
| **A. codemod + shim** | 同一种写法在上游出现**很多次**，而且调用形状固定 | 在 `Shared/Compat/` 写一个 `XxxCompat` 包装（17+ 调原生，16 走替代实现），在 `codemod.py` 里加一条改写规则 | **最低**：上游新代码合并后，重跑脚本就自动改好 |
| **B. 原地 `#available`** | 少量（< 5 处）、每处语义不同 | 用 `if #available` 或 `compatModify` 包起来，写 `// conduit-ios16:` 注释 | 中：合并冲突时要手工处理 |
| **C. 架构替换** | 整套机制在 iOS 16 上不存在 | 换实现（Observation → ObservableObject） | 高：上游改这些文件时要仔细合并 |

### 2.2 决策树

```
编译器报：'X' is only available in iOS 17.0 or newer
│
├─ X 是一个独立的视图修饰符或类型，上游用了 ≥5 次？
│     └─ 是 → A：写 shim + codemod 规则（第 10 节）
│
├─ X 的结果是存储属性的类型？（@State var p: MapCameraPosition）
│     └─ 是 → 模式 4.4：换成 16 也有的类型，或者用 AnyObject? 存储
│
├─ X 所在的整个类型或函数都是围绕 17+ 功能写的？（TipKit 的 Tip、小组件配置意图）
│     └─ 是 → 给这个类型或函数加 @available(iOS 17.0, *)，在调用处用 #available 包起来（模式 4.5）
│
├─ X 是视图链中间的一个修饰符？
│     └─ 是 → compatModify（模式 4.1）
│
├─ X 是一个系统服务？（CLMonitor、AVAudioApplication）
│     └─ 是 → 找 iOS 16 的老 API 做等价实现（CLCircularRegion、AVAudioSession）
│
└─ 找不到等价实现？
      └─ 降级：iOS 16 不显示或不提供这个功能，登记到兼容清单 B 节和“风险与已知问题”
```

### 2.3 三条原则

1. **iOS 17+ 上的行为必须和上游完全一致。** shim 里要先判断 `#available(iOS 17.0, *)` 并调用原生 API，只有 iOS 16 走替代路径。
2. **能规则化的就规则化。** 每多一处手改，以后每次合并都要多处理一处冲突。
3. **每一处改动都可追溯。** 手改的地方写 `// conduit-ios16:` 注释，并登记到兼容清单。

---

## 3. API 改法大全

下面每一项都写了：**最低版本**｜**现象**｜**改法**｜**iOS 16 效果**。✅ 表示本仓库已经有 shim 或规则。

### 3.1 SwiftUI：状态与事件

#### ✅ `onChange(of:initial:_:)` 双参数和无参数版本（17.0）

上游用了 400 多次，是数量最多的一项。

```swift
// 上游（17+）
.onChange(of: text) { oldValue, newValue in … }
.onChange(of: text) { reload() }
.onChange(of: id, initial: true) { _, new in … }
// codemod 改写后
.onChangeCompat(of: text) { oldValue, newValue in … }
```

shim 原理（`Shared/Compat/OnChangeCompat.swift`）：iOS 16 只有单参数版本 `onChange(of:perform:)`。旧值靠闭包捕获列表 `[value]` 取得：它捕获的是上一次 body 求值时的值，也就是旧值。`initial: true` 用 `onAppear` 模拟。

**注意**：
- 闭包参数必须明确写成 0 个或 2 个，不然会有重载歧义。
- iOS 16 的 `onChange` 在**同一帧内多次变化**时只触发一次，旧值可能是更早的一次。上游的逻辑一般不依赖这个细节；真依赖的话，改成 `onReceive` + `@State` 保存旧值。

#### `onKeyPress`（17.0）

没有等价实现（iOS 16 只能用 UIKit 的 `UIKeyCommand`）。用 compatModify 包起来，iOS 16 不支持外接键盘快捷键。返回 `KeyPress.Result` 的辅助函数要加 `@available(iOS 17.0, *)`。

#### `sensoryFeedback`（17.0）

iOS 16 改用 `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator`：

```swift
.compatModify { v in
    if #available(iOS 17.0, *) { v.sensoryFeedback(.success, trigger: done) }
    else { v.onChangeCompat(of: done) { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
}
```

### 3.2 SwiftUI：视图类型

#### ✅ `ContentUnavailableView`（17.0）

改写成 `ContentUnavailableViewCompat`，初始化方法完全一样（`(_:systemImage:description:)`、`(label:description:actions:)`、`.search`、`.search(text:)`）。iOS 16 用 VStack 画出接近的样式。

#### ✅ `UnevenRoundedRectangle`（17.0）

改写成 `UnevenRoundedRectangleCompat`，是一个自己画路径的 `Shape`，在所有系统上效果相同。

#### `Inspector`（17.0）

iOS 16 改用 `.sheet`。

#### `PhaseAnimator` / `KeyframeAnimator` / `.phaseAnimator` / `.keyframeAnimator`（17.0）

iOS 16 改用 `withAnimation` 加 `Timer` / `.task` 循环，或者直接不做动画（装饰性动画推荐不做）。

### 3.3 SwiftUI：布局与滚动

| API | 版本 | 本仓库 | iOS 16 处理 |
|---|---|---|---|
| ✅ `safeAreaPadding` | 17 | `safeAreaPaddingCompat` | 普通 `padding` |
| ✅ `scrollClipDisabled` | 17 | `scrollClipDisabledCompat` | 不生效。必要时用 `.padding` 加负边距 |
| ✅ `defaultScrollAnchor` | 17 | `defaultScrollAnchorCompat` | 不生效。需要的话用 `ScrollViewReader.scrollTo` 在 onAppear 时滚动 |
| ✅ `scrollIndicatorsFlash` | 17 | Compat | 不生效 |
| ✅ `scrollTargetLayout` | 17 | Compat | 不生效 |
| `scrollTargetBehavior(.paging/.viewAligned)` | 17 | compatModify | 没有吸附。需要的话用 `TabView(.page)` 或 UIScrollView 的 `isPagingEnabled` |
| `scrollPosition(id:)` | 17 | compatModify | 双向绑定不可用。读用 `GeometryReader` + PreferenceKey；写用 `ScrollViewReader.scrollTo` |
| `onScrollGeometryChange` / `onScrollPhaseChange` | 18 | 上游已判断 | — |
| `containerRelativeFrame` | 17 | — | `GeometryReader` 算宽度 |
| `contentMargins` | 17 | — | `.padding` 或 `listRowInsets` |
| `scrollBounceBehavior` | **16.4** | 无需处理 | 部署目标 16.4 的好处之一 |
| `visualEffect` / `geometryGroup` | 17 | — | 不做，或者用 `GeometryReader` |

### 3.4 SwiftUI：导航与工具栏

| API | 版本 | 处理 |
|---|---|---|
| ✅ `.topBarTrailing` / `.topBarLeading` | 17 | `…Compat` → `.navigationBarTrailing/Leading` |
| ✅ `navigationDestination(item:)` | 17 | `navigationDestinationCompat(item:)`，用 `isPresented:` 实现 |
| `toolbar(removing:)` | 17 | `.toolbar(.hidden, for: …)` 或不做 |
| `toolbarTitleDisplayMode` | 17 | `.navigationBarTitleDisplayMode` |
| `searchable(text:isPresented:)` | 17 | 去掉 `isPresented`，用 `@Environment(\.isSearching)` 读状态 |
| `presentationBackground` / `presentationCornerRadius` / `presentationCompactAdaptation` | **16.4** | 无需处理 |
| `presentationContentInteraction` | 16.4 | 无需处理 |
| `presentationSizing` | 18 | 上游一般已判断 |

### 3.5 SwiftUI：动画与 SF Symbols

| API | 版本 | 处理 |
|---|---|---|
| `.symbolEffect(...)` | 17 | compatModify；iOS 16 没有动画 |
| `.contentTransition(.symbolEffect(...))` | 17 | 同上；注意 `.contentTransition(.numericText())` 是 16 就有的，不用改 |
| `withAnimation(_:completionCriteria:_:completion:)` | 17 | iOS 16：`withAnimation` + `DispatchQueue.main.asyncAfter(动画时长)` |
| `.animation(_:body:)` | 17 | 改成 `.animation(_:value:)` |
| `Spring(duration:bounce:)`、`.smooth`、`.snappy`、`.bouncy` | 17 | `.spring(response:dampingFraction:)` |

### 3.6 SwiftUI：文本与样式

| API | 版本 | 处理 |
|---|---|---|
| `Text(...).foregroundStyle(...)` **用在 `Text + Text` 拼接里** | 17（返回 `Text` 的重载） | 拼接里改成 `.foregroundColor(...)` |
| `Text(...).font(...).bold(isActive)` | 16 | 无需处理 |
| `.typesettingLanguage` | 17 | 去掉 |
| `.textScale` | 17 | `.font(.caption)` 之类 |
| `Image(.assetName)` / `Color(.assetName)`（资源符号） | 17（`ImageResource` / `ColorResource`） | `Image("assetName")` / `Color("assetName")`。注意 `Color(.systemBackground)` 是 `UIColor` 初始化，16 就有，不用改 |

### 3.7 SwiftUI：环境与数据流

见第 5 节。速查：

| 17+ 写法 | iOS 16 写法 |
|---|---|
| `@Observable final class M` | `final class M: ObservableObject` + `@Published` |
| `@State var m = M()` | `@StateObject var m = M()` |
| `let m: M` / `var m: M`（视图读取它的属性） | `@ObservedObject var m: M` |
| `@Bindable var m: M` | `@ObservedObject var m: M` |
| `@Environment(M.self) var m` | `@EnvironmentObject var m: M` |
| `.environment(m)` | `.environmentObject(m)` |
| `@ObservationIgnored var x` | `var x`（不加 `@Published`） |
| `withObservationTracking { } onChange: { }` | 订阅 `objectWillChange` / `$prop` |

### 3.8 MapKit

iOS 17 的“MapKit for SwiftUI”（`Map(position:)`、`Map(initialPosition:)`、`Marker`、`Annotation`、`MapPolyline`、`MapCircle`、`UserAnnotation`、`.mapControls`、`.mapStyle`、`MapCameraPosition`）在 iOS 16 都没有。

iOS 16 可以用的：
- `Map(coordinateRegion:interactionModes:showsUserLocation:userTrackingMode:annotationItems:annotationContent:)`
- `MapMarker`、`MapPin`、`MapAnnotation`
- 路线、圆、多边形：SwiftUI 画不了，要用 `UIViewRepresentable` 封装 `MKMapView`，加 `MKPolylineRenderer` / `MKCircleRenderer`

改法（参考 `Conduit/Cards/RichCardViews.swift` 的 `placesMap`）：

```swift
@ViewBuilder private var placesMap: some View {
    if #available(iOS 17.0, *) { modernMap } else { legacyMap }
}
@available(iOS 17.0, *) private var modernMap: some View { Map(initialPosition: …) { … } }
private var legacyMap: some View { Map(coordinateRegion: $region, annotationItems: pins) { … } }
```

`@State var camera: MapCameraPosition` 这种存储属性**不能**用 `@available` 标注，要改存 `MKCoordinateRegion?`，再在 17+ 分支里用 `Binding` 转换（参考 `LocationSettingsViews.swift` 的 `placeMap`）。

### 3.9 CoreLocation

| API | 版本 | iOS 16 等价 |
|---|---|---|
| `CLMonitor`（条件监控） | 17 | `CLLocationManager.startMonitoring(for: CLCircularRegion)` + 代理 `didEnterRegion` / `didExitRegion`。**每个应用最多同时 20 个区域** |
| `CLLocationUpdate.liveUpdates()` | 17 | `startUpdatingLocation()` + 代理 |
| `CLBackgroundActivitySession` | 17 | `allowsBackgroundLocationUpdates = true` |
| `CLServiceSession` | 18 | 上游已判断 |

参考 `LocationBackgroundMonitor.swift`：用 `monitorBox: AnyObject?` 存储，加 `@available(iOS 17.0, *)` 的计算属性 `monitor`；`syncPlaces` 开头用 `guard #available … else { syncPlacesWithRegions(places); return }`。

### 3.10 AVFoundation

| API | 版本 | iOS 16 等价 |
|---|---|---|
| ✅ `AVAudioApplication.shared.recordPermission` | 17 | `AVAudioSession.sharedInstance().recordPermission` |
| ✅ `AVAudioApplication.requestRecordPermission()` | 17 | `AVAudioSession.sharedInstance().requestRecordPermission { }`（用 continuation 包成 async） |
| ✅ `AVAudioApplication` 输入静音 | 17 | 没有等价 API → 读到的永远是“未静音”，设置无效 |
| `AVAudioSession` 的 iOS 27 新中断字段 | 27 | 上游已判断 |

全部走 `AudioApplicationCompat`（codemod 自动改写）。

### 3.11 UIKit

| API | 版本 | iOS 16 等价 |
|---|---|---|
| `registerForTraitChanges(_:handler:)` / `unregisterForTraitChanges` | 17 | 覆写 `traitCollectionDidChange(_:)`，**只在 `#unavailable(iOS 17.0)` 时**处理，避免 17+ 上重复触发 |
| 自定义 trait：`UITraitDefinition`、`traitOverrides`、`UIMutableTraits`、`UITraitBridgedEnvironmentKey` | 17 | **没有**。本仓库的主题色走全局回退值 `ConduitAccentFallback.current`（见 `Theme.swift`） |
| `UIContentUnavailableConfiguration` | 17 | 自己画 |
| `UIHoverStyle`、`UIView.hoverStyle` | 17 | 去掉 |
| `UITextItem`（文本交互） | 17 | `UITextViewDelegate` 老 API |
| `UIViewController.contentUnavailableConfiguration` | 17 | 去掉 |

**自定义 trait 是隐藏很深的坑**：类型本身标 `@available(iOS 17.0, *)`，所有读取的地方（`traits.conduitAccent`）改成计算属性，内部判断版本。

### 3.12 WidgetKit 与 AppIntents

| API | 版本 | iOS 16 处理 |
|---|---|---|
| `AppIntentConfiguration`、`AppIntentTimelineProvider`、`WidgetConfigurationIntent` | 17 | 类型加 `@available(iOS 17.0, *)`；`WidgetBundle` 里用 `if #available(iOS 17.0, *) { … }` 包起来。iOS 16 要可配置小组件只能用 SiriKit 的 `IntentConfiguration`（需要 `.intentdefinition` 文件），一般改成 `StaticConfiguration` 更省事 |
| `Button(intent:)` / `Toggle(isOn:intent:)`（交互式小组件） | 17 | iOS 16 小组件不能交互，只能用 `Link` / `widgetURL` 打开 App |
| ✅ `.containerBackground(_, for: .widget)` | 17 | `widgetBackgroundCompat()` |
| `.invalidatableContent()` | 17 | compatModify |
| `LiveActivityIntent`、`AudioPlaybackIntent` | 17 | `@available(iOS 17.0, *)` |
| `IntentParameterDependency` | 17 | `@available(iOS 17.0, *)` |
| `ControlWidget` | 18 | 上游已判断 |
| `ActivityConfiguration`（实时活动） | **16.1** | 部署目标 16.4，无需处理 |
| `AppIntent`、`AppShortcutsProvider`、`AppEntity` | **16.0** | 无需处理；但其中一些属性和协议（比如 `isDiscoverable`、`supportedModes`）是 17/18 新增的，看编译器 |

### 3.13 其他框架

| 框架 | 最低版本 | 处理 |
|---|---|---|
| TipKit | 17 | 外观类型（facade）+ `@available` + 弱链接（见 `V2BotsHome.swift` 的 `BotsHomeGesturesTip`） |
| SwiftData | 17 | 改用 Core Data 或 JSON 文件；上游目前没用 |
| Observation | 17 | 第 5 节 |
| StoreKit 视图（`SubscriptionStoreView` 等） | 17 | 用 StoreKit 2 API 自己画 |
| ImagePlayground | 18.1 | 上游已弱链接并判断 |
| Translation | 17.4/18 | 判断 + 弱链接 |
| FoundationModels、AlarmKit | 26 | 上游已判断（链接器会自动弱链接） |
| Charts | **16** | 无需处理（但 `chartScrollableAxes` 之类是 17 的） |

### 3.14 Swift 语言与标准库

- `@Observable`、`#Preview`、`@Entry` 都是**宏**：`@Entry` 和 `#Preview` 是编译期展开的，可以用；`@Observable` 展开后依赖 Observation 框架，不能用。
- `AsyncStream.makeStream(of:)`、`Duration`、`Clock`、`Task.sleep(for:)`：16 就有或已回移植。
- `#Predicate`、`Calendar.RecurrenceRule`：17+。
- 语言特性（`if`/`switch` 表达式、参数包、`consume`、`nonisolated(unsafe)`）只看编译器版本，**和系统版本无关**，可以放心用。

---

## 4. 代码模式库

### 4.1 链中插入 17+ 修饰符：`compatModify`

```swift
someView
    .padding()
    .compatModify { view in
        if #available(iOS 17.0, *) {
            view.scrollTargetBehavior(.paging)
        } else {
            view
        }
    }
    .frame(maxWidth: .infinity)
```

`compatModify` 定义在 `Shared/Compat/ViewCompat.swift`。两个分支返回的类型可以不同（`@ViewBuilder`）。

### 4.2 条件修饰符写进 `ViewModifier`

```swift
if isOn, !reduceMotion, #available(iOS 17.0, *) {
    content.symbolEffect(.pulse, options: .repeating)
} else {
    content
}
```

`#available` 可以和其他条件写在同一个 `if` 里。

### 4.3 shim 函数：签名照抄原生 API

```swift
extension View {
    @ViewBuilder
    func scrollClipDisabledCompat(_ disabled: Bool = true) -> some View {
        if #available(iOS 17.0, *) { scrollClipDisabled(disabled) } else { self }
    }
}
```

- 名字统一用原名加 `Compat` 后缀，codemod 才好写，也好 grep。
- **参数标签、默认值和原生 API 完全一致**，这样 codemod 只需要改名字。
- 不要用原名做 shim（比如在 `extension View` 里再定义一个 `scrollClipDisabled`）。和 SwiftUI 的版本同名时，重载决议不可靠。

### 4.4 存储属性的类型是 17+ 的

编译器会报：`Stored properties cannot be marked potentially unavailable with '@available'`。

```swift
// 方法 1：用 16 也有的类型存储，用的时候转换
@State private var camera: MKCoordinateRegion?          // 替代 MapCameraPosition

// 方法 2：类型擦除存储 + 计算属性
private var monitorBox: AnyObject?
@available(iOS 17.0, *)
private var monitor: CLMonitor? {
    get { monitorBox as? CLMonitor }
    set { monitorBox = newValue }
}

// 方法 3：协议类型（any UITraitChangeRegistration）→ Any?
private var styleRegistration: Any?
```

### 4.5 整个类型只在 17+ 存在：外观（facade）

```swift
enum BotsHomeGesturesTip {                 // 所有系统都能用的门面
    static func learned() {
        if #available(iOS 17.0, *) { BotsHomeGesturesTipKit().invalidate(reason: .actionPerformed) }
    }
    @MainActor @ViewBuilder static func tipView() -> some View {
        if #available(iOS 17.0, *) { TipView(BotsHomeGesturesTipKit()) }
    }
}
@available(iOS 17.0, *)
struct BotsHomeGesturesTipKit: Tip { … }   // 原来的实现
```

调用方的代码基本不用改，只把 `TipView(tip)` 换成 `BotsHomeGesturesTip.tipView()`。

### 4.6 `WidgetBundle` / `@SceneBuilder` 里的判断

```swift
var body: some Widget {
    PulseWidget()
    if #available(iOS 17.0, *) {
        NativeLauncherWidget()
    }
}
```

### 4.7 iOS 16 的回调替代 iOS 17 的注册式 API

```swift
override func traitCollectionDidChange(_ previous: UITraitCollection?) {
    super.traitCollectionDidChange(previous)
    if #unavailable(iOS 17.0), traitCollection.userInterfaceStyle != previous?.userInterfaceStyle {
        refresh()
    }
}
```

用 `#unavailable` 避免 17+ 上两条路径都触发。

### 4.8 协议一致性只在 17+

```swift
@available(iOS 17.0, *)
extension ConduitAccentEnvironmentKey: UITraitBridgedEnvironmentKey { … }
```

### 4.9 async 包装老式回调

```swift
await withCheckedContinuation { c in
    AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) }
}
```

---

## 5. Observation 迁移详解

这是 iOS 16 移植里**最容易出运行时问题**的部分：编译能通过，但界面不刷新。

### 5.1 两套机制的区别

| | Observation（`@Observable`，17+） | Combine（`ObservableObject`，13+） |
|---|---|---|
| 追踪粒度 | **属性级**：视图只在它读过的属性变化时重绘 | **对象级**：任何一个 `@Published` 变化，所有观察这个对象的视图都重绘 |
| 订阅方式 | **自动**：body 里读了就算订阅 | **显式**：视图必须用 `@StateObject` / `@ObservedObject` / `@EnvironmentObject` 持有 |
| 嵌套对象 | 读 `a.b.c` 会自动追踪 `b` 的 `c` | 内层对象的变化**不会**自动传给外层 |
| 未标注的属性 | 默认全部追踪（`@ObservationIgnored` 排除） | 默认都不追踪（`@Published` 才追踪） |

### 5.2 转换一个类（`observable_to_oo.py`）

```bash
python scripts/ios16/observable_to_oo.py Conduit/Services/NewStore.swift:NewStore
```

脚本会：
- 删掉 `@Observable`，加上 `: ObservableObject`
- 每个普通存储属性 `var` 加 `@Published`（`static`、`lazy`、计算属性除外）
- `@ObservationIgnored` 删掉，这些属性不加 `@Published`
- 删掉 `import Observation`

**转换后人工检查**：
- `@Published` 和 `didSet`/`willSet` 可以一起用，没问题。
- `@Published private(set) var` 没问题。
- 如果原来的属性是 `let` 但指向另一个 `@Observable` 对象（嵌套），要看第 5.4 节。
- 类上有 `@MainActor` 的，`@Published` 也没问题。

### 5.3 改视图：五种持有方式

找出所有用到这个类的视图：

```bash
grep -rn "NewStore" --include=*.swift Conduit
```

逐个改：

| 原写法 | 改为 | 说明 |
|---|---|---|
| `@State private var store = NewStore()` | `@StateObject private var store = NewStore()` | 视图**创建并拥有**这个对象 |
| `_store = State(initialValue: x)` | `_store = StateObject(wrappedValue: x)` | 在 init 里赋值的写法 |
| `let store: NewStore`（视图里） | `@ObservedObject var store: NewStore` | 别人传进来的；**漏掉这一步，界面就不刷新** |
| `@Bindable var store: NewStore` | `@ObservedObject var store: NewStore` | `$store.x` 绑定照样能用 |
| `@Environment(NewStore.self) private var store` | `@EnvironmentObject private var store: NewStore` | |
| `.environment(store)` | `.environmentObject(store)` | 注意别误改 `.environment(\.key, value)` |
| 读单例 `NewStore.shared.x` | 视图加 `@ObservedObject private var s = NewStore.shared`，改读 `s.x` | 例：`ProfileAvatarView` 读 `BotFaceDirectory` |

**非视图的地方**（服务类、AppState 扩展）里的 `let store: NewStore` **不要**改成 `@ObservedObject`，那个包装器只在 View 里有意义。

### 5.4 嵌套对象：转发 objectWillChange

上游的 `AppState`（ObservableObject）里有 `let chatOnScreen = ChatState()`（原来是 @Observable）。视图通过 `appState.messages`（转发到 `chatOnScreen.messages`）读取。

- 17+ 时：视图读 `appState.messages`，Observation 自动追踪到 `chatOnScreen.messages`。
- 改成 ObservableObject 后：`chatOnScreen` 的变化**不会**让观察 `appState` 的视图重绘。

解决（`AppState.swift` 的 `shownChatChanges`）：

```swift
shownChatChanges = chatOnScreen.objectWillChange.sink { [weak self] _ in
    self?.objectWillChange.send()
}
```

**代价**：聊天的每一次变化都会让所有观察 AppState 的视图重新计算 body（上游 issue 828 之前就是这样，所以是可以接受的已知状态）。如果以后发现流式输出时卡顿，优化方向：
1. 让聊天视图直接 `@ObservedObject var chat: ChatState`，同时**去掉**转发（要确保其他读聊天数据的视图也都直接观察）。
2. 转发时节流：`.throttle(for: .milliseconds(50), scheduler: RunLoop.main, latest: true)`。

### 5.5 `withObservationTracking` 的替代

```swift
// 17+：读一次，任何读过的属性变化时回调一次
withObservationTracking { read(model) } onChange: { schedule() }

// 16：订阅 objectWillChange（任何变化都回调）
cancellable = model.objectWillChange.sink { _ in schedule() }
```

参考 `ComposerUpdates.swift`。

### 5.6 怎么发现“界面没刷新”的漏网之鱼

1. 编译不会报错，只能真机测：做一个会改变数据的操作，看界面有没有变。
2. 重点怀疑：持有对象却**没有**用属性包装器的视图（`let x: SomeStore`）。
   ```bash
   grep -rnE "^\s*(let|var) \w+: (KanbanStore|CapabilitiesStore|HostedAppsModel|LoginFlowModel|ChatState)\b" Conduit/Views
   ```
3. `Equatable` 视图（`.equatable()`）里的对象：只有 `==` 判定不等时才会重绘。如果视图里有 `@ObservedObject`，SwiftUI 仍然会因为对象发出通知而重绘。

---

## 6. 工程配置

`project.yml`（xcodegen）里和 iOS 16 有关的配置：

```yaml
options:
  deploymentTarget:
    iOS: "16.4"                    # 全局
settings:
  base:
    IPHONEOS_DEPLOYMENT_TARGET: "16.4"
targets:
  Conduit:
    deploymentTarget: "16.4"       # 每个 iOS 目标都要改：主程序 + 4 个扩展
    dependencies:
      - sdk: TipKit.framework      # iOS 17+ 框架必须弱链接
        weak: true
      # - target: ConduitWatch     # 不嵌入手表应用
  ConduitWidgets:
    sources:
      - path: Shared/Compat        # 只挑选部分 Shared 源码的目标，要把 Compat 加进去
```

**合并上游时检查**：
- 有没有新的 iOS 目标（新扩展）？它的 `deploymentTarget` 改成 16.4，sources 加上 `Shared/Compat`，`make_entitlements.py` 的 `TARGETS` 也要加一项。
- 有没有新的 `import` 了 17+ 的框架？加弱链接。
- 测试目标（ConduitTests 等）不用管，我们不编译测试。

---

## 7. 编译错误诊断手册

拿到 `build-errors.txt` 以后：

```bash
# 按错误信息归类，看看主要是哪几类
sed -E 's/^[^:]+:[0-9]+:[0-9]+: error: //' build-errors.txt | sed -E "s/'[^']+'/'X'/g" | sort | uniq -c | sort -rn | head -30
```

| 错误信息 | 原因 | 修法 |
|---|---|---|
| `'X' is only available in iOS 17.0 or newer` | 直接调用了 17+ API | 第 2.2 节决策树 |
| `'X' is only available in iOS 17.0 or newer`，位置在类型声明那一行（`: Tip`、`: AppIntentTimelineProvider`） | 遵循了 17+ 协议 | 整个类型加 `@available(iOS 17.0, *)`，然后修复连带报错的调用方 |
| `Stored properties cannot be marked potentially unavailable with '@available'` | 存储属性的类型是 17+ 的 | 模式 4.4 |
| `Conformance of 'X' to 'Y' is only available in iOS 17.0 or newer` | 标准类型的 17+ 一致性（比如某个类型 17 才符合 `Sendable`/`Hashable`） | 在 `#available` 里使用，或者手写包装 |
| `Ambiguous use of 'onChangeCompat(of:initial:_:)'` | 闭包没写参数，编译器猜不出是 0 个还是 2 个 | 明确写成 `{ _, _ in … }` 或 `{ … }` |
| `Cannot find 'XxxCompat' in scope` | 这个目标没有编译 `Shared/Compat` | `project.yml` 给这个目标加 `- path: Shared/Compat` |
| `Generic struct 'StateObject' requires that 'X' conform to 'ObservableObject'` | 类还没从 @Observable 转换 | 第 5.2 节 |
| `Type 'X' does not conform to protocol 'Equatable'`（视图里有 `@ObservedObject`） | 自动合成的 `==` 不能比较属性包装器 | 手写 `static func ==`，或者用上游的 `@IdentityEquatable` |
| `'buildExpression' is unavailable`，在 `WidgetBundle` 里 | 17+ 的小组件放在了没有判断的位置 | `if #available(iOS 17.0, *) { … }` |
| `Function declares an opaque return type, but the return statements in its body do not have matching underlying types` | `if #available` 分支返回的类型不同，但函数没写 `@ViewBuilder` | 加 `@ViewBuilder`，删掉 `return` |
| `'X' is unavailable in iOS`，并且 X 是 iOS 17 弃用的老 API | 不是 iOS 16 的问题，通常不会出现 | — |
| `The compiler is unable to type-check this expression in reasonable time` | 改了 `onChangeCompat` 以后长表达式的重载更多 | 把长的 view body 拆成几个计算属性 |

**优先级**：先处理“一处出错引起很多连带错误”的地方（类型声明、协议一致性、`@Observable` 类），再处理单独的调用点。每修一轮就推送一次，因为修好前面的错误可能会暴露后面的。

---

## 8. 运行时问题诊断

| 现象 | 排查 |
|---|---|
| 启动立刻闪退 | 1. 看崩溃日志里的 `Termination Reason`：`DYLD … Library not loaded` → 框架没有弱链接；`Symbol not found: _$s…` → 用 `swift demangle` 解析符号名，找到没有判断版本的 17+ 调用。2. 在 TrollStore 里开 JIT 并接 Mac 的“控制台”App 看实时日志 |
| 某个界面空白 | 用了 `ContentUnavailableView` 之外的 17+ 视图，iOS 16 分支返回了 `EmptyView`；或者 `navigationDestinationCompat` 没生效 |
| 数据变了界面不变 | 第 5.6 节 |
| 列表滚动跳动、位置不对 | `defaultScrollAnchor` / `scrollPosition` 在 iOS 16 上不生效，看要不要用 `ScrollViewReader` 补 |
| 颜色不对（主题色是默认的琥珀色） | 自定义 trait 回退值没有及时更新（`ConduitAccentFallback.current`） |
| 登录状态保存不住 | Keychain 的 entitlements（`ldid -e` 检查） |
| 小组件或通知扩展没有数据 | App Group 的 entitlements |

崩溃日志位置：iPhone 设置 → 隐私与安全性 → 分析与改进 → 分析数据 → `Conduit-日期.ips`，可以通过 AirDrop 发到电脑上看。

---

## 9. 上游更新后的完整工作流

（git 命令见[上游同步.md](上游同步.md)，这里讲判断。）

```
1. 合并上游
2. 冲突处理：codemod 改过的行用上游版本；conduit-ios16 手改的地方手工合并
3. python scripts/ios16/codemod.py                     ← 自动改好上游新写的同类代码
4. python scripts/ios16/scan_ios17.py --since <合并前的提交>   ← 看新代码里的疑似问题
5. grep 新的 @Observable / import / 新目标（第 6 节）
6. 按第 2 节决策树处理第 4、5 步的结果
7. 推送 → 云端编译 → 按第 7 节修错误，循环直到编译通过
8. 真机：测试清单第 1 节 + 本次上游更新涉及的功能
9. 登记：兼容清单（新增的手改和降级）、更新日志（新基线）、风险（新的降级）
```

**判断上游这次更新的风险**：

```bash
git diff --stat <旧基线>..upstream/main -- Conduit Shared ConduitWidgets | tail -1
git log --oneline <旧基线>..upstream/main | wc -l
# 改动了我们手改过的文件？
git diff --name-only <旧基线>..upstream/main | xargs grep -l "conduit-ios16" 2>/dev/null
```

最后一条命令列出的文件，是这次合并要重点处理的。

---

## 10. 如何新增 codemod 规则

当同一种 17+ API 在上游出现 5 次以上，就值得规则化：

1. **在 `Shared/Compat/` 写 shim**，参数照抄原生 API（模式 4.3）。如果 shim 只在部分目标用，看看这些目标的 sources 是否包含 `Shared/Compat`。
2. **在 `scripts/ios16/codemod.py` 的 `RULES` 里加一条**：
   ```python
   (re.compile(r"\.containerRelativeFrame\("), ".containerRelativeFrameCompat("),
   ```
   规则必须**幂等**：改写结果不能再被同一个规则匹配（用 `(?!Compat)` 负向前瞻，或者匹配到 `(` 为止）。
3. 运行 `python scripts/ios16/codemod.py`，再运行 `--check`，必须输出 `0 rewrites`。
4. 在 `scan_ios17.py` 的 `APIS` 里加上（或者确认已有）对应的检测项，标上 “not rewritten”，方便发现规则没覆盖的写法。
5. 登记到兼容清单 A 节。

**不要规则化的情况**：每处语义不同（比如 `scrollPosition` 绑定的值要怎么在 iOS 16 上同步）；或者改写需要理解上下文（比如 Map 的整块内容）。

---

## 11. 自查清单

提交前：

- [ ] `python scripts/ios16/codemod.py --check` → 0
- [ ] `python scripts/ios16/scan_ios17.py --since HEAD~1` 没有新的、没处理的项
- [ ] 每处手改都有 `// conduit-ios16:` 注释
- [ ] 新的 iOS 17+ 框架已在 `project.yml` 弱链接
- [ ] 新的 `@Observable` 类已经转换，**所有**用到它的视图都改了持有方式
- [ ] iOS 17+ 的行为没有变（shim 里先判断 `#available` 并调原生 API）
- [ ] 兼容清单、更新日志已更新

真机前：
- [ ] 云端编译 BUILD SUCCEEDED
- [ ] `ldid -e` 输出里有 App Group

---

## 12. 附录

### 12.1 iOS 17.0 新 API 速查（上游常用的）

**SwiftUI**：`@Observable`、`@Bindable`、`@Environment(Type.self)`、`onChange` 双参数版本、`ContentUnavailableView`、`symbolEffect`、`sensoryFeedback`、`scrollPosition`、`scrollTargetBehavior`、`scrollTargetLayout`、`scrollClipDisabled`、`defaultScrollAnchor`、`safeAreaPadding`、`contentMargins`、`containerRelativeFrame`、`visualEffect`、`phaseAnimator`、`keyframeAnimator`、`inspector`、`onKeyPress`、`navigationDestination(item:)`、`toolbar(removing:)`、`topBarLeading/Trailing`、`UnevenRoundedRectangle`、`Spring`、`withAnimation(completion:)`、`Text.foregroundStyle`（返回 Text）、`ImageResource`/`ColorResource`、`Map` 新 API、`Marker`、`Annotation`

**UIKit**：`registerForTraitChanges`、`UITraitDefinition`、`traitOverrides`、`UIContentUnavailableConfiguration`、`UITextItem`、`hoverStyle`

**其他**：TipKit、SwiftData、Observation、`CLMonitor`、`CLLocationUpdate`、`AVAudioApplication`、交互式小组件（`Button(intent:)`）、`AppIntentConfiguration`、`containerBackground(for: .widget)`、`LiveActivityIntent`、StoreKit 视图

### 12.2 iOS 16.4 起就有的（不用处理）

`scrollBounceBehavior`、`presentationBackground`、`presentationCornerRadius`、`presentationCompactAdaptation`、`presentationContentInteraction`、`presentationBackgroundInteraction`、`scrollDismissesKeyboard`、`ShareLink`、`ImageRenderer`、`NavigationStack`、`NavigationSplitView`、`navigationDestination(for:)`、`navigationDestination(isPresented:)`、`TextField(axis:)`、`Grid`、`Layout` 协议、`ViewThatFits`、`AnyLayout`、`Charts`、`ActivityKit`（16.1）、`AppIntents`（基础）、`Regex`、`Duration`、`Clock`

### 12.3 判断某个 API 最低支持哪个系统

1. 在 Mac 的 Xcode 里按住 Option 点击这个 API，看快速帮助里的 “Availability”。
2. 去 developer.apple.com/documentation 搜这个 API，页面右上角有版本号。
3. 不确定就交给编译器：部署目标 16.4 时，它会准确报出来。
