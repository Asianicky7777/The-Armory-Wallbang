--=============================================================
-- The Armory :: Hybrid Wallbang (Matcha)
-- https://github.com/Asianicky7777/The-Armory-Wallbang
--
-- Path 1: memory_write to Hybrid ballistics struct (sig-scan)
-- Path 2: GC fallback (RaycastParams filter clearing)
-- Path 3: wall-aware aim assist (Drawing + WorldToScreen)
--
-- Requires: Matcha executor, Unsafe LuaU Execution ENABLED
-- Target:   The Armory (Hybrid build)
--=============================================================

local Players     = game:GetService("Players")
local RunService  = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

--=============================================================
-- CONFIG + PERSISTENCE  (Matcha file API: .cfg whitelisted)
--=============================================================
local CONFIG_FILE = "armory_wallbang.cfg"

local CFG = {
    wallbang    = true,
    pen_studs   = 2000,
    pen_float   = true,
    gc_fallback = true,
    aimassist   = false,
    aim_fov     = 150,
    aim_smooth  = 0.35,
    aim_visible = false,
    write_rate  = 0.25,
    max_fail    = 20,   -- consecutive failed writes before auto-disable
}

local function loadConfig()
    if not isfile(CONFIG_FILE) then return end
    local ok, data = pcall(readfile, CONFIG_FILE)
    if not ok or not data or data == "" then return end
    for line in data:gmatch("[^\n]+") do
        local k, v = line:match("^([%w_]+)=(.-)$")
        if k and CFG[k] ~= nil then
            if type(CFG[k]) == "boolean" then
                CFG[k] = (v == "true")
            elseif type(CFG[k]) == "number" then
                CFG[k] = tonumber(v) or CFG[k]
            else
                CFG[k] = v
            end
        end
    end
end

