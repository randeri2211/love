-- The arcanite effect: veins of light drifting through a stone, drawn by a shader over the block's own tile
-- The noise runs over world coordinates, so the veins carry on from one stone into the next. It moves in steps of an art
-- pixel(unlike mana, see world_utils/manaShader), it is part of the stone and not a liquid
-- Drawn after the world light(see Map:drawGlow), it glows at night
local ArcaniteGlow = {}

local SOURCE = [[
extern number time;
extern vec2 origin;     // The box's top left in tiles
extern vec2 size;       // The box in tiles
extern vec3 deep;
extern vec3 bright;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec2 p = floor((origin + uv * size) * 32.0 + 0.01) / 32.0;
    // Veins: where two bent layers of noise cross their middle
    vec2 bend = vec2(noise(p * 1.7 + time * 0.10), noise(p * 1.7 + vec2(19.0, 7.0) - time * 0.08));
    float n = noise(p * 2.6 + bend * 2.2);
    float vein = 1.0 - abs(n * 2.0 - 1.0);
    // Slow patches swell and fade, so it breathes instead of blinking
    float patch_ = noise(p * 0.9 + vec2(time * 0.17, -time * 0.12));
    float v = pow(vein, 9.0) * (0.35 + patch_ * 0.9);
    float haze = pow(vein, 3.0) * patch_ * 0.28;
    vec3 c = mix(deep, bright, clamp(v * 1.2, 0.0, 1.0));
    return vec4(c, clamp(v + haze, 0.0, 1.0)) * color;
}
]]

local shader, pixel = nil, nil


function ArcaniteGlow.draw(x, y, w, h, tileX, tileY)
    -- Over a box. tileX, tileY is where in the noise it is, its own place in the world when left out(an icon gives one)
    if shader == nil then
        shader = love.graphics.newShader(SOURCE)
        pixel = love.graphics.newImage(love.image.newImageData(1, 1, "rgba8", string.char(255, 255, 255, 255)))
        shader:send("deep", ARCANITE_DEEP_COLOR)
        shader:send("bright", ARCANITE_BRIGHT_COLOR)
    end
    love.graphics.push("all")
    love.graphics.setBlendMode("add")
    shader:send("time", love.timer.getTime() % 1000)
    shader:send("origin", {tileX or x / TILE_SIZE, tileY or y / TILE_SIZE})
    shader:send("size", tileX and {1, 1} or {w / TILE_SIZE, h / TILE_SIZE})
    love.graphics.setShader(shader)
    love.graphics.draw(pixel, x, y, 0, w, h)
    love.graphics.pop()
end

return ArcaniteGlow
