# 古茗效期（Expiry Keeper）

门店物料效期管理 App：扫标签二维码即入账，按到期时间四档分级提醒，可连续扫多张并实时显示是否过期。

- **平台**：Android / iOS（Flutter 一套代码；两端都有原生扫码与本地提醒）
- **数据**：全部存本机（SharedPreferences），不上传服务器，飞行模式可用
- **扫码**：Android 原生 Camera + zxing（纯 Java，**不依赖 Google Play 服务**，国产机可用）；iOS 原生 AVFoundation（AVCaptureMetadataOutput）

---

## 拉取后直接构建（3 步）

### 前置要求

| 组件 | 版本 | 说明 |
|---|---|---|
| Flutter SDK | **3.50.3**（Dart 3.14.3） | 其它 3.5x 版本一般也可 |
| JDK | **17** | Android Gradle Plugin 要求 |
| Android SDK | Platform 36 + Build-Tools 36 | 缺少时 Flutter 会自动下载 |
| 设备 | Android 5.0+ | 真机开 USB 调试，或模拟器 |

检查环境：

```bash
flutter --version        # 应为 3.50.3
flutter doctor           # Android toolchain 应为绿色对勾
java -version            # 应为 17.x
```

### 构建

```bash
git clone https://github.com/yuanyanfinn-rgb/expiry-keeper.git
cd expiry-keeper

flutter pub get
flutter build apk --release --target-platform android-arm64
```

产物：`build/app/outputs/flutter-apk/app-release.apk`

> **签名**：仓库里**不包含**签名密钥。没有 `android/key.properties` 时，release 构建会退回
> **debug 签名** —— 可以安装和测试，但不能用于已发布版本的覆盖升级。要出正式包见「正式签名」。

### 调试运行

```bash
flutter run               # 连上设备后直接装；改代码热重载
flutter test              # 跑 5 项自动化测试（约 3 秒）
flutter analyze           # 静态检查（当前 0 error / 0 warning）
```

### 国内网络（可选）

构建前设置镜像环境变量（各平台设置方式不同，见 Flutter 官方文档）：

- `PUB_HOSTED_URL=https://pub.flutter-io.cn`
- `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`

Gradle 发行版与 Maven 仓库**已经**指向国内镜像（腾讯云 + 阿里云），写在
`android/gradle/wrapper/gradle-wrapper.properties` 与 `android/settings.gradle.kts` 里，无需另外配置。
在海外构建如觉得镜像慢，把这几处换回官方源即可。

---

## 正式签名（可选）

1. 生成自己的密钥（一次性）：

   ```bash
   keytool -genkeypair -v -keystore my-release.jks -alias expiry \
     -keyalg RSA -keysize 2048 -validity 10000
   ```

2. 在 `android/key.properties` 写入（该文件已被 `.gitignore` 忽略，不会提交）：

   ```properties
   storePassword=你的密码
   keyPassword=你的密码
   keyAlias=expiry
   storeFile=绝对路径/my-release.jks
   ```

3. 重新执行 `flutter build apk --release`，会**自动**使用该密钥签名。

> 密钥丢失后无法覆盖升级（只能卸载重装、清数据）。请离线备份 `my-release.jks` 与密码。

---

## iOS 真机安装（自行签名）

Release 页提供 `guming-expiry-v1.22.0-unsigned.ipa`（未签名，约 7.3MB）。iPhone 不能直接装未签名包，需要用自己的 Apple ID 重签，三种方式：

