import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// 液态玻璃的 GLSL 折射 shader 加载与缓存。
///
/// - 仅 Impeller 支持 [ui.ImageFilter.shader]；Skia 下 [ui.ImageFilter.isShaderFilterSupported]
///   为 false，调用方自动回退到模糊滤镜。
/// - 第一个 uniform（vec2 尺寸）与第一个 sampler 由引擎自动填充，Dart 侧从 index 2 开始：
///   u_strength=2、u_radius=3、u_zoom=4。
/// - 注意：模糊不在 shader 里做（实测 u_blur 未生效），由调用方用
///   `ImageFilter.compose(outer: blur, inner: 本滤镜)` 在 Dart 侧叠加。
ui.FragmentProgram? liquidProgram;

final Map<String, ui.FragmentShader> _shaderCache = <String, ui.FragmentShader>{};
bool _warned = false;

/// 在 main() 里 await 一次；失败（测试环境 / 老引擎）则静默回退。
Future<void> initLiquidShaders() async {
  try {
    liquidProgram = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    debugPrint('[Liquid] shader loaded; isShaderFilterSupported=${ui.ImageFilter.isShaderFilterSupported}');
  } catch (e) {
    liquidProgram = null;
    debugPrint('[Liquid] shader LOAD FAILED: $e');
  }
}

/// 能否走 GLSL 折射（Impeller + shader 已加载）
bool get liquidShaderReady =>
    liquidProgram != null && ui.ImageFilter.isShaderFilterSupported;

/// 生成折射滤镜（只折射 + 色散，不含模糊）。不可用时返回 null，调用方回退。
ui.ImageFilter? makeLiquidFilter({
  required double strength,
  required double radiusRatio,
  required double zoom,
}) {
  final p = liquidProgram;
  if (p == null || !ui.ImageFilter.isShaderFilterSupported) {
    if (!_warned) {
      _warned = true;
      debugPrint('[Liquid] fallback to blur (program=${p != null} supported=${ui.ImageFilter.isShaderFilterSupported})');
    }
    return null;
  }
  final key = '${strength.toStringAsFixed(2)}_${radiusRatio.toStringAsFixed(3)}_${zoom.toStringAsFixed(2)}';
  final fs = _shaderCache.putIfAbsent(key, () {
    final s = p.fragmentShader();
    s.setFloat(2, strength);
    s.setFloat(3, radiusRatio);
    s.setFloat(4, zoom);
    return s;
  });
  return ui.ImageFilter.shader(fs, filterQuality: ui.FilterQuality.medium);
}
