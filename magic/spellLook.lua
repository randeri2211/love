-- What spells look like: every element has a body of its own(Fire is a flame, Frost an ice shard, Poison a wobbling blob,
-- Lightning a crackling ball) and so do its beams, bursts and hits. The runes in the spell shape it on top(see TRAITS)
-- All of it is moving noise drawn by shaders in steps of an art pixel, like an Arcanite Stone(see world_utils/arcaniteGlow)
-- A spell with several elements shows them all, whichever is strongest at a pixel. One with none has the color of its runes
-- Forms call these from their draw, so a joined computer draws the same thing for its ghosts(see network/spellSync)
local ElementFx = require "magic.elementFx"
local Sound = require "world_utils.sound"

local SpellLook = {}

-- What a rune can add to the shape, a rune says how much of which: look = {stretch = 1}. The same ones add up
SpellLook.TRAITS = {
    "stretch",  -- A longer tail(Speed), below 0 a stubby one(Decelerate)
    "heat",     -- A white hot core with spikes(Damage), below 0 it is see-through(Weaken)
    "point",    -- A sharp tip(Pierce)
    "rings",    -- Rings around it(Rebound)
    "weight",   -- A dark heavy core(Gravity)
    "grit",     -- Chunks turning around it(Dig)
    "push",     -- A wave in front of it(Repel)
}
local NO_LOOK = {0, 0, 0, 0, 0, 0, 0}

-- The elements the shaders have a body for, in the order of their elements number
local BODIES = {Fire = 1, Frost = 2, Poison = 3, Lightning = 4}

local IMPACT_TIME = {0.3, 0.42, 0.5, 0.24}      -- Seconds a hit shows, by body
local PLAIN_IMPACT_TIME = 0.22
local MAX_IMPACTS = 80
SpellLook.onImpact = nil    -- Called with every impact(the host tells the other computers, see network/spellSync)

