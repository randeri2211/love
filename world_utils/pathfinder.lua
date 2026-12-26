-- Finds ways to walk through the world(see docs/game-design: Bound automatons), for a body that walks, jumps and drops
-- It knows nothing about the map or the physics: a grid says which tiles are solid and which are platforms, so it can be
-- tested on small drawn maps. Everything here is in tiles, y down like love, times in seconds
-- A node is a place to stand: the tile the feet are in, with something to stand on under it and room for the body
-- The tiles of a lift's column(see blocks/liftBlock) are nodes too, it floats there with nothing under it
-- Nodes are joined by moves: a step to the side, a ride up or down a lift, or a jump(up, over a gap, off an edge,
-- through a platform)
-- A jump is a planned arc: checked against the blocks along it here, and followed exactly by the body(see
-- Pathfinder.arcAt and entities/automaton), so a way that is found is a way it can go. Moves can go only one way: a deep
-- drop has no way back, so Survey tells the places it can come back from apart
local Pathfinder = {}
Pathfinder.__index = Pathfinder

local HOPS = {0.35, 1, 2, 3}       -- How far over the higher end of a jump its top is, lowest that works first
local CHECK_STEP = 1 / 60       -- Seconds between the spots of an arc that are checked
local EDGE = 0.03               -- A body this far into a tile only touches it
local JUMP_COST = 0.2           -- Seconds a jump costs on top of its flight, so it walks where it can


function Pathfinder.key(tx, ty)
    return tx * 100000 + ty + 50000
end


local function remembered(ask, known)
    -- ask(tx, ty) with its answers kept in known, looking at the map is most of the work of a search
    return function(tx, ty)
        local key = Pathfinder.key(tx, ty)
        local answer = known[key]
        if answer == nil then
            answer = ask(tx, ty) == true
            known[key] = answer
        end
        return answer
    end
end


function Pathfinder.new(grid, body)
    -- grid: solid(tx, ty), platform(tx, ty) and lift(tx, ty), nil without lifts
    -- body: width, height(tiles), speed(tiles a second), gravity(tiles a second squared), rise(the highest jump),
    -- drop(the deepest fall it takes), liftSpeed(tiles a second), liftHeight(tiles)
    local finder = setmetatable({body = body, grid = {}, known = {}}, Pathfinder)
    for name, ask in pairs(grid) do
        finder.known[name] = {}
        finder.grid[name] = remembered(ask, finder.known[name])
    end
    finder.moves = {}       -- Node key -> its moves, worked out once until a block near it changes
    finder.tall = math.ceil(body.height - EDGE)     -- Tiles the body fills standing
    finder.reach = math.ceil(2 * math.sqrt(2 * body.rise / body.gravity) * body.speed)      -- Widest jump on flat ground
    return finder
end


function Pathfinder:inLift(tx, ty)
    return self.grid.lift ~= nil and self.grid.lift(tx, ty)
end


function Pathfinder:onFloor(tx, ty)
    -- True when the body can stand there with something under its feet, not floating in a lift
    return (self.grid.solid(tx, ty + 1) or self.grid.platform(tx, ty + 1)) and self:stands(tx, ty)
end


function Pathfinder:stands(tx, ty)
    -- True when the body can be there with its feet in that tile
    local grid = self.grid
    if not grid.solid(tx, ty + 1) and not grid.platform(tx, ty + 1) and not self:inLift(tx, ty) then
        return false
    end
    for row = ty - self.tall + 1, ty do
        if grid.solid(tx, row) then
            return false
        end
    end
    return true
end


function Pathfinder.arcAt(arc, t)
    -- How far along a jump the body is after t seconds: right of and below where it started(up is below 0)
    local across = arc.finish > arc.start and (t - arc.start) / (arc.finish - arc.start) or 1
    across = math.max(0, math.min(1, across))
    return arc.dx * across, -arc.launch * t + arc.gravity * t * t / 2
end


function Pathfinder:arcClear(tx, ty, arc)
    -- True when no solid block is in the way of the body along an arc from that node
    local grid, body = self.grid, self.body
    local half = body.width / 2 - EDGE
    local lastLeft, lastRight, lastTop, lastBottom
    local steps = math.ceil(arc.time / CHECK_STEP)
    for i = 0, steps do
        local ax, ay = Pathfinder.arcAt(arc, arc.time * i / steps)
        local x, feet = tx + 0.5 + ax, ty + 1 + ay
        local left, right = math.floor(x - half), math.floor(x + half)
        local top, bottom = math.floor(feet - body.height + EDGE), math.floor(feet - EDGE)
        if left ~= lastLeft or right ~= lastRight or top ~= lastTop or bottom ~= lastBottom then
            lastLeft, lastRight, lastTop, lastBottom = left, right, top, bottom
            for column = left, right do
                for row = top, bottom do
                    if grid.solid(column, row) then
                        return false
                    end
                end
            end
        end
    end
    return true
