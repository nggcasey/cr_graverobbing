--[[
    A hole that is not there. Scripts cannot cut the game's terrain, so this paints one on top of it:
    every wall and the floor are drawn where a real pit would show them from where the camera is.
    A bank of loose earth around the edge hides the seam. Players still walk over it as solid ground.

    Points are { right, forward, up } in metres from the middle of the plot, lined up with its slope.
]]
local Hole = {}

local SIDES, DEPTH = 14, 1.1
local LIFT = 0.035        -- above the grass, so small bumps do not poke through
local BANDS = { 0.0, 0.22, 0.5, 1.0 } -- the walls get darker further down
local EARTH, BANK = { 34, 24, 16 }, { 46, 34, 23 }

---Same grave, same shape, for every player.
local function noise(seed, i) return (math.sin(seed * 12.9898 + i * 78.233) * 43758.5453) % 1.0 end

---@param halfWide number half the coffin's width
---@param halfLong number half its length
function Hole.new(x, y, halfWide, halfLong)
    local hole = { edge = {}, crest = {}, foot = {}, shade = {} }
    local seed = math.floor(x * 10) % 97 + math.floor(y * 10) % 89
    for i = 1, SIDES do
        local angle = (i - 0.5) / SIDES * math.pi * 2
        local c, s = math.cos(angle), math.sin(angle)
        -- between an ellipse and a rectangle
        local function squared(v) return (v < 0 and -1 or 1) * math.abs(v) ^ 0.45 end
        local ox, oy = squared(c), squared(s)
        hole.edge[i] = { ox * (halfWide + 0.13), oy * (halfLong + 0.13) }
        local bank = 0.10 + noise(seed, i) * 0.08
        hole.crest[i] = { ox * (halfWide + 0.13 + bank), oy * (halfLong + 0.13 + bank), 0.05 + noise(seed, i + 40) * 0.07 }
        hole.foot[i] = { ox * (halfWide + 0.38 + bank), oy * (halfLong + 0.38 + bank) }
        hole.shade[i] = 0.75 + noise(seed, i + 80) * 0.5
    end
    return hole
end

---Cuts a polygon down to the inside of a convex outline that runs anticlockwise.
local function clip(points, outline, grow)
    for i = 1, #outline do
        local a, b = outline[i], outline[i % #outline + 1]
        local ax, ay, ex, ey = a[1] * grow, a[2] * grow, (b[1] - a[1]) * grow, (b[2] - a[2]) * grow
        local kept = {}
        for j = 1, #points do
            local p, q = points[j], points[j % #points + 1]
            local dp = ex * (p[2] - ay) - ey * (p[1] - ax)
            local dq = ex * (q[2] - ay) - ey * (q[1] - ax)
            if dp >= 0 then kept[#kept + 1] = p end
            if (dp > 0 and dq < 0) or (dp < 0 and dq > 0) then
                local t = dp / (dp - dq)
                kept[#kept + 1] = { p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t }
            end
        end
        points = kept
        if #points < 3 then return points end
    end
    return points
end

---@param scene table a surveyed grave: ground, right, forward, up
---@param size number 0 is untouched grass, 1 is fully dug
function Hole.draw(hole, scene, size)
    if size <= 0.02 then return end
    local middle = vec3(scene.data.x, scene.data.y, scene.ground)
    local right, forward, up = scene.right, scene.forward, scene.up
    local function world(p, height)
        local r, f, u = p[1], p[2], height + LIFT
        return middle.x + right.x * r + forward.x * f + up.x * u, middle.y + right.y * r + forward.y * f + up.y * u,
            middle.z + right.z * r + forward.z * f + up.z * u
    end
    -- painted colours ignore the light, so they follow the clock instead
    local hour = GetClockHours()
    local light = (hour >= 21 or hour < 5) and 1.0 or (hour >= 20 or hour < 7) and 1.5 or 2.4
    local function triangle(a, ha, b, hb, c, hc, colour, shade)
        local ax, ay, az = world(a, ha)
        local bx, by, bz = world(b, hb)
        local cx, cy, cz = world(c, hc)
        shade = shade * light
        DrawPoly(ax, ay, az, bx, by, bz, cx, cy, cz, math.floor(colour[1] * shade), math.floor(colour[2] * shade), math.floor(colour[3] * shade), 255)
    end

    local grow = 0.3 + 0.7 * size
    local eye = GetFinalRenderedCamCoord() - middle
    local function along(axis) return eye.x * axis.x + eye.y * axis.y + eye.z * axis.z end
    local er, ef, eu = along(right), along(forward), along(up) - LIFT

    if eu > 0.05 then
        local depth = DEPTH * size
        ---Where something below the ground shows up on the surface, seen from the camera.
        local function seen(p, down)
            local t = eu / (eu + down)
            return { er + (p[1] * grow - er) * t, ef + (p[2] * grow - ef) * t }
        end
        local function fill(points, shade)
            points = clip(points, hole.edge, grow)
            for i = 2, #points - 1 do triangle(points[1], 0.0, points[i], 0.0, points[i + 1], 0.0, EARTH, shade) end
        end

        local floor = {}
        for i = 1, SIDES do floor[i] = seen(hole.edge[i], depth) end
        fill(floor, 0.06)
        for i = 1, SIDES do
            local a, b = hole.edge[i], hole.edge[i % SIDES + 1]
            -- only the walls that face the camera
            if (b[1] - a[1]) * (ef - a[2] * grow) - (b[2] - a[2]) * (er - a[1] * grow) > 0 then
                for band = 1, #BANDS - 1 do
                    local top, bottom = BANDS[band] * depth, BANDS[band + 1] * depth
                    fill({ seen(b, bottom), seen(a, bottom), seen(a, top), seen(b, top) }, (1.0 - band * 0.29) * hole.shade[i])
                end
            end
        end
    end

    -- the far bank first, then the near one
    for pass = 1, 2 do
        for i = 1, SIDES do
            local n = i % SIDES + 1
            local function at(list, k) return { list[k][1] * grow, list[k][2] * grow } end
            local ci, cn = at(hole.crest, i), at(hole.crest, n)
            local hi, hn = hole.crest[i][3] * size, hole.crest[n][3] * size
            local other = at(pass == 1 and hole.edge or hole.foot, i)
            local otherN = at(pass == 1 and hole.edge or hole.foot, n)
            local low = pass == 1 and 0.0 or -LIFT - 0.02
            local shade = hole.shade[i] * (pass == 1 and 0.7 or 1.0)
            if pass == 1 then
                triangle(other, low, ci, hi, cn, hn, BANK, shade)
                triangle(other, low, cn, hn, otherN, low, BANK, shade * 0.9)
            else
                triangle(ci, hi, other, low, otherN, low, BANK, shade)
                triangle(ci, hi, otherN, low, cn, hn, BANK, shade * 0.9)
            end
        end
    end
end

return Hole
