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
    float outfit;     // 1 party hat, 2 bow tie, 3 scarf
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

/// The middle of its head.
static float3 headAt(constant Plush &c) {
    return mix(float3(0, 30, 1), float3(-19 + c.perk * 1.5, 13.2 + c.perk * 6.5 + c.breath * 0.5, 9), c.lie);
}

/// Seen from its head: it turns to what it looks at.
static float3 fromHead(float3 q, constant Plush &c) {
    float3 h = q - headAt(c);
    h.xy = turned(h.xy, c.lie * (0.10 - 0.16 * c.perk));
    h.xz = turned(h.xz, c.gaze.x * 0.26);
    h.yz = turned(h.yz, -c.gaze.y * 0.14);
    return h;
}

/// The tail runs along one curve through four places.
static float3 along(float3 a, float3 b, float3 e, float3 t, float u) {
    float v = 1 - u;
    return a * v * v * v + b * 3 * v * v * u + e * 3 * v * u * u + t * u * u * u;
}

static float tailAt(float3 q, constant Plush &c) {
    float L = c.lie, w = c.wag;
    bool isCat = int(c.kind + 0.5) == 1;
    float3 a = mix(float3(8, 5, -7), float3(28, 9, -3), L), b = mix(float3(23, 2, -8), float3(46, 12, 0), L);
    float3 e = mix(float3(24 + w * 2, 13, -6), float3(44, -10, 10), L);
    float3 t = mix(float3(18.5 + w * 3.5, 25, -5), float3(35.5 + w * 3.2, -21 + abs(w) * 0.6, 9), L);
    float best = 100, thick = isCat ? 3.0 : 3.8, thin = isCat ? 2.0 : 0.5;
    float3 from = a;
    for (int i = 1; i <= 7; i++) {
        float u = i / 7.0;
        float3 to = along(a, b, e, t, u);
        best = min(best, limb(q, from, to, mix(thick, thin, (u - 1 / 7.0) * (isCat ? u : 1.0)), mix(thick, thin, u * (isCat ? u : 1.0))));
        from = to;
    }
    return best;
}

static float3 eyeAt(int kind) { return kind == 4 ? float3(8.6, 9.4, 5.4) : float3(5.9, 0.4, kind == 1 ? 8.5 : 8.7); }
static float eyeSize(int kind) { return kind == 4 ? 4.5 : kind == 1 ? 3.75 : kind == 5 ? 3.5 : 3.2; }

struct Near {
    float d;          // to the nearest thing, fur included
    float material;   // 1 fur or skin, 2 nose, 3 horn, 4 cloth, 5 second cloth, 6 pen, 7 pen point, 8 eye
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
    bool isFurry = kind < 4;

    // Trunk
    float body = egg(q - mix(float3(0, 14.5, 0), float3(-9, 10.0, 0), L), mix(float3(9.8, 10.5, 9.0), float3(14, 11.0 + puff, 11.5), L));
    body = melt(body, egg(q - mix(float3(0, 9.5, 0), float3(15, 11.0, -2), L), mix(float3(11.8, 10.5, 10.5), float3(18, 12.4 + puff, 12.5), L)), 6.0);
    // Hind legs. Lying, one is folded in front of the body and the other shows behind it.
    body = melt(body, egg(q - mix(float3(0, 9, 0), float3(21, 8.8, 6), L), mix(float3(9, 8, 8), float3(10.5, 9.0, 7.5), L)), 2.5);
    body = melt(body, egg(q - mix(float3(6.8, 2.8, 7.5), float3(10.5, 1.8, 13), L), mix(float3(4.8, 3.2, 6.2), float3(7.2, 2.7, 3.6), L)), 1.4);
    body = melt(body, egg(q - mix(float3(-6.8, 2.8, 7.5), float3(27, 1.6, 8), L), mix(float3(4.8, 3.2, 6.2), float3(5.0, 2.4, 3.4), L)), 1.4);
    // Arms. Lying, one paw is under the chin and the other hangs over the edge.
    float3 sl = mix(float3(-9, 17.5, 4), float3(-27, 7.0, 7), L), hl = mix(float3(c.left, 9), float3(-29.5, -7.5 + c.wag * 0.3, 14), L);
    float3 sr = mix(float3(9, 17.5, 4), float3(-9, 7.0, 7), L), hr = mix(float3(c.right, 9), float3(-10.5, 1.0, 17.5), L);
    body = melt(body, melt(limb(q, sl, hl, 3.7, 3.0), length(q - hl) - 3.75, 1.2), 1.8);
    body = melt(body, melt(limb(q, sr, hr, 3.7, 3.0), length(q - hr) - 3.75, 1.2), 1.8);

