import Flutter
import SwiftUI
import UIKit

/// iOS 26+ 苹果官方 Liquid Glass 材质桥（SwiftUI `.glassEffect(_:in:)`）。
///
/// 平台视图只渲染玻璃材质本身（Color.clear + glassEffect），不接收触摸；
/// 文字、图标等仍由 Flutter 子树画在材质上方（Flutter iOS 混合合成会按平台视图切层）。
/// Android 与 iOS 26 以下继续使用应用自绘的玻璃实现。
final class GlassViewFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "expiry/glass"

  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    GlassPlatformView(
      frame: frame,
      viewId: viewId,
      args: args as? [String: Any] ?? [:],
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

final class GlassPlatformView: NSObject, FlutterPlatformView {
  private let container = UIView()
  private let channel: FlutterMethodChannel
  private var host: UIViewController?
  private var model: AnyObject?

  init(frame: CGRect, viewId: Int64, args: [String: Any], messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "expiry/glass_\(viewId)", binaryMessenger: messenger)
    super.init()
    container.backgroundColor = .clear
    container.isUserInteractionEnabled = false
    container.clipsToBounds = false

    if #available(iOS 26.0, *), (args["style"] as? String) != "invisible" {
      let m = GlassMaterialModel(args: args)
      let h = UIHostingController(rootView: GlassMaterialView(model: m))
      h.view.backgroundColor = .clear
      h.view.isUserInteractionEnabled = false
      h.view.frame = container.bounds
      h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      container.addSubview(h.view)
      host = h
      model = m
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "update" {
        if #available(iOS 26.0, *),
           let m = self.model as? GlassMaterialModel,
           let a = call.arguments as? [String: Any] {
          m.apply(a)
        }
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView {
    container
  }
}

@available(iOS 26.0, *)
final class GlassMaterialModel: ObservableObject {
  @Published var radius: CGFloat = 18
  @Published var tint: Color?
  @Published var style: String = "regular"

  init(args: [String: Any]) {
    apply(args)
  }

  func apply(_ a: [String: Any]) {
    if let r = (a["radius"] as? NSNumber)?.doubleValue {
      radius = CGFloat(r)
    }
    if let t = (a["tint"] as? NSNumber)?.uint32Value {
      tint = Color(argb: t)
    } else {
      tint = nil
    }
    if let s = a["style"] as? String {
      style = s
    }
  }
}

@available(iOS 26.0, *)
private extension Color {
  /// Flutter ARGB（0xAARRGGBB）→ SwiftUI Color
  init(argb: UInt32) {
    let a = Double((argb >> 24) & 0xFF) / 255.0
    let r = Double((argb >> 16) & 0xFF) / 255.0
    let g = Double((argb >> 8) & 0xFF) / 255.0
    let b = Double(argb & 0xFF) / 255.0
    self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
  }
}

@available(iOS 26.0, *)
struct GlassMaterialView: View {
  @ObservedObject var model: GlassMaterialModel

  var body: some View {
    Color.clear
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .glassEffect(glass, in: RoundedRectangle(cornerRadius: model.radius, style: .continuous))
      .ignoresSafeArea()
  }

  private var glass: Glass {
    var g: Glass = model.style == "clear" ? .clear : .regular
    if let tint = model.tint {
      g = g.tint(tint)
    }
    return g
  }
}
