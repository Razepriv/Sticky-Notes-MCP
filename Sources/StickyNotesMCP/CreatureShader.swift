/// The creature. It is added to the end of `paperShader`. Lengths are in points, and y points up from its feet.
///
/// It is one soft body made of simple shapes, described twice, lying and standing, and mixed by `lie`. Fur is drawn as
/// strands in a thin shell around that body.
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
    float outfit;     // 1 party hat, 2 bow tie, 3 scarf, 4 round glasses, 5 sunglasses
    float height;     // above the paper it casts its shadow on
    float wag;
    float lie;        // 0 stands, 1 lies on the edge of the paper
    float perk;       // 0 rests its chin on its paws, 1 has its head up
    float breath;     // 0 to 1
    float twitch;     // of one ear
};

static float hash3(float3 p) {
    p = fract(p * float3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

static float noise3(float3 p) {
    float3 i = floor(p), f = fract(p);
    float3 u = f * f * (3 - 2 * f);
    float4 low = float4(hash3(i), hash3(i + float3(1, 0, 0)), hash3(i + float3(0, 1, 0)), hash3(i + float3(1, 1, 0)));
    float4 high = float4(hash3(i + float3(0, 0, 1)), hash3(i + float3(1, 0, 1)), hash3(i + float3(0, 1, 1)), hash3(i + 1));
    float4 a = mix(low, high, u.z);
    return mix(mix(a.x, a.y, u.x), mix(a.z, a.w, u.x), u.y);
}

static float egg(float3 p, float3 r) {
    float a = length(p / r), b = length(p / (r * r));
    return a * (a - 1) / max(b, 0.0001);
}

static float limb(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
    return length(pa - ba * h) - mix(ra, rb, h);
}

static float limb2(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0));
}