    // Tail. Lying, it hangs over the edge and swings.
    if (kind == 1 || kind == 5) {
        float far = length(q - mix(float3(16, 12, -6), float3(38, -4, 3), L)) - mix(17.0, 25.0, L);
        body = far > 6 ? min(body, far) : melt(body, tailAt(q, c), 1.5);
    } else if (isFurry) {
        body = melt(body, length(q - mix(float3(10.5, 7, -8), float3(33, 11, -2), L)) - (kind == 2 ? 5.2 : 3.4), 1.0);
    }

    // Head
    float3 h = fromHead(q, c), m = float3(abs(h.x), h.y, h.z);
    // Far from the head only its distance counts.
    float around = length(h - float3(0, 4, 0)) - (kind == 2 ? 27.0 : 22.0);
    bool isNearHead = around < min(body, 6.0);
    float head = !isNearHead ? max(around, 0.0) + 1.0 : egg(h, kind == 4 ? float3(16, 10.5, 12.5) : kind == 1 ? float3(14.0, 12.8, 12.4) : kind == 3 ? float3(14.6, 13.0, 12.5) : float3(13.4, 12.4, 12.2));
    float muzzle = 1;
    if (!isNearHead) {
    } else if (kind == 1) {
        head = melt(head, egg(m - float3(7.2, -4.6, 4.8), float3(6.2, 5.4, 6.0)), 3.5);
        muzzle = egg(m - float3(2.5, -4.9, 11.2), float3(3.7, 2.9, 2.9));
        muzzle = melt(muzzle, egg(h - float3(0, -8.0, 9.4), float3(3.4, 2.3, 2.8)), 1.6);
        head = melt(head, muzzle, 1.6);
        head = melt(head, egg(h - float3(0, -0.8, 11.4), float3(2.3, 4.0, 2.2)), 2.4);
        float3 ear = m - float3(8.4, 7.4, -1.0);
        ear.xy = turned(ear.xy, h.x > 0 ? c.twitch * 0.35 : 0.0);
        float shape = max(limb(float3(ear.xy, ear.z * 1.9), 0, float3(4.6, 12.2, -1.5), 5.6, 0.7) / 1.45, -egg(ear - float3(2.2, 5.2, 4.3), float3(3.3, 6.4, 3.4)));
        head = melt(head, shape, 1.6);
    } else if (kind == 2) {
        head = melt(head, egg(m - float3(6.8, -4.2, 4.8), float3(6.4, 5.8, 6.0)), 3.5);
        muzzle = egg(m - float3(2.4, -4.4, 11.2), float3(3.5, 3.1, 2.8));
        head = melt(head, muzzle, 1.8);
        // Lying, its ears lie back a little.
        float back = c.lie * (0.55 - 0.40 * c.perk);
        float3 ear = m - float3(5.4, 9.0, -1.5);
        ear.xy = turned(ear.xy, back + (h.x > 0 ? c.twitch * 0.3 : 0.0));
        float3 tip = float3(2.6 + c.wag * 0.25, 18.5, -2);
        float shape = max(limb(float3(ear.xy, ear.z * 1.8), 0, tip, 3.6, 3.0) / 1.4, -egg(ear - float3(1.4, 10.5, 3.2), float3(2.1, 9.0, 2.4)));
        head = melt(head, shape, 1.8);
    } else if (kind == 3) {
        muzzle = egg(h - float3(0, -4.4, 11.0), float3(6.0, 4.5, 4.4));
        head = melt(head, muzzle, 1.8);
        float3 ear = m - float3(11.0, 10.0, -1.0);
        ear.xy = turned(ear.xy, h.x > 0 ? c.twitch * 0.3 : 0.0);
        head = melt(head, max(egg(ear, float3(5.2, 5.2, 3.2)), -egg(ear - float3(0, 0, 3.6), float3(3.4, 3.4, 2.3))), 1.6);
    } else if (kind == 4) {
        head = melt(head, length(m - float3(8.6, 9.2, 3.4)) - 5.9, 2.6);
    } else {
        muzzle = egg(h - float3(0, -4.2, 10.6), float3(7.0, 4.8, 5.6));
        head = melt(head, muzzle, 2.8);
    }

