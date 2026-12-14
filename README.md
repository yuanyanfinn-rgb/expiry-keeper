# 效期管家（Expiry Keeper）

门店物料效期管理 App：扫标签二维码即入账，按到期时间四档分级提醒，可连续扫多张并实时显示是否过期。

- **平台**：Android / iOS（Flutter 一套代码，`ios/` 已就绪，需在 macOS 上 `flutter build ipa`）
- **数据**：全部存本机（SharedPreferences），不上传服务器，飞行模式可用
- **扫码**：原生 Camera + zxing（纯 Java，不依赖 Google Play 服务）

## 功能

| 模块 | 说明 |
|---|---|
| 连续扫码 | 扫到即入账，相机不停；同一标签 3 秒内重复忽略；顶部累计「已扫 N 件」，点完成一次入库 |
| 实时过期提示 | 命中后浮出结果卡：🔴 已过期 / 🟠 24 小时内 / 🔵 3 天内 / 🟢 正常，含物料名、效期、剩余时间；过期用低沉提示音 |
| 四档分级 | 首页按 已过期 / 24 小时内 / 3 天内 / 正常 分组，顶部横幅点名最紧急的一件，阈值可配 |
| 物料建档 | 按标签第 5 段「模板号」认物；扫到未建档模板时引导建档，建档后此前记录自动归到该物料 |
| 台帐 | 在库 / 已处理 / 全部 筛选，支持备注、操作人 |
| 导出 | 台帐一键复制 CSV，可直接粘贴到 Excel（含 BOM 兼容） |
| 处理登记 | 已用掉 / 已废弃 / 退回仓库 / 其他，可撤销恢复 |

## 标签二维码格式

门店标签为明文分隔串，5 段：

```
ID*类型*时间*份数*模板号
1704069127987780401*2*26-12-06 18:43*1*083
```

| 段 | 含义 | 用途 |
|---|---|---|
| 1 | 标签 ID（19 位） | 每条唯一，仅用于查重 |
| 2 | 类型码 | 保存备用 |
| 3 | 时间（`yy-MM-dd HH:mm`） | **效期**，界面显示的主体 |
| 4 | 份数 | 默认入库数量 |
| 5 | 打印模板号 | **认物依据**（同店同品项固定，如 083 = 咖啡豆） |

解析是严格的：月份/日/时越界会拒绝（避免 `Date` 把 `13 月 45 日` 静默滚动成合法日期）。

## 技术栈

| 层 | 语言 | 目录 |
|---|---|---|
| 界面与业务 | Dart（Flutter 3.50） | `lib/` |
| 扫码页 | Java（Camera + zxing-core 3.5.3） | `android/app/src/main/java/com/workbuddy/expiry_keeper/ScanActivity.java` |
| 原生桥 | Kotlin（MethodChannel `expiry/scan`） | `android/app/src/main/kotlin/.../MainActivity.kt` |

扫码识别下限实测约 **100 像素/二维码**，因此原生侧做了三档裁切 + 上采样（整幅 / 中心 55% / 中心 34%），并同时尝试 Hybrid 与 GlobalHistogram 两种二值化器。

## 构建

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64
# iOS（需 macOS + Xcode）
flutter build ipa --release
```

国内网络建议设置：

```bash
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
```

## 测试

```bash
flutter test
```

覆盖：删除物料后重启不复活、删空后重启不重灌预置物料、界面即时刷新（增/删）、建档后旧记录自动认领。

## 注意

- 物料认的是**模板号**，不是标签 ID。首次扫到新模板号时需建档（App 会引导），之后同模板自动认出。
- 数据在本机，换机请用备份；卸载会清空数据。
- 本仓库不含签名密钥与构建产物，正式包请自行生成 keystore。
