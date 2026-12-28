-- Shared client state. No logic, so any module can require it without loops.
return {
    config = nil,      ---@type table? public settings from the server
    session = nil,     ---@type table? the grave being worked on
    busy = false,      -- a step or cutscene is running
    threat = false,    -- something is chasing the player
    risen = false,     -- that something is zombies
    talking = false,   -- the Vinewood Zombie has the player's attention, and the E and G keys
    cross = false,     -- holding up a crucifix
    warding = -1000,   -- game time at which it last held a zombie back
    afflicted = false, -- hallucinating until treated
    placing = false,   -- admin placement tool is open
    cemetery = nil,    ---@type table? cemetery the player is standing in
}