    Near best;
    best.head = head < body ? 1 : 0;
    float skin = melt(head, body, 1.8);
    // Fur is short on the face, the ears and the paws, and longest on the cheeks and the chest.
    best.fur = 0;
    if (isFurry) {
        float longest = kind == 1 ? 1.9 : kind == 2 ? 2.2 : 2.1;
        float3 eye = eyeAt(kind);
        float face = smoothstep(3.2, 9.0, length((m - eye) * float3(1, 1.1, 0.6))) * smoothstep(1.0, 6.0, length(h - float3(0, -3.0, 13.0)));
        float ears = kind == 3 ? 1.0 : 1 - 0.65 * smoothstep(8.5, 12.5, h.y);
        float paws = smoothstep(2.5, 8.5, min(length(q - hl), length(q - hr)));
        best.fur = longest * mix(mix(0.42, 1.0, paws), mix(0.20, 1.0, face) * ears, best.head);
    }
    // Room for the eyes. The lids close it.
    int k = kind;
    float3 eye = eyeAt(k);
    float size = eyeSize(k), lid = max(c.open, 0.0) * (c.happy > 0.5 ? 0.0 : 1.0);
    if (best.head > 0.5 && lid > 0.06) {
        float3 e = m - eye;
        // The outer corner sits a little higher.
        if (k == 1) e.xy = turned(e.xy, -0.16);
        float gap = egg(e - float3(0, 0, 4), float3(size * 0.98, size * (k == 1 ? 0.90 : 0.97) * lid, 7.5));
        skin = max(skin, -gap);
        best.fur *= smoothstep(0.0, 1.6, gap);
    }
    best.skin = skin;
    best.d = skin - best.fur;
    best.material = 1;
    if (lid > 0.06) best = nearer(best, length(m - eye) - size, 8);

    // Nose
    if (kind == 1 || kind == 2) {
        float3 n = h - float3(0, -2.6, kind == 1 ? 14.0 : 13.4);
        best = nearer(best, egg(float3(n.x / (1 + 0.16 * n.y), n.yz), float3(1.9, 1.25, 1.2)), 2);
    }
    if (kind == 3) best = nearer(best, egg(h - float3(0, -2.0, 14.6), float3(2.9, 2.0, 1.7)), 2);
    if (kind == 5) {
        best = nearer(best, limb(m, float3(6.8, 9.5, -1), float3(10.6, 19.0, -4), 2.4, 0.5), 3);
        best = nearer(best, limb(h, float3(0, 11.2, 1), float3(0, 16.0, -2.5), 2.0, 0.4), 3);
        float3 w = mix(float3(abs(q.x), q.yz) - float3(15.5, 20, -6), q - float3(12, 25, -4), L);
        float wing = max(egg(w, float3(8.0, 8.5, 1.3)), -(length(w - float3(5.5, -8, 0)) - 6.5));
        best = nearer(best, wing * 0.8, 3);
    }

    if (outfit == 1) {
        float3 t = h - float3(0, kind == 4 ? 9.0 : 11.0, 0);
        float along = clamp(t.y / 15, 0.0, 1.0);
        float cone = max((length(t.xz) - mix(6.0, 0.4, along)) * 0.88, max(-t.y, t.y - 15.5));
        best = nearer(best, cone - 0.3, 4);
        best = nearer(best, length(t - float3(0, 16.5, 0)) - 2.2 + 0.35 * sin(t.x * 5) * sin(t.y * 5), 5);
    } else if (outfit == 2) {
        float3 t = q - headAt(c) - mix(float3(0, -12.2, 11.4), float3(0, -11.2, 11.6), L);
        float bow = limb(float3(abs(t.x), t.y, t.z), float3(1.2, 0, 0), float3(6.0, 0, -0.8), 1.0, 3.1);
        best = nearer(best, max(bow, abs(t.z) - 1.9), 4);
        best = nearer(best, egg(t - float3(0, 0, 1), float3(1.8, 1.9, 1.7)), 5);
    } else if (outfit == 3) {
        float3 t = q - headAt(c) - mix(float3(0, -11.4, 0), float3(3.5, -7.0, -3), L);
        t.xy = turned(t.xy, L * 0.7);
        best = nearer(best, length(float2(length(t.xz) - mix(10.4, 12.4, L), t.y * 0.85)) - 2.6, 4);
        float3 e = q - mix(float3(6.6, 11.8, 11.6), headAt(c) + float3(11.5, -11.0, 7.5), L);
        float2 d = abs(float2(e.x + e.y * 0.10, e.y)) - float2(2.2, 5.4);
        best = nearer(best, (length(max(float3(d, abs(e.z + e.y * 0.05) - 0.9), 0.0)) - 0.6) * 0.9, 4);
    }

