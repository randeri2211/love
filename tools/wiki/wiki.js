// The wiki: every page is built from data.js(made by the game, see dump.lua) and text.js(written by hand)
// Pages are the part of the address after #, like #/item/CopperBar, so it works from a folder without a server
const D = window.WIKI_DATA, T = window.WIKI_TEXT;
const page = document.getElementById("page");
if (!D) {
    page.innerHTML = "<h1>No data yet</h1><p>Run the game with --wiki to make data.js, then reload.</p>";
    throw new Error("no data");
}

const esc = s => String(s).replace(/[&<>"]/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"}[c]));
const num = (v, digits = 2) => String(+(+v).toFixed(digits));
const pct = v => v >= 1 ? "Always" : num(v * 100, v < 0.1 ? 1 : 0) + "%";
const range = (a, b) => a === b ? String(a) : a + " to " + b;
const list = v => Array.isArray(v) ? v : Object.values(v || {});       // An empty lua table is always []
const byTitle = (a, b) => a.title.localeCompare(b.title);

// ---------------------------------------------------------------------------------------------------------------
// Everything with a page
// ---------------------------------------------------------------------------------------------------------------
const KINDS = {
    item: {many: "Items", all: D.items}, creature: {many: "Creatures", all: D.creatures}, rune: {many: "Runes", all: D.runes},
    place: {many: "Places", all: D.places}, biome: {many: "Biomes", all: D.biomes},
};
for (const [name, item] of Object.entries(D.items)) item.title = item.display;
for (const [name, biome] of Object.entries(D.biomes)) biome.title = name;
const blocks = Object.fromEntries(D.blocks.map(b => [b.name, b]));

const TEST_ITEMS = ["Block2", "Interactive"];      // For testing, nothing in a world gives them
for (const name of TEST_ITEMS) delete D.items[name];

// Where every item comes from and what it is for
const sources = {}, uses = {};
const add = (table, item, entry) => (table[item] = table[item] || []).push(entry);
const inputItems = input => input.item ? [input.item] : list(D.groups[input.group]);
const stations = new Set();
for (const r of D.recipes) {
    add(sources, r.output, {type: "recipe", recipe: r});
    for (const input of list(r.inputs)) for (const item of inputItems(input)) add(uses, item, {output: r.output, count: input.count, station: r.station});
    if (r.station) stations.add(r.station);
    if (r.category === "Stations") stations.add(r.output);      // Ones that work without recipes too, like the Arcane Table
}
for (const p of D.processes) {
    add(sources, p.output, {type: "process", process: p});
    add(uses, p.input, {output: p.output, count: p.inputCount, station: p.station});
    stations.add(p.station);
}
for (const e of D.enemies) {
    if (!D.creatures[e.name]) continue;
    for (const loot of list(e.loot)) add(sources, loot.item, {type: "drop", creature: e.name, ...loot});
    for (const loot of list(e.choice)) add(sources, loot.item, {type: "drop", creature: e.name, min: 1, max: 1, ...loot});
}
for (const s of D.structures) for (const loot of list(s.loot)) add(sources, loot.item, {type: "chest", place: s.name, ...loot});
const made = new Set([...D.recipes, ...D.processes].map(r => r.output));
for (const b of D.blocks) {
    // A block that is crafted and drops itself is one the player placed, not a source(like tools/lootGraph)
    // Plants have no hardness: they drop something else, or grow by themselves in a biome like the cactus
    const grows = Object.values(D.biomes).some(m => m.flora && Object.values(m.flora).includes(b.name));
    const plant = b.hardness == null && (b.drop !== b.name || grows);
    if (b.drop && D.items[b.drop] && (plant || (b.hardness != null && !made.has(b.drop)))) add(sources, b.drop, {type: "dig", block: b.name});
    if (b.gives) add(sources, b.gives, {type: "take", block: b.name});
}
for (const g of list(D.grown)) {
    add(sources, g.item, {type: "grown", grown: g});
    if (g.from) add(uses, g.from, {output: g.item, count: 1, field: true});
}
for (const item of Object.keys(T.made)) add(sources, item, {type: "made"});     // Put together from parts, text.js says how
const drops = Object.fromEntries(D.enemies.map(e => [e.name, e]));
const chests = Object.fromEntries(D.structures.map(s => [s.name, list(s.loot)]));

