--[[
    A hole that is not there. Scripts cannot cut the game's terrain, so this paints one on top of it:
    the walls, the floor and the clods lying on it are drawn where a real pit would show them from where the
    camera is. A bank of loose earth hides the seam. Players still walk over it as solid ground.

    The soil is three pictures in web/soil. Painted things ignore the game's lights, so every corner gets its own
    colour here, from the hour and from the lantern beside the grave.

    Points are { r, f, h }: metres right, forward and up from the middle of the plot, lined up with its slope.
]]
local Hole = { spare = 0 } -- spare: triangles that other things drawn right now need

local SIDES, DEPTH = 20, 1.1   -- SIDES has to be even
local REST = 0.1               -- the gap around the coffin once it is up, this far below the grass at its deepest
local SLIDE, CLEAR = 1300, 500 -- ms for a cave-in, and for shovelling it out again
local LIFT = 0.035             -- above the grass, so small bumps do not poke through
local DETAIL_AT = 16.0         -- metres; further away there are no loose clods, and the hole is just dark
-- The game keeps every triangle that scripts draw in one list of a fixed size and does not check for the end of it. Drawing
-- too many overwrites the game's own memory and crashes it. The real size is not documented, so stay far below what has worked.
local MOST = 400               -- triangles in one picture, for all graves and crucifixes together
local BANK = 210               -- of those, kept for the bank and for a second grave; loose clods in the hole are left out first
local LANTERN = { 0.75, 0.75, 0.32 }
local NIGHT, DUSK, DAY = { 0.40, 0.41, 0.45 }, { 0.62, 0.58, 0.56 }, { 1.0, 0.98, 0.95 }
local SNOW_LIGHT = { 1.12, 1.18, 1.28 } -- snow throws some of the sky back
local WARM = { 1.75, 1.12, 0.62 }

local TXD = 'cr_graverobbing_soil'
local textured ---@type boolean?

---Loads the pictures the first time a grave is near. Without them the hole is plain brown.
local function prepare()
    if textured ~= nil then return end
    textured = false
    local txd = CreateRuntimeTxd(TXD)
    local all = true
    for _, name in ipairs({ 'rim', 'wall', 'floor', 'rim_snow', 'wall_snow', 'floor_snow' }) do
        local made = CreateRuntimeTextureFromImage(txd, name, ('web/soil/%s.png'):format(name))
        all = all and made ~= nil and made ~= 0
    end
    textured = all
    if not all then lib.print.warn('the soil pictures in web/soil did not load, so graves are plain brown') end
end

local SNOWY = { [`XMAS`] = true, [`SNOW`] = true, [`SNOWLIGHT`] = true, [`BLIZZARD`] = true }
local snow, checked = false, 0

---True while there is snow on the ground, from the weather script when it says so and from the game otherwise.
local function snowing()
    local now = GetGameTimer()
    if now >= checked then
        checked = now + 2000
        local weather = GlobalState.weather
        snow = type(weather) == 'table' and weather.hasSnow == true or SNOWY[GetPrevWeatherTypeHashName()] == true
    end
    return snow
end

---Same grave, same shape, for every player.
local function noise(seed, i) return (math.sin(seed * 12.9898 + i * 78.233) * 43758.5453) % 1.0 end

---How much lantern light reaches a point with this normal.
local function lit(r, f, h, nr, nf, nh)
    local lr, lf, lh = LANTERN[1] - r, LANTERN[2] - f, LANTERN[3] - h
    local d2 = lr * lr + lf * lf + lh * lh
    local facing = (nr * lr + nf * lf + nh * lh) / math.sqrt(d2 + 0.0001)
    return math.max(0.1, facing * 0.8 + 0.2) / (0.55 + 1.5 * d2)
end

---An outline between an ellipse and a rectangle, with its corners the same distance apart.
local function outline(wide, long)
    local dense, total = {}, 0.0
    local function squared(v) return (v < 0 and -1 or 1) * math.abs(v) ^ 0.5 end
    for i = 0, 360 do
        local a = math.rad(i)
        local p = { squared(math.cos(a)) * wide, squared(math.sin(a)) * long }
        if i > 0 then total = total + math.sqrt((p[1] - dense[i][1]) ^ 2 + (p[2] - dense[i][2]) ^ 2) end
        p[3] = total
        dense[i + 1] = p
    end
    local points, k = {}, 1
    for i = 0, SIDES - 1 do
        local want = total * i / SIDES
        while dense[k + 1][3] < want do k = k + 1 end
        local a, b = dense[k], dense[k + 1]
        local t = (want - a[3]) / (b[3] - a[3])
        points[i + 1] = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t }
    end
    return points