    if (c.pen > 0.02) {
        // It holds the pen near its point.
        float3 tip = float3(c.tip, 11), hand = float3(c.left, 12.5);
        float3 way = normalize(hand - tip);
        best = nearer(best, limb(q, tip + way * 4, tip + way * (6 + 17 * c.pen), 1.5, 1.5), 6);
        best = nearer(best, limb(q, tip, tip + way * 4, 0.35, 1.45), 7);
    }
    return best;
}

/// An eye, seen from its own middle.
static float3 eyeColor(float3 e, int kind, constant Plush &c) {
    float size = eyeSize(kind);
    float2 at = (e.xy - c.gaze * float2(0.75, 0.55)) / size;
    float far = length(at);
    float3 outer = kind == 1 ? float3(0.36, 0.42, 0.13) : kind == 4 ? float3(0.62, 0.40, 0.08) : kind == 5 ? float3(0.72, 0.34, 0.06) : float3(0.20, 0.11, 0.06);
    float3 inner = kind == 1 ? float3(0.80, 0.74, 0.30) : kind == 4 ? float3(0.98, 0.80, 0.30) : kind == 5 ? float3(1.00, 0.78, 0.26) : float3(0.40, 0.23, 0.12);
    // Fine threads run from the pupil outwards.
    float angle = atan2(at.y, at.x);
    float threads = noise(float2(angle * 9, far * 3)) * 0.6 + noise(float2(angle * 22, far * 5 + 9)) * 0.4;
    float3 color = mix(inner, outer, smoothstep(0.30, 0.85, far)) * (0.72 + 0.56 * threads);
    // The ball darkens the upper part, and light gathers in the lower part.
    color *= 1.05 - 0.55 * smoothstep(-0.3, 0.8, e.y / size);
    color = mix(color, float3(0.035, 0.028, 0.03), smoothstep(0.74, 0.92, far));
    float2 hole = kind == 1 ? float2(0.50, 0.62) : kind == 4 ? float2(0.66, 0.50) : kind == 5 ? float2(0.44, 0.66) : float2(0.60, 0.62);
    color = mix(color, float3(0.012, 0.010, 0.014), 1 - smoothstep(0.88, 1.08, length(at / hole)));
    return color;
}

