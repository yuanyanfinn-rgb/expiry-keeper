#include <flutter/runtime_effect.glsl>

// 液态玻璃折射（ImageFilter.shader 契约）：
//   第一个 uniform 必须是 vec2 —— 引擎自动填入输入纹理的像素尺寸
//   第一个 sampler2D —— 引擎自动绑定为滤镜输入（也就是玻璃后面的画面）
uniform vec2 u_size;
uniform float u_strength;   // 边缘折射强度（相对短边，0.0~0.6）
uniform float u_radius;     // 圆角半径（占短边比例 0.0~0.5）
uniform float u_zoom;       // 中心放大（1.0 = 不放大）
uniform sampler2D u_texture_input;

out vec4 frag_color;

void main() {
  vec2 uv = FlutterFragCoord().xy / u_size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif

  vec2 size = u_size;
  float minSide = min(size.x, size.y);
  vec2 pc = (uv - 0.5) * size;   // 以中心为原点的像素坐标

  // 归一化半径：0 在中心 → 1 在短边边缘（变形铺满整块玻璃，不只在圆角）
  // 椭圆等值线（宽高各自归一化）：宽胶囊里也能从中心到四边连续渐变
  float r = clamp(length(pc / (size * 0.5)), 0.0, 1.0);
  float bend = r * r;

  // 枕形折射：越靠边采样越往外拉（u_strength 0.55 → 边缘约 1.7x）
  // 字在玻璃里被不同倍率压缩 → 肉眼看就是“挤歪/弯曲”
  float mag = 1.0 + u_strength * bend * (1.0 + u_radius * 0.35);
  vec2 sp = pc * mag / u_zoom;
  vec2 suv = sp / size + 0.5;

  // 色散：边缘红/蓝通道轻微错位（玻璃棱镜边）
  vec2 dir = normalize(pc + vec2(0.0001));
  float ca = (0.004 * bend + 0.0004) * (u_strength * 2.4);
  vec2 off = dir * ca;

  vec2 uvR = clamp(suv + off, vec2(0.001), vec2(0.999));
  vec2 uvG = clamp(suv, vec2(0.001), vec2(0.999));
  vec2 uvB = clamp(suv - off, vec2(0.001), vec2(0.999));

  vec3 col;
  col.r = texture(u_texture_input, uvR).r;
  col.g = texture(u_texture_input, uvG).g;
  col.b = texture(u_texture_input, uvB).b;

  frag_color = vec4(col, 1.0);
}