end

---@param halfWide number half the coffin's width
---@param halfLong number half its length
function Hole.new(x, y, halfWide, halfLong)
    prepare()
    local seed = math.floor(x * 10) % 97 + math.floor(y * 10) % 89
    return { seed = seed, wide = halfWide + 0.13, long = halfLong + 0.13, edge = outline(halfWide + 0.13, halfLong + 0.13),
        foot = { (halfWide + 0.015) / (halfWide + 0.13), (halfLong + 0.015) / (halfLong + 0.13) }, limit = DEPTH, mess = 0.0, loose = 0 }
end

---Earth slides back in, or is shovelled out again. The outline of the hole stays as it is.
---@param loose integer cave-ins since the last clean scoop
---@param watched boolean false when it had already happened before the player got here
function Hole.cave(hole, loose, watched)
    if loose == hole.loose then return end
    local caved = loose > hole.loose
    hole.loose = loose
    local limit = loose > 0 and math.max(0.12, 0.42 - loose * 0.12) or DEPTH
    if caved then limit = math.min(limit, hole.depth or limit) end
    hole.move = { limit = hole.limit, mess = hole.mess, toLimit = limit, toMess = loose > 0 and 1.0 or 0.0, caved = caved,
        at = GetGameTimer() - (watched and 0 or SLIDE), ms = caved and SLIDE or CLEAR }
    -- it starts from where the floor is, not from where it could be
    if caved and hole.depth then hole.move.limit = math.min(hole.limit, hole.depth) end
end

local function eased(t)
    t = math.max(0.0, math.min(1.0, t))
    return t * t * (3.0 - 2.0 * t)
end

---Moves a cave-in along.
---@return boolean moving
local function slump(hole)
    local move = hole.move
    if not move then return false end
    local t = (GetGameTimer() - move.at) / move.ms
    hole.limit = move.limit + (move.toLimit - move.limit) * eased(t)
    hole.mess = move.mess + (move.toMess - move.mess) * eased(t * 1.8) -- the sides go first
    hole.falls = move.caved and t < 1.0 and t or nil
    if t >= 1.0 then hole.move = nil end
    return true
end

