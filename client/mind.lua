-- Hallucinations: scares that follow an ill character everywhere until they are treated.
-- The server decides who is ill. This only plays it out.
local State = require 'client.state'
local FX = require 'client.fx'
local Scares = require 'client.scares'

local Mind = {}

local run = 0 -- changes whenever the state does, which ends the old loop

---Never during a grave, a menu, a loading screen or while down.
local function quiet()
    return State.config and State.config.mind.enabled and not State.session and not State.threat and not State.busy and not State.talking and not State.placing
        and not IsPauseMenuActive() and not IsNuiFocused() and not IsScreenFadedOut() and not LocalPlayer.state.invBusy
        and not IsPedDeadOrDying(cache.ped, true) and not (QBX.PlayerData.metadata or {}).inlaststand
end

---Tells the player that it was not real and what helps. Waits until nothing is chasing them, real or not.
---@param id number the illness this belongs to; says nothing once that is over
local function explain(id)
    local stop = GetGameTimer() + 90000
    while run == id and GetGameTimer() < stop and (State.threat or State.busy or State.talking or IsPauseMenuActive()) do Wait(500) end
    if run ~= id or State.threat or IsPedDeadOrDying(cache.ped, true) then return end
    local carrying = (exports.ox_inventory:GetItemCount('antipsychotics') or 0) > 0
    FX.sound('whisper_1', { volume = 0.4 })
    FX.subtitle(locale(carrying and 'mind_hint_carried' or 'mind_hint_' .. math.random(3)), 10000)
end

local function loop(id)
    Wait(45000)
    while run == id do
        if quiet() then
            local ok, err = pcall(Scares.hallucinate) -- one failed episode must not end the illness
            if not ok then lib.print.error(('hallucination failed: %s'):format(err)) end
            Wait(8000)
            explain(id)
            local s = State.config.mind
            local resume = GetGameTimer() + math.random(s.everyMin * 60000, s.everyMax * 60000)
            while run == id and GetGameTimer() < resume do Wait(1000) end
        else
            Wait(5000)
        end
    end
end

---@param how? 'onset'|'treated' leave out to change it without telling the player
function Mind.set(afflicted, how)
    local was = State.afflicted
    State.afflicted = afflicted == true

    if State.afflicted ~= was then
        run = run + 1
        local id = run
        if State.afflicted then CreateThread(function() loop(id) end) else Scares.soothe() end
    end

    if how == 'onset' then
        local id = run
        SetTimeout(15000, function()
            if run ~= id then return end
            FX.sound('whisper_1', { volume = 0.8 })
            FX.warp(2500)
            FX.subtitle(locale('mind_onset'), 6000)
            Wait(6500)
            if run == id then FX.subtitle(locale('mind_onset_2'), 11000) end
        end)
    elseif how == 'treated' then
        FX.subtitle(locale(was and 'mind_treated' or 'mind_calm'), 6000)
    end
end

RegisterNetEvent('cr_graverobbing:client:mind', Mind.set)

return Mind
