#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// The holographic card. Coordinates are in card widths, from the card's center, y down.
// light: tilt, each axis about -1...1. kind: 0 rays, 1 cracked ice, 2 halftone, 3 liquid gold.

constant float holoAspect = 211.0 / 157.0;
constant float holoTau = 6.2831853;

static float holoHash(float2 p) {
  float3 q = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

static float2 holoHash2(float2 p) { return float2(holoHash(p), holoHash(p + 17.7)); }

static float holoNoise(float2 p) {
  float2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(holoHash(i), holoHash(i + float2(1, 0)), f.x),
             mix(holoHash(i + float2(0, 1)), holoHash(i + 1.0), f.x), f.y);
}

static float holoFbm(float2 p) {
  return holoNoise(p) * 0.55 + holoNoise(p * 2.1 + 3.0) * 0.3 + holoNoise(p * 4.3 + 9.0) * 0.15;
}

static float3 holoHue(float h) {
  float3 c = 0.5 + 0.5 * cos(holoTau * (h + float3(0.0, 0.33, 0.67)));
  return saturate(mix(float3(dot(c, float3(0.33))), c, 1.35));
}

static float holoBox(float2 p, float2 halfSize, float radius) {
  float2 q = abs(p) - halfSize + radius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

// MARK: Foils

static float3 holoRays(float2 p, float2 l) {
  float2 q = p - float2(0.0, -0.12);
  float r = length(q);
  float a = atan2(q.y, q.x) / holoTau + 0.5;
  float count = 34.0;
  float x = a * count + l.x * 0.35;
  float id = floor(x) - count * floor(floor(x) / count);
  float f = fract(x);
  float k = holoHash(float2(id, 3.0));
  float soft = 0.05 / max(r, 0.12);
  float edge = smoothstep(0.0, soft, f) * smoothstep(0.0, soft, 1.0 - f);
  float spec = pow(0.5 + 0.5 * cos(a * holoTau * 2.0 - l.x * 4.2 - l.y * 2.6 + k * 2.2), 2.0);
  float even = id - 2.0 * floor(id / 2.0);
  float3 c = holoHue(r * 1.15 + k * 0.35 + l.x * 0.75 + l.y * 0.4) * (0.5 + 1.15 * spec);
  c = mix(float3(0.05, 0.02, 0.12) + c * c * 0.28, pow(c, float3(0.72)) * 1.08, even);
  c *= 0.86 + 0.14 * sin(r * 230.0);
  c += pow(spec, 7.0) * even * 0.5;
  return mix(float3(0.02, 0.02, 0.05), c, edge) + float3(1.0, 0.95, 0.8) * exp(-r * 9.0) * 0.45;
}

static float3 holoIce(float2 p, float2 l) {
  float2 g = p * 5.2, i = floor(g), f = fract(g);
  float2 cell = 0.0, toCenter = 0.0;
  float nearest = 9.0;
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
    float2 o = float2(x, y), c = o + holoHash2(i + o) - f;
    float d = dot(c, c);
    if (d < nearest) { nearest = d; cell = i + o; toCenter = c; }
  }
  float edge = 9.0;
  for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
    float2 o = float2(x, y), c = o + holoHash2(i + o) - f;
    float2 between = c - toCenter;
    if (dot(between, between) > 1e-4) edge = min(edge, dot(0.5 * (c + toCenter), normalize(between)));
  }
  float k = holoHash(cell + 5.0);
  float2 n = float2(cos(k * holoTau), sin(k * holoTau));
  float spec = pow(0.5 + 0.5 * cos(dot(n, l) * 3.6 + k * holoTau + dot(n, toCenter) * 1.6), 3.0);
  float3 c = holoHue(k * 0.55 + dot(n, toCenter) * 0.55 + dot(l, n) * 0.8 + p.y * 0.45) * (0.42 + 1.1 * spec)
    + pow(spec, 5.0) * 0.5;
  return mix(float3(1.0), c, smoothstep(0.0, 0.035, edge)) * (0.75 + 0.25 * smoothstep(0.0, 0.12, edge));
}

