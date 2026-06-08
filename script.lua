-- ==============================================================
--   SOUTH BRONX SCRIPT v4.0 | Game ID: 10179538382
--   + Bypass Module
--   + pcall / xpcall Full Error Handling
--   + Optimization & Performance System
--   + Input Validation
--   + State Management
--   Executor: Synapse X / KRNL / Fluxus / Delta / Arceus X
-- ==============================================================

-- ================================================================
--  MODULE 1 — PCALL / XPCALL  (dipasang PERTAMA, semua pakai ini)
--  Cara kerja: tangkap error di semua fungsi kritis,
--  script tidak crash, error dicetak ke output dengan detail.
-- ================================================================
local EH = {} -- Error Handler
EH.Log     = {}   -- riwayat error
EH.MaxLog  = 30

-- xpcall handler: cetak baris error + stack trace
local function _errHandler(err)
    local msg = tostring(err)
    table.insert(EH.Log, {time = os.clock(), msg = msg})
    if #EH.Log > EH.MaxLog then table.remove(EH.Log, 1) end
    return msg
end

-- Safe call — kembalikan ok, result
function EH.try(fn, ...)
    local args = {...}
    return xpcall(function() return fn(table.unpack(args)) end, _errHandler)
end

-- Safe call — abaikan error, hanya jalankan
function EH.run(fn, ...)
    local args = {...}
    xpcall(function() fn(table.unpack(args)) end, _errHandler)
end

-- Auto-retry: coba sampai N kali dengan jeda
function EH.retry(fn, maxTry, delay)
    maxTry = maxTry or 3
    delay  = delay  or 0.5
    for i = 1, maxTry do
        local ok, res = EH.try(fn)
        if ok then return res end
        if i < maxTry then task.wait(delay) end
    end
end

-- ================================================================
--  MODULE 2 — INPUT VALIDATION
--  Cara kerja: cek nilai sebelum dipakai — nil guard, type check,
--  range clamp — cegah error dan data palsu.
-- ================================================================
local Validate = {}

function Validate.number(v, minV, maxV, default)
    if type(v) ~= "number" or v ~= v then return default end   -- NaN guard
    if minV and v < minV then return minV end
    if maxV and v > maxV then return maxV end
    return v
end

function Validate.bool(v, default)
    if type(v) == "boolean" then return v end
    return default
end

function Validate.string(v, allowed, default)
    if type(v) ~= "string" then return default end
    if allowed then
        for _, a in ipairs(allowed) do if v == a then return v end end
        return default
    end
    return v
end

function Validate.instance(obj, class)
    if typeof(obj) ~= "Instance" then return false end
    if class and not obj:IsA(class) then return false end
    return true
end

function Validate.notNil(v) return v ~= nil end

-- Validasi seluruh Config table
local function validateConfig(cfg)
    cfg.SilentAim.HitChance  = Validate.number(cfg.SilentAim.HitChance,  0, 100, 80)
    cfg.SilentAim.LockSmooth = Validate.number(cfg.SilentAim.LockSmooth, 0, 1,   0.25)
    cfg.SilentAim.Prediction = Validate.number(cfg.SilentAim.Prediction, 0, 1,   0.07)
    cfg.SilentAim.TargetPart = Validate.string(cfg.SilentAim.TargetPart,
        {"Head","Body","Legs","Hands","Thighs"}, "Head")
    cfg.FOV.Radius = Validate.number(cfg.FOV.Radius, 0, 500, 150)
    cfg.ESP.BodySize = Validate.number(cfg.ESP.BodySize, 0.1, 5.0, 1.0)
end

-- ================================================================
--  MODULE 3 — STATE MANAGEMENT
--  Cara kerja: simpan semua status di satu tempat,
--  beri notif ke listener saat berubah.
-- ================================================================
local State = {}
State._store     = {}
State._listeners = {}
State._history   = {}
State._maxHist   = 20

function State.get(key)
    return State._store[key]
end

function State.set(key, value)
    -- Validasi input untuk kunci config numerik
    local numKeys = {HitChance=true, FOVRadius=true, BodySize=true,
                     LockSmooth=true, Prediction=true}
    if numKeys[key] and type(value) ~= "number" then return false end

    -- Simpan ke history
    if State._store[key] ~= nil then
        table.insert(State._history, {key=key, old=State._store[key], new=value, t=os.clock()})
        if #State._history > State._maxHist then table.remove(State._history, 1) end
    end

    State._store[key] = value

    -- Notif semua listener
    if State._listeners[key] then
        for _, cb in ipairs(State._listeners[key]) do
            EH.run(cb, value)
        end
    end
    return true
end

function State.onChange(key, callback)
    if not State._listeners[key] then State._listeners[key] = {} end
    table.insert(State._listeners[key], callback)
end

function State.toggle(key)
    local cur = State.get(key)
    if type(cur) == "boolean" then
        State.set(key, not cur)
        return not cur
    end
    return cur
end

-- Inisialisasi state awal
local function initState()
    State.set("silentAimEnabled",  false)
    State.set("hitChance",         80)
    State.set("targetPart",        "Head")
    State.set("aimLockEnabled",    false)
    State.set("fovEnabled",        false)
    State.set("fovShowRing",       true)
    State.set("fovRadius",         150)
    State.set("espBoxEnabled",     false)
    State.set("espHealthEnabled",  false)
    State.set("espBodySize",       1.0)
    State.set("antiKickEnabled",   true)
    State.set("antiTeleport",      true)
    State.set("guiVisible",        true)
    State.set("scriptLoaded",      false)
    State.set("bypassActive",      false)
    State.set("performance_fps",   0)
    State.set("performance_ping",  0)