local COMMON = [[
extern number time;
extern number seed;
extern vec4 elements;       // Fire, Frost, Poison, Lightning, 0 or 1
extern vec4 shapeA;         // stretch, heat, point, rings
extern vec3 shapeB;         // weight, grit, push
extern vec3 tint;           // The color of its runes
extern number prism;        // 1: plain magic in every color, running through it(the Unicorn)
const number PIXEL = ART_PIXEL;

float hash(vec2 p) {
    p = mod(p, 1021.0);
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float vein(vec2 p) {
    // Thin bent lines, 1 on them
    vec2 bend = vec2(noise(p * 0.8), noise(p * 0.8 + 31.0));
    return 1.0 - abs(noise(p + bend * 1.6) * 2.0 - 1.0);
}

vec3 ramp(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
    // From dark to bright in a few flat steps, like shading in pixel art
    t = floor(clamp(t, 0.0, 0.99) * 6.0) / 5.0 * 3.0;
    return t < 1.0 ? mix(a, b, t) : t < 2.0 ? mix(b, c, t - 1.0) : mix(c, d, t - 2.0);
}

vec3 fireColor(float t) { return ramp(vec3(0.5, 0.06, 0.05), vec3(0.95, 0.3, 0.06), vec3(1.0, 0.7, 0.16), vec3(1.0, 1.0, 0.75), t); }
vec3 frostColor(float t) { return ramp(vec3(0.13, 0.32, 0.68), vec3(0.33, 0.66, 0.98), vec3(0.7, 0.92, 1.0), vec3(1.0), t); }
vec3 poisonColor(float t) { return ramp(vec3(0.07, 0.25, 0.09), vec3(0.22, 0.55, 0.12), vec3(0.56, 0.9, 0.26), vec3(0.93, 1.0, 0.68), t); }
vec3 boltColor(float t) { return ramp(vec3(0.5, 0.38, 0.75), vec3(0.98, 0.78, 0.22), vec3(1.0, 0.95, 0.5), vec3(1.0), t); }
vec3 plainColor(float t, float at) {
    // at is how far along the spell, the colors of a prism run down it
    vec3 c = prism > 0.5 ? 0.62 + 0.38 * cos(6.28318 * (at - time * 0.9 + vec3(0.0, 0.33, 0.67))) : tint;
    return ramp(c * 0.55, c, mix(c, vec3(1.0), 0.45), vec3(1.0), t);
}

vec3 elementColor(float t, float at) {
    // The colors of its first element, for bodies that are the same shape whatever they are made of
    return elements.x > 0.5 ? fireColor(t) : elements.y > 0.5 ? frostColor(t) : elements.z > 0.5 ? poisonColor(t)
        : elements.w > 0.5 ? boltColor(t) : plainColor(t, at);
}

vec3 mainColor() {
    // The color of its light
    float n = dot(elements, vec4(1.0));
    if (n < 0.5) return tint;
    return (elements.x * vec3(1.0, 0.45, 0.1) + elements.y * vec3(0.45, 0.78, 1.0) + elements.z * vec3(0.4, 0.85, 0.2)
        + elements.w * vec3(1.0, 0.88, 0.35)) / n;
}

vec2 snap(vec2 p) {
    return (floor(p / PIXEL) + 0.5) * PIXEL;
}

// Every element gives a strength(below 0 is nothing there) and a tone, the strongest one shows
void show(inout float best, inout vec3 col, float strength, vec3 c) {
    if (strength > best) {
        best = strength;
        col = c;
    }
}
]]

-- A projectile: x of q runs forward along its flight, 1 is its radius
local ORB = [[
extern vec2 center;
extern vec2 dir;
extern number unit;         // Its radius in pixels
extern number extent;       // Half of the drawn square in radii

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = (snap(center + (uv - 0.5) * 2.0 * extent * unit) - center) / unit;
    vec2 raw = vec2(dot(p, dir), dot(p, vec2(-dir.y, dir.x)));
    vec2 q = raw;
    q.x /= q.x < 0.0 ? clamp(1.0 + 0.35 * shapeA.x, 0.5, 2.4) : clamp(1.0 + 0.08 * shapeA.x, 0.8, 1.4);
    float len = length(q);
    float tail = max(0.0, -q.x);
    float best = 0.0;
    vec3 col = vec3(0.0);

    if (dot(elements, vec4(1.0)) < 0.5) {
        // Plain magic: an orb with a short thinning tail
        float wide = 1.0 - tail / 2.3;
        float n = noise(vec2(q.x * 1.6 + time * 7.0, q.y * 2.2) + seed);
        float v = wide <= 0.0 ? 0.0 : 1.0 - length(vec2(max(q.x, 0.0), q.y)) / wide - tail * 0.32 * n;
        show(best, col, v, plainColor(0.2 + v * 0.95 + n * 0.12, q.x * 0.3));
    }
    if (elements.x > 0.5) {
        // A flame: its tail whips from side to side and tears off
        float whip = (noise(vec2(q.x * 0.9 + time * 7.0, seed)) - 0.5) * tail * 0.75;
        float wide = 1.18 * (1.0 - tail / 3.5);
        float n = noise(vec2(q.x * 1.5 + time * 11.0, q.y * 2.4 + seed));
        float v = wide <= 0.0 ? 0.0 : 1.0 - length(vec2(max(q.x, 0.0), q.y + whip)) / wide - n * (0.18 + tail * 0.36);
        show(best, col, v, fireColor(0.12 + v * 1.25 - tail * 0.1));
    }
    if (elements.y > 0.5) {
        // An ice shard: a long crystal lit from one side, with two small ones growing off its back
        float v = 1.0 - (q.x > 0.0 ? q.x / 1.5 : -q.x / 2.5) - abs(q.y) / 0.78;
        vec2 s = vec2(q.x + 0.75, abs(q.y) - 0.42);
        s = vec2(s.x * 0.78 - s.y * 0.62, s.x * 0.62 + s.y * 0.78);
        float side = 1.0 - abs(s.x) / 1.15 - abs(s.y) / 0.34;
        v = max(v, side * 0.8);
        float light = dot(q.y * vec2(-dir.y, dir.x), vec2(-0.5, -0.8)) > 0.0 ? 0.62 : 0.28;
        if (abs(q.y) < 0.09 && side < v) light = 0.98;
        if (v < 0.12) light = 0.45;
        float glint = step(0.93, noise(vec2(q.x * 3.0 - time * 5.0, q.y * 3.0 + seed)));
        show(best, col, v * 1.15, frostColor(light + glint));
    }
    if (elements.z > 0.5) {
        // A blob: it wobbles, bubbles inside, and drops fall behind it
        float a = atan(q.y, q.x);
        float r = 1.08 + 0.13 * sin(a * 3.0 + time * 7.0 + seed) + 0.09 * sin(a * 5.0 - time * 5.0);
        float v = 1.0 - len / r;
        float tone = 0.3 + 0.25 * noise(q * 2.2 + vec2(time * 1.3, seed));
        if (v < 0.17) tone = 0.05;
        vec2 bubble = q - vec2(0.35 * sin(time * 2.3 + seed), 0.3 * cos(time * 1.9));
        if (abs(length(bubble) - 0.27) < 0.09) tone = 0.72;
        if (length(p - vec2(-0.38, -0.42)) < 0.2) tone = 0.99;
        for (int k = 0; k < 3; k++) {
            float f = fract(time * 1.5 + float(k) / 3.0);
            vec2 drop = q + vec2(1.0 + f * 2.1, (hash(vec2(float(k), seed)) - 0.5) * 1.1);
            float d = 1.0 - length(drop) / (0.42 * (1.0 - f * 0.75));
            if (d > v) { v = d; tone = d < 0.3 ? 0.1 : 0.5; }
        }
        show(best, col, v, poisonColor(tone));
    }
    if (elements.w > 0.5) {
        // A crackling ball: arcs jump to new places many times a second around a small core
        float jump = floor(time * 15.0) * 7.3 + seed;
        float reach = 1.0 - smoothstep(0.7, 2.3, len);
        float arc = (vein(q * 1.5 + jump) - 0.8) * 5.0 * reach;
        float core = 1.0 - len / 0.72;
        float v = max(core, arc);
        show(best, col, v > 0.1 ? v : 0.0, boltColor(core > 0.0 ? 0.5 + core * 0.8 : 0.3 + arc * 0.7));
    }
    float body = step(0.001, best);

    // The runes in it
    vec3 own = mix(mainColor(), vec3(1.0), 0.35);
    if (shapeB.x > 0.0) {
        float r = 0.5 + 0.1 * min(shapeB.x, 3.0);
        if (len < r) { body = 1.0; col = len < r * 0.72 ? vec3(0.07, 0.04, 0.14) : own; }
    }
    if (shapeA.y > 0.0) {
        float turn = time * 4.0 + seed;
        vec2 t = vec2(raw.x * cos(turn) - raw.y * sin(turn), raw.x * sin(turn) + raw.y * cos(turn));
        float spike = 1.0 - (abs(t.x) + abs(t.y)) / (1.25 + 0.3 * min(shapeA.y, 4.0)) - abs(t.x * t.y) * 9.0;
        if (spike > 0.0) { body = 1.0; col = spike > 0.4 ? vec3(1.0) : mix(own, vec3(1.0), 0.6); }
    }
    if (shapeA.z > 0.0) {
        float tip = 1.7 + 0.25 * min(shapeA.z, 4.0);
        float edge = (tip - raw.x) * 0.42 - abs(raw.y);
        if (raw.x > 0.35 && edge > 0.0) { body = 1.0; col = edge < 0.13 ? own : vec3(1.0); }
    }
    for (int k = 0; k < 3; k++) {
        if (float(k) < shapeA.w) {
            float a = atan(raw.y, raw.x) + time * (k == 1 ? -5.0 : 5.0);
            float r = 1.6 + 0.4 * float(k);
            if (abs(length(raw) - r) < 0.085 && fract(a / 2.0944) < 0.72) { body = 1.0; col = own; }
        }
        if (shapeB.y > 0.0) {
            float a = time * 6.0 + float(k) * 2.0944;
            vec2 c = abs(raw - 1.45 * vec2(cos(a), sin(a)));
            float r = 0.24 + 0.05 * min(shapeB.y, 3.0);
            if (max(c.x, c.y) < r) { body = 1.0; col = max(c.x, c.y) < r * 0.55 ? vec3(0.78, 0.62, 0.42) : vec3(0.4, 0.28, 0.18); }
        }
        if (float(k) < shapeB.z) {
            float r = 1.75 + 0.42 * float(k) + 0.12 * sin(time * 14.0);
            if (abs(length(raw) - r) < 0.09 && raw.x > r * 0.72) { body = 1.0; col = own; }
        }
    }
    body *= shapeA.y < 0.0 ? 0.55 : 1.0;

    float far = length(vec2(q.x > 0.0 ? q.x : q.x * 0.6, q.y)) / 2.6;
    float halo = floor(pow(clamp(1.0 - far, 0.0, 1.0), 1.6) * 7.0) / 7.0 * 0.42;
    return vec4(col * body + mainColor() * halo * (1.0 - body), body) * color.a;
}
]]