static float3 holoDots(float2 p, float2 l) {
  float c = cos(0.6), s = sin(0.6);
  float2x2 turn = float2x2(float2(c, -s), float2(s, c));
  float2 g = turn * p * 17.0, i = floor(g), f = fract(g) - 0.5;
  float2 w = transpose(turn) * (i + 0.5) / 17.0;
  float wave = 0.5 + 0.5 * sin(length(w - float2(l.x * 0.5, -0.1 + l.y * 0.5)) * 15.0 - l.x * 3.0);
  float r = mix(0.16, 0.56, wave);
  float dotMask = 1.0 - smoothstep(r - 0.05, r + 0.05, length(f));
  float3 base = holoHue(p.y * 0.4 + 0.02 + l.y * 0.25) * 0.42 * float3(1.0, 0.55, 0.9);
  float3 ink = holoHue(w.x * 0.55 - w.y * 0.7 + l.x * 0.9 + l.y * 0.5 + 0.15) * (0.6 + 0.75 * wave);
  ink += 0.4 * (1.0 - smoothstep(0.0, 0.2, length(f + 0.13))) * wave;
  return mix(base, ink, dotMask);
}

static float3 holoGold(float2 p, float2 l, float time) {
  float n = holoFbm(p * 2.2 + float2(l.x * 0.35, time * 0.03));
  n = holoFbm(p * 2.6 + n * 2.4 + l * 0.25);
  float line = smoothstep(0.45, 1.0, abs(fract(n * 9.0) - 0.5) * 2.0);
  float spec = pow(0.5 + 0.5 * cos(n * 20.0 + l.x * 6.0 + l.y * 4.0 + p.y * 4.0), 3.0);
  float3 gold = mix(float3(0.42, 0.2, 0.02), float3(1.0, 0.8, 0.25), spec);
  float3 c = mix(float3(0.03, 0.025, 0.03), gold, line);
  c += holoHue(n * 2.0 + l.x) * pow(spec, 3.0) * line * 0.75;
  return c + float3(1.0, 0.95, 0.75) * pow(spec, 8.0) * line * 0.8;
}

static float3 holoFoilColor(float2 p, float2 l, float time, float kind) {
  float3 c = kind < 0.5 ? holoRays(p, l) : kind < 1.5 ? holoIce(p, l) : kind < 2.5 ? holoDots(p, l) : holoGold(p, l, time);
  // A few four-pointed stars.
  float2 g = p * 7.0, i = floor(g);
  float k = holoHash(i + 2.0);
  float twinkle = pow(max(0.0, cos((k + l.x * 0.7 + l.y * 0.5 + time * 0.07) * holoTau)), 14.0) * step(0.55, k);
  float2 s = abs(fract(g) - 0.5 - (holoHash2(i) - 0.5) * 0.5) / 0.5;
  c += max(0.0, 1.0 - sqrt(s.x) - sqrt(s.y)) * twinkle * 1.4;
  return c * 0.86;
}

static float3 holoMetal(float2 p, float2 l, float kind) {
  float b = pow(0.5 + 0.5 * sin(p.x * 5.0 - p.y * 4.0 + l.x * 7.0 + l.y * 4.0), 2.0);
  float3 silver = mix(float3(0.5, 0.52, 0.58), float3(1.0), b);
  float3 gold = mix(float3(0.6, 0.36, 0.08), float3(1.0, 0.9, 0.5), b);
  float3 c = kind > 2.5 ? gold : silver;
  return mix(c, c * holoHue(p.x * 0.5 + p.y * 0.7 + l.x * 0.9) * 1.6, 0.42) * 0.92;
}

static float holoGlare(float2 p, float2 l) {
  float d = abs(dot(p - l * float2(0.75, 0.5), normalize(float2(1.0, 0.55))));
  return pow(max(0.0, 1.0 - d * 3.2), 3.0);
}

// MARK: Layers

// The foil behind the scene. shift: how far the tilt slides it, in card widths.
[[ stitchable ]] half4 holoFoil(
  float2 position, half4 color, float2 size, float2 light, float2 shift, float time, float kind
) {
  float2 p = (position - size * 0.5) / size.x - shift;
  return half4(half3(saturate(holoFoilColor(p, light, time, kind) * 1.12)), 1.0h) * color.a;
}

