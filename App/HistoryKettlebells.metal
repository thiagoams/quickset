#include <metal_stdlib>
using namespace metal;

// Two glass kettlebells, ray marched. One holds sweat, the other holds socks.
// Lengths are in kettlebell units: the round body has a radius of about 1, and its middle is the origin.
// HistoryKettlebells.swift has the same shape and the same uniforms. Change both together.

/// true: socks. false: sweat.
constant bool holdsSocks [[function_constant(0)]];

constant float WALL = 0.145;
constant float FLOOR_Y = -0.80;
constant int BUBBLES = 10;
constant float3 INK = float3(0.07, 0.06, 0.05);

struct KettlebellUniforms {
  float2 pixels;      // Size of the picture.
  float2 slope;       // How far the surface leans, across and toward the viewer.
  float4 view;        // Center x, center y, pitch, yaw.
  float4 lean;        // Tilt x, tilt y, then cosine and sine of how far the lamps moved.
  float4 roomMap;     // Kettlebell units to room picture: origin, then scale.
  float4 absorb;      // What the sweat takes out of the light.
  float unitsPerPixel;
  float inkWidth;
  float level;
  float foam;
  float wet;
  float time;
  float energy;
  float mark;         // Last month's level. Below -5 there is none.
  float side;         // Which side the character stands on.
  float glow;
  float stink;
  float unused;
};

struct QuadVertex {
  float4 position [[position]];
  float2 at;
};

vertex QuadVertex kettlebellVertex(uint id [[vertex_id]]) {
  float2 corner = float2(id & 1 ? 1.0 : -1.0, id & 2 ? 1.0 : -1.0);
  return { float4(corner, 0.0, 1.0), corner };
}

// MARK: - Shape

static float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - h * h * k * 0.25;
}

static float smax(float a, float b, float k) { return -smin(-a, -b, k); }

static float roundedBox(float2 p, float2 halfSize, float radius) {
  float2 q = abs(p) - halfSize + radius;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}

/// Distance to the outside of the glass.
static float shell(float3 p) {
  float body = length(p * float3(1.0, 1.05, 1.0)) - 1.0;
  body = smax(body, -(p.y - FLOOR_Y), 0.20);
  float handle = length(float2(roundedBox(p.xy - float2(0.0, 0.86), float2(0.60), 0.36), p.z)) - 0.205;
  return smin(body, handle, 0.22);
}

static float3 shellNormal(float3 p) {
  const float2 e = float2(1.0, -1.0) * 0.0035;
  return normalize(
    e.xyy * shell(p + e.xyy) + e.yyx * shell(p + e.yyx) + e.yxy * shell(p + e.yxy) + e.xxx * shell(p + e.xxx)
  );
}

// MARK: - Noise

static float hash(float2 p) { return fract(precise::sin(dot(p, float2(41.3, 289.1))) * 43758.5); }

static float noise(float2 p) {
  float2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash(i), hash(i + float2(1, 0)), f.x),
    mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x),
    f.y
  );
}