/// The color of its coat or skin, at a place seen from the body and from the head.
static float3 coat(float3 q, float3 h, float head, constant Plush &c) {
    int kind = int(c.kind + 0.5);
    float3 fur = c.fur.rgb;
    float3 pale = mix(fur, float3(1.0, 0.975, 0.94), kind == 4 ? 0.55 : kind == 3 ? 0.42 : 0.86);
    float3 dark = fur * (kind == 1 ? float3(0.62, 0.50, 0.42) : float3(0.55));
    float3 pink = float3(0.93, 0.64, 0.60);
    float L = c.lie;
    float3 color = fur * (0.92 + 0.16 * noise3(q * 0.22));
    float3 m = float3(abs(h.x), h.y, h.z);
    float wave = noise3(q * 0.16 + 3) * 2 - 1;
    if (head > 0.5) {
        if (kind == 1) {
            // Tabby: an M on the forehead, lines beside the eyes, and a white muzzle.
            float up = h.y + wave * 0.6;
            float brow = smoothstep(0.95, 0.35, abs(m.x - (2.9 + 0.12 * (up - 4)) )) * smoothstep(3.6, 5.0, up) * smoothstep(12.5, 9.0, up);
            brow = max(brow, smoothstep(0.75, 0.25, abs(h.x)) * smoothstep(5.0, 7.0, up) * smoothstep(12.5, 10.0, up));
            brow = max(brow, smoothstep(1.0, 0.4, abs(up - 5.0 - 0.10 * (m.x - 6) * (m.x - 6))) * smoothstep(3.0, 4.2, m.x) * smoothstep(9.5, 8.0, m.x) * 0.7);
            float side = smoothstep(0.35, 0.85, sin(up * 1.25 + m.x * 0.35 + 1.0)) * smoothstep(9.0, 11.5, m.x) * smoothstep(3.0, 0.0, up);
            color = mix(color, dark, 0.62 * max(brow * step(0.0, h.z), side));
            float white = 1 - smoothstep(0.80, 1.12, length((h.xy - float2(0, -6.6)) / float2(6.6 + wave * 0.6, 4.9)));
            white = max(white, (1 - smoothstep(0.7, 1.2, length((h.xy - float2(0, -1.5)) / float2(1.7, 5.0)))) * 0.8);
            color = mix(color, pale, white * smoothstep(3.0, 7.0, h.z));
        } else if (kind == 3) {
            color = mix(color, pale, (1 - smoothstep(0.85, 1.10, length((h.xy - float2(0, -4.6)) / float2(6.4, 4.8)))) * smoothstep(5.0, 9.0, h.z));
        } else if (kind == 2) {
            color = mix(color, pale, 0.7 * (1 - smoothstep(0.8, 1.2, length((h.xy - float2(0, -5.5)) / float2(7, 5)))) * smoothstep(4.0, 8.0, h.z));
        } else {
            color = mix(color, pale, (1 - smoothstep(0.75, 1.10, length((h.xy - float2(0, -8)) / float2(kind == 4 ? 15 : 7.5, kind == 4 ? 5.0 : 4.2)))) * smoothstep(1.0, 6.0, h.z));
        }
        // Inside of the ears
        if (kind == 1) {
            float2 e = m.xy - float2(10.6, 12.4);
            color = mix(color, pink, 0.85 * (1 - smoothstep(0.65, 1.05, length(turned(e, 0.34) / float2(2.5, 5.0)))) * step(-1.5, h.z));
        }
        if (kind == 2) {
            float back = c.lie * (0.55 - 0.40 * c.perk);
            float2 e = turned(m.xy - float2(5.4, 9.0), back) - float2(1.5, 10.5);
            color = mix(color, pink, 0.85 * (1 - smoothstep(0.60, 1.05, length(turned(e, 0.14) / float2(1.9, 8.4)))) * step(-2.0, h.z));
        }
        if (kind == 3) color = mix(color, pale * 0.85, (1 - smoothstep(0.7, 1.05, length((m.xy - float2(11, 10)) / 3.2))) * step(-0.5, h.z));
        // A blush, and light fur around the eyes.
        if (kind != 1) color = mix(color, mix(color, float3(0.98, 0.50, 0.48), 0.45), 1 - smoothstep(0.3, 1.2, length((m.xy - float2(9.0, -4.4)) / float2(3.0, 2.0))));
        float3 eye = eyeAt(kind);
        float ring = length((m.xy - eye.xy) / float2(1.0, 0.94)) - eyeSize(kind);
        if (kind == 1) color = mix(color, pale, 0.55 * smoothstep(2.4, 1.0, ring) * smoothstep(0.0, 6.0, h.z));
        color = mix(color, float3(0.09, 0.05, 0.05), (1 - smoothstep(0.10, 0.75, ring)) * step(0.0, h.z) * (c.happy > 0.5 ? 0.0 : smoothstep(0.0, 0.5, c.open)));
        // Lids that are shut, or smiling
        if (h.z > 0 && (c.happy > 0.5 || c.open < 0.25)) {
            float2 e = m.xy - eye.xy;
            float bow = c.happy > 0.5 ? -0.15 : 0.11;
            float arc = max(abs(e.y - bow * e.x * e.x + (c.happy > 0.5 ? -1.0 : 1.1)) - 0.36, abs(e.x) - eyeSize(kind) * 0.95);
            color = mix(color, float3(0.10, 0.05, 0.05), (1 - smoothstep(-0.10, 0.40, arc)));
        }
        // Mouth
        float line = 100;
        if (kind >= 4) {
            float wide = kind == 4 ? 10.0 : 5.2, low = kind == 4 ? -4.6 : -6.6;
            line = max(abs(h.y - low - 0.028 * (kind == 4 ? 1.0 : 2.0) * h.x * h.x) - 0.30, m.x - wide);
            line = min(line, length((m.xy - float2(kind == 4 ? 1.3 : 2.3, kind == 4 ? 0.6 : -2.2)) / float2(1.0, 0.8)) - 0.45);
        } else {
            float2 o = m.xy - float2(1.75, kind == 3 ? -5.4 : -5.0);
            line = max(abs(length(o) - 1.75) - 0.24, o.y);
            line = min(line, max(abs(h.x) - 0.22, abs(h.y + (kind == 3 ? 4.6 : 4.3)) - 0.9));
            // Dots the whiskers grow from
            if (kind < 3) line = min(line, length(float2(m.x - 3.8 - 1.1 * round(clamp((m.x - 3.8) / 1.1, 0.0, 1.0)), h.y + 4.3 + 1.0 * round(clamp(-(h.y + 4.3), 0.0, 1.0)))) - 0.10);
        }
        if (h.z > 4) color = mix(color, float3(0.24, 0.10, 0.09), 0.85 * (1 - smoothstep(-0.05, 0.35, line)));
    } else {
        float3 hl = mix(float3(c.left, 9), float3(-29.5, -7.5, 14), L), hr = mix(float3(c.right, 9), float3(-10.5, 1.0, 17.5), L);
        if (kind == 1) {
            // Bands around the body and the tail
            float along = mix(q.y * 1.05 + abs(q.x) * 0.25, q.x * 0.78 + q.y * 0.18, L) + wave * 1.7;
            float bands = smoothstep(0.20, 0.80, sin(along)) * mix(smoothstep(6.0, 9.5, abs(q.x)), smoothstep(-14.0, -4.0, q.x) * smoothstep(1.0, 6.0, q.y), L);
            float tail = mix(smoothstep(13.0, 15.0, q.x), smoothstep(37.0, 38.5, q.x) + smoothstep(-2.0, -4.0, q.y) * step(20.0, q.x), L);
            bands = mix(bands, smoothstep(-0.1, 0.5, sin((q.y + q.x * 0.3) * 1.15)), clamp(tail, 0.0, 1.0));
            color = mix(color, dark, 0.60 * bands);
        }
        // Belly or chest, and white socks
        float belly = 1 - smoothstep(0.80, 1.10, length((q.xy - float2(0, 11.5)) / float2(7.2, 9.5)));
        float chest = 1 - smoothstep(0.75, 1.15, length((q.xy - float2(-19, 4)) / float2(9, 7)));
        color = mix(color, pale, mix(belly, chest, L) * smoothstep(1.0, 4.0, q.z));
        if (kind == 5) color = mix(color, color * 0.82, mix(belly, 0.0, L) * smoothstep(0.75, 0.95, abs(sin(q.y * 0.95))));
        if (kind == 1) {
            float3 fr = mix(float3(6.8, 2.8, 7.5), float3(10.5, 1.8, 13), L), fl = mix(float3(-6.8, 2.8, 7.5), float3(27, 1.6, 8), L);
            float sock = min(min(length(q - hl), length(q - hr)) - 5.4, min(length((q - fr) * float3(0.75, 1.2, 0.8)), length((q - fl) * float3(0.75, 1.2, 0.8))) - 4.6);
            color = mix(color, pale, 1 - smoothstep(-0.6, 1.0, sock + wave * 0.7));
        }
        // Toes
        for (int i = 0; i < 2; i++) {
            float3 p = q - (i == 0 ? hl : hr);
            float2 way = i == 0 ? mix(c.left - float2(-9, 17.5), float2(-1, -8), L) : mix(c.right - float2(9, 17.5), float2(0, -8), L);
            way = normalize(way + float2(0, -0.01));
            float up = dot(p.xy, way), toe = abs(abs(dot(p.xy, float2(-way.y, way.x))) - 1.15) - 0.10;
            if (p.z > 0) color = mix(color, color * 0.62, (1 - smoothstep(0.0, 0.45, max(toe, 1.6 - up))) * step(length(p), 5.4));
        }
    }
    return color;
}