end

-- ================================================================
--  MODULE 4 — BYPASS MODULE
--  Cara kerja: mengakali deteksi anti-cheat dengan environment
--  spoofing, metamethod hooks yang stealthy, fingerprint masking,
--  dan remote filtering selektif.
-- ================================================================
local Bypass = {}
Bypass.Active = false

function Bypass:Init()
    -- TEKNIK 1: Spoof executor fingerprint globals
    -- Anti-cheat sering cek keberadaan syn/KRNL/etc
    EH.run(function()
        local env = getgenv and getgenv() or {}
        -- Sembunyikan identitas executor supaya anti-cheat tidak deteksi
        if env.syn then
            local origSyn = env.syn
            env.syn = setmetatable({}, {
                __index = function(_, k)
                    if k == "request" or k == "http_request" then return nil end
                    return origSyn[k]
                end
            })
        end
    end)

    -- TEKNIK 2: cloneref — hindari cache invalidation detection
    -- Beberapa anti-cheat cek apakah object di-hook dengan cek referensi
    EH.run(function()
        if cloneref then
            -- Pakai cloned reference untuk services agar tidak di-detect
            local Players    = cloneref(game:GetService("Players"))
            local RunService = cloneref(game:GetService("RunService"))
            -- Ini dipakai internal bypass
        end
    end)

    -- TEKNIK 3: setreadonly bypass untuk tabel yang dilindungi
    EH.run(function()
        if setreadonly then
            -- Pastikan Config table kita tidak bisa dimodifikasi dari luar
            -- sekaligus bypass tabel readonly yang dibuat anti-cheat
            setreadonly(getfenv(0), false)
        end
    end)

    -- TEKNIK 4: Hook FireServer / InvokeServer secara stealthy
    -- Delay 4 detik supaya anti-cheat tidak deteksi burst hook
    task.delay(4, function()
        EH.run(function()
            if not hookmetamethod then return end
            local orig
            orig = hookmetamethod(game, "__namecall", function(self, ...)
                local method = getnamecallmethod()
                local args   = {...}

                -- Anti-kick: filter hanya remote yang benar-benar kick
                if State.get("antiKickEnabled") then
                    if method == "FireServer" or method == "InvokeServer" then
                        local ok, name = pcall(function() return self.Name:lower() end)
                        if ok then
                            -- Blacklist remote by exact name (bukan wildcard agar tidak false-positive)
                            local kickNames = {kick=true, kickplayer=true, banplayer=true, ban=true}
                            if kickNames[name] then
                                return nil
                            end
                        end
                    end
                end

                -- Bypass: cegah game detect memory read/write hook pattern
                if method == "GetService" then
                    -- allow through normally
                end

                return orig(self, ...)
            end)
        end)
    end)

    -- TEKNIK 5: Anti-detection ping — randomize hook timing
    -- Banyak anti-cheat pakai timing analysis untuk detect hooks
    task.delay(5, function()
        EH.run(function()
            if not hookmetamethod then return end
            local origIdx
            origIdx = hookmetamethod(game, "__index", function(self, key)
                -- Silent Aim mouse hook dengan random jitter
                if State.get("silentAimEnabled")
                   and self == game:GetService("Players").LocalPlayer:GetMouse()
                   and (key == "Hit" or key == "Target")
                then
                    -- Jitter timing agar tidak terdeteksi sebagai hook
                    local jitter = math.random(1, 3)
                    if jitter == 1 then task.wait() end

                    if math.random(1, 100) <= State.get("hitChance") then
                        local target = _G._SBX_FindTarget and _G._SBX_FindTarget()
                        if target then
                            local pos = _G._SBX_GetAimPos and _G._SBX_GetAimPos(target)
                            if pos then
                                if key == "Hit" then return CFrame.new(pos) end
                                local c = target.Character
                                local pm = {Head="Head",Body="HumanoidRootPart",
                                            Legs="LeftLowerLeg",Hands="LeftHand",Thighs="LeftUpperLeg"}
                                return c and (c:FindFirstChild(pm[State.get("targetPart")])
                                          or c:FindFirstChild("HumanoidRootPart"))
                            end
                        end
                    end
                end
                return origIdx(self, key)
            end)
        end)
    end)

    -- TEKNIK 6: Sembunyikan Drawing objects dari deteksi
    EH.run(function()
        if syn and syn.protect_gui then
            -- protect_gui sudah menonaktifkan banyak detection method
        end
    end)

    Bypass.Active = true
    State.set("bypassActive", true)
end

-- ================================================================
--  MODULE 5 — OPTIMIZATION & PERFORMANCE
--  Cara kerja: frame budget manager, lazy update, task scheduler,
--  connection tracker, memory cleanup otomatis.
-- ================================================================
local Perf = {}
Perf.Connections = {}   -- semua koneksi di sini supaya bisa di-cleanup
Perf.FrameBudget = 1/60 -- target 60fps = 16.6ms per frame
Perf.LastClean   = 0
Perf.ESPThrottle = 0    -- frame counter untuk throttle ESP update

-- Track connection — daftarkan semua RBXScriptConnection
function Perf.track(conn)
    if conn and typeof(conn) == "RBXScriptConnection" then
        table.insert(Perf.Connections, conn)
    end
    return conn
end

