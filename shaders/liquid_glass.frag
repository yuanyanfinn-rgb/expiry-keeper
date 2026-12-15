#include <flutter/runtime_effect.glsl>

// 液态玻璃折射 + 背景模糊（ImageFilter.shader 契约）：
//   第一个 uniform 必须是 vec2 —— 引擎自动填输入纹理像素尺寸
//   第一个 sampler2D —— 引擎自动绑定为滤镜输入（玻璃后面的画面）
uniform vec2 u_size;
uniform float u_strength;   // 边缘折射强度（相对，0.0~0.6）
uniform float u_radius;     // 圆角半径（占短边比例 0~0.5）
uniform float u_zoom;       // 中心放大（1.0 = 不放大）
uniform float u_blur;       // 背景模糊半径（占短边比例，0~0.2）
uniform sampler2D u_texture_input;

out vec4 frag_color;

// 9 点盒式模糊（中心加权 2）：把玻璃后的内容变柔，避免清晰文字叠在按钮字上
vec4 blur9(vec2 uv, float bp) {
  vec2 t = bp / u_size;
  vec2 lo = vec2(0.001);
  vec2 hi = vec2(0.999);
  vec4 c = texture(u_texture_input, clamp(uv, lo, hi)) * 2.0;
  c += texture(u_texture_input, clamp(uv + vec2( t.x,   0.0), lo, hi));
  c += texture(u_texture_input, clamp(uv + vec2(-t.x,   0.0), lo, hi));
  c += texture(u_texture_input, clamp(uv + vec2(  0.0,  t.y), lo, hi));
  c += texture(u_texture_input, clamp(uv + vec2(  0.0, -t.y), lo, hi));
  c += texture(u_texture_input, clamp(uv + vec2( t.x,   t.y), lo, hi));
  c += texture(u_texture_input, clamp(uv + vec2(-t.x,   t.y), lo, hi));
  c += texture(u_texture_input, clamp(uv + vec2( t.x,  -t.y), lo, hi));
  c += texture(u_texture_input, clamp(uv + vec2(-t.x,  -t.y), lo, hi));
  return c / 10.0;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / u_size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif

  vec2 size = u_size;
  float minSide = min(size.x, size.y);
  vec2 pc = (uv - 0.5) * size;

  // 椭圆等值线归一化（宽胶囊里也能从中心到四边连续渐变）
  float r = clamp(length(pc / (size * 0.5)), 0.0, 1.0);
  float bend = r * r;

  // 枕形折射：越靠边采样越外拉 → 内容被挤压弯折
  float mag = 1.0 + u_strength * bend * (1.0 + u_radius * 0.35);
  vec2 sp = pc * mag / u_zoom;
  vec2 suv = sp / size + 0.5;

  // 色散：边缘红/蓝通道轻微错位（棱镜边）
  vec2 dir = normalize(pc + vec2(0.0001));
  float ca = (0.003 * bend + 0.0003) * (u_strength * 2.4);
  vec2 off = dir * ca;

  // 背景先柔和模糊，再做分通道采样（色散）
  float bp = u_blur * minSide;
  vec3 col;
  col.r = blur9(suv + off, bp).r;
  col.g = blur9(suv, bp).g;
  col.b = blur9(suv - off, bp).b;

  frag_color = vec4(col, 1.0);
}