// A drawn scene. Its flat green sky (#00FFB9) turns clear, so the foil shows there.
[[ stitchable ]] half4 holoScene(float2 position, half4 color, float2 size, float2 light) {
  float3 c = float3(color.rgb);
  float3 sky = float3(0.0, 1.0, 0.725);
  float k = saturate(((min(c.g, c.b) - c.r) / 0.725 - 0.5) / 0.45);
  if (k > 0.97) return half4(0.0h);
  // `c - k * sky` is already multiplied by what is left of the pixel.
  float3 ink = max(c - k * sky, 0.0);
  float2 p = (position - size * 0.5) / size.x;
  ink *= 0.8 + 0.16 * holoHue(p.x * 0.6 + p.y * 0.5 + light.x * 0.8);
  return half4(half3(ink), half(1.0 - k));
}

// Everything over the picture and under the character: shade, glare and the metal frame.
[[ stitchable ]] half4 holoFrame(float2 position, half4 color, float2 size, float2 light, float kind) {
  float2 p = (position - size * 0.5) / size.x;
  float aa = 0.6 / size.x;
  float outside = holoBox(p, float2(0.5, holoAspect * 0.5), 0.065);
  float window = holoBox(p, float2(0.45, holoAspect * 0.5 - 0.05), 0.03);
  float glare = holoGlare(p, light);

  float shade = mix(0.5, 1.0, smoothstep(0.0, 0.05, -window));
  shade *= 1.0 - 0.55 * smoothstep(holoAspect * 0.5 - 0.36, holoAspect * 0.5, p.y);
  float shine = glare * 0.2;
  float4 over = float4(float3(shine), max(1.0 - shade, shine));

  float3 metal = holoMetal(p, light, kind) + glare * 0.18;
  metal *= 1.0 - (1.0 - smoothstep(-aa, aa, abs(outside + 0.006) - 0.006));
  over = mix(over, float4(metal, 1.0), smoothstep(-aa, aa, window));
  over = mix(over, float4(0.0, 0.0, 0.0, 1.0), 1.0 - smoothstep(-aa, aa, abs(window) - 0.0075));
  over *= 1.0 - smoothstep(-aa, aa, outside);
  return half4(saturate(over));
}

// The back, without its words.
[[ stitchable ]] half4 holoBack(float2 position, half4 color, float2 size, float2 light, float time, float kind) {
  float2 p = (position - size * 0.5) / size.x;
  float aa = 0.6 / size.x;
  float outside = holoBox(p, float2(0.5, holoAspect * 0.5), 0.065);
  float window = holoBox(p, float2(0.45, holoAspect * 0.5 - 0.05), 0.03);
  float3 c = holoFoilColor(p, -light, time, kind) * 0.2 + float3(0.015, 0.015, 0.03) + holoGlare(p, light) * 0.12;
  c = mix(c, holoMetal(p, light, kind), smoothstep(-aa, aa, window));
  c *= smoothstep(-aa, aa, abs(window) - 0.0075);
  return half4(half3(saturate(c)), 1.0h) * half(1.0 - smoothstep(-aa, aa, outside));
}

// The card's light on the wall, as print dots. center and cardWidth in points.
[[ stitchable ]] half4 holoWall(
  float2 position, half4 color, float2 size, float2 center, float cardWidth, float2 light, float kind
) {
  float2x2 turn = float2x2(float2(0.8, -0.6), float2(0.6, 0.8));
  float2 g = turn * position / 9.0;
  float2 w = transpose(turn) * (floor(g) + 0.5) * 9.0;
  float2 c = (w - center) / cardWidth;
  float away = max(0.0, holoBox(c - light * float2(0.1, 0.06), float2(0.5, holoAspect * 0.5), 0.1));
  float fade = smoothstep(0.0, 0.42, (size.y - w.y) / cardWidth) * smoothstep(0.0, 0.3, w.y / cardWidth);
  float around = atan2(c.y, c.x) / holoTau;
  float flicker = 0.72 + 0.28 * cos(around * holoTau * 3.0 + light.x * 4.0 + light.y * 3.0);
  float r = 0.62 * exp(-away * 3.1) * flicker * fade;
  float a = (1.0 - smoothstep(r - 0.07, r + 0.07, length(fract(g) - 0.5))) * step(0.05, r) * 0.4;
  float3 ink = kind > 2.5
    ? mix(float3(1.0, 0.72, 0.15), holoHue(around + light.x * 0.4), 0.25)
    : holoHue(around + away * 0.6 + light.x * 0.5);
  return half4(half3(ink * a), half(a));
}