// Items a player can have before any boss: grows from what bare hands, monsters and open chests give, until nothing new
// comes of it. Whatever is left needs a boss, so it is a spoiler. New items land on the right side by themselves
const early = new Set();
for (let grew = true; grew;) {
    grew = false;
    const cap = Math.max(D.bareHandsDigCap, ...[...early].map(n => D.items[n].digCap || 0));
    for (const item of Object.keys(sources)) {
        if (early.has(item) || !D.items[item]) continue;
        const ok = sources[item].some(s =>
            s.type === "recipe" ? (!s.recipe.station || early.has(s.recipe.station)) && list(s.recipe.inputs).every(i => inputItems(i).some(n => early.has(n)))
            : s.type === "process" ? early.has(s.process.station) && early.has(s.process.input)
            : s.type === "drop" ? !D.creatures[s.creature].boss
            : s.type === "chest" ? !D.places[s.place].boss
            : s.type === "grown" ? !s.grown.from || (early.has(s.grown.from) && (!s.grown.element || !D.runes[s.grown.element].boss))
            : s.type === "dig" ? (blocks[s.block].hardness ?? 0) < cap
            : true);
        if (ok) { early.add(item); grew = true; }
    }
}
const summons = new Set([...Object.values(D.places), ...Object.values(D.creatures)].map(x => x.summon).filter(Boolean));

// Items nothing gives(tests, building pieces) have no page
for (const name of Object.keys(D.items)) if (!sources[name]) delete D.items[name];

const isSpoiler = (kind, name) =>
    kind === "item" ? !early.has(name) || summons.has(name) : kind === "creature" ? !!D.creatures[name].boss
    : kind === "place" ? !!D.places[name].boss : kind === "rune" ? !!D.runes[name].boss : false;

const opened = new Set();       // Spoiler pages opened one by one
let showAll = false;
try { showAll = localStorage.getItem("wikiSpoilers") === "yes"; } catch (e) {}
const hides = (kind, name) => !showAll && isSpoiler(kind, name) && !opened.has(kind + "/" + name);

// ---------------------------------------------------------------------------------------------------------------
// Pieces of a page
// ---------------------------------------------------------------------------------------------------------------
const pictureOf = (kind, thing) => kind === "item" ? thing.icon : thing.picture && thing.picture.file;

function link(kind, name, label) {
    const thing = KINDS[kind].all[name];
    if (!thing) return esc(label || name);
    if (hides(kind, name)) return `<a class="hidden" href="#/${kind}/${name}">hidden</a>`;
    const picture = kind === "biome" ? null : pictureOf(kind, thing);
    return `<a class="link" href="#/${kind}/${name}">${picture ? `<img src="${picture}" alt="">` : ""}${esc(label || thing.title)}</a>`;
}

function table(heads, rows) {
    // A head starting with # is a column of numbers
    if (!rows.length) return "";
    const cls = heads.map(h => h[0] === "#" ? ' class="n"' : "");
    return `<div class="scroll"><table><tr>${heads.map((h, i) => `<th${cls[i]}>${h.replace("#", "")}</th>`).join("")}</tr>` +
        rows.map(r => `<tr>${r.map((c, i) => `<td${cls[i]}>${c}</td>`).join("")}</tr>`).join("") + "</table></div>";
}

const section = (title, html) => html ? `<h2>${title}</h2>${html}` : "";
const input = i => i.count + " " + (i.item ? link("item", i.item) : `any ${esc(i.group.toLowerCase())} (${inputItems(i).map(n => link("item", n)).join(", ")})`);
const time = t => t === "day" ? "By day" : t === "night" ? "At night" : "Any time";
const levels = l => !l ? "" : l[1] == null ? (l[0] > 1 ? "Level " + l[0] + " and up" : "Any level") : `Level ${l[0]} to ${l[1]}`;
const digWith = hardness => {
    // The weakest thing that digs it: a cap has to be above the hardness
    if (hardness < D.bareHandsDigCap) return "Bare hands";
    const cores = Object.values(D.items).filter(i => i.digCap > hardness).sort((a, b) => a.digCap - b.digCap);
    return cores.length ? link("item", cores[0].name) + " or better" : "Nothing yet";
};