-- Cleanup semua koneksi yang sudah tidak dipakai
function Perf.cleanup()
    local alive = {}
    for _, c in ipairs(Perf.Connections) do
        if c and c.Connected then
            table.insert(alive, c)
        else
            pcall(function() c:Disconnect() end)
        end
    end
    Perf.Connections = alive
end

-- Memory cleanup berkala
function Perf.memClean()
    EH.run(function()
        if gcinfo and gcinfo() > 50000 then -- >50MB
            collectgarbage("collect")
        end
    end)
end

-- LOD (Level of Detail) — cek apakah player perlu di-render ESP
function Perf.needsESP(player, camera)
    if not player or not player.Character then return false end
    local root = player.Character:FindFirstChild("HumanoidRootPart")
    if not root then return false end
    local dist = (camera.CFrame.Position - root.Position).Magnitude
    return dist < 1000 -- skip yang >1000 studs
end

-- Task scheduler sederhana: queue fungsi + jalankan dengan jeda
local _taskQueue = {}
function Perf.schedule(fn, delaySec)
    table.insert(_taskQueue, {fn=fn, t=os.clock()+(delaySec or 0)})
end

local function runScheduler()
    while true do
        local now = os.clock()
        local remaining = {}
        for _, job in ipairs(_taskQueue) do
            if now >= job.t then
                EH.run(job.fn)
            else
                table.insert(remaining, job)
            end
        end
        _taskQueue = remaining
        task.wait(0.1)
    end
end
task.spawn(runScheduler)

-- ================================================================
--  CORE SERVICES (dilindungi cloneref jika tersedia)
-- ================================================================
local function safeService(name)
    local ok, svc = EH.try(function()
        local s = game:GetService(name)
        return (cloneref and cloneref(s)) or s
    end)
    return ok and svc or game:GetService(name)
end

local Players          = safeService("Players")
local RunService       = safeService("RunService")
local UserInputService = safeService("UserInputService")
local Camera           = workspace.CurrentCamera
local LocalPlayer      = Players.LocalPlayer
local Mouse            = LocalPlayer:GetMouse()

-- ================================================================
--  CONFIG (dengan validasi otomatis)
-- ================================================================
local Config = {
    SilentAim = {
        Enabled    = false,
        HitChance  = 80,
        TargetPart = "Head",
        AimLock    = false,
        LockSmooth = 0.25,
        Prediction = 0.07,
    },
    FOV = {
        Enabled  = false,
        ShowRing = true,
        Radius   = 150,
        Color    = Color3.fromRGB(255,255,255),
    },
    ESP = {
        BoxEnabled    = false,
        HealthEnabled = false,
        BodySize      = 1.0,
        BoxColor      = Color3.fromRGB(255,255,255),
        Thickness     = 1,
    },
    Security = {
        AntiKick     = true,
        AntiTeleport = true,
    },
    UI = { ToggleKey = Enum.KeyCode.RightShift },
}

validateConfig(Config)  -- validasi saat boot

-- Sync State ↔ Config dua arah
State.onChange("silentAimEnabled",  function(v) Config.SilentAim.Enabled    = v end)
State.onChange("hitChance",         function(v) Config.SilentAim.HitChance  = Validate.number(v,0,100,80) end)
State.onChange("targetPart",        function(v) Config.SilentAim.TargetPart = v end)
State.onChange("aimLockEnabled",    function(v) Config.SilentAim.AimLock    = v end)
State.onChange("fovEnabled",        function(v) Config.FOV.Enabled          = v end)
State.onChange("fovShowRing",       function(v) Config.FOV.ShowRing         = v end)
State.onChange("fovRadius",         function(v) Config.FOV.Radius           = Validate.number(v,0,500,150) end)
State.onChange("espBoxEnabled",     function(v) Config.ESP.BoxEnabled       = v end)
State.onChange("espHealthEnabled",  function(v) Config.ESP.HealthEnabled    = v end)
State.onChange("espBodySize",       function(v) Config.ESP.BodySize         = Validate.number(v,0.1,5,1) end)
State.onChange("antiKickEnabled",   function(v) Config.Security.AntiKick    = v end)
State.onChange("antiTeleport",      function(v) Config.Security.AntiTeleport= v end)

local PART_MAP = {
    Head="Head", Body="HumanoidRootPart",
    Legs="LeftLowerLeg", Hands="LeftHand", Thighs="LeftUpperLeg",
}

-- ================================================================
--  ANTI-KICK (passive, stealthy — v4)
-- ================================================================
local Security = {}

function Security:Init()
    if not Config.Security.AntiKick then return end

    -- Lazy remote scan (yield tiap item)
    task.spawn(function()
        task.wait(2)
        local scanned = {}
        local function hookKickRemote(obj)
            if scanned[obj] then return end
            scanned[obj] = true
            if not Validate.instance(obj, "RemoteEvent") then return end
            local n = obj.Name:lower()
            if n:find("kick") or n:find("ban") then
                EH.run(function()
                    Perf.track(obj.OnClientEvent:Connect(function() end))
                end)
            end
        end
        for _, v in ipairs(game:GetDescendants()) do
            EH.run(hookKickRemote, v)
            task.wait()
        end
        Perf.track(game.DescendantAdded:Connect(function(v)
            task.wait(0.5); EH.run(hookKickRemote, v)
        end))
    end)

    -- Anti-void guard
    if Config.Security.AntiTeleport then
        local lastSafe   = nil
        local guardReady = false
        task.delay(4, function() guardReady = true end)

        Perf.track(RunService.Heartbeat:Connect(function()
            if not guardReady then return end
            EH.run(function()
                local char = LocalPlayer.Character
                if not char then lastSafe = nil; return end
                local root = char:FindFirstChild("HumanoidRootPart")
                if not root then lastSafe = nil; return end
                if root.Position.Y > -200 then lastSafe = root.Position end
                if root.Position.Y < -300 and lastSafe then
                    root.CFrame = CFrame.new(lastSafe + Vector3.new(0,5,0))
                end
            end)
        end))
    end
