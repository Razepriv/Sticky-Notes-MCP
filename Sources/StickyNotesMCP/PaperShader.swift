/// The paper, the pin, and the crumpled ball, drawn on the GPU. It is compiled when the app starts, so building the
/// app needs no Metal toolchain. Lengths are in points, and y points down.
let paperShader = """
#include <metal_stdlib>
using namespace metal;

struct Sheet {
    float4 paper;     // its color, and its ruling: 0 plain, 1 ruled, 2 grid, 3 dotted
    float4 plastic;   // color of the pin
    float2 view;      // size of the whole view
    float2 origin;    // the paper's top left corner in the view
    float2 size;      // of the paper
    float2 tip;       // how far the bottom right corner is folded back
    float2 picture;   // size of the picture of the words, or 0 without one
    float radius;     // of the curl
    float roll;       // radius of the tube at the bottom when the note is rolled up
    float lift;       // how far the paper is off the surface; 1 is at rest
    float pin;        // 0 is pushed in, 1 is pulled out
    float hasPin;
    float hasPad;     // whether more sheets lie under this one
    float opacity;
    float scale;      // pixels per point
    float shade;      // how much a lifted corner darkens the sheet below it
};

struct Ball {
    float4 paper;
    float2 view;
    float2 center;
    float2 size;      // of the flat strip
    float2 place;     // of the strip on the paper it was torn from
    float2 sheet;     // size of that paper
    float radius;
    float crumple;    // 0 is flat, 1 is a ball
    float spin;
    float opacity;
    float seed;
    float unused;
};

constant float3 lightDirection = float3(-0.42, -0.56, 0.71);

static float hash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3 - 2 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), u.x), mix(hash(i + float2(0, 1)), hash(i + 1), u.x), u.y);
}

static float layered(float2 p) {
    float sum = 0, weight = 0.5;
    for (int i = 0; i < 4; i++) { sum += weight * noise(p); p = float2x2(1.6, 1.2, -1.2, 1.6) * p; weight *= 0.5; }
    return sum;
}

static float4 over(float4 top, float4 below) { return top + below * (1 - top.a); }
static float4 solid(float3 color, float alpha) { return float4(color * alpha, alpha); }

/// The paper itself: pulp, a few long fibres, fine grain, and a slow unevenness that catches the light.
static float3 paper(float2 m, float2 size, bool isBack, float4 look) {
    float3 color = isBack ? mix(look.rgb, float3(1), 0.13) : look.rgb;
    int ruling = int(look.w + 0.5);
    // The lines are printed on the front. The first one is below the top bar, and the words sit on them.
    if (ruling > 0 && !isBack && m.y > 40) {
        float3 blue = mix(look.rgb, float3(0.30, 0.50, 0.80), 0.42);
        float down = m.y - 44.8;
        float uneven = 0.80 + 0.20 * noise(m * float2(0.6, 0.1));
        if (ruling == 1) {
            float line = 1 - smoothstep(0.25, 0.75, abs(down - 22 * round(down / 22)));
            color = mix(color, blue, line * uneven);
            float margin = min(abs(m.x - 33.5), abs(m.x - 35.5));
            color = mix(color, mix(look.rgb, float3(0.90, 0.25, 0.30), 0.55), (1 - smoothstep(0.2, 0.65, margin)) * uneven);
        } else {
            float2 step = float2(11, 11), at = float2(m.x - 5, down);
            float2 off = abs(at - step * round(at / step));
            float mark = ruling == 2 ? 0.62 * (1 - smoothstep(0.2, 0.6, min(off.x, off.y))) : 1 - smoothstep(0.5, 1.0, length(off));
            color = mix(color, blue, mark * uneven);
        }
    }
    float pulp = layered(m * 0.55) - 0.47;
    // Short fibres that lie in every direction, so the paper does not look woven.
    float turn = noise(m * 0.09) * 6.3;
    float2 t = float2(m.x * cos(turn) - m.y * sin(turn), m.x * sin(turn) + m.y * cos(turn));
    float fibres = smoothstep(0.70, 0.95, noise(t * float2(0.28, 2.3) + 40));
    float grain = hash(floor(m * 2)) - 0.5;
    float waves = layered(m * 0.011 + 7) - 0.47;
    color *= 1 + 0.020 * pulp - 0.014 * fibres + 0.012 * grain + 0.036 * waves;
    if (!isBack) {
        // The glued strip lies flat. Below it the paper bows towards the viewer and into the light.
        float down = clamp(m.y / max(size.y, 1.0), 0.0, 1.0);
        float glue = 1 - smoothstep(30.0, 46.0, m.y);
        color *= 0.985 - 0.012 * glue + 0.024 * smoothstep(0.15, 1.0, down) - 0.014 * m.x / size.x;
    }
    return color;
}

static float inside(float2 m, float2 size, float scale) {
    float2 edge = min(m, size - m);
    return clamp(min(edge.x, edge.y) * scale + 0.5, 0.0, 1.0);
}

static float outsideBy(float2 m, float2 size) {
    float2 d = max(max(-m, m - size), 0.0);
    return length(d);
}

// Kept in range because tanh of a big number is not a number on the GPU.
static float softStep(float x) { return 0.5 + 0.5 * tanh(clamp(1.25 * x, -8.0, 8.0)); }

static float shadowOfBox(float2 p, float2 size, float blur) {
    float2 a = float2(softStep(p.x / blur), softStep(p.y / blur));
    float2 b = float2(softStep((size.x - p.x) / blur), softStep((size.y - p.y) / blur));
    return a.x * a.y * b.x * b.y;
}

// MARK: The pin

static float roundedDisc(float along, float across, float radius, float from, float to, float rounding) {
    float2 d = abs(float2(across, along - (from + to) / 2)) - float2(radius, (to - from) / 2) + rounding;
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - rounding;
}

/// Distance to the pin, and whether the nearest part is the steel needle.
static float2 pinDistance(float3 q, float3 axis, float out) {
    float along = dot(q, axis) - out;
    float across = length(q - axis * (along + out));
    float waist = 3.1 + 0.055 * (along - 9) * (along - 9);
    float body = max(across - waist, max(4.5 - along, along - 14.0)) * 0.72;
    float plastic = min(roundedDisc(along, across, 6.6, 3.2, 5.6, 1.1), roundedDisc(along + 0.020 * across * across, across, 6.9, 12.8, 15.8, 1.3) * 0.9);
    plastic = min(plastic, body);
    float needle = max(across - 0.55, max(-9.0 - along, along - 4.0));
    return plastic < needle ? float2(plastic, 0) : float2(needle, 1);
}

static float4 pinAt(float2 p, float out, float4 below, float3 plastic) {
    float3 axis = normalize(float3(0.16 + 0.30 * out, -0.50 - 0.10 * out, 0.95));
    float lifted = out * 5.5;
    // The shadow on the paper: from each point of it, look towards the light.
    float lit = 1, travelled = 0.6;
    float3 light = normalize(float3(-0.42, -0.62, 0.80));
    for (int i = 0; i < 44 && travelled < 34; i++) {
        float d = pinDistance(float3(p, 0) + light * travelled, axis, lifted).x;
        lit = min(lit, 0.5 + 0.5 * d / (0.20 * travelled + 0.30));
        if (lit < 0) break;
        travelled += clamp(abs(d) * 0.6, 0.35, 1.4);
    }
    lit = smoothstep(0.0, 1.0, clamp(lit, 0.0, 1.0));
    float4 color = float4(below.rgb * mix(0.66, 1.0, lit), below.a);

    float3 q = float3(p, 30);
    float nearest = 100;
    for (int i = 0; i < 70; i++) {
        float2 hit = pinDistance(q, axis, lifted);
        nearest = min(nearest, hit.x);
        if (hit.x < 0.02) {
            float2 e = float2(0.03, 0);
            float3 n = normalize(float3(
                pinDistance(q + e.xyy, axis, lifted).x - pinDistance(q - e.xyy, axis, lifted).x,
                pinDistance(q + e.yxy, axis, lifted).x - pinDistance(q - e.yxy, axis, lifted).x,
                pinDistance(q + e.yyx, axis, lifted).x - pinDistance(q - e.yyx, axis, lifted).x));
            float3 r = reflect(float3(0, 0, -1), n);
            float diffuse = max(dot(n, light), 0.0);
            float edge = pow(1 - max(n.z, 0.0), 3.0);
            // A window's reflection: a soft-edged rectangle in the direction of the light.
            float2 pane = r.xy - float2(0.02, -0.88);
            float window = smoothstep(0.24, 0.10, abs(pane.x)) * smoothstep(0.20, 0.08, abs(pane.y));
            float3 shade;
            if (hit.y > 0.5) {
                shade = mix(float3(0.30, 0.31, 0.34), float3(0.97), smoothstep(-0.5, 0.6, -r.y - r.x * 0.4));
            } else {
                shade = plastic * (0.46 + 0.66 * diffuse) + plastic * 0.30 * edge;
                shade += 0.10 * edge + 0.34 * window + 0.16 * pow(max(dot(r, light), 0.0), 26.0);
            }
            return float4(min(shade, 1.0), 1);
        }
        q.z -= hit.x;
        if (q.z < 0) break;
    }
    return color;
}

static float4 drawPin(float2 p, float out, float4 below, float scale, float3 plastic) {
    if (abs(p.x) > 50 || p.y < -30 || p.y > 58) return below;
    // Four looks at each pixel, for a smooth edge.
    float4 sum = 0;
    for (int i = 0; i < 4; i++) {
        float2 aside = float2(i & 1, i >> 1) * 0.5 - 0.25;
        sum += pinAt((p + aside / scale) / 1.2, out, below, plastic);
    }
    return sum / 4;
}

// MARK: The sheet

struct Corner { float4 position [[position]]; float2 p; };

vertex Corner sheetVertex(uint id [[vertex_id]], constant Sheet &sheet [[buffer(0)]]) {
    float2 uv = float2(id & 1, id >> 1);
    Corner out;
    out.position = float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1);
    out.p = uv * sheet.view;
    return out;
}

static float4 words(texture2d<float> picture, constant Sheet &sheet, float2 m) {
    if (sheet.picture.x <= 0) return 0;
    constexpr sampler linear(filter::linear, address::clamp_to_zero);
    return picture.sample(linear, m / sheet.picture);
}

static float brightness(float3 n) { return 0.42 + 0.58 * max(dot(n, lightDirection), 0.0) / lightDirection.z; }

fragment float4 sheetFragment(Corner in [[stage_in]], constant Sheet &sheet [[buffer(0)]],
                              texture2d<float> picture [[texture(0)]]) {
    float2 p = in.p - sheet.origin;
    float2 size = sheet.size;
    float3 shadowColor = float3(0.10, 0.07, 0.02);
    float4 color = 0;

    // Tight at the glued top, wide and soft at the bottom, where the paper stands away from the surface.
    float down = clamp(p.y / size.y, 0.0, 1.0);
    if (sheet.hasPad > 0) {
        float cast = 0.22 * shadowOfBox(p - float2(0.6, mix(1.5, 6.5, down) * sheet.lift), size,
                                        mix(3.0, 9.0, down) * sheet.lift);
        float touch = 0.17 * shadowOfBox(p - float2(0, 0.7), size, 1.4);
        color = solid(shadowColor, max(cast, touch));
        // The next sheets of the pad show as thin lines below and to the right.
        for (int i = 2; i >= 1; i--) {
            float2 m = p - float2(0.5, 0.9) * i;
            float covered = inside(m, size, sheet.scale) * (1 - smoothstep(0.0, 1.0, sheet.roll));
            color = over(solid(paper(float2(m.x, m.y), size, false, sheet.paper) * (0.955 - 0.035 * i), covered), color);
        }
    }

    float folded = length(sheet.tip);
    float4 top = 0;
    if (folded < 0.5) {
        float covered = inside(p, size, sheet.scale);
        float4 ink = words(picture, sheet, p);
        top = over(ink, solid(paper(p, size, false, sheet.paper), covered));
    } else {
        // The corner is bent around a cylinder that lies along the fold. `s` is measured across the fold.
        float2 d = sheet.tip / folded;
        float r = min(sheet.radius, folded * 0.24);
        float2 start = size - d * (folded + M_PI_F * r) / 2;
        float s = dot(p - start, d);
        float2 along = p - d * s;
        float edge = clamp((r - s) * sheet.scale + 0.5, 0.0, 1.0);
        float bend = asin(clamp(s / r, 0.0, 1.0));

        // What the lifted part darkens on the sheet below.
        if (s > 0) {
            float reach = exp(-max(s - r, 0.0) / (3 + r * 0.9));
            color = over(solid(shadowColor, 0.42 * sheet.shade * reach * inside(p, size, sheet.scale)), color);
        }
        // The front of the sheet, up to the fold.
        float2 front = along + d * (s < 0 ? s : r * bend);
        float covered = inside(front, size, sheet.scale) * edge;
        float3 frontColor = paper(front, size, false, sheet.paper) * brightness(float3(-d * sin(bend), cos(bend)));
        top = over(words(picture, sheet, front) * edge, solid(frontColor, covered));
        // The back of the sheet, on top of it.
        float angle = M_PI_F - bend;
        float2 back = along + d * (s < 0 ? M_PI_F * r - s : r * angle);
        float flap = inside(back, size, sheet.scale) * edge;
        float near = 0.34 * exp(-outsideBy(back, size) / (2.5 + r * 0.45)) * (1 - flap);
        top.rgb *= 1 - near * step(s, r);
        float3 backColor = paper(back, size, true, sheet.paper) * mix(0.70, 1.03, smoothstep(0.0, 1.0, (angle / M_PI_F - 0.5) * 2));
        backColor *= 1 - 0.09 * words(picture, sheet, back).a;
        top = over(solid(backColor, flap), top);
    }
    color = over(top, color);

    if (sheet.roll > 0.2) {
        float r = sheet.roll;
        float y = (p.y - (size.y - r)) / r;
        float covered = clamp((r - abs(p.y - (size.y - r))) * sheet.scale + 0.5, 0.0, 1.0)
                      * clamp((min(p.x + 1, size.x + 1 - p.x)) * sheet.scale + 0.5, 0.0, 1.0);
        float above = exp(-max(-(y + 1) * r, 0.0) / 4) * step(y, -1.0) * color.a;
        color.rgb *= 1 - 0.28 * above;
        float3 n = float3(0, y, sqrt(max(1 - y * y, 0.0)));
        float3 tube = paper(float2(p.x, p.y * 2.2 + 31), size, true, sheet.paper) * min(brightness(n), 1.05);
        // Paper wound around itself shows as darker rings at both ends.
        float end = min(p.x + 1, size.x + 1 - p.x);
        tube *= 1 - 0.30 * exp(-end / 1.4);
        color = over(solid(tube, covered), color);
    }
    if (sheet.hasPin > 0) color = drawPin(p - float2(size.x / 2, 16), sheet.pin, color, sheet.scale, sheet.plastic.rgb);
    return color * sheet.opacity;
}

// MARK: The ball

struct Crumb { float4 position [[position]]; float3 p; float3 local; float2 uv; };

constant int cells = 44;

static float3 field(float2 p, float seed) {
    return float3(noise(p + seed), noise(p + seed + 19.7), noise(p + seed + 47.3)) * 2 - 1;
}

vertex Crumb ballVertex(uint id [[vertex_id]], constant Ball &ball [[buffer(0)]]) {
    uint cell = id / 6, corner = id % 6;
    float2 steps[6] = { {0, 0}, {1, 0}, {0, 1}, {1, 0}, {1, 1}, {0, 1} };
    float2 uv = (float2(cell % cells, cell / cells) + steps[corner]) / cells;
    float2 flat = (uv - 0.5) * ball.size;

    // Folds of three sizes push every point somewhere inside a rough ball. Neighbours stay neighbours.
    float2 at = uv * float2(3.4, 2.6);
    float3 v = field(at, ball.seed) * 1.5 + field(at * 2.3, ball.seed + 5) * 0.85 + field(at * 5.1, ball.seed + 9) * 0.34;
    float reach = length(v);
    float3 balled = v / max(reach, 0.001) * min(reach, 1.0) * (0.74 + 0.30 * noise(at * 5.5 + ball.seed)) * ball.radius;

    // The edges go first.
    float early = length(uv - 0.5) * 0.8;
    float t = smoothstep(0.0, 1.0, clamp(ball.crumple * 1.5 - 0.5 + early * 0.6, 0.0, 1.0) * step(0.0001, ball.crumple));
    float3 local = mix(float3(flat, 0), balled, t);
    local.z += sin(t * M_PI_F) * 16 * (noise(at * 1.7 + ball.seed) - 0.3);

    float a = ball.spin, b = ball.spin * 0.63;
    float3 q = local;
    q = float3(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a), q.z);
    q = float3(q.x, q.y * cos(b) - q.z * sin(b), q.y * sin(b) + q.z * cos(b));

    Crumb out;
    float2 place = ball.center + q.xy;
    out.position = float4(place.x / ball.view.x * 2 - 1, 1 - place.y / ball.view.y * 2, 0.5 - q.z / 2000, 1);
    out.p = q;
    out.local = local;
    out.uv = uv;
    return out;
}

fragment float4 ballFragment(Crumb in [[stage_in]], constant Ball &ball [[buffer(0)]],
                             texture2d<float> picture [[texture(0)]]) {
    constexpr sampler linear(filter::linear, address::clamp_to_zero);
    float3 n = normalize(cross(dfdx(in.p), dfdy(in.p)));
    if (n.z < 0) n = -n;
    float3 color = paper(ball.place + in.uv * ball.size, ball.sheet, false, ball.paper);
    float light = 0.68 + 0.35 * max(dot(n, lightDirection), 0.0) / lightDirection.z;
    // Deep in the folds it is darker.
    float depth = mix(1.0, smoothstep(0.35, 1.0, length(in.local) / ball.radius), smoothstep(0.45, 1.0, ball.crumple));
    color *= mix(1.0, light * mix(0.78, 1.0, depth), smoothstep(0.0, 0.25, ball.crumple));
    float4 ink = picture.sample(linear, in.uv);
    color = ink.rgb + color * (1 - ink.a);
    return float4(min(color, 1.0), 1) * ball.opacity;
}
"""