function text(source) {
    // The little markup of text.js: ## titles, - and 1. lists, **bold**, `key`, [[Name]] links and {{numbers}}
    const inline = s => esc(s)
        .replace(/\*\*(.+?)\*\*/g, "<b>$1</b>").replace(/`(.+?)`/g, "<kbd>$1</kbd>")
        .replace(/\{\{(?:(tiles|percent) )?([\w.]+)\}\}/g, (_, unit, n) => {
            const v = D.numbers[n];
            if (v == null) { console.warn("text.js: no number " + n + ", run --wiki"); return "?"; }
            return unit === "tiles" ? num(v / D.numbers.TILE_SIZE, 1) : unit === "percent" ? num(v * 100, 0) + "%" : num(v);
        })
        .replace(/\[\[(?:(\w+):)?(\w+)(?:\|(.+?))?\]\]/g, (_, kind, name, label) => {
            kind = kind || Object.keys(KINDS).find(k => KINDS[k].all[name]);
            if (!kind || !KINDS[kind].all[name]) { console.warn("text.js: no page for " + name); return label || name; }
            return link(kind, name, label);
        });
    let html = "", open = "";
    const close = () => { if (open) html += `</${open}>`; open = ""; };
    for (const block of source.trim().split(/\n/)) {
        const line = block.trim(), item = line.match(/^(-|\d+\.) (.*)/);
        if (!line) continue;        // An empty line inside a list keeps its numbers going
        if (item) {
            const tag = item[1] === "-" ? "ul" : "ol";
            if (open !== tag) { close(); html += `<${tag}>`; open = tag; }
            html += `<li>${inline(item[2])}</li>`;
        } else {
            close();
            html += line.startsWith("## ") ? `<h2>${inline(line.slice(3))}</h2>` : `<p>${inline(line)}</p>`;
        }
    }
    close();
    return html;
}
const note = (kind, name) => T.notes[kind + ":" + name] ? text(T.notes[kind + ":" + name]) : "";

function head(thing, picture, kindText, extra) {
    const big = picture && picture.file ? `<img src="${picture.file}" style="width:${Math.min(260, picture.w * (picture.w < 110 ? 2 : 1))}px" alt="">`
        : picture ? `<img src="${picture}" width="96" height="96" alt="">` : "";
    return `<div class="top">${big ? `<div class="face">${big}</div>` : ""}<div class="words"><h1>${esc(thing.title)}</h1><div class="dim">${kindText}</div>${extra || ""}</div></div>`;
}

// ---------------------------------------------------------------------------------------------------------------
// Pages
// ---------------------------------------------------------------------------------------------------------------
const ITEM_KINDS = {block: "Block", item: "Material", part: "Wand part", armor: "Armor", trinket: "Trinket", focus: "Focus", tome: "Tome", shield: "Shield", ink: "Ink", meal: "Meal", potion: "Potion", seeds: "Seeds"};
const PART_KINDS = {rod: "Rod", largeRod: "Large rod", core: "Core", mote: "Mote"};
const itemKind = i => stations.has(i.name) ? "Station" : PART_KINDS[i.part] || ITEM_KINDS[i.kind] || i.kind;
// Kinds that share one category of the items page, each under its own title there
const CATEGORIES = {
    "Off hand": {Tome: "Tomes", Shield: "Shields", Focus: "Focuses"},
    "Wand part": {Rod: "Rods", "Large rod": "Large rods", Core: "Cores", Mote: "Motes", "Wand part": "Other"},   // Other: a kind only a mod has
};
const categoryOf = kind => Object.keys(CATEGORIES).find(c => CATEGORIES[c][kind]) || kind;

// Creatures by how they treat the player, in the order of their page(passive = true on a creature's class, see entities/enemy)
const MOODS = {passive: {one: "Passive", many: "Passive"}, aggressive: {one: "Aggressive", many: "Aggressive"}, boss: {one: "Boss", many: "Bosses"}};
const mood = c => c.boss ? "boss" : c.passive ? "passive" : "aggressive";