-- A wave running along the ground(a boss slamming it): steep and torn in front, trailing off behind. The floor is a
-- little under its radius
local WAVE = [[
extern vec2 center;
extern vec2 dir;
extern number unit;
extern number extent;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = (snap(center + (uv - 0.5) * 2.0 * extent * unit) - center) / unit;
    float tall = 1.13 - p.y;            // Over the floor
    if (tall < 0.0) return vec4(0.0);
    float x = p.x * dir.x - 0.4 * tall;      // It curls over forward
    float n = noise(vec2(x * 1.7 + time * 6.0, tall * 1.5 + time * 3.5 + seed)) * 0.65 + noise(vec2(x * 4.0 + time * 9.0, tall * 3.5 + time * 6.0)) * 0.35;
    float top = x < 0.45 ? 2.25 * exp((x - 0.45) * 0.75) : 2.25 * (1.0 - (x - 0.45) / 0.55);
    if (elements.y > 0.5) {
        // Ice stands up in spikes
        float k = floor(x * 2.4);
        top *= (0.55 + 0.6 * hash(vec2(k, seed))) * (1.25 - abs(fract(x * 2.4) - 0.5) * 1.5);
        n *= 0.3;
    }
    float v = (top - tall) / 1.25 - n * 0.75;
    float body = step(0.001, v) * step(-3.2, x);
    vec3 col = elementColor(0.12 + v * 1.0 + smoothstep(-0.6, 0.5, x) * 0.22, x * 0.22);
    // Broken floor thrown up in front of it
    for (int k = 0; k < 5; k++) {
        float f = fract(time * 2.6 + float(k) * 0.37);
        float r = hash(vec2(float(k), floor(time * 2.6 + float(k) * 0.37)));
        vec2 c = abs(vec2(p.x * dir.x - 0.7 - f * (0.5 + r), tall - (0.2 + 4.0 * f * (1.0 - f) * (0.7 + r))));
        float size = 0.17 * (1.2 - f);
        if (max(c.x, c.y) < size) { body = 1.0; col = c.y < size * 0.4 ? vec3(0.5, 0.43, 0.42) : vec3(0.27, 0.22, 0.24); }
    }
    float halo = floor(pow(clamp(1.0 - length(vec2(x > 0.0 ? x : x * 0.45, tall * 0.7)) / 2.2, 0.0, 1.0), 1.5) * 7.0) / 7.0 * 0.45;
    return vec4(col * body + (prism > 0.5 ? plainColor(0.5, x * 0.22) : mainColor()) * halo * (1.0 - body), body) * color.a;
}
]]

-- A tumbling rock with its element glowing in the cracks and burning off behind it
local ROCK = [[
extern vec2 center;
extern vec2 dir;
extern number unit;
extern number extent;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = (snap(center + (uv - 0.5) * 2.0 * extent * unit) - center) / unit;
    vec2 q = vec2(dot(p, dir), dot(p, vec2(-dir.y, dir.x)));
    float tail = max(0.0, -q.x);
    float n = noise(vec2(q.x * 1.6 + time * 11.0, q.y * 2.2 + seed));
    float wide = 1.45 * (1.0 - tail / 3.4);
    float v = wide <= 0.0 ? 0.0 : 1.0 - length(vec2(max(q.x, 0.0), q.y + (noise(vec2(q.x + time * 7.0, seed)) - 0.5) * tail * 0.6)) / wide - n * (0.2 + tail * 0.3);
    float body = step(0.001, v);
    vec3 col = elementColor(0.12 + v * 1.1, 0.0);
    // The rock turns as it flies
    float turn = (dir.x < 0.0 ? -1.0 : 1.0) * time * 5.0 + seed;
    vec2 r = vec2(p.x * cos(turn) + p.y * sin(turn), -p.x * sin(turn) + p.y * cos(turn));
    float a = atan(r.y, r.x);
    float edge = 1.12 + 0.13 * sin(a * 3.0 + seed) + 0.1 * sin(a * 5.0 + 2.0);
    float d = length(r);
    if (d < edge) {
        body = 1.0;
        float light = dot(p, vec2(-0.45, -0.7)) + noise(r * 2.6 + seed) * 0.8;
        col = light > 0.75 ? vec3(0.45, 0.36, 0.36) : light > 0.25 ? vec3(0.29, 0.22, 0.24) : vec3(0.17, 0.12, 0.15);
        if (d > edge - 0.14) col = vec3(0.1, 0.06, 0.09);
        float crack = vein(r * 1.3 + seed);
        if (crack > 0.86) col = elementColor(crack > 0.94 ? 0.85 : 0.5, 0.0);
    }
    float halo = floor(pow(clamp(1.0 - length(vec2(q.x > 0.0 ? q.x : q.x * 0.6, q.y)) / 2.7, 0.0, 1.0), 1.5) * 7.0) / 7.0 * 0.5;
    return vec4(col * body + mainColor() * halo * (1.0 - body), body) * color.a;
}
]]

-- Something rising from the ground: magma about to erupt, the spot lightning is about to hit
local COLUMN = [[
extern vec2 center;         // The middle of its foot
extern vec2 box;            // Width and height in pixels
extern number power;        // 0 to 1, how far it has come up

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = snap(center + vec2((uv.x - 0.5) * box.x, (uv.y - 1.0) * box.y)) - center;
    float x = p.x / (box.x * 0.5);      // -1 to 1
    float tall = -p.y;
    float up = tall / box.y;
    float best = 0.0;
    vec3 col = vec3(0.0);
    float light = 0.0;
    if (elements.w > 0.5) {
        // Static: it closes in on the middle, and crackles along the floor
        float jump = floor(time * 16.0) * 5.3 + seed;
        float wide = 1.0 - 0.75 * power;
        light = step(abs(x), wide) * (0.1 + 0.22 * power) * (1.0 - up);
        light += step(abs(abs(x) - wide), PIXEL * 1.2 / box.x) * 0.7 * (1.0 - up);
        float arc = (vein(vec2(p.x / 15.0, p.y / 24.0) + jump) - 0.9 + 0.05 * power) * 9.0 * step(abs(x), wide) * step(up, 0.4 + 0.55 * noise(vec2(p.x / 5.0, jump)));
        show(best, col, arc * step(0.25, power), boltColor(0.4 + arc * 0.6));
        float floor_ = 1.0 - abs(tall - 3.0 - noise(vec2(p.x / 7.0, jump)) * 9.0 * power) / 2.4;
        show(best, col, floor_ * step(abs(x), 0.98), boltColor(0.45 + floor_ * 0.55));
    } else {
        // Tongues of it, higher the further it is
        float n = noise(vec2(p.x / 9.0 + seed, tall / 13.0 - time * 5.5)) * 0.6 + noise(vec2(p.x / 4.5, tall / 7.0 - time * 9.0)) * 0.4;
        float lick = 0.55 + 0.75 * noise(vec2(p.x / 10.0 + seed, time * 2.6));
        float v = power * lick * (1.0 - x * x * 0.95) - up - n * 0.32 * min(1.0, up * 5.0);
        show(best, col, v, elementColor(0.15 + v * 1.25, up));
        light = (1.0 - up) * (1.0 - x * x) * power * 0.35;
    }
    float body = step(0.001, best);
    light = floor(light * 9.0 + 0.5) / 9.0;
    return vec4(col * body + mainColor() * light * (1.0 - body), body) * color.a;
}
]]