static float3 otherColor(float3 q, float material, constant Plush &c) {
    int outfit = int(c.outfit + 0.5);
    if (material > 6.5) return float3(0.80, 0.80, 0.83);
    if (material > 5.5) return c.inkwell.rgb;
    if (material > 4.5) return float3(0.97, 0.94, 0.86);
    if (material > 3.5) {
        float3 t = q - headAt(c);
        float around = c.lie > 0.5 ? (t.x > 8 && t.y < -9 ? t.y : atan2(t.x, t.z + 3) * 11) : (abs(q.x) < 9 && q.y < 16 ? q.y : atan2(q.x, q.z) * 9);
        float stripe = outfit == 1 ? smoothstep(-0.1, 0.1, sin(t.y * 1.15 + t.x * 0.5))
                     : outfit == 3 ? smoothstep(-0.15, 0.15, sin(around * 1.5))
                     : 1 - smoothstep(0.55, 0.45, length(fract(t.xy * 0.42) - 0.5) * 1.9);
        // Woven threads
        float weave = 0.90 + 0.10 * sin(q.x * 9) * sin(q.y * 9);
        return mix(float3(0.97, 0.95, 0.90), c.cloth.rgb, stripe) * weave;
    }
    if (material > 2.5) return float3(0.94, 0.85, 0.66) * (0.86 + 0.14 * sin(q.y * 2.4 + q.x));
    return int(c.kind + 0.5) == 3 ? float3(0.10, 0.07, 0.065) : float3(0.84, 0.47, 0.45);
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
    float2 s = (p - float2(mix(2.0, 5.0, c.lie), 0.5) - c.height * float2(0.12, 1.0)) / float2(mix(16.0, 37.0, c.lie) + c.height * 0.12, mix(4.2, 3.6, c.lie) + c.height * 0.06);
    float shade = 0.40 * exp(-dot(s, s) * 1.6) / (1 + c.height * 0.05);
    float hangs = smoothstep(0.85, 1.0, c.lie);
    if (hangs > 0 && p.y > 0) {
        float2 q = p - float2(3.0, 4.0);
        float w = c.wag;
        float far = limb2(q, float2(-29, -2), float2(-29.5, 7.5)) - 3.0;
        if (int(c.kind + 0.5) == 1 || int(c.kind + 0.5) == 5)
            far = min(far, min(limb2(q, float2(41.5, -3), float2(41.5 + w * 0.6, 9)), limb2(q, float2(41.5 + w * 0.6, 9), float2(35.5 + w * 3.2, 21 - abs(w) * 0.6))) - 2.0);
        // It begins softly under the edge.
        shade = max(shade, 0.30 * hangs * smoothstep(0.0, 5.0, p.y) * (1 - smoothstep(-1.5, 5.0, far)));
    }
    return shade;
}