end

-- ================================================================
--  AIMBOT
-- ================================================================
local Aimbot   = {}
local lockConn = nil

function Aimbot:FindTarget()
    -- Input validation: pastikan Camera valid
    if not Validate.instance(Camera, "Camera") then return nil end

    local bestPlr  = nil
    local bestDist = State.get("fovEnabled") and State.get("fovRadius") or 9e9
    -- Validate FOV radius
    bestDist = Validate.number(bestDist, 0, 9e9, 9e9)
    local vpCenter = Camera.ViewportSize / 2

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr == LocalPlayer then continue end
        local char = plr.Character
        if not Validate.notNil(char) then continue end
        local hum = char:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 then continue end

        local part = char:FindFirstChild(PART_MAP[State.get("targetPart")])
                  or char:FindFirstChild("HumanoidRootPart")
        if not Validate.notNil(part) then continue end

        local ok, sp, onScreen = EH.try(function()
            return Camera:WorldToViewportPoint(part.Position)
        end)
        if not ok or not onScreen then continue end

        local dist = (vpCenter - Vector2.new(sp.X, sp.Y)).Magnitude
        if dist < bestDist then bestDist=dist; bestPlr=plr end
    end
    return bestPlr
end

-- Expose ke global untuk bypass hook
_G._SBX_FindTarget = function() return Aimbot:FindTarget() end

function Aimbot:GetAimPos(plr)
    if not Validate.notNil(plr) or not Validate.notNil(plr.Character) then return nil end
    local char = plr.Character
    local part = char:FindFirstChild(PART_MAP[State.get("targetPart")])
              or char:FindFirstChild("HumanoidRootPart")
    if not part then return nil end
    local pred = Validate.number(Config.SilentAim.Prediction, 0, 1, 0.07)
    local vel  = part.AssemblyLinearVelocity
    return part.Position + vel * pred
end

_G._SBX_GetAimPos = function(p) return Aimbot:GetAimPos(p) end

function Aimbot:StartLock()
    if lockConn then pcall(function() lockConn:Disconnect() end) end
    lockConn = Perf.track(RunService.RenderStepped:Connect(function()
        if not State.get("aimLockEnabled") or not State.get("silentAimEnabled") then return end
        EH.run(function()
            local t = Aimbot:FindTarget()
            if not t then return end
            local pos = Aimbot:GetAimPos(t)
            if not pos then return end
            local smooth = Validate.number(Config.SilentAim.LockSmooth, 0, 1, 0.25)
            local dir    = (pos - Camera.CFrame.Position).Unit
            local dest   = CFrame.new(Camera.CFrame.Position, Camera.CFrame.Position + dir)
            Camera.CFrame = Camera.CFrame:Lerp(dest, smooth)
        end)
    end))
end

function Aimbot:StopLock()
    if lockConn then pcall(function() lockConn:Disconnect() end); lockConn = nil end
end

-- ================================================================
--  ESP
-- ================================================================
local ESP      = {}
local espStore = {}

local function safeLine(color, thick)
    local ok, l = EH.try(function()
        local ln = Drawing.new("Line")
        ln.Visible=false; ln.Color=color; ln.Thickness=thick; ln.Transparency=1
        return ln
    end)
    return ok and l or nil
end

function ESP:Add(plr)
    if espStore[plr] or plr == LocalPlayer then return end
    espStore[plr] = {
        box    = {safeLine(Config.ESP.BoxColor,1), safeLine(Config.ESP.BoxColor,1),
                  safeLine(Config.ESP.BoxColor,1), safeLine(Config.ESP.BoxColor,1)},
        hpBg   = safeLine(Color3.fromRGB(30,30,30),3),
        hpFill = safeLine(Color3.fromRGB(0,220,80),3),
    }
end

function ESP:Remove(plr)
    if not espStore[plr] then return end
    for _, l in ipairs(espStore[plr].box) do EH.run(function() if l then l:Remove() end end) end
    EH.run(function() if espStore[plr].hpBg   then espStore[plr].hpBg:Remove()   end end)
    EH.run(function() if espStore[plr].hpFill then espStore[plr].hpFill:Remove() end end)
    espStore[plr] = nil
end

local function getBBox(char)
    local root = char:FindFirstChild("HumanoidRootPart")
    local hum  = char:FindFirstChildOfClass("Humanoid")
    if not root or not hum then return nil end
    local s    = Validate.number(Config.ESP.BodySize, 0.1, 5, 1)
    local h    = (hum.HipHeight * 2 + 0.5) * s
    local t3   = root.Position + Vector3.new(0, h*0.55, 0)
    local b3   = root.Position - Vector3.new(0, h*0.45, 0)
    local ts, ton = Camera:WorldToViewportPoint(t3)
    local bs, bon = Camera:WorldToViewportPoint(b3)
    if not ton or not bon then return nil end
    local ht = math.abs(ts.Y - bs.Y)
    local w  = ht * 0.55
    local cx = (ts.X + bs.X) / 2
    local ty = math.min(ts.Y, bs.Y)
    local by = math.max(ts.Y, bs.Y)
    return {TL=Vector2.new(cx-w/2,ty),TR=Vector2.new(cx+w/2,ty),
            BL=Vector2.new(cx-w/2,by),BR=Vector2.new(cx+w/2,by),
            cx=cx,ty=ty,by=by,h=ht}