local function saveConfig()
    local out = {}
    for k, v in pairs(CFG) do
        out[#out+1] = k .. "=" .. tostring(v)
    end
    pcall(writefile, CONFIG_FILE, table.concat(out, "\n"))
end

loadConfig()

--=============================================================
-- UI
--=============================================================
local RUNTIME = { pen_ptr = nil, fails = 0, disabled = false }

local function setStatus(txt)
    if RUNTIME.statusLabel then
        pcall(function() RUNTIME.statusLabel:SetText(txt) end)
    end
end

UI.AddTab("Hybrid Wallbang", function(tab)
    local wb = tab:Section("Memory Wallbang", "Left")
    wb:Toggle("wallbang", "Enable Wallbang", CFG.wallbang)
    wb:SliderInt("pen_studs", "Penetration (studs)", 200, 10000, CFG.pen_studs)
    wb:Toggle("gc_fallback", "GC Fallback", CFG.gc_fallback)
    wb:Tip("Needs Unsafe LuaU. GC path is safety net.")

    wb:Button("Rescan Offset", function()
        RUNTIME.pen_ptr = nil
        RUNTIME.fails   = 0
        RUNTIME.disabled = false
        notify("Rescanning...", "Wallbang", 2)
    end)

    local statusSec = tab:Section("Status", "Left")
    statusSec:Text("Path: (scanning)")
    -- NOTE: Matcha UI doesn't expose a live-update Text handle in the
    -- docs. We keep the string update via a global + re-render if your
    -- Matcha build supports it; otherwise the notify() below is the
    -- source of truth.

    local aim = tab:Section("Aim Assist", "Right")
    aim:Toggle("aimassist", "Wall-Aware Aim", CFG.aimassist)
    aim:SliderInt("aim_fov", "FOV", 20, 800, CFG.aim_fov)
    aim:SliderFloat("aim_smooth", "Smooth", 0.05, 1.0, CFG.aim_smooth)
    aim:Toggle("aim_visible", "Require Visible", CFG.aim_visible)
end)

--=============================================================
-- BASE + SAFE READ
--=============================================================
local BASE = (function()
    local ok, b = pcall(getbase)
    if ok and b and b > 0 then return b end
    return nil
end)()

-- Early warning if Unsafe LuaU is OFF
if not BASE then
    notify("Unsafe LuaU disabled — memory path unavailable, GC only.",
           "Wallbang", 8)
end

local function rd(kind, addr)
    local ok, v = pcall(memory_read, kind, addr)
    if ok then return v end
    return nil
end

--=============================================================
-- SCAN (pointer-follow first, raw second)
--=============================================================
local function plausible(pen, spread, recoil, wid)
    return pen and spread and recoil and wid
       and pen > 0.1 and pen < 10000
       and spread >= 0 and spread < 0.5
       and recoil >= 0 and recoil < 5
       and wid >= 0 and wid < 4096
end

local function scan_pointer_follow()
    if not BASE then return nil end
    for addr = BASE, BASE + 0x2000000, 0x8 do
        local ptr = rd("uintptr_t", addr)
        if ptr and ptr > 0x10000 and ptr < 0x7FFFFFFFFFFF then
            local pen    = rd("float", ptr)
            local spread = rd("float", ptr + 4)
            local recoil = rd("float", ptr + 8)
            local wid    = rd("int",   ptr + 12)
            if plausible(pen, spread, recoil, wid) then
                return ptr
            end
        end
    end
    return nil
end

local function scan_raw()
    if not BASE then return nil end
    for addr = BASE, BASE + 0x2000000, 0x4 do
        local pen = rd("float", addr)
        if pen and pen > 0.1 and pen < 10000 then
            local spread = rd("float", addr + 4)
            local recoil = rd("float", addr + 8)
            local wid    = rd("int",   addr + 12)
            if plausible(pen, spread, recoil, wid) then
                return addr
            end
        end
    end
    return nil
end

local function resolve_ptr()
    if RUNTIME.pen_ptr then return true end
    local p = scan_pointer_follow() or scan_raw()
    if p then
        RUNTIME.pen_ptr = p
        RUNTIME.fails   = 0
        notify(string.format("Ballistics @ 0x%X", p), "Wallbang", 5)
        return true
    end
    return false
end

--=============================================================
-- WRITE + AUTO-DISABLE
--=============================================================
local function write_wallbang()
    if not CFG.wallbang or RUNTIME.disabled or not BASE then return false end
    if not resolve_ptr() then return false end

    local kind = CFG.pen_float and "float" or "int"
    local val  = CFG.pen_float and CFG.pen_studs or math.floor(CFG.pen_studs)

    local ok = pcall(memory_write, kind, RUNTIME.pen_ptr, val)
    if not ok then
        RUNTIME.pen_ptr = nil
        RUNTIME.fails   = RUNTIME.fails + 1
        if RUNTIME.fails >= CFG.max_fail then
            RUNTIME.disabled = true
            notify("Memory path disabled after " .. CFG.max_fail ..
                   " fails — GC fallback only.", "Wallbang", 8)
        end
        return false
    end
    RUNTIME.fails = 0
    return true
end

--=============================================================
-- GC FALLBACK  (widened key set + per-script filtering)
--=============================================================
local GC_KEYS = {
    "RaycastParams","raycastParams","FilterDescendantsInstances",
    "IgnoreWater","Penetration","penetration","PenetrationDepth",
    "WallPenetration","MaxPenetration","bulletPenetration",
    "bulletSpeed","BulletSpeed","Ballistics","ballistics",
}
local gcCache, gcDirty = nil, true

local function gc_apply()
    if not CFG.gc_fallback then return end
    if not gcCache or gcDirty then
        local ok, c = pcall(getgc, GC_KEYS)
        if ok then gcCache = c; gcDirty = false end
    end
    if not gcCache or #gcCache == 0 then return end
    pcall(applygc, gcCache, {
        FilterDescendantsInstances = {},
        IgnoreWater = false,
        Penetration       = CFG.pen_studs,
        penetration       = CFG.pen_studs,
        PenetrationDepth  = CFG.pen_studs,
        MaxPenetration    = CFG.pen_studs,
        WallPenetration   = CFG.pen_studs,
        bulletPenetration = CFG.pen_studs,
        BulletSpeed       = 100000,
        bulletSpeed       = 100000,
    })
end

--=============================================================
-- AIM ASSIST
--=============================================================
local aimLine = Drawing.new("Line")
aimLine.Visible, aimLine.Thickness, aimLine.Transparency = false, 1, 0.6
aimLine.Color = Color3.fromRGB(255, 80, 80)

local fovCircle = Drawing.new("Circle")
fovCircle.Visible, fovCircle.Thickness, fovCircle.NumSides = false, 1, 64
fovCircle.Transparency = 0.25
fovCircle.Color = Color3.fromRGB(255, 80, 80)

local function screenCenter()
    local cam = workspace.CurrentCamera
    if not cam then return Vector2.new(0,0) end
    local vp = cam.ViewportSize
    return Vector2.new(vp.X * 0.5, vp.Y * 0.5)
end

local function isVisible(part)
    local cam = workspace.CurrentCamera
    if not cam then return false end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { LocalPlayer.Character }
    local hit = workspace:Raycast(cam.CFrame.Position,
                                  part.Position - cam.CFrame.Position, params)
    return hit ~= nil and hit.Instance:IsDescendantOf(part.Parent)
end

local function pickTarget()
    local center = screenCenter()
    local best, bestD = nil, math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char = plr.Character
            local hrp  = char and char:FindFirstChild("HumanoidRootPart")
            local hum  = char and char:FindFirstChild("Humanoid")
            if hrp and hum and hum.Health > 0 then
                local sp, on = WorldToScreen(hrp.Position)
                if on then
                    local d = (sp - center).Magnitude
                    if d <= CFG.aim_fov and d < bestD then
                        if not CFG.aim_visible or isVisible(hrp) then
                            best, bestD = hrp, d
                        end
                    end
                end
            end
        end
    end
    return best
end

local function runAim()
    local center = screenCenter()
    if CFG.aimassist then
        fovCircle.Position, fovCircle.Radius, fovCircle.Visible = center, CFG.aim_fov, true
        local t = pickTarget()
        if t then
            local sp, on = WorldToScreen(t.Position)
            aimLine.From, aimLine.To, aimLine.Visible = center, sp, on
        else
            aimLine.Visible = false
        end
    else
        fovCircle.Visible, aimLine.Visible = false, false
    end
end

--=============================================================
-- LOOPS
--=============================================================
task.spawn(function()
    while true do
        pcall(write_wallbang)
        pcall(gc_apply)
        wait(CFG.write_rate)
        gcDirty = true
    end
end)

task.spawn(function()
    while true do
        pcall(runAim)
        wait(0.016)
    end
end)

task.spawn(function()
    while true do
        if not (LocalPlayer and LocalPlayer.Character) then
            pcall(function() LocalPlayer:WaitForChild("Character", 5) end)
        end
        wait(1)
    end
end)

-- Save config on exit-ish (best effort; Matcha has no unload event)
task.spawn(function()
    while true do
        wait(30)
        pcall(saveConfig)
    end
end)

notify("Armory Wallbang loaded", "Matcha", 4)