static float4 withWhiskers(float4 result, float2 p, constant Plush &c) {
    int kind = int(c.kind + 0.5);
    if (kind < 3) {
        // Whiskers are too thin to be found by a ray, so they are drawn on top.
        float3 at = headAt(c);
        float2 h = float2(p.x, -p.y / c.squash) - at.xy;
        h = turned(h, c.lie * (0.10 - 0.16 * c.perk));
        h -= float2(-sin(c.gaze.x * 0.26) * -13.0, sin(c.gaze.y * 0.14) * 13.0) * float2(1, 1);
        float2 m = float2(abs(h.x), h.y);
        float cover = 0;
        for (int i = 0; i < 3; i++) {
            float2 a = float2(4.4, -4.2 - i * 0.8);
            float x = clamp((m.x - a.x) / 13.5, 0.0, 1.0);
            float y = a.y + (1.6 - i * 2.1) * x - 2.6 * x * x;
            float off = abs(m.y - y);
            float width = mix(0.24, 0.07, x);
            cover = max(cover, step(a.x, m.x) * step(m.x, a.x + 13.5) * (1 - smoothstep(width, width + 0.7 / c.scale, off)) * mix(0.85, 0.35, x));
        }
        cover *= kind == 1 ? 1.0 : 0.6;
        result = result * (1 - cover) + float4(float3(0.99, 0.98, 0.95) * cover, cover);
    }
    return result;
}