static float melt(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

static float2 turned(float2 p, float angle) {
    float s = sin(angle), k = cos(angle);
    return float2(p.x * k - p.y * s, p.x * s + p.y * k);
}

/// Into the creature's own upright shape.
static float3 upright(float3 q, constant Plush &c) {
    q.xy = turned(q.xy, -c.lean);
    float wide = 1 / sqrt(c.squash);
    return float3(q.x / wide, q.y / c.squash, q.z / wide);
}

/// The middle of its head. Lying, its chin rests on the paper.
static float3 headAt(constant Plush &c) {
    int kind = int(c.kind + 0.5);
    float3 up = kind == 4 ? float3(0, 27, 2) : float3(0, 30, 2);
    float3 down = kind == 4 ? float3(0, 19.5, 3) : float3(-13, 14.6, 8);
    return mix(up, down + float3(0, c.perk * 2.2 + c.breath * 0.5, 0), c.lie);
}

/// Seen from its head: it turns to what it looks at.
static float3 fromHead(float3 q, constant Plush &c) {
    float3 h = q - headAt(c);
    float side = int(c.kind + 0.5) == 4 ? 0.0 : c.lie;
    h.xy = turned(h.xy, side * (0.07 - 0.10 * c.perk));
    h.xz = turned(h.xz, c.gaze.x * 0.24);
    h.yz = turned(h.yz, -c.gaze.y * 0.12);
    return h;
}

/// A soft thick line through four places.
static float3 along(float3 a, float3 b, float3 e, float3 t, float u) {
    float v = 1 - u;
    return a * v * v * v + b * 3 * v * v * u + e * 3 * v * u * u + t * u * u * u;
}

static float tailAt(float3 q, constant Plush &c) {
    float L = c.lie, w = c.wag;
    bool isCat = int(c.kind + 0.5) == 1;
    float3 a = mix(float3(8, 5, -7), float3(29, 8, -2), L), b = mix(float3(23, 2, -8), float3(46, 10, 2), L);
    float3 e = mix(float3(25 + w * 2, 12, -6), float3(44, -6, 11), L);
    float3 t = mix(float3(19 + w * 3, 23, -5), float3(36 + w * 3, -14 + abs(w) * 0.5, 10), L);
    float best = 100, thick = isCat ? 4.0 : 4.6, thin = isCat ? 3.7 : 1.6;
    float3 from = a;
    for (int i = 1; i <= 7; i++) {
        float u = i / 7.0;
        float3 to = along(a, b, e, t, u);
        best = min(best, limb(q, from, to, mix(thick, thin, u - 1 / 7.0), mix(thick, thin, u)));
        from = to;
    }
    if (!isCat) best = melt(best, egg(q - t, float3(4.2, 4.2, 2.6)), 1.5);
    return best;
}

/// Small dark buttons, low and far apart.
static float3 eyeAt(int kind) {
    return kind == 4 ? float3(9.6, 10.0, 9.0) : kind == 5 ? float3(9.0, -0.4, 12.9) : kind == 3 ? float3(7.8, -0.8, 13.8) : float3(8.6, -1.4, 13.5);
}
static float3 eyeSize(int kind) { return kind == 4 ? float3(2.5, 2.9, 1.7) : float3(2.25, 2.75, 1.6); }

struct Near {
    float d;          // to the nearest thing, fur included
    float material;   // 1 fur or skin, 2 nose, 3 horn, 4 cloth, 5 second cloth, 6 pen, 7 pen point, 8 eye, 9 frame, 10 dark glass
    float skin;       // to the skin under the fur
    float fur;        // how long the fur is here
    float head;       // 1 on the head, 0 on the body
};

static Near nearer(Near a, float d, float material) {
    if (d < a.d) { a.d = d; a.material = material; }
    return a;
}

static Near plushAt(float3 q, constant Plush &c) {
    int kind = int(c.kind + 0.5), outfit = int(c.outfit + 0.5);
    float L = c.lie, puff = c.breath * 0.7;
    bool isFrog = kind == 4;

    // One soft body
    float body;
    if (isFrog) {
        // It squats, with its thighs folded at its sides.
        float3 m = float3(abs(q.x), q.yz);
        body = egg(q - mix(float3(0, 12.5, 0), float3(0, 10.5, -1), L), mix(float3(13.0, 13.5, 11.5), float3(20.5 + puff, 12.5, 15), L));
        body = melt(body, egg(m - mix(float3(8, 5, 2), float3(19.5, 6.8, 0), L), mix(float3(7, 6, 7), float3(8.6, 7.6, 9.5), L)), 3.0);
        body = melt(body, egg(m - mix(float3(8.5, 1.8, 8), float3(22, 1.8, 9.5), L), mix(float3(5.6, 2.6, 5.8), float3(6.2, 2.6, 5.2), L)), 1.6);
    } else {
        body = egg(q - mix(float3(0, 11.5, 0), float3(11, 12.2, -3), L), mix(float3(12.6, 12.5, 11), float3(23.5, 13.6 + puff, 14), L));
        body = melt(body, egg(q - mix(float3(6.6, 2.6, 7), float3(23, 3.2, 8.5), L), mix(float3(5.2, 3.2, 6), float3(7.4, 4.0, 5.2), L)), 2.0);
        body = melt(body, egg(q - mix(float3(-6.6, 2.6, 7), float3(8, 3.0, 9), L), mix(float3(5.2, 3.2, 6), float3(5.5, 3.4, 3.4), L)), 2.0);
    }
    // Stubby arms. Lying, only its paws peek out over the edge.
    float3 sl = mix(float3(-9, 17, 4), isFrog ? float3(-11, 6, 12) : float3(-20, 5, 14), L), hl = mix(float3(c.left, 9), isFrog ? float3(-10, 0.2, 18) : float3(-21, -0.6, 21), L);
    float3 sr = mix(float3(9, 17, 4), isFrog ? float3(11, 6, 12) : float3(-6, 5, 14), L), hr = mix(float3(c.right, 9), isFrog ? float3(10, 0.2, 18) : float3(-5, -0.6, 21), L);
    body = melt(body, melt(limb(q, sl, hl, 4.2, 3.7), length(q - hl) - 4.3, 1.5), 2.2);
    body = melt(body, melt(limb(q, sr, hr, 4.2, 3.7), length(q - hr) - 4.3, 1.5), 2.2);

    if (kind == 1 || kind == 5) {
        float far = length(q - mix(float3(16, 12, -6), float3(38, -1, 4), L)) - mix(19.0, 24.0, L);
        body = far > 6 ? min(body, far) : melt(body, tailAt(q, c), 2.0);
    } else if (!isFrog) {
        body = melt(body, length(q - mix(float3(11, 7, -8), float3(34, 13, -2), L)) - (kind == 2 ? 5.6 : 4.2), 1.2);
    }

    // Head
    float3 h = fromHead(q, c), m = float3(abs(h.x), h.y, h.z);
    float around = kind == 2 ? length(h - float3(0, 9, 0)) - 34.0 : length(h - float3(0, 2, 0)) - 26.0;
    bool isNearHead = around < 6.0;
    float head = max(around, 0.0) + 1.0;
    if (isNearHead) {
        head = egg(h, isFrog ? float3(18.0, 12.0, 13.5) : kind == 5 ? float3(17.0, 14.2, 13.6) : float3(18.6, 14.8, 14.2));
        // Full cheeks
        head = melt(head, egg(m - float3(9.0, -5.0, 3.5), float3(9.0, 8.2, 9.0)), 5.0);
        if (kind == 1) {
            head = melt(head, egg(h - float3(0, -5.2, 11.2), float3(5.6, 3.4, 3.9)), 2.6);
            float3 ear = m - float3(10.6, 9.6, 0);
            ear.xy = turned(ear.xy, h.x > 0 ? c.twitch * 0.3 : 0.0);
            head = melt(head, max(limb(float3(ear.xy, ear.z * 1.5), 0, float3(3.2, 8.8, -0.6), 5.8, 1.1) / 1.25, -egg(ear - float3(1.2, 4.0, 4.4), float3(3.2, 5.0, 2.6))), 2.4);
        } else if (kind == 2) {
            head = melt(head, egg(h - float3(0, -5.0, 11.2), float3(5.4, 3.6, 3.8)), 2.6);
            // Long soft ears. One of them never quite stays up.
            bool isRight = h.x > 0;
            float3 ear = m - float3(6.6, 11.0, -1);
            ear.xy = turned(ear.xy, isRight ? c.twitch * 0.25 - 0.10 * (1 - c.perk) : 0.06);
            float3 flat = float3(ear.xy, ear.z * 1.5), bend = float3(1.8, 10.5, 0), tip = isRight ? float3(mix(8.8, 5.6, c.perk), mix(10.5, 17.0, c.perk), 2.0) : float3(3.0, 19.0, 0);
            float long1 = melt(limb(flat, 0, bend, 3.3, 4.3), limb(flat, bend, tip, 4.3, 3.0), 1.5) / 1.25;
            head = melt(head, long1, 1.8);
        } else if (kind == 3) {
            head = melt(head, egg(h - float3(0, -4.8, 11.4), float3(6.8, 4.9, 4.4)), 1.8);
            float3 ear = m - float3(12.4, 10.8, 0);
            ear.xy = turned(ear.xy, h.x > 0 ? c.twitch * 0.25 : 0.0);
            head = melt(head, max(egg(ear, float3(5.6, 5.6, 3.6)), -egg(ear - float3(0, 0, 4.2), float3(3.5, 3.5, 2.6))), 1.8);
        } else if (kind == 4) {
            head = melt(head, length(m - float3(9.4, 9.4, 3.2)) - 6.4, 3.0);
        } else {
            head = melt(head, egg(h - float3(0, -4.6, 10.6), float3(9.2, 5.4, 5.6)), 3.4);
        }
    }

    Near best;
    best.head = head < body ? 1 : 0;
    float skin = melt(head, body, mix(3.0, 5.0, L));
    // Short fleece, shortest on the face and the paws.
    float longest = kind == 1 ? 1.7 : kind == 2 ? 2.1 : kind == 3 ? 2.0 : 0.95;
    float3 eye = eyeAt(kind);
    float face = smoothstep(2.0, 7.0, length((m - eye) * float3(1, 1, 0.5))) * smoothstep(1.5, 7.0, length(h - float3(0, -4.0, 14.0)));
    float paws = smoothstep(3.0, 9.0, min(length(q - hl), length(q - hr)));
    best.fur = longest * mix(mix(0.50, 1.0, paws), mix(0.28, 1.0, face), best.head);
    best.skin = skin;
    best.d = skin - best.fur;
    best.material = 1;
    // Eyes. They close by becoming flat.
    float lid = c.happy > 0.5 ? 0.0 : c.open;
    if (isNearHead && lid > 0.12) best = nearer(best, egg(m - eye, eyeSize(kind) * float3(1, max(lid, 0.2), 1)), 8);

    if (kind == 1 || kind == 2) best = nearer(best, egg(h - float3(0, -3.6, 15.0), float3(1.55, 1.05, 1.0)), 2);
    if (kind == 3) best = nearer(best, egg(h - float3(0, -2.4, 15.4), float3(2.6, 1.8, 1.4)), 2);
    if (kind == 5) {
        // Round little horns, soft bumps down its back, and wings too small to fly with
        best = nearer(best, limb(m, float3(7.2, 11.5, -1), float3(9.4, 18.0, -2), 2.7, 1.7), 3);
        float3 w = mix(float3(abs(q.x), q.yz) - float3(14.5, 19, -7), q - float3(14, 29.5, -1), L);
        w.xy = turned(w.xy, mix(-0.5, -0.35, L));
        float wing = max(egg(w, float3(9.2, 7.6, 1.8)), -(length(w.xy - float2(3.5, -9.0)) - 4.4));
        best = nearer(best, wing * 0.85, 3);
        if (L > 0.5) {
            best = nearer(best, length(q - float3(2.0, 25.0, -4)) - 2.6 * L, 3);
            best = nearer(best, length(q - float3(24.5, 23.0, -4)) - 2.4 * L, 3);
            best = nearer(best, length(q - float3(31.0, 17.5, -4)) - 2.1 * L, 3);
        }
    }

    if (outfit == 1) {
        float3 t = h - float3(0, isFrog ? 10.5 : 13.2, 0);
        float along = clamp(t.y / 14, 0.0, 1.0);
        float cone = max((length(t.xz) - mix(5.8, 0.6, along)) * 0.88, max(-t.y, t.y - 14.0));
        best = nearer(best, cone - 0.4, 4);
        best = nearer(best, length(t - float3(0, 15.0, 0)) - 2.3, 5);
    } else if (outfit == 2) {
        float3 t = q - headAt(c) - mix(float3(0, -14.4, 11.5), isFrog ? float3(0, -13.0, 15) : float3(0, -12.4, 15.0), L);
        float bow = limb(float3(abs(t.x), t.y, t.z), float3(1.2, 0, 0), float3(5.6, 0, -0.6), 1.2, 3.1);
        best = nearer(best, max(bow, abs(t.z) - 2.0), 4);
        best = nearer(best, egg(t - float3(0, 0, 1), float3(1.9, 1.9, 1.8)), 5);
    } else if (outfit == 3) {
        float3 t = q - headAt(c) - mix(float3(0, -13.0, -0.5), isFrog ? float3(0, -11.5, -1) : float3(20.0, -3.0, -10.5), L);
        if (!isFrog) t.xy = turned(t.xy, L * 1.38);
        best = nearer(best, length(float2(length(t.xz) - mix(11.6, isFrog ? 18.5 : 15.0, L), t.y * 0.85)) - 2.9, 4);
        float3 e = q - mix(float3(6.8, 11.5, 12.6), headAt(c) + (isFrog ? float3(10, -14, 16) : float3(21.5, -9.0, 5.5)), L);
        float2 d = abs(float2(e.x + e.y * 0.10, e.y)) - float2(2.2, 4.6);
        best = nearer(best, (length(max(float3(d, abs(e.z + e.y * 0.05) - 0.9), 0.0)) - 0.8) * 0.9, 4);
    }

    if (outfit > 3 && isNearHead) {
        // They sit just in front of the eyes, bend a little around the face, and have arms that go back to the ears.
        bool isDark = outfit == 5;
        float front = eye.z + (isDark ? 3.1 : 2.8), bend = 0.014;
        float2 g = m.xy - eye.xy;
        float z = m.z - front + bend * (m.x * m.x - eye.x * eye.x);
        if (isDark) {
            // Wide at the top, round at the bottom
            float2 d = abs(float2(g.x, g.y + 0.3)) - float2(2.6 + 0.10 * g.y, 1.5);
            float lens = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - 3.0;
            float glass = (length(max(float2(lens, abs(z) - 0.3), 0.0)) - 0.4 + min(max(lens, abs(z) - 0.3), 0.0)) * 0.85;
            best = nearer(best, glass, 10);
            best = nearer(best, (length(float2(lens - 0.2, z)) - 0.50) * 0.85, 9);
        } else {
            best = nearer(best, (length(float2(length(g) - 5.0, z)) - 0.55) * 0.9, 9);
        }
        float reach = isDark ? 5.9 : 5.1, inner = max(eye.x - reach, 0.0), outer = eye.x + reach, up = eye.y + (isDark ? 1.8 : 1.0);
        float middle = bend * eye.x * eye.x;
        best = nearer(best, limb(m, float3(0, up + 0.5, front + middle), float3(inner, up, front + middle - bend * inner * inner), 0.5, 0.5) * 0.95, 9);
        best = nearer(best, limb(m, float3(outer, up, front + middle - bend * outer * outer), float3(isFrog ? 15.0 : 17.4, up + 0.8, isFrog ? 0.0 : 3.0), 0.5, 0.5) * 0.95, 9);
    }

    if (c.pen > 0.02) {
        // It holds the pen near its point.
        float3 tip = float3(c.tip, 14), hand = float3(c.left, 14.5);
        float3 way = normalize(hand - tip);
        best = nearer(best, limb(q, tip + way * 3.4, tip + way * (4 + 7 * c.pen), 1.9, 1.9), 6);
        best = nearer(best, limb(q, tip, tip + way * 3.4, 0.5, 1.8), 7);
    }
    return best;
}

/// The color of its coat or skin, at a place seen from the body and from the head.
static float3 coat(float3 q, float3 h, float head, constant Plush &c) {
    int kind = int(c.kind + 0.5);
    float3 fur = c.fur.rgb;
    float3 cream = mix(fur, float3(1.0, 0.975, 0.935), kind == 3 ? 0.62 : 0.86);
    float3 dark = fur * float3(0.80, 0.66, 0.54);
    float3 pink = float3(1.0, 0.70, 0.68), ink = float3(0.20, 0.12, 0.11);
    float L = c.lie, wave = noise3(q * 0.18 + 3) * 2 - 1;
    // A little lighter towards the top, as if dipped in light.
    float3 color = fur * (0.97 + 0.06 * noise3(q * 0.2));
    if (head > 0.5) {
        float3 m = float3(abs(h.x), h.y, h.z);
        if (kind == 1) {
            // Three short stripes on its forehead, one on each cheek, and a cream muzzle
            float stripe = smoothstep(1.15, 0.55, abs(m.x - (m.x > 2.0 ? 4.0 : 0.0))) * smoothstep(m.x > 2.0 ? 7.6 : 6.4, m.x > 2.0 ? 8.6 : 7.4, h.y) * smoothstep(-2.0, 1.0, h.z);
            color = mix(color, dark, 0.75 * stripe);
            color = mix(color, cream, (1 - smoothstep(0.78, 1.10, length((h.xy - float2(0, -7.4)) / float2(8.6 + wave * 0.4, 5.6)))) * smoothstep(3.0, 7.0, h.z));
        } else if (kind == 3) {
            color = mix(color, cream, (1 - smoothstep(0.84, 1.06, length((h.xy - float2(0, -4.9)) / float2(6.9, 5.0)))) * smoothstep(6.0, 9.0, h.z));
        } else if (kind == 4) {
            color = mix(color, cream, smoothstep(-3.6, -5.4, h.y + 0.012 * h.x * h.x) * smoothstep(2.0, 6.0, h.z));
        } else if (kind == 5) {
            color = mix(color, cream, (1 - smoothstep(0.80, 1.08, length((h.xy - float2(0, -7.0)) / float2(9.0, 4.6)))) * smoothstep(5.0, 9.0, h.z));
        }
        // Inside of the ears
        if (kind == 1) color = mix(color, pink, 0.75 * (1 - smoothstep(0.65, 1.05, length(turned(m.xy - float2(11.9, 13.4), 0.32) / float2(2.7, 4.4)))) * step(-0.5, h.z));
        if (kind == 3) color = mix(color, cream, (1 - smoothstep(0.70, 1.05, length((m.xy - float2(12.4, 10.8)) / 3.6))) * step(0.0, h.z));
        if (kind == 2) color = mix(color, pink, 0.62 * (1 - smoothstep(0.55, 1.05, length(turned(m.xy - float2(8.2, 21.0), h.x > 0 ? 0.24 : 0.16) / float2(2.5, 7.0)))) * step(-1.5, h.z) * smoothstep(12.0, 15.0, h.y));
        // Blush
        float2 cheek = kind == 4 ? float2(12.2, -0.6) : float2(13.0, -6.0);
        color = mix(color, float3(1.0, 0.56, 0.54), 0.50 * (1 - smoothstep(0.25, 1.15, length((m.xy - cheek) / float2(3.4, 2.3)))) * smoothstep(0.0, 4.0, h.z));
        // Eyes that are shut, or smiling
        float3 eye = eyeAt(kind);
        if (h.z > 0 && (c.happy > 0.5 || c.open < 0.2)) {
            float2 e = m.xy - eye.xy;
            float bow = c.happy > 0.5 ? -0.17 : 0.13;
            float arc = max(abs(e.y - bow * e.x * e.x + (c.happy > 0.5 ? -0.8 : 0.9)) - 0.42, abs(e.x) - 2.9);
            color = mix(color, ink, 1 - smoothstep(-0.10, 0.45, arc));
        }
        // A tiny mouth, close to the nose
        float line = 100;
        if (kind == 4) {
            line = max(abs(h.y + 1.6 - 0.035 * h.x * h.x) - 0.34, m.x - 4.6);
            line = min(line, length(m.xy - float2(1.3, 1.9)) - 0.42);
        } else if (kind == 5) {
            line = max(abs(h.y + 6.4 - 0.07 * h.x * h.x) - 0.30, m.x - 2.7);
            line = min(line, length((m.xy - float2(2.5, -2.4)) / float2(1.0, 0.8)) - 0.55);
        } else {
            float2 o = m.xy - float2(1.35, kind == 3 ? -5.2 : -5.3);
            line = max(abs(length(o) - 1.35) - 0.28, o.y);
        }
        if (h.z > 4) color = mix(color, ink, 0.85 * (1 - smoothstep(-0.05, 0.40, line)));
        if (kind == 1 && h.z > 0) {
            // Two short stitched whiskers on each side
            float2 w = m.xy - float2(15.0, -3.4);
            float stitch = min(limb2(w, float2(0, 0.6), float2(3.4, 1.3)), limb2(w, float2(0, -1.3), float2(3.4, -1.5))) - 0.24;
            color = mix(color, ink, 0.55 * (1 - smoothstep(-0.05, 0.40, stitch)));
        }
    } else {
        bool isFrog = kind == 4;
        float3 hl = mix(float3(c.left, 9), isFrog ? float3(-10, 0.2, 18) : float3(-21, -0.6, 21), L), hr = mix(float3(c.right, 9), isFrog ? float3(10, 0.2, 18) : float3(-5, -0.6, 21), L);
        if (kind == 1) {
            // Broad soft bands over its back and its tail
            float bands = smoothstep(0.25, 0.75, sin(mix(q.y * 0.8, q.x * 0.62 + wave * 0.5, L))) * mix(smoothstep(8.0, 11.0, abs(q.x)), smoothstep(8.0, 15.0, q.y) * smoothstep(-2.0, 4.0, q.x), L);
            float tail = mix(smoothstep(15.0, 17.0, q.x), smoothstep(36.0, 38.0, q.x) + smoothstep(-2.0, -4.0, q.y) * step(25.0, q.x), L);
            bands = mix(bands, smoothstep(0.1, 0.6, sin(q.y * 0.75 + 1.2)), clamp(tail, 0.0, 1.0));
            color = mix(color, dark, 0.60 * bands);
        }
        float belly = 1 - smoothstep(0.82, 1.08, length((q.xy - float2(0, 10.5)) / float2(7.8, 9.2)));
        float chest = isFrog ? 1 - smoothstep(0.80, 1.10, length((q.xy - float2(0, 6)) / float2(12, 10))) : 0.0;
        color = mix(color, cream, mix(belly, chest, L) * smoothstep(1.0, 4.0, q.z));
        if (kind == 1) {
            float3 fr = mix(float3(6.6, 2.6, 7), float3(23, 3.2, 8.5), L), fl = mix(float3(-6.6, 2.6, 7), float3(8, 3.0, 9), L);
            float sock = min(min(length(q - hl), length(q - hr)) - 5.6, min(length((q - fr) * float3(0.8, 1.2, 0.8)), length((q - fl) * float3(0.8, 1.2, 0.8))) - 4.4 * (1 - L));
            color = mix(color, cream, 1 - smoothstep(-0.6, 0.9, sock));
        }
    }
    return color;
}

static float3 otherColor(float3 q, float material, constant Plush &c) {
    int outfit = int(c.outfit + 0.5);
    if (material > 9.5) return float3(0.085, 0.09, 0.11);
    if (material > 8.5) return outfit == 5 ? float3(0.10, 0.10, 0.12) : float3(0.23, 0.19, 0.18);
    if (material > 6.5) return float3(0.80, 0.80, 0.83);
    if (material > 5.5) return c.inkwell.rgb;
    if (material > 4.5) return float3(0.97, 0.94, 0.86);
    if (material > 3.5) {
        float3 t = q - headAt(c);
        float around = c.lie > 0.5 ? (t.x > 11 && t.y < -7 ? t.y : atan2(t.x, t.z + 3) * 11) : (abs(q.x) < 9 && q.y < 16 ? q.y : atan2(q.x, q.z) * 9);
        float stripe = outfit == 1 ? smoothstep(-0.1, 0.1, sin(t.y * 1.15 + t.x * 0.5))
                     : outfit == 3 ? smoothstep(-0.15, 0.15, sin(around * 1.5))
                     : 1 - smoothstep(0.55, 0.45, length(fract(t.xy * 0.42) - 0.5) * 1.9);
        // Woven threads
        float weave = 0.90 + 0.10 * sin(q.x * 9) * sin(q.y * 9);
        return mix(float3(0.97, 0.95, 0.90), c.cloth.rgb, stripe) * weave;
    }
    if (material > 2.5) return float3(1.0, 0.90, 0.72);
    return int(c.kind + 0.5) == 3 ? float3(0.24, 0.14, 0.12) : float3(0.95, 0.50, 0.50);
}

vertex Corner plushVertex(uint id [[vertex_id]], constant Plush &c [[buffer(0)]]) {
    float2 uv = float2(id & 1, id >> 1);
    Corner out;
    out.position = float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1);
    out.p = uv * c.view;
    return out;
}