-- The light a swung blade leaves behind: a band of a circle around the shoulder, widest and brightest where the blade is
local SLASH = [[
extern vec2 center;
extern number unit;         // How far the blade reaches, in pixels
extern number side;         // 1 swinging to the right, -1 to the left
extern vec2 swing;          // From and to, radians forward from straight up
extern number age;          // 0 while it swings, to 1 when it is gone

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = (snap(center + (uv - 0.5) * 2.2 * unit) - center) / unit;
    float a = atan(p.x * side, -p.y);
    if (a < swing.x - 1.0) a += 6.28318;
    float t = (a - swing.x) / max(0.01, swing.y - swing.x);     // 1 at the blade
    if (t < 0.0 || t > 1.0) return vec4(0.0);
    float len = length(p);
    float left = (t - age * 1.1) / max(0.01, 1.0 - age * 0.9);  // It goes out from where it began
    float thick = 0.6 * pow(clamp(left, 0.0, 1.0), 0.8) * (1.0 - age * 0.6);
    if (thick < 0.02) return vec4(0.0);
    float v = (len - (1.0 - thick)) / thick;                    // 0 inside, 1 at the edge that cuts
    float n = noise(vec2(len * 16.0 + seed, a * 2.2 - time * 3.0));     // Streaks along the swing
    float body = step(0.0, v) * step(len, 1.0) * step(n * 0.75, v + 0.25 * t - age * 0.3);
    vec3 col = plainColor(v * 0.75 + t * 0.35 - n * 0.2 - age * 0.35, 0.0);
    float halo = floor(clamp(1.0 - abs(len - 0.9) / 0.3, 0.0, 1.0) * t * (1.0 - age) * 6.0) / 6.0 * 0.35 * step(len, 1.1);
    return vec4(col * body + mainColor() * halo * (1.0 - body), body) * color.a;
}
]]

-- A cut that flies: a crescent, its horns trailing off behind it
local CRESCENT = [[
extern vec2 center;
extern vec2 dir;
extern number unit;
extern number extent;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = (snap(center + (uv - 0.5) * 2.0 * extent * unit) - center) / unit;
    vec2 q = vec2(dot(p, dir), dot(p, vec2(-dir.y, dir.x)));
    float front = 1.75 - length(q - vec2(-0.7, 0.0));       // Inside the circle of its edge
    float back = length(q - vec2(-1.25, 0.0)) - 1.6;        // Outside the one cut out of it
    float v = min(front, back * 1.1);
    float n = noise(vec2(q.x * 1.3 + time * 9.0, q.y * 5.0 + seed));
    float body = step(0.0, v);
    vec3 col = plainColor(front < 0.16 ? 0.98 : 0.85 - front * 0.75 + n * 0.15, 0.0);
    // What it leaves behind, torn into streaks
    float trail = 1.0 - max(0.0, -q.x) / 3.0 - abs(q.y) / 1.7 - n * 0.75;
    if (body < 0.5 && back <= 0.0 && trail > 0.0) {
        body = 1.0;
        col = plainColor(trail * 0.7, 0.0);
    }
    float halo = floor(pow(clamp(1.0 - length(vec2(q.x > 0.0 ? q.x : q.x * 0.6, q.y * 0.8)) / 2.7, 0.0, 1.0), 1.5) * 7.0) / 7.0 * 0.45;
    return vec4(col * body + mainColor() * halo * (1.0 - body), body) * color.a;
}
]]

