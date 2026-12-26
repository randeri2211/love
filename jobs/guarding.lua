-- An automaton with a Damage spell guards its area(see docs/game-design: Bound automatons). It is a job like the others in its core's list,
-- what it does about enemies is in entities/automaton: it goes on between everything else, so there is nothing to find here
registerAutomatonJob("guard", {
    title = "Guard", order = 10, unlock = "Damage to guard",
    uses = function(spell) return ENTITY_REGISTRY.Automaton.fights(spell) end,
    status = function(core)
        -- When it fights depends on what comes before it
        local rank = core:rank("guard")
        for i, job in ipairs(core.jobs) do
            if i < rank and core:does(job.kind) then
                return "Fights when there is nothing above to do, or when it is hurt"
            end
        end
        return "Fights whatever comes into its area"
    end,
})