fragment float4 plushFragment(Corner in [[stage_in]], constant Plush &c [[buffer(0)]]) {
    float2 p = in.p - c.feet;
    float shade = plushShade(p, c);
    float4 below = float4(float3(0.10, 0.07, 0.02) * shade, shade);
    float wide = mix(40.0, 50.0, c.lie);
    if (abs(p.x) > wide || p.y > mix(9.0, 30.0, c.lie) || p.y < -78) return below;

    int kind = int(c.kind + 0.5);
    float3 light = normalize(float3(-0.45, 0.72, 0.60));
    float shrink = min(c.squash, 1 / sqrt(c.squash)) * 0.88;
    // One ray finds out whether there is anything near this pixel, and how far away it begins.
    float begins = 27, reach = 0.75 / c.scale + 0.05;
    for (int i = 0; ; i++) {
        float d = plushAt(upright(float3(p.x, -p.y, begins), c), c).d;
        if (d < reach) break;
        begins -= max(d * shrink, 0.08);
        if (begins < -18) return withWhiskers(below, p, c);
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
                lit = wrapped * mix(0.30, 1.0, shadow);
                rim = pow(1 - clamp(n.z, 0.0, 1.0), 3.0) * (0.4 + 0.6 * clamp(n.y + 0.4, 0.0, 1.0));
                // Fur lies away from the nose on the head, and down or towards the tail on the body.
                float3 h = fromHead(u, c);
                float3 way = near.head > 0.5 ? normalize(float3(h.x, h.y + 3.5, -5)) : normalize(mix(float3(u.x * 0.03, -1, 0.1), float3(0.8, -0.65, 0), c.lie));
                comb = normalize(way - n * dot(way, n) + 0.0001);
                float3 strand = normalize(comb + n * 0.6), half1 = normalize(light + float3(0, 0, 1));
                float across = dot(strand, half1);
                gloss = pow(max(1 - across * across, 0.0), 14.0) * shadow;
            }
            float3 sky = float3(0.50, 0.52, 0.57), sun = float3(0.80, 0.74, 0.65);
            float3 lightHere = sky * open * (0.75 + 0.25 * n.y) + sun * lit;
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
                    float tone = mix(0.62, 1.16, high) * (0.84 + 0.36 * hair) * (0.90 + 0.22 * clump);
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
                if (kind == 4) base *= 0.90 + 0.20 * noise3(u * 0.9);
                if (kind == 5) {
                    // Small scales
                    float2 g = float2(u.x + u.z * 0.5, u.y) * 0.62;
                    g.x += 0.5 * fmod(abs(floor(g.y)), 2.0);
                    base *= 0.84 + 0.22 * smoothstep(0.75, 0.25, length(fract(g) - float2(0.5, 0.65)));
                }
                here = base * lightHere * 1.04 + rim * 0.18;
                float3 r = reflect(float3(0, 0, -1), n);
                here += (kind == 4 ? 0.42 : kind == 5 ? 0.16 : 0.0) * pow(max(dot(r, light), 0.0), kind == 4 ? 34.0 : 14.0);
            } else if (near.material > 7.5) {
                float3 h = fromHead(u, c), eye = eyeAt(kind);
                float side = h.x < 0 ? -1 : 1;
                float3 e = h - float3(eye.x * side, eye.yz);
                here = eyeColor(e, kind, c) * (0.62 + 0.55 * open);
                // A window and a lamp in the wet of the eye. They stay where they are when it looks around.
                float size = eyeSize(kind);
                float2 w = e.xy / size;
                here = mix(here, float3(1), 0.96 * (1 - smoothstep(0.17, 0.25, length((w - float2(-0.30, 0.36)) * float2(1, 0.9)))));
                here = mix(here, float3(0.95, 0.97, 1), 0.60 * (1 - smoothstep(0.06, 0.13, length(w - float2(0.34, -0.34)))));
                here += 0.10 * smoothstep(0.55, 1.0, length(w)) * float3(0.8, 0.9, 1.0) * step(0.0, w.y);
            } else {
                here = otherColor(u, near.material, c) * lightHere;
                float hard = near.material > 5.5 ? 0.6 : near.material < 2.5 ? 0.45 : near.material < 3.5 ? 0.25 : 0.0;
                here += hard * pow(max(dot(reflect(float3(0, 0, -1), n), light), 0.0), 26.0);
            }
            color += left * here;
            left = 0;
        }
        if (left < 0.06) { color /= 1 - left; left = 0; }
        float4 seen = float4(min(color, 1.0), 1 - left);
        sum += seen + below * left;
    }
    return withWhiskers(sum / 4, p, c);
}
"""