/// What it darkens around it: the paper it stands on, and the paper its paw and tail hang in front of.
static float plushShade(float2 p, constant Plush &c) {
    bool isFrog = int(c.kind + 0.5) == 4;
    float2 s = (p - float2(mix(2.0, isFrog ? 1.0 : 4.0, c.lie), 0.8) - c.height * float2(0.12, 1.0)) / float2(mix(17.0, isFrog ? 31.0 : 36.0, c.lie) + c.height * 0.12, mix(4.2, 3.8, c.lie) + c.height * 0.06);
    float shade = 0.36 * exp(-dot(s, s) * 1.6) / (1 + c.height * 0.05);
    float hangs = smoothstep(0.85, 1.0, c.lie);
    if (hangs > 0 && p.y > 0) {
        float2 q = p - float2(2.5, 3.5);
        float w = c.wag;
        float far = isFrog ? length(float2(abs(q.x) - 10, q.y - 0.5)) - 3.5 : length(float2(abs(q.x + 13) - 8, q.y - 1.0)) - 3.5;
        if (int(c.kind + 0.5) == 1 || int(c.kind + 0.5) == 5)
            far = min(far, min(limb2(q, float2(41.0, -4), float2(41.0 + w * 0.6, 5)), limb2(q, float2(41.0 + w * 0.6, 5), float2(36 + w * 3, 14 - abs(w) * 0.5))) - 3.0);
        // It begins softly under the edge.
        shade = max(shade, 0.26 * hangs * smoothstep(0.0, 5.0, p.y) * (1 - smoothstep(-1.5, 5.0, far)));
    }
    return shade;
}

