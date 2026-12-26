local Hands = require "entities.automatonHands"
local OrderWork = require "entities.automatonOrders"
local Inventories = require "items.inventories"
local Items = require "items.items"
local Orders = require "items.orders"
local Pathfinder = require "world_utils.pathfinder"

-- A bound automaton's work(see docs/game-design: Bound automatons): between its rounds it does the first of its core's jobs
-- (core.jobs) there is something to do for. It finishes what it is at before it looks again, only guarding goes in
-- between: at once when it comes first, else when there is no work before it(automaton.busy) or it was hurt
-- What the jobs are is not known here: each registers itself(registerAutomatonJob, the game's are in jobs/), says what there is to
-- do(find) and does it stage by stage. A stage is called each step and returns whether it goes on. The stages every job can use are
-- here: fetch(its job.needs from the chests, then "work"), collect(what a station made) and put(everything it carries away)
-- Every item is a real one. What it carries is kept by its core(core.carried), so nothing is lost when it falls or the world is
-- saved: whatever it carries without a job for it, it puts away first
local AutomatonWork = {}

local AGAIN = 1             -- Seconds until it looks for something to do again
-- What its core's screen says while it is at it
local SAYS = {fetch = "Fetching what it needs", work = "Making it", collect = "Getting it from the station", put = "Putting it away"}


-- Finding something to do
local function hasWork(core)
    -- Whether any of its jobs could have something to do, most automatons only guard
    for i, entry in ipairs(core.jobs) do
        local job = AUTOMATON_JOB_REGISTRY[entry.kind]
        if job.find ~= nil and core:can(entry.kind) and (not job.orders or #core.orders > 0) then
            return true
        end
    end
    return false
end


local function carriedRank(core)
    -- Where putting away what it carries comes in the jobs: with the work it is from. nil with empty hands
    local rank = nil
    for i, slot in ipairs(core.carried.slots) do
        if slot then
            local mine, any = math.huge, math.huge
            local known = false
            for j, entry in ipairs(core.jobs) do
                local job = AUTOMATON_JOB_REGISTRY[entry.kind]
                if job.gathers ~= nil and job.gathers(slot.item) or job.orders and OrderWork.about(core, entry.kind, slot.item) then
                    known, mine = true, math.min(mine, core:rank(entry.kind))
                elseif job.orders then
                    any = math.min(any, core:rank(entry.kind))
                end
            end
            rank = math.min(rank or math.huge, known and mine or any)
        end
    end
    return rank
end


local function nextJob(automaton)
    -- What to do now: the first of the core's jobs there is something to do for, after what it carries is put away
    -- Fills automaton.jobStates and automaton.orderStates
    local core = automaton.core
    local places = Orders.places(core)
    automaton.places, automaton.stuck, automaton.jobStates, automaton.orderStates = places, false, {}, {}
    local first = nil
    local carrying, putJob, holds = carriedRank(core), nil, nil
    for i, slot in ipairs(carrying and core.carried.slots or {}) do
        if slot then
            local chest, why = OrderWork.homeOf(automaton, slot.item, places)
            if chest ~= nil then
                putJob = {stage = "put", rank = carrying}
            else
                holds = "Holds " .. Items.displayName(slot.item) .. ". " .. why
            end
            break
        end
    end
    for i, order in ipairs(core.orders) do      -- Of jobs that arent done
        local kind = OrderWork.jobOf(order)
        local job = AUTOMATON_JOB_REGISTRY[kind]
        automaton.stuck = automaton.stuck or not core:can(kind)
        automaton.orderStates[i] = not core:can(kind) and {text = job.locked or job.title .. " is not known", kind = "bad"}
            or {text = "Turn on " .. job.title .. " in its jobs", kind = job.chosen and "bad" or "wait"}
    end
    for i, entry in ipairs(core.jobs) do
        local def = AUTOMATON_JOB_REGISTRY[entry.kind]
        local job, text, how = nil, nil, nil
        if def.find == nil or not core:does(entry.kind) then
            -- Nothing to look for
        elseif def.orders and holds ~= nil then
            for j, order in ipairs(core.orders) do
                if OrderWork.jobOf(order) == entry.kind then
                    automaton.orderStates[j] = {text = holds, kind = "bad"}
                end
            end
            automaton.stuck, text, how = true, holds, "bad"
        else
            job, text, how = def.find(automaton, places)
            automaton.stuck = automaton.stuck or def.orders and how == "bad" or false
            if def.gathers ~= nil and holds ~= nil and job == nil then
                text, how = holds, "bad"
            end
        end
        if job ~= nil then
            job.kind, job.rank = entry.kind, i
            if first == nil then
                first = job
            else
                text, how = "Next", "wait"
            end
        end
        automaton.jobStates[entry.kind] = text ~= nil and {text = text, kind = how} or nil
    end
    if putJob ~= nil and not (first ~= nil and AUTOMATON_JOB_REGISTRY[first.kind].gathers ~= nil and first.rank <= carrying) then
        return putJob       -- A whole field first, then to the chest
    end
    if first ~= nil then
        automaton.stuck = automaton.stuck and holds ~= nil
    end
    return first
end


-- Doing it
local STAGES = {}


function STAGES.fetch(automaton, job, dt)
    -- Chest by chest, until it has everything or no chest has more
    local carried = automaton.core.carried
    local missing = nil
    local sources = OrderWork.sourcesOf(automaton, job.order, automaton.places) or {}
    for i, need in ipairs(job.needs) do
        local short = need.count - Orders.have({carried}, need)
        if short > 0 and missing == nil then
            for j, chest in ipairs(sources) do
                if map:peek(chest.mx, chest.my) == chest and Orders.have({chest.inventory}, need) > 0 then
                    missing = {chest = chest}
                    break
                end
            end
        end
    end
    if missing == nil then
        job.stage = "work"
        return true
    end
    local how = Hands.goTo(automaton, missing.chest, dt)
    if how == "never" then
        return false
    elseif how == "there" then
        local took = 0
        for i, need in ipairs(job.needs) do
            took = took + Hands.move(missing.chest.inventory, carried, need, need.count - Orders.have({carried}, need))
        end
        job.at = nil
        if took == 0 then
            job.stage = "work"      -- Its hands are full, it makes what it can of that
        end
    end
    return true
end


function STAGES.collect(automaton, job, dt)
    local station = job.station
    if map:peek(station.mx, station.my) ~= station then
        return false
    end
    local how = Hands.goTo(automaton, station, dt)
    if how ~= "there" then
        return how == "going"
    end
    local out = station.output
    if out then
        local left = Inventories.addStack(automaton.core.carried, out)
        station.output = left > 0 and {item = out.item, count = left, data = out.data} or false
    end
    return false
end


function STAGES.put(automaton, job, dt)
    -- Everything it carries that goes in the same chest
    local carried = automaton.core.carried
    local first = nil
    for i, slot in ipairs(carried.slots) do
        first = first or slot or nil
    end
    local chest = first and OrderWork.homeOf(automaton, first.item, automaton.places) or nil
    if chest == nil or map:peek(chest.mx, chest.my) ~= chest then
        return false
    end
    local how = Hands.goTo(automaton, chest, dt)
    if how ~= "there" then
        return how == "going"
    end
    for i, slot in ipairs(carried.slots) do
        if slot and OrderWork.homeOf(automaton, slot.item, automaton.places) == chest then
            Inventories.moveSlot(carried, i, chest.inventory)
        end
    end
    job.at = nil
    return not Inventories.isEmpty(carried)
end


function AutomatonWork.stop(automaton)
    automaton.job, automaton.lookForWork = nil, 0
end


function AutomatonWork.step(automaton, dt, before)
    -- Between two moves: true while it is at work(else it walks its rounds, see Automaton:choose)
    -- before is asked first, with enemies still to be looked at: only the work its core has before guarding
    local core = automaton.core
    local guard = before and core:rank("guard") or math.huge
    if before then
        automaton.busy = false
        local any = false
        for i, job in ipairs(core.jobs) do
            any = any or (i < guard and core:does(job.kind))
        end
        if not any then
            return false
        end
    end
    if not hasWork(core) and Inventories.isEmpty(core.carried) then
        automaton.job, automaton.stuck, automaton.orderStates, automaton.jobStates = nil, false, nil, nil
        return false
    end
    local tx, ty = automaton:locate()
    if core.survey == nil or tx == nil or not core.survey.safe[Pathfinder.key(tx, ty)] then
        return false
    end
    automaton.lost = 0
    automaton.avoid = automaton.avoid or setmetatable({}, {__mode = "k"})
    local job = automaton.job
    if job ~= nil and (job.order ~= nil and not core:hasOrder(job.order) or job.kind ~= nil and not core:does(job.kind)) then
        job, automaton.job = nil, nil      -- Its owner changed their mind
    end
    if job == nil or job.rank > guard then
        automaton.lookForWork = (automaton.lookForWork or 0) - dt
        if automaton.lookForWork <= 0 then
            automaton.lookForWork = AGAIN
            local found = nextJob(automaton)
            if job == nil or (found ~= nil and found.rank < guard) then
                job = found         -- Something it was at stays for after the fight
            end
            automaton.job = job
        end
        if job == nil or job.rank > guard then
            return false
        end
    end
    automaton.busy = before == true
    local states = automaton.orderStates
    if job.index ~= nil and states ~= nil and states[job.index] ~= nil then
        local def = AUTOMATON_JOB_REGISTRY[job.kind]
        states[job.index].text, states[job.index].kind = def.says ~= nil and def.says[job.stage] or SAYS[job.stage], "good"
    end
    local stages = job.kind ~= nil and AUTOMATON_JOB_REGISTRY[job.kind].stages or nil
    local stage = stages ~= nil and stages[job.stage] or STAGES[job.stage]
    if not stage(automaton, job, dt) then
        AutomatonWork.stop(automaton)
        return before == true or automaton.route ~= nil      -- It looks for more before it turns to an enemy
    end
    return true
end


function AutomatonWork.carries(automaton)
    -- The item it shows in its hands, nil for none
    for i, slot in ipairs(automaton.core.carried.slots) do
        if slot then
            return slot.item
        end
    end
    return nil
end

return AutomatonWork