const pages = {
    item(name, item) {
        const from = sources[name] || [], of = type => from.filter(s => s.type === type);
        const tip = list(item.tooltip).map(l => `<li class="${l.good === true ? "good" : l.good === false ? "bad" : ""}">${esc(l.text)}</li>`).join("");
        const b = blocks[item.places];
        const kind = itemKind(item), category = categoryOf(kind);
        let html = head(item, item.icon, (category === kind ? kind : category + ", " + kind.toLowerCase()) + (item.stack > 1 ? ", stacks to " + item.stack : ""),
            (tip ? `<ul class="tip">${tip}</ul>` : "") + (item.lore ? `<p class="lore">${esc(item.lore)}</p>` : "") + note("item", name));
        if (T.made[name]) html += section("How to make it", text(T.made[name]));
        html += section("Crafting", table(["Makes", "From", "At", "Tier"], of("recipe").map(({recipe: r}) =>
            [r.count, list(r.inputs).map(input).join("<br>"), r.station ? link("item", r.station) : "By hand", D.tiers[r.tier - 1] || ""])));
        html += section("Made over time", table(["Makes", "From", "In", "Takes"], of("process").map(({process: p}) =>
            [p.outputCount, p.inputCount + " " + link("item", p.input), link("item", p.station) + (p.needsMana ? " on a mana network" : ""), num(p.time) + " s"])));
        html += section("Grown", table(["From", "Takes", "#Gives"], of("grown").filter(s => s.grown.from).map(({grown: g}) =>
            [link("item", g.from) + (g.element ? ", touched by " + link("rune", g.element) + " while it grows" : ""), num(g.minutes) + " min", range(g.min, g.max)])));
        html += section("Found in wild plants", table(["Plant", "#Chance"], of("grown").filter(s => s.grown.plant).map(({grown: g}) =>
            [esc(g.plant.replace(/([a-z])([A-Z])/g, "$1 $2")), pct(g.chance)])));
        const digs = of("dig").concat(of("take"));
        html += section("In the world", table(["From", "Found in", "Needs"], digs.map(s => {
            const where = Object.values(D.biomes).filter(m => list(m.ores).some(o => o.block === s.block)
                || Object.values(m.blocks || {}).includes(s.block) || (m.flora && Object.values(m.flora).some(f => s.block.startsWith(f))));
            const hard = blocks[s.block].hardness;
            return [esc(D.items[s.block] ? D.items[s.block].title : s.block.replace(/([a-z])([A-Z])/g, "$1 $2")), where.map(m => link("biome", m.title)).join(", ") || "-",
                s.type === "take" ? "Taken by hand" : hard == null ? "Bare hands" : digWith(hard)];
        })));
        html += section("Dropped by", table(["Creature", "#Amount", "#Chance"], of("drop").map(s => [link("creature", s.creature), range(s.min, s.max), pct(s.chance)])));
        html += section("In chests", table(["Place", "Chest level", "Only in", "#Amount", "#Chance"], of("chest").map(s =>
            [link("place", s.place), levels(s.levels), list(s.biomes).map(m => link("biome", m)).join(", ") || "Anywhere", range(s.min, s.max), pct(s.chance)])));
        html += section("Used for", table(["Makes", "#Takes", "At"], (uses[name] || []).map(u => [link("item", u.output), u.count, u.field ? "In a field" : u.station ? link("item", u.station) : "By hand"])));
        if (stations.has(name)) {
            const here = [...new Set([...D.recipes, ...D.processes].filter(r => r.station === name).map(r => r.output))].sort();
            if (here.length) html += section("Made here", `<div class="grid">${here.map(n => card("item", n)).join("")}</div>`);
        }
        if (b && b.hardness != null) html += section("As a block", table(["Hardness", "Health", "Dug with"], [[b.hardness, b.hp == null ? "-" : num(b.hp), digWith(b.hardness)]]));
        return html;
    },

    creature(name, c) {
        const loot = drops[name] || {}, lair = Object.values(D.places).find(p => p.boss === name), summon = c.summon || (lair && lair.summon);
        const resist = Object.entries(c.resistances || {}).map(([e, v]) => `<li class="${v > 0 ? "good" : "bad"}">${v > 0 ? "Resists" : "Weak to"} ${e} (${v > 0 ? "+" : ""}${v})</li>`).join("");
        let html = head(c, c.picture, MOODS[mood(c)].one, note("creature", name) + (resist ? `<ul class="tip">${resist}</ul>` : ""));
        html += section("Behavior", T.behavior[name] ? text(T.behavior[name]) + `<p class="dim">See also <a href="#/guide/creatures">how creatures behave</a>.</p>` : "");
        html += section("Strength", table(["Level", "#Health", "#Touch damage", "#Experience"], list(c.levels).map(l =>
            [c.boss ? "Always" : l.level, num(l.hp, 0), num(l.touch, 0), num((c.xp || 0) * l.level, 0)])));
        html += section("Where it lives", table(["Biome", "Where", "When", "In groups of"], list(c.spawns).map(s =>
            [link("biome", s.biome), s.where === "cave" ? "Caves" : "Surface", time(s.time), range(...list(s.group))])));
        const guards = Object.values(D.places).filter(p => list(p.guards).some(g => list(g.list).some(e => e.enemy === name)) || list(p.named).some(e => e.enemy === name));
        if (guards.length) html += section("Guards", `<p>${guards.map(p => link("place", p.name)).join(", ")}</p>`);
        if (c.boss) {
            html += section("How to find it", `<p>${lair ? "It waits in the " + link("place", lair.name) + ". " : ""}${summon ? "Call it with " + link("item", summon) + "." : ""}</p>`);
            const rune = c.teaches || (lair && lair.glyph);
            html += section("Magic it gives", `<p>${rune ? "Beating it teaches " + link("rune", rune) + ". " : ""}Tracing guides: ${list(c.guides).map(g => link("rune", g)).join(", ")}.</p>`);
        }
        html += section("Drops", table(["Item", "#Amount", "#Chance"], [...list(loot.loot).map(l => [link("item", l.item), range(l.min, l.max), pct(l.chance)]),
            ...list(loot.choice).map(l => [link("item", l.item), 1, pct(l.chance)])]));
        if (list(loot.choice).length) html += '<p class="dim">One of these for every win, never two.</p>';
        return html;
    },

    rune(name, r) {
        const KIND = {form: "Form, the shape of a spell", modifier: "Modifier, changes a spell", trigger: "Trigger, casts another spell"};
        const lair = Object.values(D.places).find(p => p.glyph === name), teacher = Object.values(D.creatures).find(c => c.teaches === name);
        const learn = r.start ? "You know it from the start." : lair ? `On the glyph wall of the ${link("place", lair.name)}, once ${link("creature", lair.boss)} is beaten.`
            : teacher ? `Everyone who hurt ${link("creature", teacher.name)} learns it when it is beaten.`
            : `On the glyph wall of a ${link("place", "MageTower")}${r.towerLevel > 1 ? " of level " + r.towerLevel + " or more" : ""}.`;
        let html = head(r, r.picture, `${KIND[r.kind]}. ${num(r.mana)} mana, ${r.complexity} complexity`,
            (r.lore ? `<p class="lore">${esc(r.lore)}</p>` : "") + note("rune", name));
        html += section("How to learn it", `<p>${learn}</p>` + (r.start ? "" : `<p>${r.guide ? "Its tracing guide comes from " +
            Object.values(D.creatures).filter(c => list(c.guides).includes(name)).map(c => link("creature", c.name)).join(" or ") + ". Until then you draw it from memory." : "You draw it from memory."}</p>`));
        if (r.kind === "form") html += section("On its own", table(["Value", "#Amount"], baseStats(r)));
        // Forms that change the same way share a line
        const lines = new Map();
        for (const e of list(r.effects)) {
            const change = list(e.changes).map(describe).filter(Boolean).join("<br>") || "Changes how it behaves";
            lines.set(change, [...(lines.get(change) || []), e.form]);
        }
        html += section("What one of it does", table(["On", "Change"], [...lines].map(([change, forms]) => [forms.map(f => link("rune", f)).join(", "), change])));
        if (r.affects) html += `<p>${esc(r.affects)}.</p>`;
        html += section("Marks", list(r.marks).length ? table(["Draw around it", "What it does"], list(r.marks).map(m => [m.shape ? `<b>${esc(m.shape)}</b>` : "", esc(m.text)])) : "");
        if (r.element) html += section("Reactions", reactionTable(D.reactions.filter(x => list(x.elements).includes(name))));
        return html;
    },

    place(name, p) {
        const near = [];
        if (p.away) near.push(`At least ${p.away} tiles from where you start.`);
        if (p.depth) near.push(`${p.depth[0]} to ${p.depth[1]} tiles underground.`);
        if (p.minLevel) near.push(`Its guards are never under level ${p.minLevel}.`);
        let html = head(p, null, p.where === "cave" ? "Underground" : "On the surface", note("place", name) + (near.length ? `<p>${near.join(" ")}</p>` : ""));
        html += `<div class="pictures">${list(p.pictures).map(x => `<img src="${x.file}" width="${x.w}" height="${x.h}" loading="lazy" alt="${esc(p.title)}">`).join("")}</div>`;
        if (p.boss) html += section("Boss", `<p>${link("creature", p.boss)}${p.summon ? ", called with " + link("item", p.summon) + " at the altar" : ""}. The glyph wall teaches ${link("rune", p.glyph)} once it is beaten.</p>`);
        const guards = [...list(p.named).map(g => [g.count + " " + link("creature", g.enemy), "Anywhere"]),
            ...list(p.guards).map(g => [`${p.guardCount} ${list(g.list).length > 1 ? "of " : ""}${list(g.list).map(e => link("creature", e.enemy)).join(", ")}`, g.biome ? link("biome", g.biome) : list(p.guards).length > 1 ? "Elsewhere" : "Anywhere"])];
        html += section("Guards", p.guardCount || list(p.named).length ? table(["Who", "In"], guards) : "");
        html += section("Chests", table(["Item", "Chest level", "Only in", "#Amount", "#Chance"], (chests[name] || []).map(l =>
            [link("item", l.item), levels(l.levels), list(l.biomes).map(m => link("biome", m)).join(", ") || "Anywhere", range(l.min, l.max), pct(l.chance)])));
        return html;
    },

    biome(name, b) {
        let html = head(b, null, b.kind === "surface" ? "Surface" : `Underground, from ${num(b.fromDepth)} tiles down`, note("biome", name));
        if (b.picture) html += `<div class="pictures"><img src="${b.picture.file}" width="${b.picture.w}" height="${b.picture.h}" alt="${esc(name)}"></div>`;
        html += section("Ores", table(["Ore", "From", "Dug with"], list(b.ores).map(o => [link("item", o.block), o.minDepth ? o.minDepth + " tiles down" : "Everywhere in it", digWith(blocks[o.block].hardness)])));
        html += section("Creatures", table(["Creature", "Where", "When", "In groups of"], list(b.spawns).sort((x, y) => y.weight - x.weight).map(s =>
            [link("creature", s.enemy), s.where === "cave" ? "Caves" : "Surface", time(s.time), range(...list(s.group))])));
        const ground = [...new Set(Object.values(b.blocks || {}).filter(n => D.items[n]))];
        html += section("Ground", ground.length ? `<p>${ground.map(n => link("item", n)).join(", ")}</p>` : "");
        return html;
    },
};

