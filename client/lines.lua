--[[
    Subtitles for the recorded voice lines.

    The game already has the words, in the language the player's copy of GTA is set to, so they are read from there and
    none of them are stored here. A locale file can replace any of them with a key such as "voice_PBZB_AAAA1".
    Everyday chatter (GENERIC_...) has no text in the game, so those lines are described in the locale files instead.
]]
local Lines = {}

local SLOT, PATIENCE = 7, 3000 -- the text slot the game itself uses for conversations
local BLOCKS = { PBZB = 'PBZBAUD', PBJS = 'PBJSAUD', RECGF = 'RECGFAU' }
local NEEDS = { ZOMBIE = { 'PBZB' }, JESSE = { 'PBJS', 'RECGF' } } -- by voice

local LABELS = {
    PBZB_AAAA1 = 'PBZB_RAND_1_1', PBZB_AAAA3 = 'PBZB_RAND_1_4', PBZB_AAAA4 = 'PBZB_RAND_1_6', PBZB_AAAA6 = 'PBZB_RAND_1_5',
    PBZB_AAAB1 = 'PBZB_RAND_1_7', PBZB_AAAB2 = 'PBZB_RAND_1_8',
    PBZB_ACAA1 = 'PBZB_RAND_3_1', PBZB_ACAA2 = 'PBZB_RAND_3_2', PBZB_ACAB1 = 'PBZB_RAND_3_3',
    PBZB_ADAA1 = 'PBZB_RAND_4_1', PBZB_ADAA2 = 'PBZB_RAND_4_3', PBZB_ADAA3 = 'PBZB_RAND_4_4', PBZB_ADAA4 = 'PBZB_RAND_4_7',
    PBZB_ADAB = 'PBZB_RAND_4_8', PBZB_ADAC1 = 'PBZB_RAND_4_9', PBZB_ADAC2 = 'PBZB_RAND_4_10', PBZB_ADAD = 'PBZB_RAND_4_12',
    PBZB_ADAE = 'PBZB_RAND_4_2', PBZB_ADAF = 'PBZB_RAND_4_5', PBZB_ADAG = 'PBZB_RAND_4_6', PBZB_ADAH = 'PBZB_RAND_4_11',
    PBZB_ADAI = 'PBZB_RAND_4_13',
    PBZB_AEAA1 = 'PBZB_RAND_5_1', PBZB_AEAA2 = 'PBZB_RAND_5_2', PBZB_AEAB = 'PBZB_RAND_5_3', PBZB_AEAC1 = 'PBZB_RAND_5_4',
    PBZB_AEAD = 'PBZB_RAND_5_5', PBZB_AEAE = 'PBZB_RAND_5_6',
    PBZB_AHAB2 = 'PBZB_RAND_8_4', PBZB_AHAC1 = 'PBZB_RAND_8_5', PBZB_AHAC2 = 'PBZB_RAND_8_6',
    PBZB_ANAI = 'PBZB_CONV_M1_1', PBZB_ANAN = 'PBZB_CONV_M1_2', PBZB_ANAJ = 'PBZB_CONV_M1_3',
    PBZB_AQAF = 'PBZB_CONV_F1_6', PBZB_ARAH = 'PBZB_CONV_T1_5',
    PBJS_ABAC = 'PBJS_RAND_1_4', PBJS_ACAB = 'PBJS_RAND_2_2', PBJS_AEAB = 'PBJS_RAND_4_3',
    RECGF_BHAB = 'RECGF_END_2',
}

local words = {}    ---@type table<string, string> line -> what is said
local finished = {} ---@type table<string, boolean> blocks that were read, or could not be
local loading = false

local function yes(value) return value and value ~= 0 end

local function read(prefix)
    local block = BLOCKS[prefix]
    if not yes(DoesTextBlockExist(block)) then return false end
    RequestAdditionalText(block, SLOT)
    local limit = GetGameTimer() + PATIENCE
    while not yes(HasThisAdditionalTextLoaded(block, SLOT)) do
        if GetGameTimer() > limit then return false end
        Wait(0)
    end
    local found = false
    for line, label in pairs(LABELS) do
        if line:match('^%u+') == prefix and yes(DoesTextLabelExist(label)) then
            found = true
            words[line] = GetLabelText(label):gsub('~z~', '') -- the mark for "only when the game's subtitles are on"
        end
    end
    ClearAdditionalText(SLOT, true)
    return found
end

---Fetches the words for a voice in the background. The slot holds one block at a time, so they take turns.
function Lines.prepare(voice)
    if loading then return end
    local wanted = {}
    for _, prefix in ipairs(NEEDS[voice] or {}) do
        if not finished[prefix] then wanted[#wanted + 1] = prefix end
    end
    if #wanted == 0 then return end

    loading = true
    CreateThread(function()
        for _, prefix in ipairs(wanted) do
            local ok, found = pcall(read, prefix)
            finished[prefix] = true
            if not ok or not found then lib.print.warn(('no subtitles in the game for the %s lines'):format(prefix)) end
        end
        loading = false
    end)
end

---@return string? text nil while it is not known
function Lines.text(line)
    local key = 'voice_' .. line
    local own = locale(key)
    return own ~= key and own or words[line]
end

return Lines