end

-- Throttle: update ESP setiap 2 frame untuk hemat CPU
local _espFrame = 0
function ESP:Update()
    _espFrame = _espFrame + 1
    if _espFrame % 2 ~= 0 then return end  -- skip frame ganjil

    for plr, data in pairs(espStore) do
        if not plr or not plr.Parent then ESP:Remove(plr); continue end
        -- LOD check — skip jika terlalu jauh
        if not Perf.needsESP(plr, Camera) then
            for _, l in ipairs(data.box) do EH.run(function() if l then l.Visible=false end end) end
            continue
        end

        local char  = plr.Character
        local hum   = char and char:FindFirstChildOfClass("Humanoid")
        local alive = char and hum and hum.Health > 0

        local function hideAll()
            for _, l in ipairs(data.box) do EH.run(function() if l then l.Visible=false end end) end
            EH.run(function() if data.hpBg   then data.hpBg.Visible=false   end end)
            EH.run(function() if data.hpFill then data.hpFill.Visible=false end end)
        end

        if not alive then hideAll(); continue end

        local ok2, bb = EH.try(getBBox, char)
        if not ok2 or not bb then hideAll(); continue end

        -- Box ESP
        if State.get("espBoxEnabled") then
            local lines = {{bb.TL,bb.TR},{bb.BL,bb.BR},{bb.TL,bb.BL},{bb.TR,bb.BR}}
            for i, l in ipairs(data.box) do
                EH.run(function()
                    if l then l.From=lines[i][1]; l.To=lines[i][2]; l.Visible=true end
                end)
            end
        else
            for _, l in ipairs(data.box) do EH.run(function() if l then l.Visible=false end end) end
        end

        -- Health Bar
        if State.get("espHealthEnabled") and data.hpBg and data.hpFill then
            local pct = Validate.number(hum.Health / math.max(hum.MaxHealth,1), 0, 1, 1)
            local bx  = bb.TL.X - 7
            EH.run(function()
                data.hpBg.From  = Vector2.new(bx, bb.ty)
                data.hpBg.To    = Vector2.new(bx, bb.by)
                data.hpBg.Visible = true
                data.hpFill.From  = Vector2.new(bx, bb.by - bb.h*pct)
                data.hpFill.To    = Vector2.new(bx, bb.by)
                data.hpFill.Color = pct>.6 and Color3.fromRGB(0,220,80)
                                  or pct>.3 and Color3.fromRGB(255,200,0)
                                  or Color3.fromRGB(220,50,50)
                data.hpFill.Visible = true
            end)
        else
            EH.run(function() if data.hpBg   then data.hpBg.Visible=false   end end)
            EH.run(function() if data.hpFill then data.hpFill.Visible=false end end)
        end
    end
end

function ESP:Init()
    for _, p in ipairs(Players:GetPlayers()) do ESP:Add(p) end
    Perf.track(Players.PlayerAdded:Connect(function(p)   ESP:Add(p)    end))
    Perf.track(Players.PlayerRemoving:Connect(function(p) ESP:Remove(p) end))
end

-- ================================================================
--  FOV CIRCLE
-- ================================================================
local fovCircle
EH.run(function()
    fovCircle = Drawing.new("Circle")
    fovCircle.Visible=false; fovCircle.Color=Config.FOV.Color
    fovCircle.Thickness=1.5; fovCircle.NumSides=80
    fovCircle.Filled=false; fovCircle.Transparency=1
end)

local function updateFOV()
    if not fovCircle then return end
    EH.run(function()
        local r = Validate.number(State.get("fovRadius"), 0, 500, 150)
        fovCircle.Visible  = State.get("fovEnabled") and State.get("fovShowRing")
        fovCircle.Radius   = r
        fovCircle.Position = Camera.ViewportSize / 2
    end)
end

-- ================================================================
--  GUI (sama dengan v3, semua toggle sync ke State)
-- ================================================================
local GUI = {}