// What a rune changes, in words. Distances are in tiles, the game keeps them in pixels
const TILES = new Set(["areaRadius", "triggerRadius", "reach", "chainRange", "radius", "width", "speed", "throwSpeed"]);
const WORDS = {areaRadius: "radius", triggerRadius: "trigger radius", radius: "size", manaScale: "mana cost", manaCost: "mana cost", complexityScale: "complexity",
    cooldownScale: "cooldown", terrainDamage: "damage to blocks", lifetime: "duration", blockHP: "block health", glow: "light", lightness: "gravity on you",
    gravityScale: "gravity", count: "projectiles", repeats: "casts", burnDps: "fire damage a second", burnTime: "seconds of burning", frostSlow: "slow", frostTime: "seconds of frost",
    frostShatter: "more damage on frosted", poisonDps: "poison damage a second", poisonTime: "seconds of poison", poisonMax: "most poison stacks",
    chainDamage: "of the damage jumps on", chainRange: "tiles of jump", chainTargets: "jumps", throwSpeed: "throw speed", armTime: "seconds to arm", expandTime: "seconds to grow"};
const PERCENT = new Set(["frostSlow", "frostShatter", "chainDamage"]);
const word = p => WORDS[p] || p.replace(/([A-Z])/g, " $1").toLowerCase();
const value = (p, v) => PERCENT.has(p) ? num(v * 100, 0) + "%" : num(TILES.has(p) ? v / D.numbers.TILE_SIZE : v);