/// smoothstep, but the edges may run downhill. Metal leaves that undefined.
static float ramp(float from, float to, float x) {
  float t = clamp((x - from) / (to - from), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

// MARK: - Light

static float slab(float2 q, float2 center, float2 halfSize, float soft) {
  float2 d = abs(q - center) - halfSize;
  return ramp(soft, -soft, max(d.x, d.y));
}

/// The basement as the glass sees it: strip light above, soft light on the left, the character next door.
static float3 surroundings(float3 d, constant KettlebellUniforms &u) {
  d.xy = float2x2(float2(u.lean.z, -u.lean.w), float2(u.lean.w, u.lean.z)) * d.xy;
  d = normalize(d + float3(0.0, u.lean.y * 0.5, 0.0));
  float3 c = mix(float3(0.80, 0.77, 0.71), float3(0.40, 0.37, 0.33), ramp(-0.05, -0.55, d.y));
  c = mix(c, float3(0.50, 0.48, 0.45), ramp(0.15, 0.75, d.y));
  if (d.y > 0.02) { c += float3(1.0, 0.97, 0.88) * 3.6 * slab(d.xz / d.y, float2(0.1, 0.55), float2(1.25, 0.20), 0.09); }
  if (d.x < -0.02) { c += float3(0.97, 0.99, 1.0) * 2.7 * slab(d.yz / -d.x, float2(0.38, 0.85), float2(0.62, 0.26), 0.10); }
  if (d.x > 0.02) { c += float3(0.9, 0.95, 1.0) * 0.9 * slab(d.yz / d.x, float2(0.1, 0.35), float2(0.75, 0.10), 0.10); }
  c += float3(0.30, 0.95, 0.98) * 0.55 * ramp(0.72, 0.98, dot(d, normalize(float3(u.side, 0.05, 0.25))));
  return c;
}

static float3 roomBehind(float2 s, texture2d<float> room, constant KettlebellUniforms &u) {
  constexpr sampler smooth(filter::linear, address::clamp_to_edge);
  return room.sample(smooth, u.roomMap.xy + float2(s.x, -s.y) * u.roomMap.zw).rgb;
}

// MARK: - Sweat

static float wave(float2 q, constant KettlebellUniforms &u) {
  float r = length(q);
  float slosh = 0.075 * sin(q.x * 5.2 + u.time * 9.0) * cos(q.y * 3.1) + 0.05 * cos(r * 9.0 - u.time * 13.0);
  return u.energy * slosh + 0.004 * sin(q.x * 7.0 + u.time * 1.7);
}

/// Height over the surface. Negative is under it. The sweat climbs a little at the glass.
static float aboveSweat(float3 p, constant KettlebellUniforms &u) {
  float climb = 0.035 * ramp(0.35, 0.95, length(p.xz));
  return p.y - u.level - dot(u.slope, p.xz) - wave(p.xz, u) - climb;
}

/// What a ray sees between where it enters the hollow (`a`) and where it leaves it (`a + dir * reach`).
static float3 sweatInside(
  float3 a, float3 dir, float reach, float3 insideNormal, float2 s, float2 bend,
  texture2d<float> room, constant KettlebellUniforms &u, constant float4 *bubbles
) {
  float3 absorb = u.absorb.xyz;
  float3 b = a + dir * reach;
  float3 backNormal = shellNormal(b);
  float startsAbove = aboveSweat(a, u);
  bool crosses = (startsAbove < 0.0) != (aboveSweat(b, u) < 0.0);

  float cut = reach;
  if (crosses) {
    float low = 0.0, high = reach;
    for (int i = 0; i < 9; i++) {
      float middle = (low + high) * 0.5;
      if ((aboveSweat(a + dir * middle, u) < 0.0) == (startsAbove < 0.0)) { low = middle; } else { high = middle; }
    }
    cut = (low + high) * 0.5;
  }
  float from = startsAbove < 0.0 ? 0.0 : (crosses ? cut : reach);
  float to = startsAbove < 0.0 && crosses ? cut : reach;
  float deep = to - from;
  float liquid = ramp(0.0, 0.05, deep);

  float3 back = roomBehind(s + bend * mix(0.5, 2.3, liquid) - backNormal.xy * mix(0.10, 0.22, liquid), room, u);
  float3 passes = exp(-absorb * (deep * 0.95 + 0.02 * liquid));
  float height = clamp(((a + dir * (from + to) * 0.5).y + 1.0) * 0.62, 0.0, 1.0);
  float3 body = exp(-absorb * (0.22 + deep * 0.62)) * (0.80 + 0.42 * height);

  // Light gathers on the side away from the lamp.
  float3 outward = normalize(b * float3(1.0, 1.0, 0.6) + float3(0.0, 0.1, 0.0));
  float focus = pow(max(dot(outward, normalize(float3(0.62, -0.52, 0.30))), 0.0), 5.0);
  body += exp(-absorb * 0.14) * focus * 1.5;
  passes += exp(-absorb * 0.3) * focus * 0.5;

  float ripple = noise(b.xy * float2(5.0, 3.4) + u.slope * 2.0 + u.time * 0.10) + noise(b.xy * float2(7.0, 5.0) - u.time * 0.13);
  ripple = pow(max(1.0 - abs(ripple - 1.0), 0.0), 7.0) * ramp(u.level, u.level - 1.1, b.y);
  back += exp(-absorb * 0.05) * ripple * 0.55 * liquid;
  float3 col = mix(back * mix(float3(1.0), passes, liquid), body, liquid * (1.0 - exp(-deep * 1.6)) * 0.62);

  for (int i = 0; i < BUBBLES; i++) {
    float4 bubble = bubbles[i];
    if (bubble.w < 0.004) { continue; }
    float3 k = bubble.xyz - a;
    float3 off = k - dir * clamp(dot(k, dir), from, to);
    float h = length(off) / bubble.w;
    if (h < 1.25) {
      float ring = ramp(0.55, 0.95, h) * ramp(1.22, 1.0, h);
      float2 w = off.xy / bubble.w;
      col += exp(-absorb * 0.12) * ring * 0.38;
      col += ramp(0.34, 0.12, length(w - float2(0.34, -0.36))) * 0.85;
      col -= float3(0.10, 0.09, 0.05) * ramp(1.0, 0.2, h) * 0.5;
    }
  }

  if (crosses && startsAbove > 0.0) {
    // Looking down on the surface.
    float3 q = a + dir * cut;
    float2 e = float2(0.012, 0.0);
    float3 up = normalize(float3(
      aboveSweat(q + e.xyy, u) - aboveSweat(q - e.xyy, u),
      0.024,
      aboveSweat(q + e.yyx, u) - aboveSweat(q - e.yyx, u)
    ));
    float mirror = 0.06 + 0.94 * pow(1.0 - max(dot(up, -dir), 0.0), 4.0);
    float wall = -(shell(q) + WALL);
    float3 top = exp(-absorb * 0.46) * (0.92 + 0.22 * ramp(0.7, -0.7, q.z));
    col = mix(col, top, 0.74) + surroundings(reflect(dir, up), u) * (mirror * 0.8 + 0.05);
    col *= 1.0 - 0.22 * ramp(0.10, 0.0, wall) * step(q.z, 0.0);
    float cells = noise(q.xz * 22.0 + u.time * 0.15) * 0.55 + noise(q.xz * 47.0) * 0.45;
    float froth = ramp(0.13 + 0.55 * u.foam, 0.0, wall + (cells - 0.5) * 0.16) * (0.30 + 0.70 * u.foam);
    col = mix(col, float3(1.0, 0.965, 0.84) * (0.86 + 0.22 * cells), clamp(froth, 0.0, 0.95));
    col += float3(1.0, 0.96, 0.80) * ramp(0.035, 0.0, wall) * 0.45;
  }

  // Foam against the front of the glass.
  float around = atan2(a.x, a.z);
  float thick = 0.022 + 0.10 * u.foam;
  float cells = noise(float2(around * 13.0, a.y * 30.0)) * 0.6 + noise(float2(around * 31.0, a.y * 62.0)) * 0.4;
  float band = ramp(thick, thick * 0.35, abs(startsAbove + thick * 0.35) + (cells - 0.5) * 0.05 * u.foam);
  col = mix(col, float3(1.0, 0.95, 0.78) * (0.88 + 0.2 * cells), band * (0.42 + 0.5 * u.foam));

  // Drops left on the glass.
  if (startsAbove > 0.0) {
    float2 q = float2(around * 5.5, a.y * 5.2 + u.time * 0.015);
    float2 cell = floor(q), f = fract(q) - 0.5;
    float h = hash(cell);
    float2 offset = float2(hash(cell + 3.1), hash(cell + 7.7)) * 0.5 - 0.25;
    float radius = 0.07 + 0.15 * h * h;
    float away = length((f - offset) * float2(1.0, 0.82)) / radius;
    float shows = step(0.50, h) * ramp(1.15 + u.wet, 0.2, startsAbove) * ramp(0.80, 0.62, abs(insideNormal.y));
    if (away < 1.0 && shows > 0.0) {
      float2 w = (f - offset) / radius;
      col = mix(col, exp(-absorb * 0.10) * (0.75 - 0.5 * w.y), 0.55 * shows * ramp(1.0, 0.8, away));
      col += shows * ramp(0.36, 0.10, length(w - float2(-0.3, 0.36))) * 0.8;
    }
  }
  return col;
}

// MARK: - Socks

static float3 socksInside(
  float3 a, float reach, float3 backNormal, float2 s, float2 bend, float3x3 camera,
  texture2d<float> room, texture2d<float> socks, constant KettlebellUniforms &u
) {
  constexpr sampler smooth(filter::linear, address::clamp_to_edge);
  // Hazier than the sweat, so socks read at phone size.
  float haze = 0.58 * ramp(0.0, 0.2, u.stink);
  float3 back = mix(roomBehind(s + bend * 0.5 - backNormal.xy * 0.10, room, u), float3(0.80, 0.79, 0.72), haze);
  back *= float3(0.93, 0.95, 0.90) * mix(1.0, 0.80, clamp(reach * 0.5, 0.0, 1.0));

  float2 q = s + bend * 0.62;
  float2 uv = ((q - u.view.xy) / u.unitsPerPixel) / u.pixels + 0.5;
  uv.y = 1.0 - uv.y;
  float4 pile = socks.sample(smooth, uv);
  float4 shadow = socks.sample(smooth, uv + float2(0.03, -0.035));
  back *= 1.0 - 0.30 * shadow.a * (1.0 - pile.a);

  float3 z = camera * float3(q, 0.0);
  float wall = -(shell(float3(z.xy, 0.0)) + WALL);
  float3 col = back * (1.0 - pile.a) + pile.rgb * mix(0.74, 1.12, ramp(-0.02, 0.34, wall));

  // Stale air. It lags behind the tilt and pools at the bottom.
  float2 g = float2(a.x * 1.7 - u.slope.x * 1.4, a.y * 1.5 + a.x * u.slope.x * 1.2 - u.time * 0.10);
  float fog = noise(g * 1.6 + noise(g * 2.3 + u.time * 0.16) * 1.4) * 0.62 + noise(g * 4.1 - u.time * 0.10) * 0.38;
  fog = ramp(0.38, 0.80, fog + 0.16 * ramp(0.5, -0.9, a.y + a.x * u.slope.x));
  fog *= ramp(0.0, 0.30, wall) * ramp(u.level + 0.75, u.level - 0.2, a.y);
  return mix(col, float3(0.60, 0.74, 0.20) * (0.86 + 0.3 * fog), fog * u.stink);
}

// MARK: - Glass

/// Everything around the kettlebell: its shadow, light that made it through the sweat, and the ink outline.
static float4 floorAround(float2 s, float2 at, float nearest, float pitchCosine, constant KettlebellUniforms &u) {
  float2 g = float2(s.x, (s.y - FLOOR_Y * pitchCosine) / 0.30);
  float2 wide = float2((g.x - 0.30) / 1.196, g.y / 1.5);
  float shade = 0.60 * exp(-pow(length(float2(g.x / 0.92, g.y * 1.25)), 3.0) * 1.1) + 0.22 * exp(-dot(wide, wide) * 1.1);
  float3 warm = 0.0;
  if (!holdsSocks) {
    float2 spot = float2((g.x - 0.52) / 0.55, (g.y + 0.25) / 0.75);
    warm = exp(-u.absorb.xyz * 0.42) * 0.52 * exp(-dot(spot, spot) * 1.6) * clamp((u.level + 1.0) * 0.9, 0.0, 1.0);
  }
  float4 c = float4(warm * 0.8, clamp(shade, 0.0, 0.8) * (1.0 - warm.r * 0.55));
  c *= ramp(1.0, 0.80, abs(at.x)) * ramp(1.0, 0.80, abs(at.y));
  float px = u.unitsPerPixel;
  float wobble = u.inkWidth * 0.45 * (noise(s * 7.0) - 0.5);
  float line = ramp(u.inkWidth + px * 0.7, u.inkWidth - px * 0.7, nearest + wobble);
  return mix(c, float4(INK, 1.0), line);
}

fragment float4 kettlebellFragment(
  QuadVertex in [[stage_in]],
  constant KettlebellUniforms &u [[buffer(0)]],
  constant float4 *bubbles [[buffer(1)]],
  texture2d<float> room [[texture(0)]],
  texture2d<float> socks [[texture(1), function_constant(holdsSocks)]]
) {
  float px = u.unitsPerPixel;
  float2 s = (in.at * u.pixels * 0.5) * px + u.view.xy;
  float cp = cos(u.view.z), sp = sin(u.view.z), cy = cos(u.view.w), sy = sin(u.view.w);
  float3x3 camera = float3x3(float3(cy, 0.0, -sy), float3(sy * sp, cp, cy * sp), float3(sy * cp, -sp, cy * cp));
  float3 rd = camera * float3(0.0, 0.0, -1.0);
  float3 ro = camera * float3(s, 4.0);

  float t = 1.8, nearest = 9.0;
  bool hit = false;
  for (int i = 0; i < 72; i++) {
    float d = shell(ro + rd * t);
    nearest = min(nearest, d);
    if (d < 0.0012) { hit = true; break; }
    t += d * 0.92;
    if (t > 6.4) { break; }
  }
  if (!hit) { return floorAround(s, in.at, nearest, cp, u); }

  float3 p = ro + rd * t;
  float3 n = shellNormal(p);
  float facing = max(dot(n, -rd), 0.0);
  float fresnel = 0.045 + 0.955 * pow(1.0 - facing, 4.2);
  float3 mirrored = surroundings(reflect(rd, n), u);

  // Through the glass wall.
  float3 r1 = refract(rd, n, 1.0 / 1.10);
  float2 bend = r1.xy - rd.xy;
  float glass = 0.012;
  bool reachesInside = false;
  for (int i = 0; i < 28; i++) {
    float d = shell(p + r1 * glass);
    if (d > 0.004 && glass > 0.05) { break; }
    if (d + WALL < 0.003) { reachesInside = true; break; }
    glass += max((d + WALL) * 0.9, 0.006);
  }

  float3 col;
  if (!reachesInside) {
    // Solid glass at the edge drags in whatever is beside it.
    col = roomBehind(s + n.xy * -0.55, room, u) * 0.62 + surroundings(refract(rd, n, 1.0 / 1.5), u) * 0.16;
    if (!holdsSocks) {
      float under = ramp(0.10, -0.10, p.y - u.level - dot(u.slope, p.xz));
      col = mix(col, exp(-u.absorb.xyz * 0.5) * 1.05, 0.42 * under);
    }
  } else {
    float3 a = p + r1 * glass;
    float3 insideNormal = shellNormal(a);
    bool startsWet = !holdsSocks && aboveSweat(a, u) < 0.0;
    float3 r2 = normalize(mix(rd, r1, startsWet ? 1.0 : 0.35));
    float reach = 0.02;
    for (int i = 0; i < 34; i++) {
      float d = -(shell(a + r2 * reach) + WALL);
      if (d < 0.003 && reach > 0.05) { break; }
      reach += max(d * 0.92, 0.008);
    }
    if (holdsSocks) {
      col = socksInside(a, reach, shellNormal(a + r2 * reach), s, bend, camera, room, socks, u);
    } else {
      col = sweatInside(a, r2, reach, insideNormal, s, bend, room, u, bubbles);
    }
    // The inner wall has its own, fainter reflection. That second line is what reads as thick glass.
    float inner = 0.03 + 0.5 * pow(1.0 - max(dot(insideNormal, -rd), 0.0), 3.0);
    col += surroundings(reflect(r1, insideNormal), u) * inner * 0.34;
  }

  col *= exp(-glass * float3(0.62, 0.34, 0.42) * 0.9);
  col = mix(col, col * float3(0.50, 0.56, 0.54), ramp(0.52, 0.12, facing) * 0.62);
  col = col * (1.0 - fresnel * 0.75) + mirrored * fresnel * 0.92;
  col += max(mirrored - 1.2, 0.0) * (holdsSocks ? 0.11 : 0.20);

  if (u.mark > -5.0) {
    // Last month, engraved around the glass.
    float y = p.y - u.mark;
    float dash = ramp(0.30, 0.22, abs(fract(atan2(n.x, n.z) * 5.2) - 0.5)) * step(0.0, n.z) * ramp(0.12, 0.35, facing);
    float line = ramp(u.inkWidth * 0.72 + px, u.inkWidth * 0.72 - px * 0.5, abs(y));
    col = mix(col, float3(0.10, 0.08, 0.05), line * dash * 0.82);
    col += 0.28 * ramp(px * 1.8, 0.0, abs(y + u.inkWidth)) * dash;
  }
  col += float3(0.55, 0.98, 0.99) * u.glow * (0.16 + 0.8 * pow(1.0 - facing, 2.0));
  col = mix(INK, col, ramp(0.0, 0.17, facing));
  return float4(saturate(col), 1.0);
}

// MARK: - One sock

struct SockUniforms {
  float4 box;     // Center, then half size, in kettlebell units.
  float2 turn;    // Cosine and sine.
  float2 toClip;  // Kettlebell units to clip space.
  float2 lean;
  float depth;    // 0 at the back of the pile, 1 at the front.
  float unused;
};

vertex QuadVertex kettlebellSockVertex(uint id [[vertex_id]], constant SockUniforms &u [[buffer(0)]]) {
  float2 corner = float2(id & 1 ? 1.0 : -1.0, id & 2 ? 1.0 : -1.0);
  float2 p = corner * u.box.zw;
  p = float2(p.x * u.turn.x - p.y * u.turn.y, p.x * u.turn.y + p.y * u.turn.x) + u.box.xy;
  return { float4(p * u.toClip, 0.0, 1.0), float2(corner.x * 0.5 + 0.5, 0.5 - corner.y * 0.5) };
}

/// The flat drawing, lit by its height map so it looks stuffed.
fragment float4 kettlebellSockFragment(
  QuadVertex in [[stage_in]],
  constant SockUniforms &u [[buffer(0)]],
  texture2d<float> art [[texture(0)]],
  texture2d<float> relief [[texture(1)]]
) {
  constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
  float4 c = art.sample(smooth, in.at);
  if (c.a < 0.02) { discard_fragment(); }
  float2 tilt = relief.sample(smooth, in.at).xy * 2.0 - 1.0;
  tilt = float2(tilt.x * u.turn.x - tilt.y * u.turn.y, tilt.x * u.turn.y + tilt.y * u.turn.x);
  float3 n = normalize(float3(tilt * 1.5, 0.62));
  float3 light = normalize(float3(-0.42 - u.lean.x * 0.8, 0.78, 0.55 + u.lean.y));
  float rim = pow(1.0 - n.z, 2.0) * max(n.x * 0.7 - n.y * 0.3, 0.0);
  float3 k = c.rgb / max(c.a, 0.001) * (0.62 + 0.80 * max(dot(n, light), 0.0)) * mix(0.70, 1.12, u.depth);
  k += float3(0.55, 0.9, 0.9) * rim * 0.16;
  k += pow(max(dot(n, normalize(light + float3(0.0, 0.0, 1.0))), 0.0), 22.0) * 0.16;
  return float4(k * c.a, c.a);
}