-- A beam: u of the strip runs along it and v across it, both in pixels
local BEAM = [[
extern number halfWidth;    // Of the beam that hits, in pixels
extern number total;        // How long it is

float zig(float s, float turn, float cell) {
    // A line of random corners
    float c = floor(s / cell);
    return mix(hash(vec2(c, turn)), hash(vec2(c + 1.0, turn)), fract(s / cell)) - 0.5;
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = snap(uv);
    float s = p.x;
    float w = p.y / halfWidth;      // -1 to 1 is the beam that hits
    float speed = clamp(1.0 + 0.4 * shapeA.x, 0.4, 3.0);
    float thin = min(1.0, min(s / (halfWidth * 3.0) + 0.45, (total - s) / (halfWidth * 2.0) + 0.6));
    float a = abs(w) / thin;
    float best = 0.0;
    vec3 col = vec3(0.0);

    if (dot(elements, vec4(1.0)) < 0.5) {
        float n = noise(vec2(s / 11.0 - time * 14.0 * speed, w * 1.2 + seed));
        float v = 1.25 - a - n * 0.35;
        show(best, col, v, plainColor(0.15 + v * 0.9, s / 150.0));
    }
    if (elements.x > 0.5) {
        float n = noise(vec2(s / 9.0 - time * 16.0 * speed, w * 0.9 + seed));
        float lick = noise(vec2(s / 17.0 - time * 11.0 * speed, sign(w) * 5.0 + seed));
        float v = 1.0 - a / (0.9 + lick * lick * 3.4) - n * 0.3;
        show(best, col, v, fireColor(0.15 + v * 1.15));
    }
    if (elements.y > 0.5) {
        // Frozen: crystals of different sizes stand on it and hardly move
        float side = sign(w) * 17.0;
        float cell = 13.0;
        float at = s + side;
        float k = floor(at / cell);
        float tall = 0.9 + 2.5 * pow(hash(vec2(k, side)), 1.6);
        float f = fract(at / cell);
        float slope = f < 0.7 ? f / 0.7 : (1.0 - f) / 0.3;
        float v = 1.0 - a / (0.75 + tall * slope);
        float light = f < 0.7 ? 0.36 : 0.68;
        if (a < 0.4) light = 0.98;
        light += step(0.9, noise(vec2(s / 7.0 - time * 9.0, w))) * 0.5;
        show(best, col, v, frostColor(light));
    }
    if (elements.z > 0.5) {
        // Sludge: it swells as lumps are pumped along, and drips
        float sway = sin(s / 19.0 - time * 7.0 * speed) * 0.45;
        float lump = 0.5 + 0.5 * sin(s / 12.0 - time * 12.0 * speed);
        float v = 1.0 - abs(w - sway) / thin / (1.25 + lump * 1.35);
        float tone = v < 0.25 ? 0.05 : 0.32 + 0.25 * noise(vec2(s / 8.0 - time * 6.0, w));
        if (v > 0.45 && noise(vec2(s / 5.0 - time * 8.0, w * 1.5 + 9.0)) > 0.72) tone = 0.95;
        float k = floor(s / 22.0);
        float fall = fract(time * 1.4 + hash(vec2(k, seed)));
        float drop = 1.0 - length(vec2(s - (k + 0.5) * 22.0, p.y - sign(hash(vec2(k, 3.0)) - 0.5) * halfWidth * (1.0 + fall * 2.6))) / (halfWidth * 0.9 * (1.0 - fall * 0.7));
        if (drop > v) { v = drop; tone = 0.45; }
        show(best, col, v, poisonColor(tone));
    }
    if (elements.w > 0.5) {
        float jump = floor(time * 18.0) + seed;
        float ends = min(1.0, min(s, total - s) / 14.0);
        float main_ = abs(w - zig(s, jump, 15.0) * 6.8 * ends);
        float fork_ = abs(w - zig(s, jump + 40.0, 9.0) * 8.6 * ends);
        float v = max(1.0 - main_ / 0.9, (1.0 - fork_ / 0.36) * 0.6);
        show(best, col, v, boltColor(0.4 + v * 0.7));
    }
    float body = step(0.001, best);

    vec3 own = mix(mainColor(), vec3(1.0), 0.35);
    float hot = shapeA.y > 0.0 ? 0.35 + 0.14 * min(shapeA.y, 4.0) : 0.0;
    if (abs(w) < hot) { body = 1.0; col = vec3(1.0); }
    if (shapeB.x > 0.0 && abs(w) < 0.3 + 0.08 * min(shapeB.x, 3.0)) { body = 1.0; col = vec3(0.08, 0.05, 0.16); }
    if (shapeA.z > 0.0) {
        // Arrow heads run down it
        float f = mod(s - time * 260.0 * speed + abs(p.y) * 1.3, 46.0 / min(shapeA.z, 3.0) + 14.0);
        if (f < 4.0 && abs(w) < 2.1) { body = 1.0; col = vec3(1.0); }
    }
    if (shapeA.w > 0.0) {
        float f = abs(mod(s - time * 60.0, 34.0) - 17.0) / 3.2;
        float ring = abs(length(vec2(f, w / 2.4)) - 1.0);
        if (ring < 0.17) { body = 1.0; col = own; }
    }
    if (shapeB.y > 0.0) {
        float f = mod(s - time * 150.0, 20.0);
        float side = p.y * (mod(floor((s - time * 150.0) / 20.0), 2.0) < 0.5 ? 1.0 : -1.0) / halfWidth;
        if (f < 5.0 && side > 0.9 && side < 2.3) { body = 1.0; col = f < 2.6 ? vec3(0.78, 0.62, 0.42) : vec3(0.4, 0.28, 0.18); }
    }
    if (shapeB.z > 0.0) {
        float f = abs(abs(w) - 2.2 - 0.5 * sin(s / 10.0 - time * 20.0));
        if (f < 0.24) { body = 1.0; col = own; }
    }
    body *= shapeA.y < 0.0 ? 0.55 : 1.0;

    float halo = floor(pow(clamp(1.0 - abs(w) / 4.6, 0.0, 1.0), 1.7) * 6.0) / 6.0 * 0.4;
    return vec4(col * body + mainColor() * halo * (1.0 - body), body) * color.a;
}
]]

-- A burst: a circle growing to its size, a faint fill and a bright edge made of its element
local BURST = [[
extern vec2 center;
extern number radius;       // Pixels
extern number fade;         // 1 while it grows, down to 0 as it fades
extern number pull;         // 1 with gravity
extern number size;         // Pixels across the square

float ring(float d, float r, float wide) {
    return step(abs(d - r), wide);
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = snap(center + (uv - 0.5) * size) - center;
    float d = length(p);
    float r = d / max(radius, 1.0);
    float around = atan(p.y, p.x) / 6.28318 + 0.5;
    float fill = 0.18 * step(r, 1.0);
    vec3 light = tint * (0.9 * ring(d, radius, PIXEL) + 0.35 * ring(d, radius * 0.6, PIXEL * 0.6));
    vec3 paint = mainColor();
    float best = 0.0;
    vec3 col = vec3(0.0);

    if (elements.x > 0.5) {
        // A wall of fire, its flames rise and tear it on the inside
        float n = noise(p / 13.0 + vec2(seed, time * 5.0)) * 0.65 + noise(p / 6.0 + vec2(seed, time * 9.0)) * 0.35;
        float v = r < 1.0 ? smoothstep(0.3, 1.0, r) * 1.05 - n * 1.15 : 0.78 - (r - 1.0) * 6.0 - n * 1.15;
        show(best, col, v - (1.0 - fade) * 0.45, fireColor(0.1 + v * 1.35));
    }
    if (elements.y > 0.5) {
        // Ice: spikes around the edge and cracks across the floor of it
        float count = floor(clamp(radius / 5.0, 9.0, 30.0));
        float f = abs(fract(around * count) - 0.5) * 2.0;
        float k = floor(around * count);
        float tall = 0.16 + 0.2 * hash(vec2(k, seed));
        float v = 1.0 - abs(r - 0.93) / (tall * (1.0 - f) + 0.012);
        show(best, col, v * 0.8, frostColor(fract(around * count) < 0.5 ? 0.7 : 0.35));
        float crack = (vein(p / 21.0 + seed) - 0.93) * 12.0;
        if (r < 0.95) show(best, col, crack * 0.6, frostColor(0.75));
    }
    if (elements.z > 0.5) {
        // A cloud: lumps boil inside it
        float n = noise(p / 15.0 + vec2(time * 1.2, seed)) * 0.6 + noise(p / 7.0 - time * 1.7) * 0.4;
        float v = (r < 1.0 ? n * (0.55 + r * 0.6) - 0.36 : 0.0) + (abs(r - 0.96) < 0.05 + n * 0.05 ? 0.3 : 0.0);
        show(best, col, v - (1.0 - fade) * 0.3, poisonColor(v * 1.9));
    }
    if (elements.w > 0.5) {
        float jump = floor(time * 16.0) * 5.1 + seed;
        float v = r < 1.04 ? (vein(p / 17.0 + jump) - 0.87) * 7.0 * smoothstep(0.1, 0.8, r) : 0.0;
        float edge = 1.0 - abs(d - radius - (noise(vec2(around * 40.0, jump)) - 0.5) * 11.0) / 2.6;
        show(best, col, max(v, edge), boltColor(0.45 + max(v, edge) * 0.55));
    }
    float body = step(0.001, best);

    vec3 own = mix(mainColor(), vec3(1.0), 0.35);
    if (pull > 0.0) {
        for (int k = 0; k < 3; k++) {
            float f = 1.0 - fract(time * 0.8 + float(k) / 3.0);
            light += own * 0.6 * f * ring(d, radius * f, PIXEL);
        }
    }
    if (shapeA.y > 0.0) light += vec3(1.0) * 0.9 * ring(d, radius * 0.9, PIXEL * (0.6 + 0.5 * min(shapeA.y, 3.0)));
    if (shapeA.z > 0.0 && r < 1.12 && r > 0.35) light += vec3(0.8) * step(abs(fract(around * 8.0) - 0.5) * r, 0.02);
    if (shapeB.z > 0.0) light += own * 0.5 * ring(d, radius * 1.08, PIXEL);
    if (shapeB.y > 0.0) {
        float f = abs(fract(around * 14.0 + time * 0.3) - 0.5);
        if (f < 0.13 && abs(r - 0.85) < 0.06) { body = 1.0; col = vec3(0.6, 0.45, 0.3); }
    }
    body *= fade * (shapeA.y < 0.0 ? 0.55 : 1.0);
    fill *= fade;
    return vec4(col * body + (paint * fill + light * fade) * (1.0 - body), body + fill * (1.0 - body)) * color.a;
}
]]

