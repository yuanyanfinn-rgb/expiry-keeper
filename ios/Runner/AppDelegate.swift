import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    // 通知代理 + 申请本地通知权限（效期提醒 / 打烊提醒）
    ExpiryNotifications.shared.setup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    // 原生通道：扫码 / 提醒 / 通知点击进入处理界面
    ExpiryChannels.shared.register(messenger: messenger)
    // iOS 26+ 官方 Liquid Glass 材质平台视图（expiry/glass）
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ExpiryGlass") {
      registrar.register(GlassViewFactory(messenger: messenger), withId: GlassViewFactory.viewType)
    }
  }
}
