/// The plush creature. It is added to the end of `paperShader`. In here y points up from its feet.
let creatureShader = """

struct Plush {
    float4 fur;
    float4 cloth;     // color of what it wears
    float4 inkwell;   // color of its pen
    float2 view;      // size of the whole view
    float2 feet;      // where it stands in the view, y pointing down
    float2 gaze;      // where it looks, each part from -1 to 1
    float2 left;      // its hands, seen from the front
    float2 right;
    float2 tip;       // of the pen
    float scale;      // pixels per point
    float squash;     // 1 at rest, less when pressed flat
    float lean;       // in radians
    float open;       // eyes: 0 closed, 1 open
    float happy;      // 1 smiles with its eyes
    float pen;        // 0 has none, 1 has it out
    float kind;       // 1 cat, 2 bunny, 3 bear, 4 frog, 5 dragon
    float outfit;     // 1 party hat, 2 bow tie, 3 scarf
    float height;     // above the paper it casts its shadow on
    float wag;
};

static float egg(float3 p, float3 r) {
    float a = length(p / r), b = length(p / (r * r));
    return a * (a - 1) / max(b, 0.0001);
}

static float limb(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
    return length(pa - ba * h) - mix(ra, rb, h);
}

static float melt(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

static float2 nearer(float2 a, float2 b) { return a.x < b.x ? a : b; }

/// Into the creature's own upright shape.
static float3 upright(float3 q, constant Plush &c) {
    float s = sin(-c.lean), k = cos(-c.lean);
    q.xy = float2(q.x * k - q.y * s, q.x * s + q.y * k);
    float wide = 1 / sqrt(c.squash);
    return float3(q.x / wide, q.y / c.squash, q.z / wide);
}

/// Distance and material: 1 fur, 2 nose, 3 horn, 4 cloth, 5 second cloth, 6 pen, 7 pen point.
static float2 plushAt(float3 q, constant Plush &c) {
    int kind = int(c.kind + 0.5), outfit = int(c.outfit + 0.5);
    float3 m = float3(abs(q.x), q.y, q.z);
    float fur = melt(egg(q - float3(0, 11.5, 0), float3(12.2, 12.5, 10.5)), egg(q - float3(0, 30, 1), float3(16, 13, 13)), 4.0);
    fur = melt(fur, egg(m - float3(6.8, 2.8, 7.5), float3(5.0, 3.2, 6.2)), 1.5);
    fur = min(fur, limb(q, float3(-10, 17.5, 4), float3(c.left, 9), 3.5, 3.9));
    fur = min(fur, limb(q, float3(10, 17.5, 4), float3(c.right, 9), 3.5, 3.9));
    float2 best = float2(100, 1);

    if (kind == 1) {
        fur = melt(fur, limb(m, float3(9.2, 37.5, 0), float3(12.4, 46.5, -1), 5.0, 0.9), 2.5);
        float3 a = float3(9, 5, -8), b = float3(18, 7 + c.wag * 2, -8), e = float3(20.5 + c.wag * 3, 17, -7);
        fur = min(fur, melt(limb(q, a, b, 2.9, 2.7), limb(q, b, e, 2.7, 2.4), 2.0));
        fur = melt(fur, egg(m - float3(2.9, 25.6, 12.6), float3(4.1, 3.1, 3.0)), 1.6);
    } else if (kind == 2) {
        float3 ear = m - float3(0, 0, 0);
        float flat = limb(float3(ear.x, ear.y, ear.z * 1.7), float3(6.0, 40, 0), float3(8.2 + c.wag, 57, -2), 3.6, 3.0) / 1.25;
        fur = melt(fur, flat, 2.0);
        fur = min(fur, length(q - float3(11, 8, -8)) - 5.0);
        fur = melt(fur, egg(m - float3(2.6, 25.6, 12.8), float3(3.7, 3.0, 2.8)), 1.6);
    } else if (kind == 3) {
        fur = melt(fur, length(m - float3(12.0, 40.5, -1)) - 5.2, 1.5);
        fur = min(fur, length(q - float3(10.5, 6, -8)) - 3.6);
        fur = melt(fur, egg(q - float3(0, 26.2, 12.4), float3(6.6, 4.9, 4.2)), 1.2);
    } else if (kind == 4) {
        fur = melt(fur, length(m - float3(8.8, 41, 4)) - 6.1, 2.5);
    } else {
        fur = melt(fur, egg(q - float3(0, 26.0, 12.0), float3(7.6, 5.2, 5.6)), 2.5);
        float3 a = float3(8, 4.5, -7), b = float3(19, 4 + c.wag, -7), e = float3(25 + c.wag * 2, 11, -6);
        fur = min(fur, melt(limb(q, a, b, 4.2, 2.8), limb(q, b, e, 2.8, 0.9), 2.0));
        best = nearer(best, float2(limb(m, float3(7.2, 40.5, 0), float3(10.8, 49.5, -3), 2.5, 0.6), 3));
        // Small wings, and a crest between the horns.
        float3 w = m - float3(15.5, 20, -6);
        float wing = max(egg(w, float3(7.5, 8.5, 1.5)), -(length(w - float3(5.5, -8, 0)) - 6.5));
        best = nearer(best, float2(wing * 0.8, 3));
        best = nearer(best, float2(limb(q, float3(0, 42, 1), float3(0, 47, -2.5), 2.1, 0.5), 3));
    }
    best = nearer(best, float2(fur, 1));
    if (kind == 1 || kind == 2) best = nearer(best, float2(egg(q - float3(0, 27.9, 15.6), float3(1.7, 1.2, 1.1)), 2));
    if (kind == 3) best = nearer(best, float2(egg(q - float3(0, 28.8, 16.0), float3(2.4, 1.7, 1.4)), 2));

    if (outfit == 1) {
        float3 h = q - float3(0, 41.2, 1);
        float along = clamp(h.y / 15, 0.0, 1.0);
        float cone = max((length(h.xz) - mix(6.8, 0.4, along)) * 0.88, max(-h.y, h.y - 15.5));
        best = nearer(best, float2(cone - 0.3, 4));
        best = nearer(best, float2(length(h - float3(0, 16.5, 0)) - 2.2 + 0.35 * sin(h.x * 5) * sin(h.y * 5), 5));
    } else if (outfit == 2) {
        float3 t = q - float3(0, 18.6, 11.6);
        float bow = limb(float3(abs(t.x), t.y, t.z), float3(1.2, 0, 0), float3(6.2, 0, -0.8), 1.0, 3.3);
        best = nearer(best, float2(max(bow, abs(t.z) - 1.9), 4));
        best = nearer(best, float2(egg(t - float3(0, 0, 1), float3(1.9, 2.0, 1.7)), 5));
    } else if (outfit == 3) {
        float3 t = q - float3(0, 18.8, 1);
        float ring = length(float2(length(t.xz) - 10.8, t.y * 0.85)) - 2.7;
        best = nearer(best, float2(ring, 4));
        float3 e = q - float3(6.6, 11.8, 12.2);
        float2 d = abs(float2(e.x + e.y * 0.10, e.y)) - float2(2.2, 5.6);
        float end = length(max(float3(d, abs(e.z + e.y * 0.05) - 0.9), 0.0)) - 0.6;
        best = nearer(best, float2(end * 0.9, 4));
    }

    if (c.pen > 0.02) {
        // It holds the pen near its point.
        float3 tip = float3(c.tip, 11), hand = float3(c.left, 12.5);
        float3 way = normalize(hand - tip);
        float3 far = tip + way * (6 + 17 * c.pen);
        best = nearer(best, float2(limb(q, tip + way * 4, far, 1.5, 1.5), 6));
        best = nearer(best, float2(limb(q, tip, tip + way * 4, 0.35, 1.45), 7));
    }
    return best;
}

static float3 plushColor(float3 q, float material, constant Plush &c) {
    int kind = int(c.kind + 0.5);
    float3 fur = c.fur.rgb;
    float light = dot(fur, float3(0.3, 0.6, 0.1));
    if (material > 6.5) return float3(0.80, 0.80, 0.83);
    if (material > 5.5) return c.inkwell.rgb;
    if (material > 4.5) return float3(0.97, 0.94, 0.86);
    if (material > 3.5) {
        float stripe = int(c.outfit + 0.5) == 1 ? smoothstep(-0.1, 0.1, sin(q.y * 1.15 + q.x * 0.5))
                     : int(c.outfit + 0.5) == 3 ? smoothstep(-0.15, 0.15, sin((abs(q.x) < 9 && q.y < 16 ? q.y : atan2(q.x, q.z) * 9) * 1.5))
                     : 1 - smoothstep(0.55, 0.45, length(fract(q.xy * 0.42) - 0.5) * 1.9);
        return mix(float3(0.97, 0.95, 0.90), c.cloth.rgb, stripe);
    }
    if (material > 2.5) return float3(0.96, 0.88, 0.70);
    if (material > 1.5) return kind == 3 ? float3(0.12, 0.08, 0.07) : float3(0.86, 0.42, 0.46);

    float3 pale = mix(fur, float3(1.0, 0.97, 0.92), kind == 4 ? 0.50 : 0.62);
    float3 dark = fur * 0.55;
    float3 color = fur;
    float front = smoothstep(2.0, 5.0, q.z);
    float2 m = float2(abs(q.x), q.y);
    // Belly, muzzle, and the inside of the ears.
    color = mix(color, pale, front * (1 - smoothstep(0.85, 1.05, length((q.xy - float2(0, 10.5)) / float2(7.8, 8.6)))));
    if (kind != 4) color = mix(color, pale, front * (1 - smoothstep(0.88, 1.05, length((q.xy - float2(0, 25.2)) / float2(kind == 5 ? 7.8 : 6.8, 4.9)))));
    float3 pink = mix(fur, float3(0.98, 0.66, 0.66), 0.72);
    if (kind == 1) {
        color = mix(color, pink, (1 - smoothstep(0.7, 1.1, length((m - float2(11.0, 41.8)) / float2(2.4, 3.4)))) * step(0.5, q.z));
        // Tabby stripes on the forehead and down the sides.
        float brow = smoothstep(0.75, 0.35, abs(m.x - (m.x > 1.7 ? 3.4 : 0.0))) * smoothstep(36.0, 37.5, q.y) * smoothstep(43.5, 41.0, q.y);
        float side = smoothstep(0.2, 0.7, sin(q.y * 1.5)) * smoothstep(12.2, 14.0, m.x) * smoothstep(38.0, 34.0, q.y);
        color = mix(color, dark, 0.55 * max(brow * front, side));
    }
    if (kind == 2) color = mix(color, pink, (1 - smoothstep(0.7, 1.05, length((m - float2(7.5, 49.5)) / float2(1.9, 7.0)))) * step(0.3, q.z));
    if (kind == 3) color = mix(color, pale, (1 - smoothstep(0.7, 1.05, length((m - float2(12.2, 40.8)) / 3.0))) * step(1.0, q.z));
    if (kind == 5) color = mix(color, pale * 0.86, front * smoothstep(0.75, 0.95, abs(sin(q.y * 0.95))) * (1 - smoothstep(0.80, 0.95, length((q.xy - float2(0, 10.5)) / float2(7.8, 8.6)))));

    if (q.z > 3 && q.y > 19) {
        float2 eye = kind == 4 ? float2(8.8, 41.6) : float2(6.9, 31.8);
        float2 size = kind == 4 ? float2(3.3, 3.6) : float2(2.55, 3.15);
        // Cheeks.
        float2 cheek = (m - float2(11.0, kind == 4 ? 28.5 : 26.4)) / float2(2.9, 1.9);
        color = mix(color, mix(fur, float3(1.0, 0.45, 0.46), 0.62), 0.75 * (1 - smoothstep(0.4, 1.1, length(cheek))));
        // Mouth.
        float line;
        if (kind == 4 || kind == 5) {
            float wide = kind == 4 ? 7.5 : 5.0, low = kind == 4 ? 26.5 : 23.6;
            float bend = low + 0.045 * (kind == 4 ? 1.0 : 1.6) * q.x * q.x;
            line = max(abs(q.y - bend) - 0.42, m.x - wide);
        } else {
            float2 o = m - float2(1.75, 25.6);
            line = max(abs(length(o) - 1.75) - 0.38, o.y);
            line = min(line, max(abs(q.x) - 0.36, max(25.6 - q.y, q.y - 27.6)));
        }
        color = mix(color, float3(0.20, 0.10, 0.10), 0.85 * (1 - smoothstep(-0.12, 0.28, line)));
        if (kind == 5) color = mix(color, dark, 0.8 * (1 - smoothstep(0.5, 1.0, length((m - float2(2.4, 28.2)) / float2(0.85, 0.6)))));
        // Eyes: open, closed, or smiling.
        float shut = 1 - c.open;
        float2 e = m - eye;
        if (c.happy > 0.5 || c.open < 0.12) {
            float bow = c.happy > 0.5 ? -0.20 : 0.16;
            float arc = max(abs(e.y - bow * e.x * e.x + (c.happy > 0.5 ? -0.8 : 0.9)) - 0.48, abs(e.x) - size.x * 1.05);
            color = mix(color, float3(0.10, 0.07, 0.08), 1 - smoothstep(-0.15, 0.30, arc));
        } else {
            float2 d = e / float2(size.x, size.y * max(c.open, 0.1));
            float inEye = 1 - smoothstep(0.90, 1.06, length(d));
            float2 plain = float2(q.x - (q.x < 0 ? -eye.x : eye.x), e.y);
            float2 to = c.gaze * float2(0.95, 0.85);
            float3 ball = mix(float3(0.23, 0.13, 0.09), float3(0.045, 0.035, 0.05), 1 - smoothstep(1.2, 2.3, length(plain - to)));
            ball += 0.10 * smoothstep(0.0, -3.0, plain.y);
            ball = mix(ball, float3(1), 1 - smoothstep(0.62, 0.95, length(plain - to * 0.55 - float2(-0.85, 1.15))));
            ball = mix(ball, float3(0.85), 0.8 * (1 - smoothstep(0.25, 0.5, length(plain - to * 0.55 - float2(0.95, -0.95)))));
            color = mix(color, ball, inEye * step(shut, 0.98));
        }
    }
    return color * (0.97 + 0.06 * light);
}

vertex Corner plushVertex(uint id [[vertex_id]], constant Plush &c [[buffer(0)]]) {
    float2 uv = float2(id & 1, id >> 1);
    Corner out;
    out.position = float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1);
    out.p = uv * c.view;
    return out;
}

fragment float4 plushFragment(Corner in [[stage_in]], constant Plush &c [[buffer(0)]]) {
    float2 p = in.p - c.feet;
    // Its shadow gets wider and fainter as it leaves the ground.
    float2 s = (p - float2(2.0, 0.5) - c.height * float2(0.12, 1.0)) / float2(16 + c.height * 0.12, 4.2 + c.height * 0.06);
    float shade = 0.40 * exp(-dot(s, s) * 1.6) / (1 + c.height * 0.05);
    float4 below = float4(float3(0.10, 0.07, 0.02) * shade, shade);
    if (abs(p.x) > 38 || p.y > 8 || p.y < -76) return below;

    float3 light = normalize(float3(-0.45, 0.70, 0.62));
    float4 sum = 0;
    for (int look = 0; look < 4; look++) {
        float2 aside = (float2(look & 1, look >> 1) * 0.5 - 0.25) / c.scale;
        float3 q = float3(p.x + aside.x, -(p.y + aside.y), 27);
        float shrink = min(c.squash, 1 / sqrt(c.squash)) * 0.92;
        float4 seen = below;
        for (int i = 0; i < 44; i++) {
            float2 hit = plushAt(upright(q, c), c);
            if (hit.x < 0.05) {
                float3 u = upright(q, c);
                float2 e = float2(1, -1) * 0.12;
                float3 n = normalize(e.xyy * plushAt(u + e.xyy, c).x + e.yyx * plushAt(u + e.yyx, c).x
                                   + e.yxy * plushAt(u + e.yxy, c).x + e.xxx * plushAt(u + e.xxx, c).x);
                float3 color = plushColor(u, hit.y, c);
                bool isSoft = hit.y < 1.5 || (hit.y > 3.5 && hit.y < 5.5);
                bool isEye = hit.y < 1.5 && dot(color, float3(1)) < 0.5;
                if (isSoft && !isEye) {
                    // Short pile that lies every which way.
                    float2 f = u.xy * 2.1 + u.z * 0.7;
                    n = normalize(n + 0.30 * (float3(noise(f), noise(f + 17), noise(f + 31)) - 0.5));
                    color *= 0.93 + 0.14 * noise(u.xy * float2(4.2, 2.6) + u.z);
                }
                float wrapped = clamp((dot(n, light) + 0.45) / 1.45, 0.0, 1.0);
                float open = clamp(plushAt(u + n * 2.6, c).x / 2.6, 0.0, 1.0);
                float ground = clamp(0.62 + u.y * 0.03, 0.0, 1.0);
                float3 lit = color * (0.40 + 0.72 * wrapped) * mix(0.62, 1.0, open) * ground;
                float rim = pow(1 - clamp(n.z, 0.0, 1.0), 2.5);
                if (isSoft && !isEye) lit += rim * 0.20 * (color + 0.25);
                float gloss = isEye ? 0.0 : hit.y > 5.5 ? 0.6 : hit.y > 1.5 && hit.y < 3.5 ? 0.35 : 0.0;
                lit += gloss * pow(max(dot(reflect(float3(0, 0, -1), n), light), 0.0), 22.0);
                seen = float4(min(lit, 1.0), 1);
                break;
            }
            q.z -= hit.x * shrink;
            if (q.z < -16) break;
        }
        sum += seen;
    }
    return sum / 4;
}
"""