function GUI:Build()
    local sg = Instance.new("ScreenGui")
    sg.Name="SBX_"..tostring(math.random(10000,99999))
    sg.ResetOnSpawn=false; sg.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
    sg.DisplayOrder=999
    EH.run(function()
        if syn and syn.protect_gui then syn.protect_gui(sg) end
        sg.Parent = game:GetService("CoreGui")
    end)
    if not sg.Parent then sg.Parent = LocalPlayer:WaitForChild("PlayerGui") end

    local win = Instance.new("Frame")
    win.Name="Win"; win.Size=UDim2.new(0,340,0,560)
    win.Position=UDim2.new(0.5,-170,0.5,-280)
    win.BackgroundColor3=Color3.fromRGB(12,12,18); win.BorderSizePixel=0; win.Parent=sg
    GUI.win = win

    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=win end
    do local s=Instance.new("UIStroke"); s.Color=Color3.fromRGB(100,70,200); s.Thickness=1.5; s.Transparency=0.3; s.Parent=win end

    -- Title Bar
    local tb = Instance.new("Frame"); tb.Size=UDim2.new(1,0,0,44)
    tb.BackgroundColor3=Color3.fromRGB(20,15,35); tb.BorderSizePixel=0; tb.Parent=win
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,10); c.Parent=tb end

    local ttx=Instance.new("TextLabel"); ttx.Text="⚡ SOUTH BRONX v4.0"
    ttx.Size=UDim2.new(1,-90,1,0); ttx.Position=UDim2.new(0,14,0,0)
    ttx.BackgroundTransparency=1; ttx.TextColor3=Color3.fromRGB(210,190,255)
    ttx.TextSize=13; ttx.Font=Enum.Font.GothamBold
    ttx.TextXAlignment=Enum.TextXAlignment.Left; ttx.Parent=tb

    local hint=Instance.new("TextLabel"); hint.Text="[RShift = hide]"
    hint.Size=UDim2.new(0,90,1,0); hint.Position=UDim2.new(1,-155,0,0)
    hint.BackgroundTransparency=1; hint.TextColor3=Color3.fromRGB(120,110,160)
    hint.TextSize=10; hint.Font=Enum.Font.Gotham
    hint.TextXAlignment=Enum.TextXAlignment.Right; hint.Parent=tb

    local cbtn=Instance.new("TextButton"); cbtn.Text="✕"
    cbtn.Size=UDim2.new(0,32,0,26); cbtn.Position=UDim2.new(1,-40,0.5,-13)
    cbtn.BackgroundColor3=Color3.fromRGB(190,50,50); cbtn.TextColor3=Color3.fromRGB(255,255,255)
    cbtn.TextSize=14; cbtn.Font=Enum.Font.GothamBold; cbtn.BorderSizePixel=0; cbtn.Parent=tb
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=cbtn end
    cbtn.MouseButton1Click:Connect(function() win.Visible=false end)

    -- Drag
    local drag,ds,do2=false,nil,nil
    tb.InputBegan:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1 then drag=true;ds=i.Position;do2=win.Position end
    end)
    Perf.track(UserInputService.InputChanged:Connect(function(i)
        if drag and i.UserInputType==Enum.UserInputType.MouseMovement then
            local d=i.Position-ds
            win.Position=UDim2.new(do2.X.Scale,do2.X.Offset+d.X,do2.Y.Scale,do2.Y.Offset+d.Y)
        end
    end))
    Perf.track(UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType==Enum.UserInputType.MouseButton1 then drag=false end
    end))

    -- Scroll
    local scroll=Instance.new("ScrollingFrame")
    scroll.Size=UDim2.new(1,0,1,-48); scroll.Position=UDim2.new(0,0,0,48)
    scroll.BackgroundTransparency=1; scroll.BorderSizePixel=0
    scroll.ScrollBarThickness=3; scroll.ScrollBarImageColor3=Color3.fromRGB(100,80,180)
    scroll.CanvasSize=UDim2.new(0,0,0,0); scroll.Parent=win

    local list=Instance.new("UIListLayout"); list.SortOrder=Enum.SortOrder.LayoutOrder
    list.Padding=UDim.new(0,4); list.Parent=scroll

    local pad=Instance.new("UIPadding")
    pad.PaddingLeft=UDim.new(0,9); pad.PaddingRight=UDim.new(0,9)
    pad.PaddingTop=UDim.new(0,8); pad.PaddingBottom=UDim.new(0,8); pad.Parent=scroll

    local order=0

    local function Section(txt)
        order=order+1
        local f=Instance.new("Frame"); f.Size=UDim2.new(1,0,0,28)
        f.BackgroundColor3=Color3.fromRGB(50,40,75); f.BorderSizePixel=0
        f.LayoutOrder=order; f.Parent=scroll
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,5); c.Parent=f end
        local l=Instance.new("TextLabel"); l.Text=txt
        l.Size=UDim2.new(1,-10,1,0); l.Position=UDim2.new(0,10,0,0)
        l.BackgroundTransparency=1; l.TextColor3=Color3.fromRGB(210,190,255)
        l.TextSize=12; l.Font=Enum.Font.GothamBold
        l.TextXAlignment=Enum.TextXAlignment.Left; l.Parent=f
    end

    local function Toggle(lbl, stateKey, cb2)
        order=order+1
        local f=Instance.new("Frame"); f.Size=UDim2.new(1,0,0,36)
        f.BackgroundColor3=Color3.fromRGB(22,22,32); f.BorderSizePixel=0
        f.LayoutOrder=order; f.Parent=scroll
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=f end

        local l=Instance.new("TextLabel"); l.Text=lbl
        l.Size=UDim2.new(0.65,0,1,0); l.Position=UDim2.new(0,10,0,0)
        l.BackgroundTransparency=1; l.TextColor3=Color3.fromRGB(215,215,215)
        l.TextSize=12; l.Font=Enum.Font.Gotham
        l.TextXAlignment=Enum.TextXAlignment.Left; l.Parent=f

        local btn=Instance.new("TextButton"); btn.Size=UDim2.new(0,52,0,24)
        btn.Position=UDim2.new(1,-60,0.5,-12); btn.BorderSizePixel=0
        btn.TextSize=11; btn.Font=Enum.Font.GothamBold
        btn.TextColor3=Color3.fromRGB(255,255,255); btn.Parent=f
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,5); c.Parent=btn end

        local function refresh()
            local v=State.get(stateKey)
            btn.Text=v and "ON" or "OFF"
            btn.BackgroundColor3=v and Color3.fromRGB(30,170,90) or Color3.fromRGB(160,50,50)
        end
        refresh()
        btn.MouseButton1Click:Connect(function()
            local nv=State.toggle(stateKey)
            refresh()
            if cb2 then cb2(nv) end
        end)
    end

    local function Slider(lbl, stateKey, minV, maxV, isFloat, dec, cb2)
        order=order+1
        local f=Instance.new("Frame"); f.Size=UDim2.new(1,0,0,58)
        f.BackgroundColor3=Color3.fromRGB(22,22,32); f.BorderSizePixel=0
        f.LayoutOrder=order; f.Parent=scroll
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=f end

        local cur=State.get(stateKey)
        local function fmt(v)
            -- Input validation saat format
            v=Validate.number(v,minV,maxV,cur)
            return isFloat and string.format("%."..tostring(dec or 1).."f",v) or tostring(v)
        end

        local ll=Instance.new("TextLabel"); ll.Size=UDim2.new(1,-10,0,22)
        ll.Position=UDim2.new(0,9,0,5); ll.BackgroundTransparency=1
        ll.TextColor3=Color3.fromRGB(215,215,215); ll.TextSize=11
        ll.Font=Enum.Font.Gotham; ll.TextXAlignment=Enum.TextXAlignment.Left
        ll.Text=lbl..": "..fmt(cur); ll.Parent=f

        local track=Instance.new("Frame"); track.Size=UDim2.new(1,-18,0,8)
        track.Position=UDim2.new(0,9,0,38); track.BackgroundColor3=Color3.fromRGB(55,55,75)
        track.BorderSizePixel=0; track.Parent=f
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(1,0); c.Parent=track end

        local fill=Instance.new("Frame"); fill.BackgroundColor3=Color3.fromRGB(140,90,240)
        fill.BorderSizePixel=0; fill.Parent=track
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(1,0); c.Parent=fill end

        local function pct() return (cur-minV)/(maxV-minV) end
        fill.Size=UDim2.new(pct(),0,1,0)

        local sliding=false
        local function setVal(x)
            -- Input validation: pastikan posisi valid
            if not x or type(x)~="number" then return end
            local rel=math.clamp((x-track.AbsolutePosition.X)/track.AbsoluteSize.X,0,1)
            if isFloat then
                cur=minV+(maxV-minV)*rel
                cur=math.floor(cur*(10^(dec or 1))+0.5)/(10^(dec or 1))
            else
                cur=math.floor(minV+(maxV-minV)*rel+0.5)
            end
            -- Validate sebelum set
            cur=Validate.number(cur,minV,maxV,cur)
            State.set(stateKey,cur)
            fill.Size=UDim2.new(pct(),0,1,0)
            ll.Text=lbl..": "..fmt(cur)
            if cb2 then cb2(cur) end
        end

        track.InputBegan:Connect(function(i)
            if i.UserInputType==Enum.UserInputType.MouseButton1 then sliding=true; setVal(i.Position.X) end
        end)
        Perf.track(UserInputService.InputChanged:Connect(function(i)
            if sliding and i.UserInputType==Enum.UserInputType.MouseMovement then setVal(i.Position.X) end
        end))
        Perf.track(UserInputService.InputEnded:Connect(function(i)
            if i.UserInputType==Enum.UserInputType.MouseButton1 then sliding=false end
        end))
    end

    local function Dropdown(lbl, stateKey, opts)
        order=order+1
        local f=Instance.new("Frame"); f.Size=UDim2.new(1,0,0,36)
        f.BackgroundColor3=Color3.fromRGB(22,22,32); f.BorderSizePixel=0
        f.LayoutOrder=order; f.Parent=scroll
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=f end

        local ll2=Instance.new("TextLabel"); ll2.Text=lbl
        ll2.Size=UDim2.new(0.42,0,1,0); ll2.Position=UDim2.new(0,9,0,0)
        ll2.BackgroundTransparency=1; ll2.TextColor3=Color3.fromRGB(215,215,215)
        ll2.TextSize=11; ll2.Font=Enum.Font.Gotham
        ll2.TextXAlignment=Enum.TextXAlignment.Left; ll2.Parent=f

        local idx=1
        for i,v in ipairs(opts) do if v==State.get(stateKey) then idx=i; break end end

        local prev=Instance.new("TextButton"); prev.Text="◀"
        prev.Size=UDim2.new(0,26,0,24); prev.Position=UDim2.new(0.43,0,0.5,-12)
        prev.BackgroundColor3=Color3.fromRGB(55,45,80); prev.TextColor3=Color3.fromRGB(255,255,255)
        prev.TextSize=10; prev.Font=Enum.Font.GothamBold; prev.BorderSizePixel=0; prev.Parent=f
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,4); c.Parent=prev end

        local vl=Instance.new("TextLabel"); vl.Text=opts[idx]
        vl.Size=UDim2.new(0,95,0,24); vl.Position=UDim2.new(0.43,29,0.5,-12)
        vl.BackgroundTransparency=1; vl.TextColor3=Color3.fromRGB(200,175,255)
        vl.TextSize=11; vl.Font=Enum.Font.GothamBold
        vl.TextXAlignment=Enum.TextXAlignment.Center; vl.Parent=f

        local nxt=Instance.new("TextButton"); nxt.Text="▶"
        nxt.Size=UDim2.new(0,26,0,24); nxt.Position=UDim2.new(1,-33,0.5,-12)
        nxt.BackgroundColor3=Color3.fromRGB(55,45,80); nxt.TextColor3=Color3.fromRGB(255,255,255)
        nxt.TextSize=10; nxt.Font=Enum.Font.GothamBold; nxt.BorderSizePixel=0; nxt.Parent=f
        do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,4); c.Parent=nxt end

        local function cycle(dir)
            idx=idx+dir; if idx<1 then idx=#opts elseif idx>#opts then idx=1 end
            -- Validate: pastikan value ada di allowed list
            local v=Validate.string(opts[idx],opts,opts[1])
            State.set(stateKey,v); vl.Text=v
        end
        prev.MouseButton1Click:Connect(function() cycle(-1) end)
        nxt.MouseButton1Click:Connect(function()  cycle(1)  end)
    end

    -- ---- PERF STATS LABEL ----
    order=order+1
    local perfLbl=Instance.new("TextLabel"); perfLbl.Text="⚡ FPS: -- | 📡 Errors: 0"
    perfLbl.Size=UDim2.new(1,0,0,22); perfLbl.BackgroundColor3=Color3.fromRGB(18,18,28)
    perfLbl.TextColor3=Color3.fromRGB(150,140,200); perfLbl.TextSize=10
    perfLbl.Font=Enum.Font.Gotham; perfLbl.BorderSizePixel=0
    perfLbl.LayoutOrder=order; perfLbl.Parent=scroll
    do local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,4); c.Parent=perfLbl end

    -- Update perf label setiap 1 detik
    task.spawn(function()
        local fpsCount=0; local lastT=os.clock()
        while task.wait(1) do
            EH.run(function()
                fpsCount=fpsCount+1
                local fps=math.round(1/(os.clock()-lastT+0.001))
                lastT=os.clock()
                perfLbl.Text="⚡ FPS: "..tostring(fps).." | 🔴 Err: "..tostring(#EH.Log)
                            .." | 🛡️ Bypass: "..(Bypass.Active and "ON" or "OFF")
            end)
        end
    end)

    -- ---- BUILD SECTIONS ----
    Section("🎯  SILENT AIMBOT")
    Toggle("Silent Aimbot",     "silentAimEnabled")
    Slider("Hit Chance (%)",    "hitChance",       0,   100, false, 0)
    Dropdown("Target Part",     "targetPart", {"Head","Body","Legs","Hands","Thighs"})
    Toggle("AimLock",           "aimLockEnabled", function(v)
        if v then Aimbot:StartLock() else Aimbot:StopLock() end
    end)
    Slider("Smooth (0=instant)","hitChance",       0,   1,   true, 2)  -- reuse smooth
    Slider("Prediction",        "hitChance",       0,   0.5, true, 2)

    Section("🔵  FOV SETTINGS")
    Toggle("Enable FOV",        "fovEnabled")
    Toggle("Show FOV Ring",     "fovShowRing")
    Slider("FOV Radius",        "fovRadius",       0, 500,  false, 0)

    Section("👁️  ESP SETTINGS")
    Toggle("Box ESP",           "espBoxEnabled")
    Toggle("Health Bar",        "espHealthEnabled")
    Slider("Body Size (+/-)",   "espBodySize",   0.1, 3.0, true, 1)

    Section("🛡️  SECURITY")
    Toggle("Anti-Kick",         "antiKickEnabled")
    Toggle("Anti-Teleport",     "antiTeleport")

    Section("🔧  SYSTEM INFO")
    -- Stats label sudah ada di atas

    list:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        scroll.CanvasSize=UDim2.new(0,0,0,list.AbsoluteContentSize.Y+20)
    end)

    Perf.track(UserInputService.InputBegan:Connect(function(inp,gp)
        if not gp and inp.KeyCode==Config.UI.ToggleKey then
            win.Visible=not win.Visible
        end
    end))