fragment float4 plushFragment(Corner in [[stage_in]], constant Plush &c [[buffer(0)]]) {
    float2 p = in.p - c.feet;
    float shade = plushShade(p, c);
    float4 below = float4(float3(0.10, 0.07, 0.02) * shade, shade);
    float wide = mix(40.0, 50.0, c.lie);
    if (abs(p.x) > wide || p.y > mix(9.0, 26.0, c.lie) || p.y < -78) return below;

    int kind = int(c.kind + 0.5);
    float3 light = normalize(float3(-0.45, 0.72, 0.60));
    float shrink = min(c.squash, 1 / sqrt(c.squash)) * 0.88;
    // One ray finds out whether there is anything near this pixel, and how far away it begins.
    float begins = 27, reach = 0.75 / c.scale + 0.05;
    for (int i = 0; ; i++) {
        float d = plushAt(upright(float3(p.x, -p.y, begins), c), c).d;
        if (d < reach) break;
        begins -= max(d * shrink, 0.08);
        if (begins < -18) return below;
        if (i > 60) break;
    }
    begins = min(begins + 0.6, 27.0);

    // The light changes slowly from place to place, so the four looks at a pixel share it.
    float3 n = 0, comb = 0, litAt = 1000;
    float lit = 0, open = 1, rim = 0, gloss = 0, litFor = 0;
    float4 sum = 0;
    for (int look = 0; look < 4; look++) {
        float2 aside = (float2(look & 1, look >> 1) * 0.5 - 0.25) / c.scale;
        float3 q = float3(p.x + aside.x, -(p.y + aside.y), begins);
        float3 color = 0;
        float left = 1;
        bool isInFur = false;
        float3 base = 0;
        for (int i = 0; i < 60 && left > 0.03; i++) {
            float3 u = upright(q, c);
            Near near = plushAt(u, c);
            if (near.d > 0.05) {
                isInFur = false;
                q.z -= max(near.d * shrink, 0.06);
                if (q.z < -18) break;
                continue;
            }
            bool isCoat = near.material < 1.5;
            if (!isInFur && (litFor != near.material + near.head * 0.5 || distance(u, litAt) > 1.5 / c.scale + 0.3)) {
                litFor = near.material + near.head * 0.5;
                litAt = u;
                // The light is worked out once, where the ray meets the fur.
                float2 e = float2(1, -1) * 0.20;
                float4 d = isCoat ? float4(plushAt(u + e.xyy, c).skin, plushAt(u + e.yyx, c).skin, plushAt(u + e.yxy, c).skin, plushAt(u + e.xxx, c).skin)
                                  : float4(plushAt(u + e.xyy, c).d, plushAt(u + e.yyx, c).d, plushAt(u + e.yxy, c).d, plushAt(u + e.xxx, c).d);
                n = normalize(e.xyy * d.x + e.yyx * d.y + e.yxy * d.z + e.xxx * d.w);
                float shadow = 1;
                float3 s = u + n * 1.2;
                float t = 1.2;
                for (int j = 0; j < 7; j++) {
                    float far = plushAt(s + light * t, c).d;
                    shadow = min(shadow, clamp(0.5 + 0.5 * far / (0.22 * t), 0.0, 1.0));
                    t += clamp(far, 1.2, 4.0);
                }
                shadow = shadow * shadow * (3 - 2 * shadow);
                open = clamp(0.35 + 0.65 * plushAt(u + n * 4.0, c).d / 4.0, 0.25, 1.0);
                float wrapped = clamp((dot(n, light) + 0.35) / 1.35, 0.0, 1.0);
                lit = wrapped * mix(0.45, 1.0, shadow);
                rim = pow(1 - clamp(n.z, 0.0, 1.0), 3.0) * (0.4 + 0.6 * clamp(n.y + 0.4, 0.0, 1.0));
                // Fur lies away from the nose on the head, and down or towards the tail on the body.
                float3 h = fromHead(u, c);
                float3 way = near.head > 0.5 ? normalize(float3(h.x, h.y + 3.5, -5)) : normalize(mix(float3(u.x * 0.03, -1, 0.1), float3(0.8, -0.65, 0), c.lie));
                comb = normalize(way - n * dot(way, n) + 0.0001);
                float3 strand = normalize(comb + n * 0.6), half1 = normalize(light + float3(0, 0, 1));
                float across = dot(strand, half1);
                gloss = pow(max(1 - across * across, 0.0), 14.0) * shadow;
            }
            float3 sky = float3(0.78, 0.755, 0.76), sun = float3(0.45, 0.41, 0.35);
            float3 lightHere = sky * mix(0.55, 1.0, open) * (0.86 + 0.14 * n.y) + sun * lit;
            if (isCoat && near.fur > 0.12) {
                // Its color hardly changes within the length of the fur.
                if (!isInFur) base = coat(u, fromHead(u, c), near.head, c);
                isInFur = true;
                // Three layers at a time. In between, the skin is as good as flat.
                float deeper = max(near.fur * 0.11, 0.07), skin = near.skin;
                for (int layer = 0; layer < 3 && left > 0.03; layer++) {
                    float high = clamp(skin / near.fur, 0.0, 1.0);
                    // Where this strand grows from. It keeps its number all the way up.
                    float3 root = u - n * skin - comb * skin * 1.15;
                    float clump = noise3(root * 0.75), hair = noise3(root * 3.1 + clump * 1.5);
                    float tall = 0.30 + 0.45 * hair + 0.42 * clump;
                    float thick = smoothstep(high - 0.10, high + 0.16, tall);
                    float tone = mix(0.80, 1.08, high) * (0.93 + 0.14 * hair) * (0.95 + 0.10 * clump);
                    float3 shine = base * lightHere * tone + gloss * high * 0.13 * (base + 0.35) + rim * high * 0.30 * (base * 0.6 + 0.4);
                    float cover = skin < 0.06 ? 1.0 : thick * 0.52;
                    color += left * cover * shine;
                    left *= 1 - cover;
                    q.z -= deeper;
                    u.z -= deeper * sqrt(c.squash);
                    skin -= deeper * sqrt(c.squash) * n.z;
                    if (skin > near.fur) break;
                }
                continue;
            }
            float3 here;
            if (isCoat) {
                base = coat(u, fromHead(u, c), near.head, c);
                here = base * lightHere * 1.04 + rim * 0.18;
            } else if (near.material > 7.5 && near.material < 8.5) {
                float3 h = fromHead(u, c), eye = eyeAt(kind);
                float2 w = (float2(h.x - (h.x < 0 ? -eye.x : eye.x), h.y - eye.y) - c.gaze * 0.25) / eyeSize(kind).xy;
                // A warm black button, with a window in it, a small lamp, and a soft glow from below
                here = mix(float3(0.10, 0.060, 0.055), float3(0.30, 0.17, 0.13), smoothstep(0.1, -0.9, w.y) * 0.7);
                here = mix(here, float3(1), 0.97 * (1 - smoothstep(0.26, 0.38, length(w - float2(-0.28, 0.38)))));
                here = mix(here, float3(1), 0.75 * (1 - smoothstep(0.08, 0.18, length(w - float2(0.34, -0.30)))));
            } else {
                here = otherColor(u, near.material, c) * lightHere;
                float hard = near.material > 5.5 ? 0.6 : near.material < 2.5 ? 0.45 : near.material < 3.5 ? 0.05 : 0.0;
                here += hard * pow(max(dot(reflect(float3(0, 0, -1), n), light), 0.0), 26.0);
                if (near.material > 9.5) {
                    // The sky in the upper half, and a slanted streak of light
                    float3 h = fromHead(u, c);
                    float2 w = float2(abs(h.x), h.y) - eyeAt(kind).xy;
                    float slant = (h.x < 0 ? -w.x : w.x) + 0.6 * w.y;
                    here += float3(0.20, 0.23, 0.29) * smoothstep(-2.5, 4.5, w.y);
                    here += 0.34 * smoothstep(0.75, 0.35, abs(slant + 1.4)) + 0.22 * smoothstep(0.40, 0.10, abs(slant - 0.4));
                }
            }
            color += left * here;
            left = 0;
        }
        if (left < 0.06) { color /= 1 - left; left = 0; }
        float4 seen = float4(min(color, 1.0), 1 - left);
        sum += seen + below * left;
    }
    return sum / 4;
}
"""