### 方式 A：Sideloadly（Windows / macOS，最简单）
1. 装 [Sideloadly](https://sideloadly.io/)（Windows 另需官方版 iTunes + iCloud）；
2. 手机连电脑并信任，把 ipa 拖进 Sideloadly，填自己的 Apple ID，点 Start；
3. 手机 **设置 → 通用 → VPN与设备管理** 信任开发者描述文件后打开 App。
4. 免费 Apple ID 签名 **7 天有效**，到期再点一次 Start 覆盖安装（数据不丢）；付费账号（$99/年）1 年。

### 方式 B：AltStore（可自动续签）
按 [altstore.io](https://altstore.io/) 装 AltServer/AltStore，在 AltStore 里安装 ipa；每 7 天同一 Wi-Fi 下点刷新续签。

### 方式 C：Xcode 自己签名（需要 Mac）
1. 装 Flutter 3.50.x + Xcode，克隆本仓库 `flutter pub get`；
2. Xcode → Settings → Accounts 登录 Apple ID；打开 `ios/Runner.xcworkspace` → Runner → Signing & Capabilities → 选自己的 Team；
3. `flutter build ipa --release`，用 Xcode Devices and Simulators / `ideviceinstaller` / Apple Configurator 2 装到手机。
---

## 仓库结构

```
lib/                        Dart 业务（界面 + 数据）
  main.dart                 入口、RootPage(IndexedStack)、首页
  scan.dart                 连续扫码流程、确认/手动录入/处理弹层
  pages.dart                物料 / 台帐 / 设置、可复用的物料编辑器
  store.dart                数据仓库（SharedPreferences 持久化 + 业务）
  models.dart               二维码解析、效期分级、格式化、CSV
android/
  app/src/main/java/com/workbuddy/expiry_keeper/ScanActivity.java   原生扫码页（Camera + zxing）
  app/src/main/java/com/google/zxing/                              zxing-core 3.5.3 源码（Apache-2.0，随仓库携带便于离线构建）
  app/src/main/kotlin/.../MainActivity.kt                         MethodChannel 桥（expiry/scan）
  app/src/main/AndroidManifest.xml                                CAMERA 权限、ScanActivity 注册
ios/                       iOS 工程（同一份 Dart；CocoaPods 管理依赖，见 ios/Podfile）
  Runner/QRScannerViewController.swift  原生扫码页（AVFoundation 二维码；完成回传 JSON）
  Runner/ExpiryChannels.swift           MethodChannel 桥（expiry/scan、expiry/notify、expiry/launch）
  Runner/ExpiryNotifications.swift      本地通知（过期前 2 分钟提醒、每日打烊提醒、点击通知进处理页）
test/                      自动化测试
```

> 多码同框模式下整帧解码（Android：QRCodeMultiReader + HybridBinarizer，兜底单码 + GlobalHistogram；iOS：系统 AVFoundation 多目标识别）。
> 旧版「只识别取景框内」的中心裁剪模式已由整帧多码识别取代。

---

## 标签二维码格式

门店标签为明文分隔串，5 段：

```
1704069127987780281*2*26-12-19 05:40*1*085
物料码（19 位）       *类型*效期时间      *份数*模板号
```

| 段 | 含义 | 用途 |
|---|---|---|
| 1 | **物料码**（19 位，如 `1704069127987780281`） | **认物依据**：同一物料固定、不同物料不同 |
| 2 | 类型码 | 备用 |
| 3 | 时间 `yy-MM-dd HH:mm` | **效期**（界面主体） |
| 4 | 份数 | 默认入库数量 |
| 5 | 打印模板号（如 `085`） | 仅作信息展示，**不参与认物** |

> **查重**：按**整串二维码**判定（同一张标签重复扫）。同物料不同批次/效期的标签第 1 段相同，
> 但属于不同标签，不会误判重复。

解析采用严格校验：月/日/时越界直接拒绝，避免 `Date` 把 `13 月 45 日` 静默滚动成合法日期。

---

## 内置物料清单

`lib/seed_materials.dart` 内置门店物料基础清单（41 条：物料名称 + 19 位物料码 + 默认分类，来自门店物料表；后厨 12 条、前台 29 条）。
- **首次安装**：物料页自动灌入这 24 个物料
- **老版本升级**：`Store.load()` 按 `expiry.seed.rev` 自动补齐 —— 同物料码跳过（未分类的补默认分类、不覆盖用户分类）、同名无码补码、其余新增（幂等）
- 如需增改清单：改 `seed_materials.dart` 并把 `Store.kSeedRevision` +1

## 测试

```bash
flutter test
```

覆盖 5 项：删除物料后重启不复活、删空后重启不重灌预置物料、界面即时刷新（增/删）、建档后旧记录自动认领。

---

## 功能一览

| 模块 | 说明 |
|---|---|
| 连续扫码 | **多码同框全部识别**（一个镜头扫遍整排）；每个二维码下方实时标注：彩色状态角标（已过期 X / 今日到期 / 剩 X）+ 物料名 + 到期时间；扫到即入账、相机不停；同标签 3 秒冷却、本次重复不计数；顶部累计「已扫 N 件」 |
| 扫码区域 | **整帧识别**：Android 用 zxing QRCodeMultiReader 一帧解出同框所有码，iOS 用 AVCaptureMetadataOutput 同框多目标；标注卡跟随码的位置（放不下自动翻到码上方） |
| 小码识别 | 每帧多尺度快速扫描（命中即返）+ 小码兜底 TRY_HARDER/GlobalHistogram；点击屏幕或 ~1.6s 未命中自动重新对焦 |
| 过期提醒 | 到期前 **2 分钟** 系统通知横幅（AlarmManager 精确闹钟，记录变化自动重排；退出/后台也弹） |
| 通知点击 | 点通知直接打开 App 并弹出该物料的**处理记录**界面（屏幕中间悬浮弹窗，带「关闭」按钮；冷启动 / 运行中都可） |
| 实时过期提示 | 扫到即浮出结果卡：已过期(红) / 24h 内(橙) / 3 天内(蓝) / 正常(绿)；过期用低沉提示音 |
| 四档分级 | 首页分组 + 顶部横幅点名最紧急的一件，阈值（24h / 72h）可配 |
| 按物料码认物 | 扫到未建档物料码（第 1 段）→ 完成后引导建档（预填物料码），建档后历史记录自动认领 |
| 物料分类 | 物料页顶部分类筛选：全部 / 后厨物料 / 前台物料 / 未分类（「全部」按 后厨物料 → 前台物料 → 未分类 分组）；新增/编辑物料时可选择分类；旧数据与内置物料默认归入「未分类」 |
| 台帐 | 在库 / 已处理 / 全部；处理登记（已用掉/废弃/退回/其他，可撤销） |
| 导出 | 一键复制，格式为 `物料名称/效期/状态` 每行一条（效期 `yyyy-MM-dd HH:mm`；不含物料码） |
| 营业/打烊时间 | 设置 → 「每日营业开始时间」（默认 07:00）与「每日打烊时间」（默认 21:00） |
| 打烊自动清理 | 到打烊时刻把「到**次日营业开始前**已到期」的在库物料归档为「打烊清理」（不再出现在首页/台帐，数据保留，历史物料可查）。例：07:00 营业 / 21:00 打烊 → 今晚 21:00 后到期的、次晨 7:00 前到期的、当天已过期的都清；效期更长的（如解冻生椰乳 3 天）保留。Android 原生 AlarmManager 每日触发（App 不在也清）+ 前台定时 + 启动/回前台补清理，清理后发通知；iOS 用本地通知提醒到点，打开 App（点通知或主动进入）时按同一规则归档 |
| 历史物料 | 台帐页右上角历史图标 → 选日期查看当天所有物料（支持「按录入日期 / 按效期日期」切换；含已处理与已打烊清理记录） |

---

## 界面设计语言（Apple HIG 对齐）

界面按苹果人机界面指南整改，设计令牌集中在 `lib/ui/tokens.dart`，共用控件在 `lib/ui/app_ui.dart`：

- **浅色 / 深色双主题**：跟随系统（`ThemeMode.system`），不给 App 内单独的外观开关；玻璃、卡片、文字、状态色都有深浅两套值。
- **对比度达标（WCAG AA）**：正文 17.8:1、次要文字 ≥5.4:1、脚注 4.84:1；状态色校准为 已过期 `#C0301F`(5.7)、临期 `#B45309`(5.0)、近效 `#4338CA`(7.9)、正常 `#187A43`(5.4)，近效用靛蓝避免与品牌操作蓝语义冲突，白底彩字与白字彩底均 ≥4.5:1。
- **字号阶梯**：大标题 22、标题 17、正文 15、说明 13、脚注 12（去掉了 10/11 的细字）。
- **触控目标**：图标按钮 44、列表行 ≥56、弹窗主按钮 50、关闭/文本按钮 ≥44；扫码页 Android「完成」补到 48dp 并让出状态栏/挖孔安全区（iOS 用 safeAreaInsets）。
- **玻璃克制**：液态玻璃只用于浮动功能层（底部导航、扫码 FAB、工具条、筛选胶囊、主按钮）；有色玻璃底色提浓到 92%+ 保证白字对比度；内容层卡片/分组列表为纯色发丝边。
- **深色玻璃校准**：深色模式下高光/镜面层统一乘 0.20、描边亮环乘 0.28、阴影改为中性黑影、中性玻璃上的图标改用提亮蓝 `#7AB0FF`（≥5.2:1）——修复此前多层白色高光叠加把中性胶囊抬成亮银色、白字看不清的问题。
- **动效**：弹窗/提醒框淡入 + 0.95→1 放大 + 轻微上移（300ms easeOutCubic，退场对称）；二级页面从右滑入 + 淡入、被新页盖住时下层缩至 0.96；底部切页按方向左右滑入淡出（300ms）；列表/卡片错峰入场；数字滚动；所有按钮/卡片按压即缩；系统「减少动效」时全部降级为静态。
- **弹窗与提醒**：居中弹窗（圆角 26、自适应深浅、内容可滚）；破坏性确认用 Apple 风格竖排按钮提醒框（`showAppAlert`）；输入框/下拉框统一圆角填充底 + 品牌聚焦边。
- **自绘日期 / 时间选择器**（`lib/ui/datetime_picker.dart`）：全部中文——「2026年12月」「周一…周日」、24 小时制；Apple 风格中文日历（周一起始、选中品牌圆点、今天淡蓝圆底、上下月切换、范围外灰显）+ 时分滚轮（`CupertinoPicker` 自定义选中条）；替代系统 Material 日期/时间面板（手动录入「精确时间」、历史物料选日期、设置里营业/打烊时间）。
- **界面固定简体中文**：`MaterialApp` 指定 `zh_CN` 与 `flutter_localizations` 代理，系统组件、文本选择菜单等同步中文化。
- **减弱动效**：系统开启「减少动效」时，切页/入场/数字滚动/图标缩放全部降级为无动画。
- **空状态与文案**：空状态给图标 + 说明 + 下一步操作；修正「右下角扫码」为「底部中间」；设置项「临期阈值 1/2」改为「24 小时提醒 / 3 天提醒」。
- **应用图标与启动屏**：品牌蓝渐变 + 白色效期标签（二维码 + 绿色状态块）；iOS 全套 AppIcon（20–1024，含 iPad）、Android 自适应图标（`mipmap-anydpi-v26`，前景/底色分层）与各密度图标；Android 启动窗口底色浅 `#F2F3F5` / 深 `#0F1114`，iOS 启动屏背景用 `systemBackgroundColor` 自动适配深浅色，中间为标签图形。
- **Dynamic Type**：字号放大到 1.25 倍以上时，首页四档统计卡自动从 1×4 重排为 2×2；新增 `test/large_text_test.dart` 在手机尺寸下以 1.6 倍字号验证四个主页面与手动录入弹窗无溢出。
- **提高对比度**：系统开启 Increase Contrast 时，玻璃控件退化为不透明实底 + 清晰描边（HIG：高对比度需更强填充与边界）。
- **触感反馈**：保存 / 确认处理 / 扫码入账 / 删除等「提交」动作触发系统触感；切换标签、点开卡片等高频操作不触发（HIG：避免过度使用）。
- **屏幕阅读器**：Tab、统计卡、关闭按钮、历史日期选择、删除记录按钮均带语义标签与按钮角色；`test/contrast_test.dart` 自动校验浅/深色全部文字与状态色对比度 ≥4.5:1。

## 常见问题

**Q：构建报 `Kotlin ... Could not close incremental caches`？**
Windows 文件句柄被占用。关掉再开的 Android Studio / Gradle 守护进程，重跑 `flutter clean && flutter build apk --release`。
工程已设 `kotlin.incremental=false`，一般不会再遇到。

**Q：扫不到码？**
① 距离 10–15cm 让二维码填满取景框；② 标签码印制发虚或过小（实测需 ≥100 像素）无法识别，改用手动录入；
③ 确认相机权限已授予。

**Q：换了电脑 / 重装后数据没了？**
数据在本机 SharedPreferences，不联网同步。换机需自行备份。

**Q：iOS 26+ 的液态玻璃是怎么适配的？**
iOS 26 及以上版本，应用外框的液态玻璃改用苹果官方 Liquid Glass（SwiftUI `glassEffect(_:in:)`，见 `ios/Runner/GlassPlatformView.swift` + `lib/ui/liquid.dart` 的 `_IosGlassMaterial` 平台视图）：底部导航 4 个胶囊、中间扫码 FAB、AppBar 右上工具条玻璃胶囊与单图标玻璃按钮使用系统材质（`Glass.regular` / 有色 tone 用 `Glass.tint`，连续圆角 squircle），自动继承系统外观与无障碍设置；iOS 26 以下与 Android 继续使用应用自绘的折射玻璃（GLSL + 模糊），Android 端不做任何改动。
覆盖范围（iOS 26+）：底部导航胶囊、扫码 FAB、AppBar 工具条/图标按钮、分类胶囊（LiquidChip）、个别玻璃主按钮（LiquidButton）。弹窗里的主/次按钮已改为系统观感的实底按钮（见下节）。页面内/弹窗中的纯 Flutter 内容（标签、输入框、下拉框）会因平台视图混合合成被切层遮挡，故在弹窗外壳加了 `IosGlassLiftLayer`（透明占位平台视图 + 白色底）把内容提层到正确合成层；原生玻璃启用时 `FadeStack` 改用 Offstage 切页避免隐藏页残影。

**Q：iOS 支持哪些功能？**
iOS 与 Android 共用全部 Dart 功能：连续扫码（真机 AVFoundation，模拟器无摄像头会提示改用真机/手动录入）、四档分级、手动录入/处理/台帐/历史/导出 CSV、过期前 2 分钟本地通知（点击通知直达处理页）；打烊时刻发本地通知，iOS 本地通知不能在后台执行代码，打开 App 时按与 Android 相同的边界规则自动归档打烊清理（历史物料可查）。iOS 通知权限在首次启动时请求。

**Q：iOS 怎么构建？**
需要 macOS + Xcode + CocoaPods：
```bash
flutter config --no-enable-swift-package-manager   # 本工程 iOS 依赖走 CocoaPods（ios/Podfile）
cd ios && pod install && cd ..
flutter build ios --release --no-codesign          # 产出 build/ios/iphoneos/Runner.app（未签名）
```
正式发布需配置签名（Xcode 里选 Team 或 `flutter build ipa --release`）。Windows 上无法编译 iOS。