function describe({param, from, to}) {
    if (!from) return `+${value(param, to)} ${word(param)}`;
    if (param === "count" || param === "repeats") return `+${num(to - from)} ${word(param)}`;
    return `x${num(to / from)} ${word(param)}`;
}

function baseStats(r) {
    const rows = [["Damage", "damage"], ["Duration", "lifetime"], ...list(r.stats).map(s => [s.label, s.param])], seen = new Set();
    return rows.filter(([, p]) => r.params[p] && !seen.has(p) && seen.add(p)).map(([label, p]) =>
        [label, value(p, r.params[p]) + (p === "speed" || p === "throwSpeed" ? " tiles a second" : TILES.has(p) ? " tiles" : p === "lifetime" || p.endsWith("Time") ? " s" : "")]);
}

const reactionTable = rs => table(["Reaction", "Elements", "What happens"], rs.map(r => [`<b style="color:rgb(${list(r.color).map(c => c * 255).join()})">${esc(r.name)}</b>`,
    list(r.elements).map(e => link("rune", e)).join(" + "), esc(r.text)]));

// ---------------------------------------------------------------------------------------------------------------
// Lists, the front page and guides
// ---------------------------------------------------------------------------------------------------------------
function card(kind, name, small) {
    if (hides(kind, name)) return `<a class="card" href="#/${kind}/${name}"><span class="dim">Hidden<small>Spoiler</small></span></a>`;
    const thing = KINDS[kind].all[name];
    return `<a class="card" href="#/${kind}/${name}"><img src="${pictureOf(kind, thing)}" alt="" loading="lazy"><span>${esc(thing.title)}${small ? `<small>${small}</small>` : ""}</span></a>`;
}

