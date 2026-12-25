// Made by scripts/site/make.sh from Sources/StickyNotesMCP/CreatureShader.swift. Do not edit.
export const creatureShader = `#version 300 es
precision highp float;
precision highp int;
uniform vec4 c_fur;
uniform vec4 c_cloth;
uniform vec4 c_inkwell;
uniform vec2 c_view;
uniform vec2 c_feet;
uniform vec2 c_gaze;
uniform vec2 c_left;
uniform vec2 c_right;
uniform vec2 c_tip;
uniform float c_scale;
uniform float c_squash;
uniform float c_lean;
uniform float c_open;
uniform float c_happy;
uniform float c_pen;
uniform float c_kind;
uniform float c_outfit;
uniform float c_height;
uniform float c_wag;
uniform float c_lie;
uniform float c_perk;
uniform float c_breath;
uniform float c_twitch;
in vec2 at;
float hash3(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}
float noise3(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    vec4 low = vec4(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)));
    vec4 high = vec4(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + 1.0));
    vec4 a = mix(low, high, u.z);
    return mix(mix(a.x, a.y, u.x), mix(a.z, a.w, u.x), u.y);
}
float egg(vec3 p, vec3 r) {
    float a = length(p / r), b = length(p / (r * r));
    return a * (a - 1.0) / max(b, 0.0001);
}
float limb(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
    return length(pa - ba * h) - mix(ra, rb, h);
}
float limb2(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0));
}
float melt(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}
vec2 turned(vec2 p, float angle) {
    float s = sin(angle), k = cos(angle);
    return vec2(p.x * k - p.y * s, p.x * s + p.y * k);
}
/// Into the creature's own upright shape.
vec3 upright(vec3 q) {
    q.xy = turned(q.xy, -c_lean);
    float wide = 1.0 / sqrt(c_squash);
    return vec3(q.x / wide, q.y / c_squash, q.z / wide);
}
/// The middle of its head. Lying, its chin rests on the paper.
vec3 headAt() {
    int kind = int(c_kind + 0.5);
    vec3 up = kind == 4 ? vec3(0.0, 27.0, 2.0) : vec3(0.0, 30.0, 2.0);
    vec3 down = kind == 4 ? vec3(0.0, 19.5, 3.0) : vec3(-13.0, 14.6, 8.0);
    return mix(up, down + vec3(0.0, c_perk * 2.2 + c_breath * 0.5, 0.0), c_lie);
}
/// Seen from its head: it turns to what it looks at.
vec3 fromHead(vec3 q) {
    vec3 h = q - headAt();
    float side = int(c_kind + 0.5) == 4 ? 0.0 : c_lie;
    h.xy = turned(h.xy, side * (0.07 - 0.10 * c_perk));
    h.xz = turned(h.xz, c_gaze.x * 0.24);
    h.yz = turned(h.yz, -c_gaze.y * 0.12);
    return h;
}
/// A soft thick line through four places.
vec3 along(vec3 a, vec3 b, vec3 e, vec3 t, float u) {
    float v = 1.0 - u;
    return a * v * v * v + b * 3.0 * v * v * u + e * 3.0 * v * u * u + t * u * u * u;
}
float tailAt(vec3 q) {
    float L = c_lie, w = c_wag;
    bool isCat = int(c_kind + 0.5) == 1;
    vec3 a = mix(vec3(8.0, 5.0, -7.0), vec3(29.0, 8.0, -2.0), L), b = mix(vec3(23.0, 2.0, -8.0), vec3(46.0, 10.0, 2.0), L);
    vec3 e = mix(vec3(25.0 + w * 2.0, 12.0, -6.0), vec3(44.0, -6.0, 11.0), L);
    vec3 t = mix(vec3(19.0 + w * 3.0, 23.0, -5.0), vec3(36.0 + w * 3.0, -14.0 + abs(w) * 0.5, 10.0), L);
    float best = 100.0, thick = isCat ? 4.0 : 4.6, thin = isCat ? 3.7 : 1.6;
    vec3 from = a;
    for (int i = 1; i <= 7; i++) {
        float u = float(i) / 7.0;
        vec3 to = along(a, b, e, t, u);
        best = min(best, limb(q, from, to, mix(thick, thin, u - 1.0 / 7.0), mix(thick, thin, u)));
        from = to;
    }
    if (!isCat) best = melt(best, egg(q - t, vec3(4.2, 4.2, 2.6)), 1.5);
    return best;
}
/// Small dark buttons, low and far apart.
vec3 eyeAt(int kind) {
    return kind == 4 ? vec3(9.6, 10.0, 9.0) : kind == 5 ? vec3(9.0, -0.4, 12.9) : kind == 3 ? vec3(7.8, -0.8, 13.8) : vec3(8.6, -1.4, 13.5);
}
vec3 eyeSize(int kind) { return kind == 4 ? vec3(2.5, 2.9, 1.7) : vec3(2.25, 2.75, 1.6); }
struct Near {
    float d;          // to the nearest thing, fur included
    float material;   // 1.0 fur or skin, 2.0 nose, 3.0 horn, 4.0 cloth, 5.0 second cloth, 6.0 pen, 7.0 pen point, 8.0 eye, 9.0 frame, 10.0 dark glass
    float skin;       // to the skin under the fur
    float fur;        // how long the fur is here
    float head;       // 1.0 on the head, 0.0 on the body
};
Near nearer(Near a, float d, float material) {
    if (d < a.d) { a.d = d; a.material = material; }
    return a;
}
Near plushAt(vec3 q) {
    int kind = int(c_kind + 0.5), outfit = int(c_outfit + 0.5);
    float L = c_lie, puff = c_breath * 0.7;
    bool isFrog = kind == 4;
    // One soft body
    float body;
    if (isFrog) {
        // It squats, with its thighs folded at its sides.
        vec3 m = vec3(abs(q.x), q.yz);
        body = egg(q - mix(vec3(0.0, 12.5, 0.0), vec3(0.0, 10.5, -1.0), L), mix(vec3(13.0, 13.5, 11.5), vec3(20.5 + puff, 12.5, 15.0), L));
        body = melt(body, egg(m - mix(vec3(8.0, 5.0, 2.0), vec3(19.5, 6.8, 0.0), L), mix(vec3(7.0, 6.0, 7.0), vec3(8.6, 7.6, 9.5), L)), 3.0);
        body = melt(body, egg(m - mix(vec3(8.5, 1.8, 8.0), vec3(22.0, 1.8, 9.5), L), mix(vec3(5.6, 2.6, 5.8), vec3(6.2, 2.6, 5.2), L)), 1.6);
    } else {
        body = egg(q - mix(vec3(0.0, 11.5, 0.0), vec3(11.0, 12.2, -3.0), L), mix(vec3(12.6, 12.5, 11.0), vec3(23.5, 13.6 + puff, 14.0), L));
        body = melt(body, egg(q - mix(vec3(6.6, 2.6, 7.0), vec3(23.0, 3.2, 8.5), L), mix(vec3(5.2, 3.2, 6.0), vec3(7.4, 4.0, 5.2), L)), 2.0);
        body = melt(body, egg(q - mix(vec3(-6.6, 2.6, 7.0), vec3(8.0, 3.0, 9.0), L), mix(vec3(5.2, 3.2, 6.0), vec3(5.5, 3.4, 3.4), L)), 2.0);
    }
    // Stubby arms. Lying, only its paws peek out over the edge.
    vec3 sl = mix(vec3(-9.0, 17.0, 4.0), isFrog ? vec3(-11.0, 6.0, 12.0) : vec3(-20.0, 5.0, 14.0), L), hl = mix(vec3(c_left, 9.0), isFrog ? vec3(-10.0, 0.2, 18.0) : vec3(-21.0, -0.6, 21.0), L);
    vec3 sr = mix(vec3(9.0, 17.0, 4.0), isFrog ? vec3(11.0, 6.0, 12.0) : vec3(-6.0, 5.0, 14.0), L), hr = mix(vec3(c_right, 9.0), isFrog ? vec3(10.0, 0.2, 18.0) : vec3(-5.0, -0.6, 21.0), L);
    body = melt(body, melt(limb(q, sl, hl, 4.2, 3.7), length(q - hl) - 4.3, 1.5), 2.2);
    body = melt(body, melt(limb(q, sr, hr, 4.2, 3.7), length(q - hr) - 4.3, 1.5), 2.2);
    if (kind == 1 || kind == 5) {
        float far = length(q - mix(vec3(16.0, 12.0, -6.0), vec3(38.0, -1.0, 4.0), L)) - mix(19.0, 24.0, L);
        body = far > 6.0 ? min(body, far) : melt(body, tailAt(q), 2.0);
    } else if (!isFrog) {
        body = melt(body, length(q - mix(vec3(11.0, 7.0, -8.0), vec3(34.0, 13.0, -2.0), L)) - (kind == 2 ? 5.6 : 4.2), 1.2);
    }
    // Head
    vec3 h = fromHead(q), m = vec3(abs(h.x), h.y, h.z);
    float around = kind == 2 ? length(h - vec3(0.0, 9.0, 0.0)) - 34.0 : length(h - vec3(0.0, 2.0, 0.0)) - 26.0;
    bool isNearHead = around < 6.0;
    float head = max(around, 0.0) + 1.0;
    if (isNearHead) {
        head = egg(h, isFrog ? vec3(18.0, 12.0, 13.5) : kind == 5 ? vec3(17.0, 14.2, 13.6) : vec3(18.6, 14.8, 14.2));
        // Full cheeks
        head = melt(head, egg(m - vec3(9.0, -5.0, 3.5), vec3(9.0, 8.2, 9.0)), 5.0);
        if (kind == 1) {
            head = melt(head, egg(h - vec3(0.0, -5.2, 11.2), vec3(5.6, 3.4, 3.9)), 2.6);
            vec3 ear = m - vec3(10.6, 9.6, 0.0);
            ear.xy = turned(ear.xy, h.x > 0.0 ? c_twitch * 0.3 : 0.0);
            head = melt(head, max(limb(vec3(ear.xy, ear.z * 1.5), vec3(0.0), vec3(3.2, 8.8, -0.6), 5.8, 1.1) / 1.25, -egg(ear - vec3(1.2, 4.0, 4.4), vec3(3.2, 5.0, 2.6))), 2.4);
        } else if (kind == 2) {
            head = melt(head, egg(h - vec3(0.0, -5.0, 11.2), vec3(5.4, 3.6, 3.8)), 2.6);
            // Long soft ears. One of them never quite stays up.
            bool isRight = h.x > 0.0;
            vec3 ear = m - vec3(6.6, 11.0, -1.0);
            ear.xy = turned(ear.xy, isRight ? c_twitch * 0.25 - 0.10 * (1.0 - c_perk) : 0.06);
            vec3 level = vec3(ear.xy, ear.z * 1.5), bend = vec3(1.8, 10.5, 0.0), tip = isRight ? vec3(mix(8.8, 5.6, c_perk), mix(10.5, 17.0, c_perk), 2.0) : vec3(3.0, 19.0, 0.0);
            float long1 = melt(limb(level, vec3(0.0), bend, 3.3, 4.3), limb(level, bend, tip, 4.3, 3.0), 1.5) / 1.25;
            head = melt(head, long1, 1.8);
        } else if (kind == 3) {
            head = melt(head, egg(h - vec3(0.0, -4.8, 11.4), vec3(6.8, 4.9, 4.4)), 1.8);
            vec3 ear = m - vec3(12.4, 10.8, 0.0);
            ear.xy = turned(ear.xy, h.x > 0.0 ? c_twitch * 0.25 : 0.0);
            head = melt(head, max(egg(ear, vec3(5.6, 5.6, 3.6)), -egg(ear - vec3(0.0, 0.0, 4.2), vec3(3.5, 3.5, 2.6))), 1.8);
        } else if (kind == 4) {
            head = melt(head, length(m - vec3(9.4, 9.4, 3.2)) - 6.4, 3.0);
        } else {
            head = melt(head, egg(h - vec3(0.0, -4.6, 10.6), vec3(9.2, 5.4, 5.6)), 3.4);
        }
    }
    Near best;
    best.head = head < body ? 1.0 : 0.0;
    float skin = melt(head, body, mix(3.0, 5.0, L));
    // Short fleece, shortest on the face and the paws.
    float longest = kind == 1 ? 1.7 : kind == 2 ? 2.1 : kind == 3 ? 2.0 : 0.95;
    vec3 eye = eyeAt(kind);
    float face = smoothstep(2.0, 7.0, length((m - eye) * vec3(1.0, 1.0, 0.5))) * smoothstep(1.5, 7.0, length(h - vec3(0.0, -4.0, 14.0)));
    float paws = smoothstep(3.0, 9.0, min(length(q - hl), length(q - hr)));
    best.fur = longest * mix(mix(0.50, 1.0, paws), mix(0.28, 1.0, face), best.head);
    best.skin = skin;
    best.d = skin - best.fur;
    best.material = 1.0;
    // Eyes. They close by becoming level.
    float lid = c_happy > 0.5 ? 0.0 : c_open;
    if (isNearHead && lid > 0.12) best = nearer(best, egg(m - eye, eyeSize(kind) * vec3(1.0, max(lid, 0.2), 1.0)), 8.0);
    if (kind == 1 || kind == 2) best = nearer(best, egg(h - vec3(0.0, -3.6, 15.0), vec3(1.55, 1.05, 1.0)), 2.0);
    if (kind == 3) best = nearer(best, egg(h - vec3(0.0, -2.4, 15.4), vec3(2.6, 1.8, 1.4)), 2.0);
    if (kind == 5) {
        // Round little horns, soft bumps down its back, and wings too small to fly with
        best = nearer(best, limb(m, vec3(7.2, 11.5, -1.0), vec3(9.4, 18.0, -2.0), 2.7, 1.7), 3.0);
        vec3 w = mix(vec3(abs(q.x), q.yz) - vec3(14.5, 19.0, -7.0), q - vec3(14.0, 29.5, -1.0), L);
        w.xy = turned(w.xy, mix(-0.5, -0.35, L));
        float wing = max(egg(w, vec3(9.2, 7.6, 1.8)), -(length(w.xy - vec2(3.5, -9.0)) - 4.4));
        best = nearer(best, wing * 0.85, 3.0);
        if (L > 0.5) {
            best = nearer(best, length(q - vec3(2.0, 25.0, -4.0)) - 2.6 * L, 3.0);
            best = nearer(best, length(q - vec3(24.5, 23.0, -4.0)) - 2.4 * L, 3.0);
            best = nearer(best, length(q - vec3(31.0, 17.5, -4.0)) - 2.1 * L, 3.0);
        }
    }
    if (outfit == 1) {
        vec3 t = h - vec3(0.0, isFrog ? 10.5 : 13.2, 0.0);
        float along = clamp(t.y / 14.0, 0.0, 1.0);
        float cone = max((length(t.xz) - mix(5.8, 0.6, along)) * 0.88, max(-t.y, t.y - 14.0));
        best = nearer(best, cone - 0.4, 4.0);
        best = nearer(best, length(t - vec3(0.0, 15.0, 0.0)) - 2.3, 5.0);
    } else if (outfit == 2) {
        vec3 t = q - headAt() - mix(vec3(0.0, -14.4, 11.5), isFrog ? vec3(0.0, -13.0, 15.0) : vec3(0.0, -12.4, 15.0), L);
        float bow = limb(vec3(abs(t.x), t.y, t.z), vec3(1.2, 0.0, 0.0), vec3(5.6, 0.0, -0.6), 1.2, 3.1);
        best = nearer(best, max(bow, abs(t.z) - 2.0), 4.0);
        best = nearer(best, egg(t - vec3(0.0, 0.0, 1.0), vec3(1.9, 1.9, 1.8)), 5.0);
    } else if (outfit == 3) {
        vec3 t = q - headAt() - mix(vec3(0.0, -13.0, -0.5), isFrog ? vec3(0.0, -11.5, -1.0) : vec3(20.0, -3.0, -10.5), L);
        if (!isFrog) t.xy = turned(t.xy, L * 1.38);
        best = nearer(best, length(vec2(length(t.xz) - mix(11.6, isFrog ? 18.5 : 15.0, L), t.y * 0.85)) - 2.9, 4.0);
        vec3 e = q - mix(vec3(6.8, 11.5, 12.6), headAt() + (isFrog ? vec3(10.0, -14.0, 16.0) : vec3(21.5, -9.0, 5.5)), L);
        vec2 d = abs(vec2(e.x + e.y * 0.10, e.y)) - vec2(2.2, 4.6);
        best = nearer(best, (length(max(vec3(d, abs(e.z + e.y * 0.05) - 0.9), 0.0)) - 0.8) * 0.9, 4.0);
    }
    if (outfit > 3 && isNearHead) {
        // They sit just in front of the eyes, bend a little around the face, and have arms that go back to the ears.
        bool isDark = outfit == 5;
        float front = eye.z + (isDark ? 3.1 : 2.8), bend = 0.014;
        vec2 g = m.xy - eye.xy;
        float z = m.z - front + bend * (m.x * m.x - eye.x * eye.x);
        if (isDark) {
            // Wide at the top, round at the bottom
            vec2 d = abs(vec2(g.x, g.y + 0.3)) - vec2(2.6 + 0.10 * g.y, 1.5);
            float lens = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - 3.0;
            float glass = (length(max(vec2(lens, abs(z) - 0.3), 0.0)) - 0.4 + min(max(lens, abs(z) - 0.3), 0.0)) * 0.85;
            best = nearer(best, glass, 10.0);
            best = nearer(best, (length(vec2(lens - 0.2, z)) - 0.50) * 0.85, 9.0);
        } else {
            best = nearer(best, (length(vec2(length(g) - 5.0, z)) - 0.55) * 0.9, 9.0);
        }
        float reach = isDark ? 5.9 : 5.1, inner = max(eye.x - reach, 0.0), outer = eye.x + reach, up = eye.y + (isDark ? 1.8 : 1.0);
        float middle = bend * eye.x * eye.x;
        best = nearer(best, limb(m, vec3(0.0, up + 0.5, front + middle), vec3(inner, up, front + middle - bend * inner * inner), 0.5, 0.5) * 0.95, 9.0);
        best = nearer(best, limb(m, vec3(outer, up, front + middle - bend * outer * outer), vec3(isFrog ? 15.0 : 17.4, up + 0.8, isFrog ? 0.0 : 3.0), 0.5, 0.5) * 0.95, 9.0);
    }
    if (c_pen > 0.02) {
        // It holds the pen near its point.
        vec3 tip = vec3(c_tip, 14.0), hand = vec3(c_left, 14.5);
        vec3 way = normalize(hand - tip);
        best = nearer(best, limb(q, tip + way * 3.4, tip + way * (4.0 + 7.0 * c_pen), 1.9, 1.9), 6.0);
        best = nearer(best, limb(q, tip, tip + way * 3.4, 0.5, 1.8), 7.0);
    }
    return best;
}
/// The color of its coat or skin, at a place seen from the body and from the head.
vec3 coat(vec3 q, vec3 h, float head) {
    int kind = int(c_kind + 0.5);
    vec3 fur = c_fur.rgb;
    vec3 cream = mix(fur, vec3(1.0, 0.975, 0.935), kind == 3 ? 0.62 : 0.86);
    vec3 dark = fur * vec3(0.80, 0.66, 0.54);
    vec3 pink = vec3(1.0, 0.70, 0.68), ink = vec3(0.20, 0.12, 0.11);
    float L = c_lie, wave = noise3(q * 0.18 + 3.0) * 2.0 - 1.0;
    // A little lighter towards the top, as if dipped in light.
    vec3 color = fur * (0.97 + 0.06 * noise3(q * 0.2));
    if (head > 0.5) {
        vec3 m = vec3(abs(h.x), h.y, h.z);
        if (kind == 1) {
            // Three short stripes on its forehead, one on each cheek, and a cream muzzle
            float stripe = smoothstep(1.15, 0.55, abs(m.x - (m.x > 2.0 ? 4.0 : 0.0))) * smoothstep(m.x > 2.0 ? 7.6 : 6.4, m.x > 2.0 ? 8.6 : 7.4, h.y) * smoothstep(-2.0, 1.0, h.z);
            color = mix(color, dark, 0.75 * stripe);
            color = mix(color, cream, (1.0 - smoothstep(0.78, 1.10, length((h.xy - vec2(0.0, -7.4)) / vec2(8.6 + wave * 0.4, 5.6)))) * smoothstep(3.0, 7.0, h.z));
        } else if (kind == 3) {
            color = mix(color, cream, (1.0 - smoothstep(0.84, 1.06, length((h.xy - vec2(0.0, -4.9)) / vec2(6.9, 5.0)))) * smoothstep(6.0, 9.0, h.z));
        } else if (kind == 4) {
            color = mix(color, cream, smoothstep(-3.6, -5.4, h.y + 0.012 * h.x * h.x) * smoothstep(2.0, 6.0, h.z));
        } else if (kind == 5) {
            color = mix(color, cream, (1.0 - smoothstep(0.80, 1.08, length((h.xy - vec2(0.0, -7.0)) / vec2(9.0, 4.6)))) * smoothstep(5.0, 9.0, h.z));
        }
        // Inside of the ears
        if (kind == 1) color = mix(color, pink, 0.75 * (1.0 - smoothstep(0.65, 1.05, length(turned(m.xy - vec2(11.9, 13.4), 0.32) / vec2(2.7, 4.4)))) * step(-0.5, h.z));
        if (kind == 3) color = mix(color, cream, (1.0 - smoothstep(0.70, 1.05, length((m.xy - vec2(12.4, 10.8)) / 3.6))) * step(0.0, h.z));
        if (kind == 2) color = mix(color, pink, 0.62 * (1.0 - smoothstep(0.55, 1.05, length(turned(m.xy - vec2(8.2, 21.0), h.x > 0.0 ? 0.24 : 0.16) / vec2(2.5, 7.0)))) * step(-1.5, h.z) * smoothstep(12.0, 15.0, h.y));
        // Blush
        vec2 cheek = kind == 4 ? vec2(12.2, -0.6) : vec2(13.0, -6.0);
        color = mix(color, vec3(1.0, 0.56, 0.54), 0.50 * (1.0 - smoothstep(0.25, 1.15, length((m.xy - cheek) / vec2(3.4, 2.3)))) * smoothstep(0.0, 4.0, h.z));
        // Eyes that are shut, or smiling
        vec3 eye = eyeAt(kind);
        if (h.z > 0.0 && (c_happy > 0.5 || c_open < 0.2)) {
            vec2 e = m.xy - eye.xy;
            float bow = c_happy > 0.5 ? -0.17 : 0.13;
            float arc = max(abs(e.y - bow * e.x * e.x + (c_happy > 0.5 ? -0.8 : 0.9)) - 0.42, abs(e.x) - 2.9);
            color = mix(color, ink, 1.0 - smoothstep(-0.10, 0.45, arc));
        }
        // A tiny mouth, close to the nose
        float line = 100.0;
        if (kind == 4) {
            line = max(abs(h.y + 1.6 - 0.035 * h.x * h.x) - 0.34, m.x - 4.6);
            line = min(line, length(m.xy - vec2(1.3, 1.9)) - 0.42);
        } else if (kind == 5) {
            line = max(abs(h.y + 6.4 - 0.07 * h.x * h.x) - 0.30, m.x - 2.7);
            line = min(line, length((m.xy - vec2(2.5, -2.4)) / vec2(1.0, 0.8)) - 0.55);
        } else {
            vec2 o = m.xy - vec2(1.35, kind == 3 ? -5.2 : -5.3);
            line = max(abs(length(o) - 1.35) - 0.28, o.y);
        }
        if (h.z > 4.0) color = mix(color, ink, 0.85 * (1.0 - smoothstep(-0.05, 0.40, line)));
        if (kind == 1 && h.z > 0.0) {
            // Two short stitched whiskers on each side
            vec2 w = m.xy - vec2(15.0, -3.4);
            float stitch = min(limb2(w, vec2(0.0, 0.6), vec2(3.4, 1.3)), limb2(w, vec2(0.0, -1.3), vec2(3.4, -1.5))) - 0.24;
            color = mix(color, ink, 0.55 * (1.0 - smoothstep(-0.05, 0.40, stitch)));
        }
    } else {
        bool isFrog = kind == 4;
        vec3 hl = mix(vec3(c_left, 9.0), isFrog ? vec3(-10.0, 0.2, 18.0) : vec3(-21.0, -0.6, 21.0), L), hr = mix(vec3(c_right, 9.0), isFrog ? vec3(10.0, 0.2, 18.0) : vec3(-5.0, -0.6, 21.0), L);
        if (kind == 1) {
            // Broad soft bands over its back and its tail
            float bands = smoothstep(0.25, 0.75, sin(mix(q.y * 0.8, q.x * 0.62 + wave * 0.5, L))) * mix(smoothstep(8.0, 11.0, abs(q.x)), smoothstep(8.0, 15.0, q.y) * smoothstep(-2.0, 4.0, q.x), L);
            float tail = mix(smoothstep(15.0, 17.0, q.x), smoothstep(36.0, 38.0, q.x) + smoothstep(-2.0, -4.0, q.y) * step(25.0, q.x), L);
            bands = mix(bands, smoothstep(0.1, 0.6, sin(q.y * 0.75 + 1.2)), clamp(tail, 0.0, 1.0));
            color = mix(color, dark, 0.60 * bands);
        }
        float belly = 1.0 - smoothstep(0.82, 1.08, length((q.xy - vec2(0.0, 10.5)) / vec2(7.8, 9.2)));
        float chest = isFrog ? 1.0 - smoothstep(0.80, 1.10, length((q.xy - vec2(0.0, 6.0)) / vec2(12.0, 10.0))) : 0.0;
        color = mix(color, cream, mix(belly, chest, L) * smoothstep(1.0, 4.0, q.z));
        if (kind == 1) {
            vec3 fr = mix(vec3(6.6, 2.6, 7.0), vec3(23.0, 3.2, 8.5), L), fl = mix(vec3(-6.6, 2.6, 7.0), vec3(8.0, 3.0, 9.0), L);
            float sock = min(min(length(q - hl), length(q - hr)) - 5.6, min(length((q - fr) * vec3(0.8, 1.2, 0.8)), length((q - fl) * vec3(0.8, 1.2, 0.8))) - 4.4 * (1.0 - L));
            color = mix(color, cream, 1.0 - smoothstep(-0.6, 0.9, sock));
        }
    }
    return color;
}
vec3 otherColor(vec3 q, float material) {
    int outfit = int(c_outfit + 0.5);
    if (material > 9.5) return vec3(0.085, 0.09, 0.11);
    if (material > 8.5) return outfit == 5 ? vec3(0.10, 0.10, 0.12) : vec3(0.23, 0.19, 0.18);
    if (material > 6.5) return vec3(0.80, 0.80, 0.83);
    if (material > 5.5) return c_inkwell.rgb;
    if (material > 4.5) return vec3(0.97, 0.94, 0.86);
    if (material > 3.5) {
        vec3 t = q - headAt();
        float around = c_lie > 0.5 ? (t.x > 11.0 && t.y < -7.0 ? t.y : atan(t.x, t.z + 3.0) * 11.0) : (abs(q.x) < 9.0 && q.y < 16.0 ? q.y : atan(q.x, q.z) * 9.0);
        float stripe = outfit == 1 ? smoothstep(-0.1, 0.1, sin(t.y * 1.15 + t.x * 0.5))
                     : outfit == 3 ? smoothstep(-0.15, 0.15, sin(around * 1.5))
                     : 1.0 - smoothstep(0.55, 0.45, length(fract(t.xy * 0.42) - 0.5) * 1.9);
        // Woven threads
        float weave = 0.90 + 0.10 * sin(q.x * 9.0) * sin(q.y * 9.0);
        return mix(vec3(0.97, 0.95, 0.90), c_cloth.rgb, stripe) * weave;
    }
    if (material > 2.5) return vec3(1.0, 0.90, 0.72);
    return int(c_kind + 0.5) == 3 ? vec3(0.24, 0.14, 0.12) : vec3(0.95, 0.50, 0.50);
}
/// What it darkens around it: the paper it stands on, and the paper its paw and tail hang in front of.
float plushShade(vec2 p) {
    bool isFrog = int(c_kind + 0.5) == 4;
    vec2 s = (p - vec2(mix(2.0, isFrog ? 1.0 : 4.0, c_lie), 0.8) - c_height * vec2(0.12, 1.0)) / vec2(mix(17.0, isFrog ? 31.0 : 36.0, c_lie) + c_height * 0.12, mix(4.2, 3.8, c_lie) + c_height * 0.06);
    float shade = 0.36 * exp(-dot(s, s) * 1.6) / (1.0 + c_height * 0.05);
    float hangs = smoothstep(0.85, 1.0, c_lie);
    if (hangs > 0.0 && p.y > 0.0) {
        vec2 q = p - vec2(2.5, 3.5);
        float w = c_wag;
        float far = isFrog ? length(vec2(abs(q.x) - 10.0, q.y - 0.5)) - 3.5 : length(vec2(abs(q.x + 13.0) - 8.0, q.y - 1.0)) - 3.5;
        if (int(c_kind + 0.5) == 1 || int(c_kind + 0.5) == 5)
            far = min(far, min(limb2(q, vec2(41.0, -4.0), vec2(41.0 + w * 0.6, 5.0)), limb2(q, vec2(41.0 + w * 0.6, 5.0), vec2(36.0 + w * 3.0, 14.0 - abs(w) * 0.5))) - 3.0);
        // It begins softly under the edge.
        shade = max(shade, 0.26 * hangs * smoothstep(0.0, 5.0, p.y) * (1.0 - smoothstep(-1.5, 5.0, far)));
    }
    return shade;
}
out vec4 result;
uniform int c_looks;
vec4 creature(vec2 at) {
    vec2 p = at - c_feet;
    float shade = plushShade(p);
    vec4 below = vec4(vec3(0.10, 0.07, 0.02) * shade, shade);
    float wide = mix(40.0, 50.0, c_lie);
    if (abs(p.x) > wide || p.y > mix(9.0, 26.0, c_lie) || p.y < -78.0) return below;
    int kind = int(c_kind + 0.5);
    vec3 light = normalize(vec3(-0.45, 0.72, 0.60));
    float shrink = min(c_squash, 1.0 / sqrt(c_squash)) * 0.88;
    // One ray finds out whether there is anything near this pixel, and how far away it begins.
    float begins = 27.0, reach = 0.75 / c_scale + 0.05;
    for (int i = 0; ; i++) {
        float d = plushAt(upright(vec3(p.x, -p.y, begins))).d;
        if (d < reach) break;
        begins -= max(d * shrink, 0.08);
        if (begins < -18.0) return below;
        if (i > 60) break;
    }
    begins = min(begins + 0.6, 27.0);
    // The light changes slowly from place to place, so the four looks at a pixel share it.
    vec3 n = vec3(0.0), comb = vec3(0.0), litAt = vec3(1000.0);
    float lit = 0.0, open = 1.0, rim = 0.0, gloss = 0.0, litFor = 0.0;
    vec4 sum = vec4(0.0);
    for (int look = 0; look < c_looks; look++) {
        vec2 aside = (c_looks == 1 ? vec2(0.0) : c_looks == 2 ? vec2(float(look) * 0.5 - 0.25) : vec2(float(look & 1), float(look >> 1)) * 0.5 - 0.25) / c_scale;
        vec3 q = vec3(p.x + aside.x, -(p.y + aside.y), begins);
        vec3 color = vec3(0.0);
        float left = 1.0;
        bool isInFur = false;
        vec3 base = vec3(0.0);
        for (int i = 0; i < 60 && left > 0.03; i++) {
            vec3 u = upright(q);
            Near near = plushAt(u);
            if (near.d > 0.05) {
                isInFur = false;
                q.z -= max(near.d * shrink, 0.06);
                if (q.z < -18.0) break;
                continue;
            }
            bool isCoat = near.material < 1.5;
            if (!isInFur && (litFor != near.material + near.head * 0.5 || distance(u, litAt) > 1.5 / c_scale + 0.3)) {
                litFor = near.material + near.head * 0.5;
                litAt = u;
                // The light is worked out once, where the ray meets the fur.
                vec2 e = vec2(1.0, -1.0) * 0.20;
                vec4 d = isCoat ? vec4(plushAt(u + e.xyy).skin, plushAt(u + e.yyx).skin, plushAt(u + e.yxy).skin, plushAt(u + e.xxx).skin)
                                  : vec4(plushAt(u + e.xyy).d, plushAt(u + e.yyx).d, plushAt(u + e.yxy).d, plushAt(u + e.xxx).d);
                n = normalize(e.xyy * d.x + e.yyx * d.y + e.yxy * d.z + e.xxx * d.w);
                float shadow = 1.0;
                vec3 s = u + n * 1.2;
                float t = 1.2;
                for (int j = 0; j < 7; j++) {
                    float far = plushAt(s + light * t).d;
                    shadow = min(shadow, clamp(0.5 + 0.5 * far / (0.22 * t), 0.0, 1.0));
                    t += clamp(far, 1.2, 4.0);
                }
                shadow = shadow * shadow * (3.0 - 2.0 * shadow);
                open = clamp(0.35 + 0.65 * plushAt(u + n * 4.0).d / 4.0, 0.25, 1.0);
                float wrapped = clamp((dot(n, light) + 0.35) / 1.35, 0.0, 1.0);
                lit = wrapped * mix(0.45, 1.0, shadow);
                rim = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.0) * (0.4 + 0.6 * clamp(n.y + 0.4, 0.0, 1.0));
                // Fur lies away from the nose on the head, and down or towards the tail on the body.
                vec3 h = fromHead(u);
                vec3 way = near.head > 0.5 ? normalize(vec3(h.x, h.y + 3.5, -5.0)) : normalize(mix(vec3(u.x * 0.03, -1.0, 0.1), vec3(0.8, -0.65, 0.0), c_lie));
                comb = normalize(way - n * dot(way, n) + 0.0001);
                vec3 strand = normalize(comb + n * 0.6), half1 = normalize(light + vec3(0.0, 0.0, 1.0));
                float across = dot(strand, half1);
                gloss = pow(max(1.0 - across * across, 0.0), 14.0) * shadow;
            }
            vec3 sky = vec3(0.78, 0.755, 0.76), sun = vec3(0.45, 0.41, 0.35);
            vec3 lightHere = sky * mix(0.55, 1.0, open) * (0.86 + 0.14 * n.y) + sun * lit;
            if (isCoat && near.fur > 0.12) {
                // Its color hardly changes within the length of the fur.
                if (!isInFur) base = coat(u, fromHead(u), near.head);
                isInFur = true;
                // Three layers at a time. In between, the skin is as good as level.
                float deeper = max(near.fur * 0.11, 0.07), skin = near.skin;
                for (int layer = 0; layer < 3 && left > 0.03; layer++) {
                    float high = clamp(skin / near.fur, 0.0, 1.0);
                    // Where this strand grows from. It keeps its number all the way up.
                    vec3 root = u - n * skin - comb * skin * 1.15;
                    float clump = noise3(root * 0.75), hair = noise3(root * 3.1 + clump * 1.5);
                    float tall = 0.30 + 0.45 * hair + 0.42 * clump;
                    float thick = smoothstep(high - 0.10, high + 0.16, tall);
                    float tone = mix(0.80, 1.08, high) * (0.93 + 0.14 * hair) * (0.95 + 0.10 * clump);
                    vec3 shine = base * lightHere * tone + gloss * high * 0.13 * (base + 0.35) + rim * high * 0.30 * (base * 0.6 + 0.4);
                    float cover = skin < 0.06 ? 1.0 : thick * 0.52;
                    color += left * cover * shine;
                    left *= 1.0 - cover;
                    q.z -= deeper;
                    u.z -= deeper * sqrt(c_squash);
                    skin -= deeper * sqrt(c_squash) * n.z;
                    if (skin > near.fur) break;
                }
                continue;
            }
            vec3 here;
            if (isCoat) {
                base = coat(u, fromHead(u), near.head);
                here = base * lightHere * 1.04 + rim * 0.18;
            } else if (near.material > 7.5 && near.material < 8.5) {
                vec3 h = fromHead(u), eye = eyeAt(kind);
                vec2 w = (vec2(h.x - (h.x < 0.0 ? -eye.x : eye.x), h.y - eye.y) - c_gaze * 0.25) / eyeSize(kind).xy;
                // A warm black button, with a window in it, a small lamp, and a soft glow from below
                here = mix(vec3(0.10, 0.060, 0.055), vec3(0.30, 0.17, 0.13), smoothstep(0.1, -0.9, w.y) * 0.7);
                here = mix(here, vec3(1.0), 0.97 * (1.0 - smoothstep(0.26, 0.38, length(w - vec2(-0.28, 0.38)))));
                here = mix(here, vec3(1.0), 0.75 * (1.0 - smoothstep(0.08, 0.18, length(w - vec2(0.34, -0.30)))));
            } else {
                here = otherColor(u, near.material) * lightHere;
                float hard = near.material > 5.5 ? 0.6 : near.material < 2.5 ? 0.45 : near.material < 3.5 ? 0.05 : 0.0;
                here += hard * pow(max(dot(reflect(vec3(0.0, 0.0, -1.0), n), light), 0.0), 26.0);
                if (near.material > 9.5) {
                    // The sky in the upper half, and a slanted streak of light
                    vec3 h = fromHead(u);
                    vec2 w = vec2(abs(h.x), h.y) - eyeAt(kind).xy;
                    float slant = (h.x < 0.0 ? -w.x : w.x) + 0.6 * w.y;
                    here += vec3(0.20, 0.23, 0.29) * smoothstep(-2.5, 4.5, w.y);
                    here += 0.34 * smoothstep(0.75, 0.35, abs(slant + 1.4)) + 0.22 * smoothstep(0.40, 0.10, abs(slant - 0.4));
                }
            }
            color += left * here;
            left = 0.0;
        }
        if (left < 0.06) { color /= 1.0 - left; left = 0.0; }
        vec4 seen = vec4(min(color, 1.0), 1.0 - left);
        sum += seen + below * left;
    }
    return sum / float(c_looks);
}
void main() { result = creature(at); }`;