-- Where a spell hit something, age goes from 0 to 1
local IMPACT = [[
extern vec2 center;
extern number unit;         // Half of the square in pixels
extern number age;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = (snap(center + (uv - 0.5) * 2.0 * unit) - center) / unit;
    float d = length(p);
    float around = atan(p.y, p.x) / 6.28318 + 0.5;
    float grown = 1.0 - (1.0 - age) * (1.0 - age);
    float left = 1.0 - age;
    float best = 0.0;
    vec3 col = vec3(0.0);

    if (dot(elements, vec4(1.0)) < 0.5) {
        float v = 1.0 - abs(d - grown * 0.75) / (0.16 * left + 0.02);
        if (age < 0.35) v = max(v, 1.0 - d / (0.4 * (1.0 - age * 2.5)));
        show(best, col, v * step(0.25 * age, noise(vec2(around * 14.0, seed))), plainColor(0.3 + v * 0.6 * left, around));
    }
    if (elements.x > 0.5) {
        // A puff of flame that rises, burns out and leaves smoke
        vec2 up = p + vec2(0.0, 0.35 * age);
        float n = noise(up * 3.4 + vec2(seed, time * 3.0)) * 0.6 + noise(up * 7.0 + seed) * 0.4;
        float v = 1.0 - length(up) / (0.35 + 0.6 * grown) - n * (0.3 + age * 1.0);
        show(best, col, v, age > 0.6 && v < 0.22 ? vec3(0.2, 0.15, 0.17) : fireColor(0.25 + v * 1.7 - age * 0.35));
    }
    if (elements.y > 0.5) {
        // Shards fly apart
        float k = floor(around * 9.0);
        float r = hash(vec2(k, seed));
        float f = (fract(around * 9.0) - 0.5 + (r - 0.5) * 0.3) * d;
        float at = grown * (0.45 + r * 0.45);
        float v = 1.0 - abs(d - at) / (0.3 * left + 0.05) - abs(f) / (0.13 * left + 0.02);
        show(best, col, v, frostColor(f > 0.0 ? 0.45 : 0.85));
        float flash = 1.0 - (abs(p.x) + abs(p.y)) / (0.5 * (1.0 - age * 3.0));
        if (age < 0.3) show(best, col, flash, vec3(1.0));
    }
    if (elements.z > 0.5) {
        // A splat: uneven arms, then it runs down and thins out
        vec2 run = vec2(p.x, p.y - 0.22 * age * noise(vec2(p.x * 7.0, seed)));
        float a = atan(run.y, run.x);
        float arms = 0.3 + 0.32 * pow(0.5 + 0.5 * sin(a * 4.0 + seed), 2.0) + 0.16 * sin(a * 7.0 - seed * 2.0);
        float v = 1.0 - length(run) / max(0.05, arms * (0.4 + 0.9 * grown)) - age * age * 0.9;
        for (int k = 0; k < 4; k++) {
            float t = 6.28318 * hash(vec2(float(k), seed));
            float drop = 1.0 - length(p - vec2(cos(t), sin(t) + age * 0.35) * grown * 0.85) / (0.15 * left + 0.02);
            v = max(v, drop);
        }
        show(best, col, v, poisonColor(v < 0.2 ? 0.08 : 0.3 + v * 0.6));
    }
    if (elements.w > 0.5) {
        // Arcs crawl away from it
        float jump = floor(age * 5.0) * 3.7 + seed;
        float v = (vein(p * 3.0 + jump) - 0.84) * 6.0 * step(d, grown * 1.05) * (0.4 + left);
        v = max(v, 1.0 - d / (0.42 * left + 0.01));
        show(best, col, v > 0.08 ? v * step(d, 1.0) : 0.0, boltColor(0.4 + v * 0.7));
    }
    float body = step(0.001, best) * clamp(left * 3.0, 0.0, 1.0);
    float halo = floor(pow(clamp(1.0 - d, 0.0, 1.0), 1.5) * 6.0) / 6.0 * 0.5 * left;
    return vec4(col * body + mainColor() * halo * (1.0 - body), body) * color.a;
}
]]

local shaders = {}
local pixel = nil       -- A white pixel stretched over the box, so the shader gets 0 to 1 across it
local strip = nil       -- The beam's mesh, filled again for every beam


local uniforms = {}      -- By shader: which values it takes and the last one of each it was sent
local bodiesOf = setmetatable({}, {__mode = "k"})   -- By elements list: the elements number of the shaders
local NO_ELEMENTS = {0, 0, 0, 0}

local function send(shader, name, value)
    -- A shader drops the values it has no use for, and one it already has isnt sent again(hundreds of spells look alike)
    local known = uniforms[shader]
    if known[name] == nil then
        known[name] = {used = shader:hasUniform(name)}
    end
    local entry = known[name]
    if entry.used and entry.value ~= value then
        entry.value = value
        shader:send(name, value)
    end
