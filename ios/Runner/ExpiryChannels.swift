import AVFoundation
import Flutter
import UIKit

/// iOS 原生通道：expiry/scan、expiry/notify、expiry/launch（对应 Android MainActivity 的通道逻辑）
final class ExpiryChannels: NSObject {

  static let shared = ExpiryChannels()

  private var launchChannel: FlutterMethodChannel?
  private var pendingRecordId: String?
  private var dartReady = false
  private var scanBusy = false
  private var scanner: QRScannerViewController?

  private override init() {
    super.init()
  }

  func register(messenger: FlutterBinaryMessenger) {
    // 扫码
    let scan = FlutterMethodChannel(name: "expiry/scan", binaryMessenger: messenger)
    scan.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "scan" {
        let args = call.arguments as? [String: Any]
        let cfg = (args?["config"] as? String) ?? "{}"
        self.startScan(cfg, result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    // 提醒 / 打烊
    let notify = FlutterMethodChannel(name: "expiry/notify", binaryMessenger: messenger)
    notify.setMethodCallHandler { call, result in
      switch call.method {
      case "schedule":
        let args = call.arguments as? [String: Any]
        let raw = (args?["items"] as? [Any]) ?? []
        var items: [[String: Any]] = []
        for it in raw {
          if let m = it as? [String: Any] { items.append(m) }
        }
        ExpiryNotifications.shared.reschedule(items: items)
        result(true)
      case "scheduleClose":
        let args = call.arguments as? [String: Any]
        let h = (args?["hour"] as? Int) ?? 21
        let m = (args?["minute"] as? Int) ?? 0
        let oh = (args?["openHour"] as? Int) ?? 7
        let om = (args?["openMinute"] as? Int) ?? 0
        ExpiryNotifications.shared.scheduleClose(hour: h, minute: m, openHour: oh, openMinute: om)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 通知点击进入 → 处理界面
    let launch = FlutterMethodChannel(name: "expiry/launch", binaryMessenger: messenger)
    launchChannel = launch
    launch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "takePendingRecord" {
        self.dartReady = true
        let id = self.pendingRecordId
        self.pendingRecordId = nil
        result(id)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 点击「过期提醒」通知时由 ExpiryNotifications 调用：
  /// Dart 已就绪 → 直接 openRecord；否则（冷启动）暂存待 Dart takePendingRecord 取走
  func onOpenRecord(_ id: String) {
    DispatchQueue.main.async {
      if self.dartReady, let ch = self.launchChannel {
        ch.invokeMethod("openRecord", arguments: id)
      } else {
        self.pendingRecordId = id
      }
    }
  }

  // MARK: - Scan

  private func startScan(_ configJson: String, result: @escaping FlutterResult) {
    if scanBusy {
      result("__ERR__上一轮扫码还没结束")
      return
    }
    let hasCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
      || AVCaptureDevice.default(for: .video) != nil
    if !hasCamera {
      result("__ERR__当前设备没有可用摄像头（模拟器不支持相机），请用真机扫码或手动录入")
      return
    }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      presentScanner(configJson, result: result)
    case .notDetermined:
      scanBusy = true
      AVCaptureDevice.requestAccess(for: .video) { granted in
        DispatchQueue.main.async {
          if granted {
            self.scanBusy = false
            self.presentScanner(configJson, result: result)
          } else {
            self.scanBusy = false
            result("__ERR__未获得相机权限，请在系统设置中允许「古茗效期」使用相机")
          }
        }
      }
    default:
      result("__ERR__未获得相机权限，请在系统设置中允许「古茗效期」使用相机")
    }
  }

  private func presentScanner(_ configJson: String, result: @escaping FlutterResult) {
    guard let vc = topViewController() else {
      result("__ERR__无法打开扫码页面")
      return
    }
    scanBusy = true
    let scanner = QRScannerViewController(configJson: configJson) { [weak self] json in
      self?.scanBusy = false
      self?.scanner = nil
      result(json)
    }
    self.scanner = scanner
    scanner.modalPresentationStyle = .fullScreen
    vc.present(scanner, animated: true)
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let p = top?.presentedViewController {
      top = p
    }
    return top
  }
}