end


function Pathfinder:jump(tx, ty, dx, dy)
    -- The quickest arc that gets from one node to another dx, dy away, nil when there is none
    local body = self.body
    local g, up = body.gravity, math.max(0, -dy)
    local best = nil
    local function try(rise, late, spread)
        -- late: straight up until it is over the landing, then across. spread: across the whole flight, else as fast as it goes
        if rise > body.rise then
            return
        end
        local launch = math.sqrt(2 * g * rise)
        local time = (launch + math.sqrt(launch * launch + 2 * g * dy)) / g
        if best ~= nil and time >= best.time then
            return
        end
        local start = 0
        if late then
            start = (launch - math.sqrt(math.max(0, launch * launch - 2 * g * (up + EDGE)))) / g
        end
        local across = math.abs(dx) / body.speed
        if start + across > time then
            return
        end
        local arc = {dx = dx, launch = launch, gravity = g, time = time, start = start,
            finish = spread and time or start + across}
        if self:arcClear(tx, ty, arc) then
            best = arc
        end
    end
    if dx == 0 and dy > 0 then
        try(0, false, false)        -- Straight down through a platform
        return best
    end
    for i, hop in ipairs(HOPS) do
        try(up + hop, false, false)
        try(up + hop, false, true)
        if up > 0 then
            try(up + hop, true, false)
        end
    end
    return best
end


function Pathfinder:movesFrom(tx, ty)
    -- Every move from a node: {tx, ty, cost, arc, lift}, arc for a jump, lift true for a ride, neither for a step
    local key = Pathfinder.key(tx, ty)
    local moves = self.moves[key]
    if moves ~= nil then
        return moves
    end
    moves = {}
    self.moves[key] = moves
    if not self:stands(tx, ty) then
        return moves
    end
    for side = -1, 1, 2 do
        if self:stands(tx + side, ty) then
            table.insert(moves, {tx = tx + side, ty = ty, cost = 1 / self.body.speed})
        end
    end
    if self:inLift(tx, ty) then
        for dy = -1, 1, 2 do
            if self:stands(tx, ty + dy) and self:inLift(tx, ty + dy) then
                table.insert(moves, {tx = tx, ty = ty + dy, cost = 1 / self.body.liftSpeed, lift = true})
            end
        end
    end
    if not self:onFloor(tx, ty) then
        return moves        -- Nothing to jump from
    end
    local onPlatform = self.grid.platform(tx, ty + 1)
    for dx = -self.reach, self.reach do
        for dy = -math.floor(self.body.rise), self.body.drop do
            local wanted = dx ~= 0 or dy < 0 or (dy > 0 and onPlatform)
            if dy == 0 and math.abs(dx) == 1 then
                wanted = false      -- A step
            end
            if wanted and self:onFloor(tx + dx, ty + dy) then
                -- Not over flat ground it could walk on
                local side, flat = dx > 0 and 1 or -1, dy == 0
                for i = 1, math.abs(dx) - 1 do
                    flat = flat and self:stands(tx + i * side, ty)
                end
                local arc = not flat and self:jump(tx, ty, dx, dy) or nil
                if arc ~= nil then
                    table.insert(moves, {tx = tx + dx, ty = ty + dy, cost = arc.time + JUMP_COST, arc = arc})
                end
            end
        end
    end
    return moves
end


function Pathfinder:changed(tx, ty)
    -- A block changed there: nodes whose moves could pass by it are worked out again
    local body = self.body
    local above = math.max(body.drop, body.liftHeight or 0) + 1     -- A lift's column is made by the blocks under it
    for column = tx - self.reach - 1, tx + self.reach + 1 do
        for row = ty - above, ty + math.ceil(body.rise) + self.tall do
            self.moves[Pathfinder.key(column, row)] = nil
        end
    end
    for name, known in pairs(self.known) do
        for row = ty - above, ty do
            known[Pathfinder.key(tx, row)] = nil
        end
    end
end


function Pathfinder:moveTo(tx, ty, toX, toY)
    -- The move from one node to another as things are now, nil when it is gone
    for i, move in ipairs(self:movesFrom(tx, ty)) do
        if move.tx == toX and move.ty == toY then
            return move
        end
    end
    return nil