end


local function sendList(shader, name, a, b, c, d)
    -- The same for a few numbers, without a new table for every spell
    local known = uniforms[shader]
    local list = known[name]
    if list == nil then
        list = {used = shader:hasUniform(name)}
        known[name] = list
    end
    if list.used and (list[1] ~= a or list[2] ~= b or list[3] ~= c or list[4] ~= d) then
        list[1], list[2], list[3], list[4] = a, b, c, d
        shader:send(name, list)
    end
end


local function elementsOf(elements)
    if elements == nil then
        return NO_ELEMENTS
    end
    local on = bodiesOf[elements]
    if on == nil then
        on = {0, 0, 0, 0}
        for i, name in ipairs(elements) do
            if BODIES[name] ~= nil then
                on[BODIES[name]] = 1
            end
        end
        bodiesOf[elements] = on
    end
    return on
end


local before = nil      -- The shader that was on, finish puts it back

local function begin(source, elements, look, tint, seed, prism)
    -- Switches to a shader with what every one of them needs. The blend is premultiplied: bodies cover what is behind
    -- them and halos add light to it, in one draw
    local shader = shaders[source]
    if shader == nil then
        shader = love.graphics.newShader((COMMON:gsub("ART_PIXEL", string.format("%.4f", TILE_SIZE / 32))) .. source)
        shaders[source] = shader
        uniforms[shader] = {}
        pixel = pixel or love.graphics.newImage(love.image.newImageData(1, 1, "rgba8", string.char(255, 255, 255, 255)))
    end
    look = look or NO_LOOK
    before = love.graphics.getShader()
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.setShader(shader)
    local on = elementsOf(elements)
    send(shader, "time", love.timer.getTime() % 500)
    send(shader, "seed", seed or 0)
    sendList(shader, "elements", on[1], on[2], on[3], on[4])
    sendList(shader, "shapeA", look[1] or 0, look[2] or 0, look[3] or 0, look[4] or 0)
    sendList(shader, "shapeB", look[5] or 0, look[6] or 0, look[7] or 0)
    sendList(shader, "tint", tint[1], tint[2], tint[3])
    send(shader, "prism", prism and 1 or 0)
    return shader
end


local function finish()
    love.graphics.setShader(before)
    love.graphics.setBlendMode("alpha")
    love.graphics.setColor(1, 1, 1, 1)
end


function SpellLook.add(total, look)
    -- Adds what a rune does to the shape to a list by TRAITS(plain numbers, so it goes over the network as it is)
    if look == nil then
        return total
    end
    total = total or {0, 0, 0, 0, 0, 0, 0}
    for i, trait in ipairs(SpellLook.TRAITS) do
        total[i] = total[i] + (look[trait] or 0)
    end
    return total
end


local function flying(source, form, x, y, dirX, dirY, radius, extent, alpha)
    -- A square of extent radii around something flying toward dirX, dirY
    local shader = begin(source, form.elements, form.look, form.color, form.lookSeed, form.prism)
    sendList(shader, "center", x, y)
    sendList(shader, "dir", dirX, dirY)
    send(shader, "unit", radius)
    send(shader, "extent", extent)
    love.graphics.setColor(1, 1, 1, alpha or 1)
    local half = extent * radius
    love.graphics.draw(pixel, x - half, y - half, 0, half * 2, half * 2)
    finish()
end


function SpellLook.orb(form, x, y, dirX, dirY, radius, alpha)
    -- A projectile of a form(its elements, look and color), flying toward dirX, dirY
    local look = form.look or NO_LOOK
    flying(ORB, form, x, y, dirX, dirY, radius, 3.7 * math.max(1, math.min(2.4, 1 + 0.35 * look[1])), alpha)
end


function SpellLook.wave(form, x, y, dirX, dirY, radius, alpha)
    -- One running along the floor
    flying(WAVE, form, x, y, dirX < 0 and -1 or 1, 0, radius, 3.6, alpha)
end


function SpellLook.rock(form, x, y, dirX, dirY, radius, alpha)
    flying(ROCK, form, x, y, dirX, dirY, radius, 3.6, alpha)
end


function SpellLook.crescent(form, x, y, dirX, dirY, radius, alpha)
    flying(CRESCENT, form, x, y, dirX, dirY, radius, 3.6, alpha)
end


-- A projectile whose spell has a lookKind(a boss's) is drawn as that
local KINDS = {wave = SpellLook.wave, rock = SpellLook.rock, crescent = SpellLook.crescent}

function SpellLook.projectile(form, x, y, dirX, dirY, radius)
    (KINDS[form.lookKind] or SpellLook.orb)(form, x, y, dirX, dirY, radius)
end


function SpellLook.slash(form, x, y, side, reach, from, to, age)
    -- What a blade swung around x, y leaves in the air, from and to in radians forward from straight up
    -- age is 0 while it swings and 1 when it is gone
    local shader = begin(SLASH, nil, nil, form.color, form.lookSeed)
    sendList(shader, "center", x, y)
    send(shader, "unit", reach)
    send(shader, "side", side)
    sendList(shader, "swing", from, to)
    send(shader, "age", age)
    love.graphics.setColor(1, 1, 1, 1)
    local half = reach * 1.1
    love.graphics.draw(pixel, x - half, y - half, 0, half * 2, half * 2)
    finish()
end


function SpellLook.column(form, x, y, width, height, power, alpha)
    -- Rises from x, y on the floor, power from 0 to 1 is how far it has come
    local shader = begin(COLUMN, form.elements, nil, form.color, (x * 0.13) % 50)
    sendList(shader, "center", x, y)
    sendList(shader, "box", width, height)
    send(shader, "power", power)
    love.graphics.setColor(1, 1, 1, alpha or 1)
    love.graphics.draw(pixel, x - width / 2, y - height, 0, width, height)
    finish()
end


-- Fire breathed out along the floor: narrow at the mouth, wider and more torn the further it is
local BREATH = [[
extern vec2 center;         // The mouth
extern vec2 box;            // Length and half the height at the far end, in pixels
extern number side;         // 1 to the right, -1 to the left
extern number drop;         // How much lower its far end is, in pixels
extern number power;        // 0 to 1, how far it has come

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = snap(center + vec2((uv.x - 0.5) * 2.0 * box.x, (uv.y - 0.5) * 2.0 * (1.3 * box.y + drop))) - center;
    float far = p.x * side;
    float along = far / box.x;
    float wide = BREATH_START + (1.0 - BREATH_START) * along;
    float s = (p.y - drop * along) / (box.y * wide);
    float n = noise(vec2(far / 15.0 - time * 11.0, p.y / 7.0 + seed)) * 0.6 + noise(vec2(far / 7.0 - time * 16.0, p.y / 4.0)) * 0.4;
    float best = 0.0;
    vec3 col = vec3(0.0);
    float inside = step(0.0, along) * step(along, 1.0);
    float v = (1.15 - s * s - n * (0.35 + 0.6 * along) - smoothstep(power - 0.2, power + 0.06, along) * 1.2) * inside;
    show(best, col, v, elementColor(0.15 + v * 1.1, along * 0.8));
    float body = step(0.001, best);
    float light = max(0.0, 1.0 - s * s) * inside * (1.0 - smoothstep(power - 0.45, power, along)) * 0.32;
    light = floor(light * 9.0 + 0.5) / 9.0;
    return vec4(col * body + mainColor() * light * (1.0 - body), body) * color.a;
}
]]
local BREATH_START = 0.2        -- How wide it is at the mouth, of its width at the end
BREATH = BREATH:gsub("BREATH_START", string.format("%.2f", BREATH_START))