local function face(list, a, b, c)
    local ur, uf, uh, vr, vf, vh = b[1] - a[1], b[2] - a[2], b[3] - a[3], c[1] - a[1], c[2] - a[2], c[3] - a[3]
    list[#list + 1] = { a, b, c, uf * vh - uh * vf, uh * vr - ur * vh, ur * vf - uf * vr }
end

-- the corners and sides of a lump: five around the middle, a top and a bottom
local CORNERS, FACES = {}, {}
for i = 1, 5 do
    local a = i / 5 * math.pi * 2
    CORNERS[i] = { math.cos(a), math.sin(a), 0.0 }
    FACES[i], FACES[i + 5] = { i, i % 5 + 1, 6 }, { i % 5 + 1, i, 7 }
end
CORNERS[6], CORNERS[7] = { 0.0, 0.0, 1.0 }, { 0.0, 0.0, -1.0 }

local function lump(seed, r, f, h, size, shade)
    local turn, corners, faces = noise(seed, 1) * math.pi, {}, {}
    local c, s = math.cos(turn), math.sin(turn)
    local u, v = 0.1 + noise(seed, 2) * 0.6, 0.1 + noise(seed, 3) * 0.7
    for i = 1, #CORNERS do
        local at = CORNERS[i]
        local reach = size * (0.75 + noise(seed, 10 + i) * 0.55)
        local nr, nf, nh = at[1] * c - at[2] * s, at[1] * s + at[2] * c, at[3]
        local pr, pf, ph = r + nr * reach, f + nf * reach, h + nh * reach * 0.75
        -- the underside is in its own shadow
        corners[i] = { pr, pf, ph, u + at[1] * 0.08, v + at[2] * 0.04, lit(pr, pf, ph, nr, nf, nh) * shade, shade * (0.85 + nh * 0.35) }
    end
    for i = 1, #FACES do face(faces, corners[FACES[i][1]], corners[FACES[i][2]], corners[FACES[i][3]]) end
    return faces
end

local STEPS = { 0.0, 0.1, 0.27, 0.52 } -- the bank, outwards from the edge
local STRIP = { 0.0, 0.2, 0.52, 1.0 }  -- where that is on the picture, which ends in loose crumbs
local BANDS = { 0.0, 0.4, 1.0 }        -- the walls, downwards

---Works out every corner for a hole dug this far.
---@param size number 0 is untouched grass, 1 is fully dug
---@param depth number metres down to the floor
---@param opened boolean the lid is off, so nothing may stick up inside the coffin
local function shape(hole, size, depth, opened)
    hole.size, hole.depth, hole.opened = size, depth, opened
    local mess = hole.mess
    local seed, grow = hole.seed, 0.3 + 0.7 * size
    local edge, out = {}, {}
    for i = 1, SIDES do edge[i] = { hole.edge[i][1] * grow, hole.edge[i][2] * grow } end
    for i = 1, SIDES do
        local a, b = edge[(i - 2) % SIDES + 1], edge[i % SIDES + 1]
        local r, f = b[2] - a[2], a[1] - b[1]
        local length = math.sqrt(r * r + f * f)
        out[i] = { r / length, f / length }
    end
    hole.rim = edge
    hole.safe = { 1.0 / (hole.wide * grow), 1.0 / (hole.long * grow) }
    -- one picture runs halfway round, and back again, so it always meets itself
    local function round(i) return i <= SIDES / 2 and i * 2 / SIDES or 2.0 - i * 2 / SIDES end

    -- the bank
    local bank = {}
    for i = 1, SIDES do
        bank[i] = {}
        for j = 1, #STEPS do
            local rough = noise(seed, i * 7 + j)
            local off = (STEPS[j] + ((j == 2 or j == 3) and (rough - 0.5) * 0.08 or 0.0)) * (0.5 + 0.5 * size)
            local high = j == 1 and 0.0 or j == 2 and 0.045 + rough * 0.05 or j == 3 and 0.045 + rough * 0.075 or 0.012 - LIFT
            bank[i][j] = { edge[i][1] + out[i][1] * off, edge[i][2] + out[i][2] * off, j == #STEPS and high or high * size * (1.0 - 0.3 * mess), 0.0, STRIP[j] }
        end
    end
    hole.inner, hole.outer = {}, {}
    for i = 1, SIDES do
        for j = 1, #STEPS do
            local p = bank[i][j]
            local a, b = bank[(i - 2) % SIDES + 1][j], bank[i % SIDES + 1][j]
            local c, d = bank[i][math.max(1, j - 1)], bank[i][math.min(#STEPS, j + 1)]
            local ur, uf, uh, vr, vf, vh = d[1] - c[1], d[2] - c[2], d[3] - c[3], b[1] - a[1], b[2] - a[2], b[3] - a[3]
            local nr, nf, nh = uf * vh - uh * vf, uh * vr - ur * vh, ur * vf - uf * vr
            local length = math.sqrt(nr * nr + nf * nf + nh * nh)
            p[4] = round(i - 1)
            p[6] = lit(p[1], p[2], p[3], nr / length, nf / length, nh / length)
            p[7] = (j == 1 and 0.72 or 1.0) * (0.86 + noise(seed, i * 3 + j) * 0.28)
        end
    end
    for i = 1, SIDES do
        local n = i % SIDES + 1
        for j = 1, #STEPS - 1 do
            local list = j == 1 and hole.inner or hole.outer
            face(list, bank[i][j], bank[i][j + 1], bank[n][j + 1])
            face(list, bank[i][j], bank[n][j + 1], bank[n][j])
        end
    end

    -- the walls: { r, f, h, u, v, lantern, shade }, a little uneven below the edge
    local covered = 1.0 - 0.35 * hole.up -- the coffin keeps the light out
    local function gloom(down) return (1.0 - 0.6 * (down / DEPTH) ^ 0.8) * covered end
    local wall, deep = {}, {}
    for i = 1, SIDES do
        wall[i] = {}
        -- what came off the walls lies against them
        deep[i] = depth - mess * math.min(depth * 0.6, 0.05 + noise(seed, i // 3 + 600) * 0.16 + noise(seed, i + 620) * 0.05)
        for j = 1, #BANDS do
            local down = BANDS[j] * deep[i]
            local bulge = j == 2 and noise(seed, i * 5 + j + 200) * (0.05 + 0.05 * mess) * math.min(1.0, depth * 3.0) or 0.0
            local r, f = edge[i][1] - out[i][1] * bulge, edge[i][2] - out[i][2] * bulge
            local dark = gloom(down) * (0.85 + noise(seed, i * 11 + j) * 0.3)
            wall[i][j] = { r, f, -down, round(i - 1), down / DEPTH, lit(r, f, -down, -out[i][1], -out[i][2], 0.0) * dark, dark }
        end
    end
    hole.wall = wall

    -- The floor: loose earth, heaped up towards the middle. When the coffin comes up the earth comes with it, first to
    -- the height of the grass and then a little higher, banked up against its sides so that it never seems to hover.
    local full = eased(hole.full)
    local banked = full >= 1.0 and eased((hole.up - 0.12) / 0.12) or 0.0
    local half = SIDES / 2
    local function ground(r, f, h, i)
        local dark = gloom(math.max(0.0, -h)) * (0.85 + noise(seed, i + 300) * 0.3)
        -- the picture is laid over the slope, or it would smear where the earth is steep
        local rise = h > 0.0 and h * 1.4 or 0.0
        return { r, f, h, 0.5 + (r / hole.wide + (r < 0 and rise or -rise)) * 0.42, 0.5 + (f / hole.long + (f < 0 and rise or -rise)) * 0.42, lit(r, f, h, 0.0, 0.0, 1.0) * dark, dark }
    end
    local function between(a, b, t) return a + (b - a) * t end
    local rim, lip, foot, inside = {}, {}, {}, {}
    local footR, footF = hole.foot[1], hole.foot[2]
    local inner = opened and 0.93 or 0.8
    for i = 1, SIDES do rim[i] = ground(edge[i][1], edge[i][2], -deep[i], i) end
    for i = 1, half do
        local p, n1, n2 = edge[i * 2 - 1], noise(seed, i + 320), noise(seed, i + 340)
        local rough = math.min(depth * 0.5, (0.02 + n1 * 0.05) * size + mess * n2 * 0.13)
        lip[i] = ground(p[1] * between(0.8, (1.0 + footR) / 2, full), p[2] * between(0.88, (1.0 + footF) / 2, full), between(-depth + rough, 0.0, full), i + 40)
        rough = math.min(depth * 0.5, (0.03 + n2 * 0.07) * size + mess * n1 * 0.08)
        local h = between(-depth + rough, 0.0, full)
        foot[i] = ground(p[1] * between(0.5, footR, full), p[2] * between(0.55, footF, full), h + banked * (0.035 + n1 * 0.04 + mess * n2 * 0.05), i + 60)
        inside[i] = ground(p[1] * between(0.25, footR * inner, full), p[2] * between(0.3, footF * inner, full), h, i + 80)
    end
    local middle = ground(0.0, 0.0, between(-depth + math.min(depth * 0.5, 0.08 * size), 0.0, full), 100)
    hole.floor, hole.bed = {}, {}
    local above = banked > 0.0 and hole.bed or hole.floor
    for i = 1, half do
        local n, a, b, c = i % half + 1, rim[i * 2 - 1], rim[i * 2], rim[i * 2 % SIDES + 1]
        face(hole.floor, a, b, lip[i])
        face(hole.floor, b, lip[n], lip[i])
        face(hole.floor, b, c, lip[n])
        face(above, lip[i], lip[n], foot[n])
        face(above, lip[i], foot[n], foot[i])
        if opened or banked == 0.0 then -- under a closed coffin nobody can see it
            face(above, foot[i], foot[n], inside[n])
            face(above, foot[i], inside[n], inside[i])
            face(above, inside[i], inside[n], middle)
        end
    end

    -- what is left of the inside from far away
    hole.cover = {}
    local dark = { 0.0, 0.0, 0.0, 0.5, 0.5, 0.0, 0.3 }
    for i = 1, SIDES, 2 do
        local a, b = edge[i], edge[(i + 1) % SIDES + 1]
        face(hole.cover, { a[1], a[2], 0.0, 0.5 + a[1] / hole.wide * 0.48, 0.5 + a[2] / hole.long * 0.48, 0.1, 0.5 },
            { b[1], b[2], 0.0, 0.5 + b[1] / hole.wide * 0.48, 0.5 + b[2] / hole.long * 0.48, 0.1, 0.5 }, dark)
    end

    -- the bank as it looks from further away, or while another grave is closer
    hole.simple = {}
    for i = 1, SIDES, 2 do
        local n = (i + 1) % SIDES + 1
        face(hole.simple, bank[i][1], bank[i][3], bank[n][3])
        face(hole.simple, bank[i][1], bank[n][3], bank[n][1])
        face(hole.simple, bank[i][3], bank[i][#STEPS], bank[n][#STEPS])
        face(hole.simple, bank[i][3], bank[n][#STEPS], bank[n][3])
    end

    -- loose clods, on the bank, rolled into the grass and fallen in
    hole.clods, hole.fallen = {}, {}
    for k = 1, 8 do
        local i, j = math.floor(noise(seed, k + 400) * SIDES) + 1, math.floor(noise(seed, k + 430) * 2) + 3
        local p, big = bank[i][j], (0.022 + noise(seed, k + 460) ^ 2 * 0.05) * (0.4 + 0.6 * size)
        hole.clods[k] = { out = out[i], at = p, faces = lump(seed + k, p[1], p[2], p[3] + big * 0.35, big, 1.0) }
    end
    -- above the grass they are drawn as they are, below it through the hole
    hole.risen = {}
    local function drop(seedling, r, f, h, big)
        local list = h > 0.0 and hole.risen or hole.fallen
        list[#list + 1] = lump(seedling, r, f, h, big, gloom(math.max(0.0, -h)))
    end
    for k = 1, 4 do
        local p, t = edge[math.floor(noise(seed, k + 500) * SIDES) + 1], between(0.45 + noise(seed, k + 520) * 0.42, 0.95, full)
        local big = (0.025 + noise(seed, k + 540) * 0.045) * (0.4 + 0.6 * size) * (1.0 - 0.4 * full)
        drop(seed + k + 50, p[1] * t, p[2] * t, between(-depth, 0.0, full) + 0.03 + big * 0.5, big)
    end
    -- the ones a cave-in brings down: off the bank, over the edge, and they stay until they are shovelled out
    if mess > 0.0 then
        for k = 1, 9 do
            local i = math.floor(noise(seed, k + 700) * SIDES) + 1
            local p, rest = edge[i], between(0.5 + noise(seed, k + 720) * 0.4, 0.93 + noise(seed, k + 720) * 0.06, full)
            local big = (0.035 + noise(seed, k + 740) ^ 2 * 0.075) * (hole.falls and 1.0 or mess) * (1.0 - 0.35 * full)
            local t = hole.falls and (hole.falls - noise(seed, k + 760) * 0.55) / 0.45 or 1.0
            if t > 0.0 and big > 0.004 then
                t = math.min(1.0, t)
                local bottom = between(-depth, 0.0, full) + 0.04 + big * 0.5
                local along = between(1.14, rest, t)
                drop(seed + k + 80 + (t < 1.0 and math.floor(t * 9) or 9), p[1] * along, p[2] * along, between(0.1, bottom, t * t) + (1.0 - t) * t * 0.12, big)
            end
        end
    end
end

local NONE, side = {}, {}

---Cuts a polygon down to the inside of the hole.
---@param sides integer a bit for every side that some of it is beyond
local function clip(points, rim, sides)
    for e = 1, SIDES do
        if sides & (1 << e) ~= 0 then
            local a, b = rim[e], rim[e % SIDES + 1]
            local ar, af, er, ef = a[1], a[2], b[1] - a[1], b[2] - a[2]
            local count, beyond = #points, 0
            for j = 1, count do
                local p = points[j]
                local d = er * (p[2] - af) - ef * (p[1] - ar)
                side[j] = d
                if d < 0 then beyond = beyond + 1 end
            end
            if beyond == count then return NONE end
            if beyond > 0 then -- an earlier cut may already have taken care of it
                local kept, k = {}, 0
                for j = 1, count do
                    local n = j < count and j + 1 or 1
                    local p, dp, dq = points[j], side[j], side[n]
                    if dp >= 0 then
                        k = k + 1
                        kept[k] = p
                    end
                    if (dp > 0 and dq < 0) or (dp < 0 and dq > 0) then
                        local q, t = points[n], dp / (dp - dq)
                        k = k + 1
                        kept[k] = {
                            p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t, 0.0, p[4] + (q[4] - p[4]) * t,
                            p[5] + (q[5] - p[5]) * t, p[6] + (q[6] - p[6]) * t, p[7] + (q[7] - p[7]) * t,
                        }
                    end
                end
                if k < 3 then return NONE end
                points = kept
            end
        end
    end
    return points
end

local frame = 0 -- corners are shared, so each is worked out once per picture
local left, pictured = MOST, -1

---How many triangles may still be drawn in this picture.
local function budget()
    local current = GetFrameCount()
    if current ~= pictured then pictured, left = current, MOST - Hole.spare end
    return left
end
Hole.budget = budget

---@param scene table a surveyed grave: ground, right, forward, up
---@param size number how wide it is, 0 is untouched grass, 1 is fully dug
---@param dug number how deep it is, 0 to 1
---@param up number how far the coffin has come out, 0 to 1
---@param glow number brightness of the lantern, 0 when it is out
---@param nearest boolean only one grave at a time is drawn in full
function Hole.draw(hole, scene, size, dug, up, glow, nearest)
    if size <= 0.02 or budget() <= 0 then return end
    local moving, opened = slump(hole), scene.data.opened == true
    -- the earth follows the coffin up and down, but never in one jump
    local wanted = math.min(1.0, up / 0.12)
    local before = hole.full or wanted
    local most = math.min(0.05, GetFrameTime()) * 1.7
    hole.full = before + math.max(-most, math.min(most, wanted - before))
    moving = moving or hole.full ~= before
    if moving or hole.size ~= size or hole.dug ~= dug or hole.up ~= up or hole.opened ~= opened then
        hole.up, hole.dug = up, dug
        local full = eased(hole.full)
        local depth = math.max(0.14 * size, DEPTH * dug) * (1.0 - full) + REST * size * full
        shape(hole, size, math.min(depth, hole.limit), opened)
    end
    frame = frame + 1

    local now, plain, draw, drawPlain = frame, not textured, DrawSpritePoly_2, DrawPoly
    local mx, my, mz = scene.data.x, scene.data.y, scene.ground
    local R, F, U = scene.right, scene.forward, scene.up
    local rx, ry, rz, fx, fy, fz, ux, uy, uz = R.x, R.y, R.z, F.x, F.y, F.z, U.x, U.y, U.z
    local hour = GetClockHours()
    local sky = (hour >= 21 or hour < 5) and NIGHT or (hour >= 20 or hour < 7) and DUSK or DAY
    local sr, sg, sb = sky[1] * 255, sky[2] * 255, sky[3] * 255
    local RIM, WALL, FLOOR = 'rim', 'wall', 'floor'
    if snowing() then
        RIM, WALL, FLOOR = 'rim_snow', 'wall_snow', 'floor_snow'
        sr, sg, sb = sr * SNOW_LIGHT[1], sg * SNOW_LIGHT[2], sb * SNOW_LIGHT[3]
    end
    local wr, wg, wb = WARM[1] * 255 * glow, WARM[2] * 255 * glow, WARM[3] * 255 * glow

    ---Position in the world and colour of a corner.
    local function place(p)
        p.now = now
        if not p.x then
            local r, f, h = p[1], p[2], p[3] + LIFT
            p.x, p.y, p.z = mx + rx * r + fx * f + ux * h, my + ry * r + fy * f + uy * h, mz + rz * r + fz * f + uz * h
        end
        local k, s = p[6], p[7]
        local red, green, blue = sr * s + wr * k, sg * s + wg * k, sb * s + wb * k
        p.r, p.g, p.b = red < 255.0 and red or 255.0, green < 255.0 and green or 255.0, blue < 255.0 and blue or 255.0
    end
    local function triangle(picture, a, b, c)
        if left <= 0 then return end
        left = left - 1
        if a.now ~= now then place(a) end
        if b.now ~= now then place(b) end
        if c.now ~= now then place(c) end
        if plain then
            if picture == RIM and c[5] == 1.0 then return end -- the crumbs need their picture
            return drawPlain(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z,
                math.floor((a.r + b.r + c.r) * 0.11), math.floor((a.g + b.g + c.g) * 0.08), math.floor((a.b + b.b + c.b) * 0.055), 255)
        end
        draw(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, a.r, a.g, a.b, 255, b.r, b.g, b.b, 255, c.r, c.g, c.b, 255,
            TXD, picture, a[4], a[5], 1.0, b[4], b[5], 1.0, c[4], c[5], 1.0)
    end

    local eye = GetFinalRenderedCamCoord()
    local ex, ey, ez = eye.x - mx, eye.y - my, eye.z - mz
    local er, ef, eh = ex * rx + ey * ry + ez * rz, ex * fx + ey * fy + ez * fz, ex * ux + ey * uy + ez * uz - LIFT
    local close = nearest and er * er + ef * ef + eh * eh < DETAIL_AT * DETAIL_AT
    local function towards(t)
        local a = t[1]
        return (er - a[1]) * t[4] + (ef - a[2]) * t[5] + (eh - a[3]) * t[6] > 0
    end
    local function solid(picture, faces)
        for i = 1, #faces do
            local t = faces[i]
            if towards(t) then triangle(picture, t[1], t[2], t[3]) end
        end
    end

    if not close then
        solid(FLOOR, hole.cover)
        return solid(RIM, hole.simple)
    elseif eh > 0.05 then
        -- the walls that face the camera, and the edges that can be in front of them, as lines
        local rim, near, far, nearR, nearF, nearC = hole.rim, {}, {}, {}, {}, {}
        for i = 1, SIDES do
            local a, b = rim[i], rim[i % SIDES + 1]
            local lr, lf = a[2] - b[2], b[1] - a[1]
            local lc = -lr * a[1] - lf * a[2]
            if lr * er + lf * ef + lc > 0 then
                far[#far + 1] = i
            else
                local n = #near + 1
                near[n], nearR[n], nearF[n], nearC[n] = 1 << i, lr, lf, lc
            end
        end
        local count, safeR, safeF = #near, hole.safe[1], hole.safe[2]
        ---Where something below the ground shows up on the surface, seen from the camera.
        local function seen(p)
            local q = p.seen
            if not q then
                q = { 0.0, 0.0, 0.0, p[4], p[5], p[6], p[7] }
                p.seen = q
            end
            if q.at ~= now then
                local t = eh / (eh - p[3])
                local r, f = er + (p[1] - er) * t, ef + (p[2] - ef) * t
                q.at, q[1], q[2], q.x = now, r, f, nil
                local beyond = 0
                local sr2, sf2 = r * safeR, f * safeF
                if sr2 * sr2 + sf2 * sf2 > 0.94 then -- the ellipse inside the outline needs no checking
                    for e = 1, count do
                        if nearR[e] * r + nearF[e] * f + nearC[e] < 0 then beyond = beyond | near[e] end
                    end
                end
                q.beyond = beyond
            end
            return q
        end
        local function sunk(picture, a, b, c)
            a, b, c = seen(a), seen(b), seen(c)
            if a.beyond & b.beyond & c.beyond ~= 0 then return end -- hidden by one of the nearest sides
            if a.beyond | b.beyond | c.beyond == 0 then return triangle(picture, a, b, c) end
            local points = clip({ a, b, c }, rim, a.beyond | b.beyond | c.beyond)
            for i = 2, #points - 1 do triangle(picture, points[1], points[i], points[i + 1]) end
        end
        local function below(picture, faces)
            for i = 1, #faces do
                local t = faces[i]
                if towards(t) then sunk(picture, t[1], t[2], t[3]) end
            end
        end

        solid(FLOOR, hole.cover) -- shadow behind it all, so no grass shows through the cracks
        for k = 1, #far do
            local a, b = hole.wall[far[k]], hole.wall[far[k] % SIDES + 1]
            for j = 1, #BANDS - 1 do
                sunk(WALL, b[j + 1], a[j + 1], a[j])
                sunk(WALL, b[j + 1], a[j], b[j])
            end
        end
        below(FLOOR, hole.floor)
        for k = 1, #hole.fallen do if left <= BANK then break end below(FLOOR, hole.fallen[k]) end
    end

    solid(FLOOR, hole.bed)
    for k = 1, #hole.risen do if left <= BANK then break end solid(FLOOR, hole.risen[k]) end

    -- the far side first, then the bank, then what lies in front of it
    local function clods(behind)
        for k = 1, #hole.clods do
            local clod = hole.clods[k]
            local hidden = (er - clod.at[1]) * clod.out[1] + (ef - clod.at[2]) * clod.out[2] < 0
            if hidden == behind then solid(FLOOR, clod.faces) end
        end
    end
    solid(RIM, hole.inner)
    solid(RIM, hole.outer)
    clods(true)
    clods(false)
end

return Hole