end


local function push(heap, item)
    local i = #heap + 1
    heap[i] = item
    while i > 1 do
        local parent = math.floor(i / 2)
        if heap[parent].rank <= heap[i].rank then
            break
        end
        heap[parent], heap[i] = heap[i], heap[parent]
        i = parent
    end
end


local function pop(heap)
    local first, last = heap[1], table.remove(heap)
    if #heap > 0 then
        heap[1] = last
        local i = 1
        while true do
            local child = i * 2
            if child > #heap then
                break
            end
            if child < #heap and heap[child + 1].rank < heap[child].rank then
                child = child + 1
            end
            if heap[i].rank <= heap[child].rank then
                break
            end
            heap[i], heap[child] = heap[child], heap[i]
            i = child
        end
    end
    return first
end


local function inBox(box, tx, ty)
    return tx >= box[1] and tx <= box[3] and ty >= box[2] and ty <= box[4]
end


function Pathfinder:route(fromX, fromY, toX, toY, box)
    -- The quickest way between two nodes inside a box of tiles({x1, y1, x2, y2}): the list of moves, nil when there is
    -- none(A*: the most promising node first, by the time so far and the least the rest can take)
    local function rest(tx, ty)
        return math.abs(toX - tx) / self.body.speed
    end
    local heap, spent, from = {}, {}, {}
    spent[Pathfinder.key(fromX, fromY)] = 0
    push(heap, {tx = fromX, ty = fromY, spent = 0, rank = rest(fromX, fromY)})
    while #heap > 0 do
        local node = pop(heap)
        local key = Pathfinder.key(node.tx, node.ty)
        if node.tx == toX and node.ty == toY then
            local moves = {}
            while from[key] ~= nil do
                table.insert(moves, 1, from[key].move)
                key = from[key].key
            end
            return moves
        end
        if node.spent <= spent[key] then
            for i, move in ipairs(self:movesFrom(node.tx, node.ty)) do
                local total = node.spent + move.cost
                local next = Pathfinder.key(move.tx, move.ty)
                if inBox(box, move.tx, move.ty) and (spent[next] == nil or total < spent[next]) then
                    spent[next], from[next] = total, {key = key, move = move}
                    push(heap, {tx = move.tx, ty = move.ty, spent = total, rank = total + rest(move.tx, move.ty)})
                end
            end
        end
    end
    return nil
end


-- Everywhere it can go from its home inside a box and come back from, worked out a few nodes at a time
local Survey = {}
Survey.__index = Survey


function Pathfinder:survey(homeX, homeY, box)
    local survey = setmetatable({finder = self, home = {tx = homeX, ty = homeY}, box = box, done = false}, Survey)
    survey.queue, survey.head = {survey.home}, 1
    survey.seen = {[Pathfinder.key(homeX, homeY)] = survey.home}
    survey.into = {}        -- Node key -> the nodes with a move to it
    return survey
end


function Survey:step(count)
    -- Looks at up to count more nodes, true once everything is known: spots is then the list of nodes
    while not self.done and count > 0 do
        count = count - 1
        local node = self.queue[self.head]
        self.head = self.head + 1
        if node == nil then
            self:finish()
        else
            for i, move in ipairs(self.finder:movesFrom(node.tx, node.ty)) do
                if inBox(self.box, move.tx, move.ty) then
                    local key = Pathfinder.key(move.tx, move.ty)
                    if self.seen[key] == nil then
                        self.seen[key] = {tx = move.tx, ty = move.ty}
                        table.insert(self.queue, self.seen[key])
                    end
                    self.into[key] = self.into[key] or {}
                    table.insert(self.into[key], node)
                end
            end
        end
    end
    return self.done
end


function Survey:finish()
    -- Back from home along the moves: whatever is found that way can come home
    self.spots, self.safe = {self.home}, {[Pathfinder.key(self.home.tx, self.home.ty)] = true}
    local head = 1
    while self.spots[head] ~= nil do
        local node = self.spots[head]
        head = head + 1
        for i, before in ipairs(self.into[Pathfinder.key(node.tx, node.ty)] or {}) do
            local key = Pathfinder.key(before.tx, before.ty)
            if not self.safe[key] then
                self.safe[key] = true
                table.insert(self.spots, before)
            end
        end
    end
    self.done, self.queue, self.seen, self.into = true, nil, nil, nil
end

return Pathfinder