function SpellLook.breathWidth(along)
    -- Part of its full width at a part of its length, for what it hits
    return BREATH_START + (1 - BREATH_START) * along
end


function SpellLook.breath(form, x, y, side, length, half, drop, power, alpha)
    -- From a mouth at x, y to a side, half is half its height at the end and drop how much lower that is, power from 0 to 1 is how far it has come
    local shader = begin(BREATH, form.elements, nil, form.color, form.lookSeed)
    sendList(shader, "center", x, y)
    sendList(shader, "box", length, half)
    send(shader, "side", side)
    send(shader, "drop", drop)
    send(shader, "power", power)
    love.graphics.setColor(1, 1, 1, alpha or 1)
    love.graphics.draw(pixel, x - length, y - half * 1.3 - drop, 0, length * 2, (half * 1.3 + drop) * 2)
    finish()
end


local MOST_POINTS = 1700        -- Vertices in the strip, two a side: a beam has about 400 points, corners take twice

local function beamStrip(points, half)
    -- Vertices of a strip along the points, half pixels to each side. Straight stretches become one piece
    -- Returns the vertices and how long the beam is
    local vertices = {}
    local along = 0
    local x, y = points[1], points[2]
    local dx, dy = nil, nil     -- The way the piece before went

    local function pair(px, py, nx, ny)
        if #vertices < MOST_POINTS - 1 then
            table.insert(vertices, {px + nx * half, py + ny * half, along, half})
            table.insert(vertices, {px - nx * half, py - ny * half, along, -half})
        end
    end

    for i = 3, #points - 1, 2 do
        local ex, ey = points[i] - x, points[i + 1] - y
        local length = math.sqrt(ex * ex + ey * ey)
        if length > 0.01 then
            ex, ey = ex / length, ey / length
            if dx == nil then
                pair(x, y, -ey, ex)
            else
                local straight = dx * ex + dy * ey
                if straight < 0.8 then
                    pair(x, y, -dy, dx)     -- A bounce: this piece ends and the next one starts
                    pair(x, y, -ey, ex)
                elseif straight < 0.99999 then
                    local mx, my = dx + ex, dy + ey
                    local size = math.sqrt(mx * mx + my * my)
                    pair(x, y, -my / size, mx / size)
                end
            end
            along = along + length
            dx, dy = ex, ey
            x, y = points[i], points[i + 1]
        end
    end
    if dx ~= nil then
        pair(x, y, -dy, dx)
    end
    return vertices, along
end
SpellLook.beamStrip = beamStrip


function SpellLook.beam(form, points, width, alpha)
    -- A laser of a form along its points
    local halfWidth = math.max(1.6, width / 2)
    local vertices, total = beamStrip(points, halfWidth * 4.8)
    if #vertices < 4 then
        return
    end
    strip = strip or love.graphics.newMesh(MOST_POINTS, "strip", "stream")
    strip:setVertices(vertices)
    strip:setDrawRange(1, #vertices)
    local shader = begin(BEAM, form.elements, form.look, form.color, form.lookSeed or 0, form.prism)
    send(shader, "halfWidth", halfWidth)
    send(shader, "total", total)
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(strip)
    finish()
end


function SpellLook.burst(form, x, y, radius, fade, pull)
    -- An area of a form, radius is how far it has grown
    local size = radius * 2.3 + 16
    local shader = begin(BURST, form.elements, form.look, form.color, form.lookSeed)
    sendList(shader, "center", x, y)
    send(shader, "radius", radius)
    send(shader, "fade", fade)
    send(shader, "pull", pull and 1 or 0)
    send(shader, "size", size)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(pixel, x - size / 2, y - size / 2, 0, size, size)
    finish()
end


-- Impacts: short, drawn where a spell hit something
local impacts = {}


function SpellLook.impact(elements, color, x, y, size)
    -- size is half the box it fills, in pixels
    if SpellLook.onImpact ~= nil then
        SpellLook.onImpact(elements, color, x, y, size)
    end
    Sound.near("hit" .. (elements and elements[1] or ""), x, y)
    if size >= SLAM_SOUND_SIZE then
        Sound.near("slam", x, y)
    end
    if #impacts >= MAX_IMPACTS then
        table.remove(impacts, 1)
    end
    local life = PLAIN_IMPACT_TIME
    for i, name in ipairs(elements or {}) do
        life = math.max(life, IMPACT_TIME[BODIES[name]] or 0)
        ElementFx.emit(name, x, y, 6, 10)
    end
    table.insert(impacts, {elements = elements, color = color, x = x, y = y, size = size, time = 0, life = life,
        seed = love.math.random() * 100})
end


function SpellLook.update(dt)
    for i = #impacts, 1, -1 do
        impacts[i].time = impacts[i].time + dt
        if impacts[i].time >= impacts[i].life then
            table.remove(impacts, i)
        end
    end
end


function SpellLook.drawImpacts()
    for i, impact in ipairs(impacts) do
        local shader = begin(IMPACT, impact.elements, nil, impact.color, impact.seed)
        sendList(shader, "center", impact.x, impact.y)
        send(shader, "unit", impact.size)
        send(shader, "age", impact.time / impact.life)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(pixel, impact.x - impact.size, impact.y - impact.size, 0, impact.size * 2, impact.size * 2)
        finish()
    end
end


function SpellLook.impactCount()
    return #impacts
end


function SpellLook.clear()
    -- Loading a world starts without old ones
    impacts = {}
end

return SpellLook