function shot(kind, name, small) {
    if (hides(kind, name)) return `<a class="shot" href="#/${kind}/${name}"><div class="view fit"></div><b class="dim">Hidden</b><small>Spoiler</small></a>`;
    const thing = KINDS[kind].all[name], picture = thing.picture || list(thing.pictures)[0];
    return `<a class="shot" href="#/${kind}/${name}"><div class="view${kind === "creature" ? " fit" : ""}" style="background-image:url(${picture ? picture.file : ""})"></div><b>${esc(thing.title)}</b>${small ? `<small>${small}</small>` : ""}</a>`;
}

// Hidden ones go last, in the open their place in the alphabet would give them away
const sorted = kind => Object.entries(KINDS[kind].all).sort((a, b) => hides(kind, a[0]) - hides(kind, b[0]) || byTitle(a[1], b[1]));
let itemFilter = "All";

const lists = {
    item() {
        const kinds = ["All", ...new Set(Object.values(D.items).map(i => categoryOf(itemKind(i))))].sort((a, b) => (b === "All") - (a === "All") || a.localeCompare(b));
        const cards = fits => {
            const items = sorted("item").filter(([, i]) => fits(itemKind(i)));
            return items.length ? `<div class="grid">${items.map(([n, i]) => card("item", n, itemKind(i))).join("")}</div>` : "";
        };
        const parts = CATEGORIES[itemFilter];
        return `<div class="filters">${kinds.map(k => `<button data-filter="${k}" class="${k === itemFilter ? "on" : ""}">${k}</button>`).join("")}</div>` +
            (parts ? Object.entries(parts).map(([kind, many]) => section(many, cards(k => k === kind))).join("") : cards(k => itemFilter === "All" || k === itemFilter));
    },
    // A group nothing is in yet is left out
    creature: () => Object.entries(MOODS).map(([m, {many}]) => {
        const group = sorted("creature").filter(([, c]) => mood(c) === m);
        return section(many, group.length ? `<div class="grid wide">${group.map(([n]) => shot("creature", n)).join("")}</div>` : "");
    }).join(""),
    rune: () => ["form", "modifier", "trigger"].map(k => section({form: "Forms", modifier: "Modifiers", trigger: "Triggers"}[k],
        `<div class="grid">${sorted("rune").filter(([, r]) => r.kind === k).map(([n, r]) => card("rune", n, num(r.mana) + " mana")).join("")}</div>`)).join(""),
    place: () => `<div class="grid wide">${sorted("place").map(([n, p]) => shot("place", n, p.where === "cave" ? "Underground" : "On the surface")).join("")}</div>`,
    biome: () => `<div class="grid wide">${sorted("biome").map(([n, b]) => shot("biome", n, b.kind === "surface" ? "Surface" : "Underground")).join("")}</div>`,
};

const cover = (what, key) => `<div class="cover"><h1>Spoiler</h1><p>${what}</p><button data-open="${key}">Show this page</button><button data-open="*">Show all spoilers</button></div>`;

function home() {
    return `<div class="hero" style="background-image:url(img/biome-Plains.png)"></div>
        <h1>Magiam fac wiki</h1><p>${esc(T.welcome)}</p><a class="start" href="#/guide/${T.guides[0].id}">${esc(T.guides[0].title)}</a>
        <h2>Browse</h2><div class="grid">${Object.entries(KINDS).map(([k, v]) => {
            const first = k === "biome" ? D.biomes.Plains.picture.file : pictureOf(k, v.all[{item: "WoodenCore", creature: "Slime", rune: "Bullet"}[k]] || {}) || D.places.RuinedCamp.pictures[0].file;
            return `<a class="card" href="#/${k}"><img src="${first}" alt=""><span>${v.many}<small>${Object.keys(v.all).length} pages</small></span></a>`;
        }).join("")}</div>
        <h2>Guides</h2><ul>${T.guides.map(g => `<li><a href="#/guide/${g.id}">${esc(g.title)}</a></li>`).join("")}<li><a href="#/controls">Controls</a></li><li><a href="#/reactions">Element reactions</a></li></ul>
        <p class="dim">Made from the game on ${esc(D.version)}.</p>`;
}