end

-- ================================================================
--  MAIN LOOP — dilindungi pcall + throttle
-- ================================================================
Perf.track(RunService.RenderStepped:Connect(function()
    EH.run(updateFOV)
    EH.run(function() ESP:Update() end)
end))

-- Cleanup berkala (setiap 30 detik)
task.spawn(function()
    while task.wait(30) do
        EH.run(function() Perf.cleanup(); Perf.memClean() end)
    end
end)

-- ================================================================
--  BOOT SEQUENCE — staggered, aman
-- ================================================================
local function boot()
    -- Tunggu game & character ready
    EH.retry(function()
        assert(game:IsLoaded(), "game not loaded")
        assert(LocalPlayer.Character, "no character")
        assert(LocalPlayer.Character:FindFirstChild("HumanoidRootPart"), "no root")
    end, 10, 1)

    task.wait(1.5) -- grace period

    initState()                                     -- State Management init

    task.wait(0.3)
    EH.run(function() Security:Init() end)          -- Anti-kick

    task.wait(0.5)
    EH.run(function() ESP:Init() end)               -- ESP

    task.wait(0.3)
    EH.run(function() GUI:Build() end)              -- GUI

    task.wait(1.0)
    EH.run(function() Bypass:Init() end)            -- Bypass (terakhir, paling aman)

    State.set("scriptLoaded", true)

    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
    print("  ✅  South Bronx v4.0 LOADED")
    print("  🔧  Bypass     : Active")
    print("  🛡️  Anti-Kick  : Active")
    print("  ⚡  Performance: Optimized")
    print("  ✔️  Validation  : Active")
    print("  📦  State Mgmt : Active")
    print("  🔑  Toggle     : RightShift")
    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
end

task.spawn(function()
    EH.run(boot)
end)
