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

local function loop(id)
    Wait(45000)
    local count = 0
    while run == id do
        if quiet() then
            count = count + 1
            local ok, err = pcall(Scares.hallucinate) -- one failed episode must not end the illness
            if not ok then lib.print.error(('hallucination failed: %s'):format(err)) end
            if count == 1 or count % 2 == 0 then
                Wait(9000)
                if run == id and not State.threat then 
                    local carrying = (exports.ox_inventory:GetItemCount('antipsychotics') or 0) > 0
                    FX.subtitle(locale(carrying and 'mind_hint_carried' or 'mind_hint_' .. math.random(3)), 7000)
                end
            end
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
            FX.subtitle(locale('mind_onset'), 7000)
        end)
    elseif how == 'treated' then
        FX.subtitle(locale(was and 'mind_treated' or 'mind_calm'), 5000)
    end
end

RegisterNetEvent('cr_graverobbing:client:mind', Mind.set)

return Mind