function render() {
    const [kind, name] = location.hash.replace(/^#\/?/, "").split("/").map(decodeURIComponent);
    let html, title = "";
    if (!kind) html = home();
    else if (kind === "guide") {
        const guide = T.guides.find(g => g.id === name);
        if (guide) { title = guide.title; html = `<div class="guide"><h1>${esc(guide.title)}</h1>${text(guide.text)}</div>`; }
    } else if (kind === "controls") {
        title = "Controls";
        html = "<h1>Controls</h1>" + D.controls.map(s => section(esc(s.title), table(["Key", "What it does"], list(s.rows).map(r => [`<kbd>${esc(r[0])}</kbd>`, esc(r[1])])))).join("");
    } else if (kind === "reactions") {
        title = "Element reactions";
        html = showAll || opened.has("reactions") ? `<h1>${title}</h1>${text(T.reactions)}${reactionTable(D.reactions)}` : cover("Reactions are about runes that bosses teach.", "reactions");
    } else if (KINDS[kind] && !name) {
        title = KINDS[kind].many;
        html = `<h1>${title}</h1>${T.lists[kind] ? text(T.lists[kind]) : ""}${lists[kind]()}`;
    } else if (KINDS[kind] && KINDS[kind].all[name]) {
        const thing = KINDS[kind].all[name];
        if (hides(kind, name)) html = cover("This page is about something you find after, or by, fighting a boss.", kind + "/" + name);
        else { title = thing.title; html = pages[kind](name, thing); }
    }
    page.innerHTML = html || "<h1>No such page</h1><p>The game may have changed. Try the search.</p>";
    document.title = (title ? title + " - " : "") + "Magiam fac wiki";
    document.getElementById("nav").innerHTML = [["guide/" + T.guides[0].id, "Getting started"], ...Object.entries(KINDS).map(([k, v]) => [k, v.many])]
        .map(([to, label]) => `<a href="#/${to}" class="${to.split("/")[0] === kind ? "on" : ""}">${label}</a>`).join("");
}

// ---------------------------------------------------------------------------------------------------------------
// Search, spoilers and buttons
// ---------------------------------------------------------------------------------------------------------------
const search = document.getElementById("search"), results = document.getElementById("results"), toggle = document.getElementById("spoilers");
let found = [], at = 0;

function showResults() {
    const q = search.value.trim().toLowerCase();
    results.hidden = !q;
    if (!q) return;
    found = [];
    for (const g of T.guides) if (g.title.toLowerCase().includes(q)) found.push({title: g.title, to: "guide/" + g.id, kind: "Guide"});
    for (const [kind, {many, all}] of Object.entries(KINDS)) {
        for (const [name, thing] of Object.entries(all)) {
            if (thing.title.toLowerCase().includes(q) && !hides(kind, name)) {
                found.push({title: thing.title, to: kind + "/" + name, kind: kind === "item" ? itemKind(thing) : many.slice(0, -1), picture: kind === "biome" ? null : pictureOf(kind, thing)});
            }
        }
    }
    found.sort((a, b) => b.title.toLowerCase().startsWith(q) - a.title.toLowerCase().startsWith(q) || byTitle(a, b));
    found = found.slice(0, 12);
    at = 0;
    drawResults();
}

function drawResults() {
    results.innerHTML = found.length ? found.map((f, i) => `<a href="#/${f.to}" class="${i === at ? "on" : ""}">${f.picture ? `<img src="${f.picture}" width="24" height="24" style="object-fit:contain" alt="">` : ""}${esc(f.title)}<small>${f.kind}</small></a>`).join("")
        : `<p>Nothing found.${showAll ? "" : " Spoilers are left out."}</p>`;
}

search.addEventListener("input", showResults);
search.addEventListener("focus", showResults);
search.addEventListener("keydown", e => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") { at = (at + (e.key === "ArrowDown" ? 1 : -1) + found.length) % (found.length || 1); drawResults(); e.preventDefault(); }
    else if (e.key === "Enter" && found[at]) { location.hash = "#/" + found[at].to; closeSearch(); }
    else if (e.key === "Escape") closeSearch();
});
function closeSearch() { search.value = ""; results.hidden = true; search.blur(); }
document.addEventListener("keydown", e => { if (e.key === "/" && document.activeElement !== search) { search.focus(); e.preventDefault(); } });
document.addEventListener("click", e => {
    if (e.target.closest("#results a")) closeSearch();
    else if (!e.target.closest(".search")) results.hidden = true;
    const button = e.target.closest("button");
    if (!button) return;
    if (button.dataset.filter) { itemFilter = button.dataset.filter; render(); }
    if (button.dataset.open === "*") setSpoilers(true);
    else if (button.dataset.open) { opened.add(button.dataset.open); render(); }
});

function setSpoilers(on) {
    showAll = toggle.checked = on;
    try { localStorage.setItem("wikiSpoilers", on ? "yes" : "no"); } catch (e) {}
    render();
}
toggle.checked = showAll;
toggle.addEventListener("change", () => setSpoilers(toggle.checked));
window.addEventListener("hashchange", () => { render(); window.scrollTo(0, 0); });
render();
