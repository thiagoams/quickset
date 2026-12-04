#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Rainbow foil painted into the card art (not the character).
// position, color: the pixel SwiftUI is shading.
// size: view size in points. light: tilt, each axis -1...1.
// strength: 0 returns the pixel unchanged. bands: rainbow cycles across the card.
// bandAngle: band direction in degrees. saturation: chroma of the rainbow.
// lumaInfluence: how hard near-black ink knocks the foil back.
[[ stitchable ]] half4 freakFoilBase(
  float2 position,
  half4 color,
  float2 size,
  float2 light,
  float strength,
  float bands,
  float bandAngle,
  float saturation,
  float lumaInfluence
) {
  if (strength <= 0.0001) {
    return color;
  }

  float2 safeSize = max(size, float2(1.0));
  float2 uv = position / safeSize;
  float radians = bandAngle * 0.01745329252;
  float2 direction = float2(cos(radians), sin(radians));
  float t = dot(uv - 0.5, direction) * bands + dot(light, float2(0.8, 0.6));
  float hue = fract(t);

  float3 rainbow = 0.5 + 0.5 * cos(6.2831853 * (float3(hue) + float3(0.0, 0.33, 0.67)));
  float lumaRainbow = dot(rainbow, float3(0.299, 0.587, 0.114));
  rainbow = mix(float3(lumaRainbow), rainbow, saturate(saturation));

  float luma = dot(float3(color.rgb), float3(0.299, 0.587, 0.114));
  float ink = smoothstep(0.02, 0.35, luma);
  float mid = 1.0 - abs(luma - 0.62);
  float mask = mix(1.0, saturate(ink * (0.45 + 0.55 * mid)), saturate(lumaInfluence));

  float3 base = float3(color.rgb);
  float3 low = 2.0 * base * rainbow;
  float3 high = 1.0 - 2.0 * (1.0 - base) * (1.0 - rainbow);
  float3 overlay = mix(low, high, step(float3(0.5), base));
  float3 result = mix(base, overlay, saturate(strength * mask));
  return half4(half3(result), color.a);
}

static float freakHash(float2 cell) {
  float3 p = fract(float3(cell.xyx) * float3(0.1031, 0.1030, 0.0973));
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

// Glitter plus a glare streak, drawn as light to add with plusLighter.
// sparkle: twinkle brightness. sparkleDensity: fraction of cells allowed to shine.
// glare: streak brightness. glareWidth: streak thickness in 0...1 of the card.
// glareAngle: streak direction in degrees. time: seconds, frozen when motion is off.
[[ stitchable ]] half4 freakFoilSparkle(
  float2 position,
  half4 color,
  float2 size,
  float2 light,
  float time,
  float sparkle,
  float sparkleDensity,
  float glare,
  float glareWidth,
  float glareAngle
) {
  float2 safeSize = max(size, float2(1.0));
  float2 uv = position / safeSize;

  float cellSize = 11.0;
  float2 cell = floor(position / cellSize);
  float seed = freakHash(cell);
  float twinkle = fract(seed + dot(light, float2(1.7, 1.3)) * 0.45 + time * 0.12);
  float peak = pow(saturate(1.0 - abs(twinkle * 2.0 - 1.0)), 18.0);
  float gate = step(1.0 - saturate(sparkleDensity), fract(seed * 17.13));
  float glitter = peak * gate * max(sparkle, 0.0);

  float radians = glareAngle * 0.01745329252;
  float2 normal = float2(-sin(radians), cos(radians));
  float2 center = float2(0.5) + light * float2(0.32, 0.22);
  float distance = abs(dot(uv - center, normal));
  float streak = 1.0 - smoothstep(0.0, max(glareWidth, 0.001), distance);
  streak = streak * streak * max(glare, 0.0);

  float amount = saturate(glitter + streak);
  half lightAmount = half(amount);
  return half4(lightAmount, lightAmount, lightAmount, lightAmount);
}
