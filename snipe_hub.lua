-- Luau (Velocity executor), file: snipe_hub.lua, target: Snipe For Animals (place 134649509355224)
-- Client menu over the remote surface mapped in the audit report. Every feature sends the same
-- payload the game's own client sends. Server handlers are not in the dump, so results depend on
-- how much the server re-validates. RightShift shows / hides the window. UNLOAD removes everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G

if env.SnipeHub and type(env.SnipeHub) == "table" and type(env.SnipeHub.unload) == "function" then
    pcall(env.SnipeHub.unload)
end

-- ============================================================================
-- Theme
-- ============================================================================

local C = {
    bg        = Color3.fromRGB(12, 15, 21),
    card      = Color3.fromRGB(23, 29, 39),
    rail      = Color3.fromRGB(14, 18, 25),
    railHover = Color3.fromRGB(24, 30, 41),
    input     = Color3.fromRGB(11, 14, 20),
    stroke    = Color3.fromRGB(42, 51, 67),
    accent    = Color3.fromRGB(255, 184, 28),
    accentHov = Color3.fromRGB(255, 202, 76),
    orange    = Color3.fromRGB(255, 122, 26),
    text      = Color3.fromRGB(240, 243, 248),
    muted     = Color3.fromRGB(139, 148, 164),
    dim       = Color3.fromRGB(92, 101, 118),
    green     = Color3.fromRGB(61, 220, 132),
    red       = Color3.fromRGB(255, 96, 102),
    trackOff  = Color3.fromRGB(46, 55, 70),
    btn       = Color3.fromRGB(34, 43, 58),
    btnHover  = Color3.fromRGB(46, 57, 76),
    dark      = Color3.fromRGB(14, 15, 18),
}

local F = {
    regular = Enum.Font.Gotham,
    medium  = Enum.Font.GothamSemibold,
    bold    = Enum.Font.GothamBold,
    black   = Enum.Font.GothamBlack,
    mono    = Enum.Font.Code,
}

-- ============================================================================
-- Remote access + status
-- ============================================================================

local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)

local function getRemote(name)
    if not remotesFolder then
        return nil
    end
    local r = remotesFolder:FindFirstChild(name)
    if r and (r:IsA("RemoteEvent") or r:IsA("RemoteFunction")) then
        return r
    end
    return nil
end

local statusLabel
local statusDot
local statusCount = 0

local function status(text, kind)
    if not statusLabel then
        return
    end
    statusCount = statusCount + 1
    local ok = pcall(function()
        statusLabel.Text = string.format("[%s]  %s", os.date("%H:%M:%S"), tostring(text))
        if kind == "err" then
            statusDot.BackgroundColor3 = C.red
        elseif kind == "ok" then
            statusDot.BackgroundColor3 = C.green
        else
            statusDot.BackgroundColor3 = C.accent
        end
    end)
    if not ok then
        -- never let a status paint break a firing loop
    end
end

local function fire(name, ...)
    local r = getRemote(name)
    if not r or not r:IsA("RemoteEvent") then
        status(name .. " is not available on this server", "err")
        return false
    end
    local args = table.pack(...)
    local ok, err = pcall(function()
        r:FireServer(table.unpack(args, 1, args.n))
    end)
    if not ok then
        status(name .. " failed: " .. tostring(err), "err")
    end
    return ok
end

-- ============================================================================
-- State + parsing helpers
-- ============================================================================

local running = true
local toggles = {}
local ui = {}

local state = {
    -- HerdShoot
    herdShoot = false,
    herdAll = false,
    herdScope = true,
    herdInterval = 0.12,
    herdCounter = 0,
    -- HerdWatch
    herdWatch = false,
    watchInterval = 0.5,
    watchStages = {},
    watchSent = 0,
    -- AFK
    afkBoost = false,
    afkInterval = 0.3,
    afkCount = 0,
    afkAuto = false,
    afkLevel = 1,
    afkMax = 10,
    afkAutoInterval = 1.0,
    -- GunGameHit
    gunHit = false,
    gunInterval = 0.08,
    gunSeq = 0,
    -- GoblinKingShot
    kingHit = false,
    kingInterval = 0.2,
    kingSeq = 0,
    -- GoldMine
    meltAuto = false,
    meltInterval = 0.5,
    meltCount = 0,
    meltNames = {},
    warpId = 1,
    -- FreeChestClaim
    freeChest = false,
    chestInterval = 2.0,
    chestSent = 0,
}

local function toNumber(text, fallback, minValue, maxValue)
    local n = tonumber(text)
    if not n then
        return fallback
    end
    if minValue and n < minValue then n = minValue end
    if maxValue and n > maxValue then n = maxValue end
    return n
end

local function toLevel(text, fallback, minValue, maxValue)
    local n = toNumber(text, fallback, minValue, maxValue)
    return math.floor(n + 0.5)
end

local function parseNames(text)
    local out, seen = {}, {}
    for token in string.gmatch(text or "", "[^,]+") do
        local name = string.match(token, "^%s*(.-)%s*$")
        if name and name ~= "" and not seen[name] then
            seen[name] = true
            table.insert(out, name)
        end
    end
    return out
end

local function parseStages(text)
    local out, seen = {}, {}
    for token in string.gmatch(text or "", "[^,]+") do
        local n = tonumber(token)
        if n then
            n = math.floor(n)
            if n >= 1 and n <= 20 and not seen[n] then
                seen[n] = true
                table.insert(out, n)
            end
        end
    end
    table.sort(out)
    return out
end

local function getRoot()
    local char = LocalPlayer.Character
    if not char then
        return nil, nil
    end
    return char, char:FindFirstChild("HumanoidRootPart")
end

local ALL_STAGES = {}
for i = 1, 20 do
    ALL_STAGES[i] = tostring(i)
end
ALL_STAGES = table.concat(ALL_STAGES, ",")
state.watchStages = parseStages(ALL_STAGES)

-- ============================================================================
-- Target discovery
-- ============================================================================

local herdCache = { at = 0, list = {} }

local function scanHerds()
    local list, seen = {}, {}

    local function collect(container)
        local ok, desc = pcall(function()
            return container:GetDescendants()
        end)
        if not ok then
            return
        end
        for _, d in ipairs(desc) do
            if d:IsA("Model") and not seen[d] then
                local id = d:GetAttribute("HerdId")
                if id ~= nil then
                    local ok2, pos = pcall(function()
                        return d:GetPivot().Position
                    end)
                    if ok2 and pos then
                        seen[d] = true
                        table.insert(list, { id = id, model = d, pos = pos, name = d.Name })
                    end
                end
            end
        end
    end

    local view = workspace:FindFirstChild("HerdView")
    if view then
        collect(view)
    end
    if #list == 0 then
        collect(workspace)
    end
    return list
end

local function liveHerds(force)
    local now = os.clock()
    if force or now - herdCache.at > 0.4 then
        herdCache.at = now
        herdCache.list = scanHerds()
    end
    local list = {}
    for _, h in ipairs(herdCache.list) do
        if h.model and h.model.Parent ~= nil then
            table.insert(list, h)
        end
    end
    local _, hrp = getRoot()
    if hrp then
        local origin = hrp.Position
        table.sort(list, function(a, b)
            return (a.pos - origin).Magnitude < (b.pos - origin).Magnitude
        end)
    end
    return list
end

local function liveMobs()
    local out = {}
    local folder = workspace:FindFirstChild("GunGameMobs")
    if not folder then
        return out
    end
    local ok, desc = pcall(function()
        return folder:GetDescendants()
    end)
    if not ok then
        return out
    end
    for _, m in ipairs(desc) do
        if m:IsA("Model") then
            local id = m:GetAttribute("GunGameMob")
            if id ~= nil and m:GetAttribute("Dead") ~= true and m.Parent ~= nil then
                local ok2, cf = pcall(function()
                    return m:GetPivot()
                end)
                table.insert(out, { id = id, model = m, pos = ok2 and cf and cf.Position or nil })
            end
        end
    end
    return out
end

local function cameraAim(targetPos)
    local cam = workspace.CurrentCamera
    if cam then
        local camPos = cam.CFrame.Position
        if targetPos then
            local delta = targetPos - camPos
            if delta.Magnitude > 0.01 then
                return delta.Unit
            end
        end
        return cam.CFrame.LookVector
    end
    local _, hrp = getRoot()
    if hrp then
        return hrp.CFrame.LookVector
    end
    return Vector3.new(0, 0, -1)
end

-- ============================================================================
-- Feature engines
-- ============================================================================

-- HerdShoot (audit F1) : (herdId, scopeOn, tostring(counter))
local function fireHerd(h, scope)
    state.herdCounter = state.herdCounter + 1
    return fire("HerdShoot", h.id, scope and true or false, tostring(state.herdCounter))
end

local function fireHerdOnce()
    local list = liveHerds(true)
    if #list == 0 then
        status("No model with a HerdId attribute is in view", "err")
        return
    end
    local h = list[1]
    if fireHerd(h, state.herdScope) then
        status(("HerdShoot -> %s | HerdId=%s | shot %d"):format(tostring(h.name), tostring(h.id), state.herdCounter), "ok")
    end
end

local function setHerdShoot(on)
    state.herdRun = (state.herdRun or 0) + 1
    local token = state.herdRun
    state.herdShoot = on and true or false
    if not on then
        return
    end
    status("HerdShoot armed")
    task.spawn(function()
        local ticks = 0
        while running and state.herdShoot and state.herdRun == token do
            ticks = ticks + 1
            local list = liveHerds()
            if #list > 0 then
                local targets = list
                if not state.herdAll then
                    targets = { list[1] }
                end
                local sent = 0
                for _, h in ipairs(targets) do
                    if fireHerd(h, state.herdScope) then
                        sent = sent + 1
                    end
                end
                if ticks % 6 == 1 then
                    local label = state.herdAll and ("all " .. tostring(sent)) or tostring(list[1].name)
                    status(("HerdShoot -> %s | shots %d"):format(label, state.herdCounter))
                    if toggles.herdShoot then
                        toggles.herdShoot.setDesc(("Live: %s | total shots %d"):format(label, state.herdCounter))
                    end
                end
            elseif ticks % 12 == 1 then
                status("HerdShoot: no herd in view, waiting")
            end
            task.wait(state.herdInterval)
        end
    end)
end

-- HerdWatch (audit F5) : stage-list array
local function sendWatchOnce()
    local stages = state.watchStages
    if #stages == 0 then
        status("HerdWatch: stage list is empty", "err")
        return
    end
    if fire("HerdWatch", stages) then
        state.watchSent = state.watchSent + 1
        status(("HerdWatch -> {%s}"):format(table.concat(stages, ",")), "ok")
    end
end

local function setHerdWatch(on)
    state.herdWatchRun = (state.herdWatchRun or 0) + 1
    local token = state.herdWatchRun
    state.herdWatch = on and true or false
    if not on then
        return
    end
    status("HerdWatch armed")
    task.spawn(function()
        local ticks = 0
        while running and state.herdWatch and state.herdWatchRun == token do
            local stages = state.watchStages
            if #stages > 0 then
                if fire("HerdWatch", stages) then
                    state.watchSent = state.watchSent + 1
                    ticks = ticks + 1
                    if ticks % 5 == 1 then
                        status(("HerdWatch -> %d stage(s) | sent %d"):format(#stages, state.watchSent))
                        if toggles.herdWatch then
                            toggles.herdWatch.setDesc(("Live: %d stage(s) | sent %d"):format(#stages, state.watchSent))
                        end
                    end
                end
            else
                status("HerdWatch: stage list is empty", "err")
                task.wait(0.5)
            end
            task.wait(state.watchInterval)
        end
    end)
end

-- AfkBoost (audit F7) : tostring(counter)
local function setAfkBoost(on)
    state.afkRun = (state.afkRun or 0) + 1
    local token = state.afkRun
    state.afkBoost = on and true or false
    if not on then
        return
    end
    status("AfkBoost armed")
    task.spawn(function()
        local ticks = 0
        while running and state.afkBoost and state.afkRun == token do
            local nextCount = state.afkCount + 1
            if fire("AfkBoost", tostring(nextCount)) then
                state.afkCount = nextCount
                ticks = ticks + 1
                if ticks % 10 == 1 then
                    status(("AfkBoost -> %d"):format(state.afkCount))
                    if toggles.afkBoost then
                        toggles.afkBoost.setDesc(("Live: sent counter %d"):format(state.afkCount))
                    end
                end
            end
            task.wait(state.afkInterval)
        end
    end)
end

local function fireAfkUpgradeOnce()
    if fire("AfkUpgrade", state.afkLevel) then
        status(("AfkUpgrade -> level %d"):format(state.afkLevel), "ok")
    end
end

-- Auto upgrade walks AfkUpgrade(level) from state.afkLevel up to state.afkMax.
local function setAfkAuto(on)
    state.afkAutoRun = (state.afkAutoRun or 0) + 1
    local token = state.afkAutoRun
    state.afkAuto = on and true or false
    if not on then
        return
    end
    status("AfkUpgrade auto armed")
    task.spawn(function()
        local lvl = state.afkLevel
        while running and state.afkAuto and state.afkAutoRun == token and lvl <= state.afkMax do
            if fire("AfkUpgrade", lvl) then
                status(("AfkUpgrade -> level %d"):format(lvl))
                if toggles.afkAuto then
                    toggles.afkAuto.setDesc(("Live: sent level %d / %d"):format(lvl, state.afkMax))
                end
                lvl = lvl + 1
                state.afkLevel = lvl
                if ui.afkLevel then
                    ui.afkLevel.box.Text = tostring(lvl)
                end
            end
            task.wait(state.afkAutoInterval)
        end
        if state.afkAuto and state.afkAutoRun == token then
            state.afkAuto = false
            if toggles.afkAuto then
                toggles.afkAuto.set(false, true)
                toggles.afkAuto.resetDesc()
            end
            status(("AfkUpgrade: finished up to level %d"):format(state.afkMax), "ok")
        end
    end)
end

-- GunGameHit (audit F2) : (LookVector, mobIdList, flag, nil, tostring(seq))
local function fireGunOnce()
    local mobs = liveMobs()
    if #mobs == 0 then
        status("GunGameHit: no live GunGameMobs found", "err")
        return 0
    end
    local ids = {}
    for i, m in ipairs(mobs) do
        ids[i] = m.id
    end
    state.gunSeq = state.gunSeq + 1
    fire("GunGameHit", cameraAim(mobs[1].pos), ids, nil, nil, tostring(state.gunSeq))
    return #ids
end

local function setGunHit(on)
    state.gunRun = (state.gunRun or 0) + 1
    local token = state.gunRun
    state.gunHit = on and true or false
    if not on then
        return
    end
    status("GunGameHit armed")
    task.spawn(function()
        local ticks = 0
        while running and state.gunHit and state.gunRun == token do
            ticks = ticks + 1
            local mobs = liveMobs()
            if #mobs > 0 then
                local ids = {}
                for i, m in ipairs(mobs) do
                    ids[i] = m.id
                end
                state.gunSeq = state.gunSeq + 1
                fire("GunGameHit", cameraAim(mobs[1].pos), ids, nil, nil, tostring(state.gunSeq))
                if ticks % 10 == 1 then
                    status(("GunGameHit -> %d mob(s) | seq %d"):format(#ids, state.gunSeq))
                    if toggles.gunHit then
                        toggles.gunHit.setDesc(("Live: %d mob(s) | shots %d"):format(#ids, state.gunSeq))
                    end
                end
            elseif ticks % 20 == 1 then
                status("GunGameHit: no live GunGameMobs found")
                if toggles.gunHit then
                    toggles.gunHit.setDesc("Waiting for GunGameMobs in workspace")
                end
            end
            task.wait(state.gunInterval)
        end
    end)
end

-- GoblinKingShot (audit F3) : (counter, LookVector, "King", nil, impactPosition)
local function fireKingHit()
    local cam = workspace.CurrentCamera
    local char = LocalPlayer.Character
    local head = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))
    if not cam or not head then
        status("GoblinKingShot: no camera or character", "err")
        return false
    end
    local camPos = cam.CFrame.Position
    local look = cam.CFrame.LookVector
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { char }
    local hit = workspace:Raycast(camPos, look * 4000, params)
    local point = hit and hit.Position or (camPos + look * 300)
    local origin = head.Position
    local delta = point - origin
    local dist = math.max(delta.Magnitude, 1)
    local dir = delta.Unit
    state.kingSeq = state.kingSeq + 1
    local ok = fire("GoblinKingShot", state.kingSeq, dir, "King", nil, origin + dir * dist)
    if ok then
        status(("GoblinKingShot -> seq %d | kind King | %d studs"):format(state.kingSeq, math.floor(dist)))
    end
    return ok
end

local function setKingHit(on)
    state.kingRun = (state.kingRun or 0) + 1
    local token = state.kingRun
    state.kingHit = on and true or false
    if not on then
        return
    end
    status("GoblinKingShot armed (King)")
    task.spawn(function()
        while running and state.kingHit and state.kingRun == token do
            fireKingHit()
            task.wait(state.kingInterval)
        end
    end)
end

-- GoldMineMelt (audit F4) : ("heat", name, bool) | ("done", name)
local function defaultMeltNames()
    local names, seen = {}, {}
    local function add(n)
        if n and n ~= "" and not seen[n] then
            seen[n] = true
            table.insert(names, n)
        end
    end
    local gm = workspace:FindFirstChild("GoldMine")
    local markers = gm and gm:FindFirstChild("Markers")
    if markers then
        for _, d in ipairs(markers:GetChildren()) do
            if string.match(d.Name, "^Spike_%d+$") then
                add(d.Name)
            end
        end
    end
    if #names == 0 then
        for i = 1, 40 do
            add(string.format("Spike_%02d", i))
        end
    end
    table.sort(names)
    add("Gate")
    return names
end

local function sendMeltAll(action, value)
    local names = state.meltNames
    if #names == 0 then
        status("GoldMineMelt: names list is empty", "err")
        return
    end
    local sent = 0
    for _, n in ipairs(names) do
        local ok
        if action == "done" then
            ok = fire("GoldMineMelt", "done", n)
        else
            ok = fire("GoldMineMelt", action, n, value)
        end
        if ok then
            sent = sent + 1
        end
    end
    local label = action
    if action == "heat" then
        label = value and "heat ON" or "heat OFF"
    end
    status(("GoldMineMelt -> %s x%d"):format(label, sent), "ok")
end

local function setMeltAuto(on)
    state.meltRun = (state.meltRun or 0) + 1
    local token = state.meltRun
    state.meltAuto = on and true or false
    if not on then
        return
    end
    status("GoldMineMelt auto armed")
    task.spawn(function()
        local ticks = 0
        while running and state.meltAuto and state.meltRun == token do
            local names = state.meltNames
            if #names > 0 then
                local sent = 0
                for _, n in ipairs(names) do
                    if fire("GoldMineMelt", "done", n) then
                        sent = sent + 1
                    end
                end
                state.meltCount = state.meltCount + 1
                ticks = ticks + 1
                if ticks % 4 == 1 then
                    status(("GoldMineMelt -> done x%d | cycle %d"):format(sent, state.meltCount))
                    if toggles.meltAuto then
                        toggles.meltAuto.setDesc(("Live: %d name(s)/tick | cycles %d"):format(sent, state.meltCount))
                    end
                end
            else
                status("Melt: names list is empty", "err")
                task.wait(0.5)
            end
            task.wait(state.meltInterval)
        end
    end)
end

-- FreeChestClaim (audit F7)
local function fireChestOnce()
    if fire("FreeChestClaim") then
        state.chestSent = state.chestSent + 1
        status(("FreeChestClaim sent | session total %d"):format(state.chestSent), "ok")
    end
end

local function setChest(on)
    state.chestRun = (state.chestRun or 0) + 1
    local token = state.chestRun
    state.freeChest = on and true or false
    if not on then
        return
    end
    status("FreeChestClaim auto armed")
    task.spawn(function()
        while running and state.freeChest and state.chestRun == token do
            if fire("FreeChestClaim") then
                state.chestSent = state.chestSent + 1
                status(("FreeChestClaim sent | session total %d"):format(state.chestSent))
                if toggles.freeChest then
                    toggles.freeChest.setDesc(("Live: session sends %d"):format(state.chestSent))
                end
            end
            task.wait(state.chestInterval)
        end
    end)
end

-- ============================================================================
-- UI primitives
-- ============================================================================

local function make(className, props, parent)
    local inst = Instance.new(className)
    for k, v in pairs(props or {}) do
        inst[k] = v
    end
    if parent then
        inst.Parent = parent
    end
    return inst
end

local function round(inst, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = inst
    return c
end

local function border(inst, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or C.stroke
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = inst
    return s
end

-- A card row: title (left, top), description (left, bottom), control pinned right.
-- Returns frame, titleLabel, descLabel. The control should reserve (rightWidth + 24) px.
local function makeRow(parent, opts)
    local rw = opts.rightWidth or 56
    local h = opts.height or 54
    local f = make("Frame", {
        Size = UDim2.new(1, 0, 0, h),
        BackgroundColor3 = C.card,
        BorderSizePixel = 0,
    }, parent)
    round(f, 8)
    border(f, C.stroke, 1, 0.5)
    local title = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 9),
        Size = UDim2.new(1, -(24 + rw), 0, 18),
        Font = F.medium,
        TextSize = 14,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = opts.title or "",
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, f)
    local desc = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 28),
        Size = UDim2.new(1, -(24 + rw), 0, 16),
        Font = F.regular,
        TextSize = 12,
        TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = opts.desc or "",
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, f)
    return f, title, desc
end

-- Button pinned to the right edge of a row. AnchorPoint is (1, 0.5).
local function attachButton(parentFrame, width, text, primary, onClick)
    local btn = make("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Size = UDim2.fromOffset(width, 30),
        BackgroundColor3 = primary and C.accent or C.btn,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = F.bold,
        TextSize = 13,
        TextColor3 = primary and C.dark or C.text,
        Text = text,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, parentFrame)
    round(btn, 8)
    if not primary then
        border(btn, C.stroke, 1, 0)
    end
    btn.MouseEnter:Connect(function()
        TweenService:Create(btn, TweenInfo.new(0.1), {
            BackgroundColor3 = primary and C.accentHov or C.btnHover,
        }):Play()
    end)
    btn.MouseLeave:Connect(function()
        TweenService:Create(btn, TweenInfo.new(0.1), {
            BackgroundColor3 = primary and C.accent or C.btn,
        }):Play()
    end)
    btn.Activated:Connect(function()
        if onClick then
            local ok, err = pcall(onClick)
            if not ok then
                status("button error: " .. tostring(err), "err")
            end
        end
    end)
    return btn
end

local function newToggle(parent, opts)
    local f, title, desc = makeRow(parent, {
        title = opts.title,
        desc = opts.desc,
        rightWidth = 62,
        height = opts.height,
    })
    local track = make("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(46, 24),
        BackgroundColor3 = C.trackOff,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
    }, f)
    round(track, 12)
    local knob = make("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 3, 0.5, 0),
        Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
    }, track)
    round(knob, 9)

    local ctrl = { frame = f, title = title, desc = desc, button = track, on = false }

    local function paint(animate)
        local pos = ctrl.on and UDim2.new(1, -21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
        local col = ctrl.on and C.accent or C.trackOff
        if animate then
            TweenService:Create(knob, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = pos }):Play()
            TweenService:Create(track, TweenInfo.new(0.14), { BackgroundColor3 = col }):Play()
        else
            knob.Position = pos
            track.BackgroundColor3 = col
        end
    end

    function ctrl.set(value, silent)
        value = value and true or false
        if ctrl.on == value then
            return
        end
        ctrl.on = value
        paint(true)
        if not silent and opts.onChange then
            local ok, err = pcall(opts.onChange, value)
            if not ok then
                status("toggle error: " .. tostring(err), "err")
            end
        end
    end

    function ctrl.get()
        return ctrl.on
    end

    function ctrl.setDesc(text)
        desc.Text = text or opts.desc or ""
    end

    function ctrl.resetDesc()
        desc.Text = opts.desc or ""
    end

    track.Activated:Connect(function()
        ctrl.set(not ctrl.on)
    end)

    if opts.default then
        ctrl.on = true
    end
    paint(false)
    return ctrl
end

local function newButton(parent, opts)
    local w = opts.width or 132
    local f, title, desc = makeRow(parent, {
        title = opts.title,
        desc = opts.desc,
        rightWidth = w + 24,
        height = opts.height,
    })
    local btn = attachButton(f, w, opts.text or "Run", opts.primary, opts.onClick)
    btn.Position = UDim2.new(1, -12, 0.5, 0)
    return { frame = f, title = title, desc = desc, button = btn }
end

local function newButtons(parent, opts)
    local list = opts.buttons
    local n = #list
    local bw = opts.buttonWidth or 76
    local gap = 6
    local rightW = n * bw + (n - 1) * gap + 24
    local f, title, desc = makeRow(parent, {
        title = opts.title,
        desc = opts.desc,
        rightWidth = rightW,
        height = opts.height,
    })
    for i, b in ipairs(list) do
        local btn = attachButton(f, bw, b.text, b.primary, b.onClick)
        btn.Position = UDim2.new(1, -(12 + (n - i) * (bw + gap)), 0.5, 0)
    end
    return { frame = f, title = title, desc = desc }
end

local function styleBox(box, opts)
    box.BackgroundColor3 = C.input
    box.BorderSizePixel = 0
    box.Font = F.mono
    box.TextSize = 14
    box.TextColor3 = C.text
    box.PlaceholderText = opts.placeholder or ""
    box.PlaceholderColor3 = C.dim
    box.Text = opts.default or ""
    box.ClearTextOnFocus = false
    box.TextXAlignment = opts.align or Enum.TextXAlignment.Center
    box.ClipsDescendants = true
    round(box, 8)
    local st = border(box, C.stroke, 1, 0)
    box.Focused:Connect(function()
        st.Color = C.accent
    end)
    box.FocusLost:Connect(function()
        st.Color = C.stroke
        if opts.onCommit then
            local ok, err = pcall(opts.onCommit, box.Text)
            if not ok then
                status("input error: " .. tostring(err), "err")
            end
        end
    end)
    box:GetPropertyChangedSignal("Text"):Connect(function()
        if opts.onChanged then
            local ok, err = pcall(opts.onChanged, box.Text)
            if not ok then
                status("input error: " .. tostring(err), "err")
            end
        end
    end)
end

local function newInput(parent, opts)
    local w = opts.width or 92
    local f, title, desc = makeRow(parent, {
        title = opts.title,
        desc = opts.desc,
        rightWidth = w + 24,
        height = opts.height,
    })
    local box = Instance.new("TextBox")
    box.AnchorPoint = Vector2.new(1, 0.5)
    box.Position = UDim2.new(1, -12, 0.5, 0)
    box.Size = UDim2.fromOffset(w, 30)
    styleBox(box, opts)
    box.Parent = f
    return { frame = f, title = title, desc = desc, box = box }
end

local function newInputButton(parent, opts)
    local iw = opts.width or 76
    local bw = opts.buttonWidth or 74
    local rightW = iw + bw + 8 + 24
    local f, title, desc = makeRow(parent, {
        title = opts.title,
        desc = opts.desc,
        rightWidth = rightW,
        height = opts.height,
    })
    local box = Instance.new("TextBox")
    box.AnchorPoint = Vector2.new(1, 0.5)
    box.Position = UDim2.new(1, -(12 + bw + 8), 0.5, 0)
    box.Size = UDim2.fromOffset(iw, 30)
    styleBox(box, opts)
    box.Parent = f
    local btn = attachButton(f, bw, opts.text or "Send", opts.primary, function()
        if opts.onClick then
            opts.onClick(box.Text)
        end
    end)
    btn.Position = UDim2.new(1, -12, 0.5, 0)
    return { frame = f, title = title, desc = desc, box = box, button = btn }
end

local function sectionHeader(page, title, subtitle, order)
    local holder = Instance.new("Frame")
    holder.BackgroundTransparency = 1
    holder.BorderSizePixel = 0
    holder.Size = UDim2.new(1, 0, 0, subtitle and 44 or 26)
    holder.LayoutOrder = order
    holder.Parent = page
    make("TextLabel", {
        Parent = holder,
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(2, 8),
        Size = UDim2.new(1, -4, 0, 16),
        Font = F.bold,
        TextSize = 12,
        TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = string.upper(title),
    })
    if subtitle then
        make("TextLabel", {
            Parent = holder,
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(2, 24),
            Size = UDim2.new(1, -4, 0, 16),
            Font = F.regular,
            TextSize = 12,
            TextColor3 = C.muted,
            TextXAlignment = Enum.TextXAlignment.Left,
            Text = subtitle,
            TextTruncate = Enum.TextTruncate.AtEnd,
        })
    end
    return holder
end

local function noteCard(page, order, height)
    local f = make("Frame", {
        Size = UDim2.new(1, 0, 0, height or 88),
        BackgroundColor3 = C.card,
        BorderSizePixel = 0,
        LayoutOrder = order,
    }, page)
    round(f, 8)
    border(f, C.stroke, 1, 0.5)
    local label = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 9),
        Size = UDim2.new(1, -24, 1, -18),
        Font = F.regular,
        TextSize = 12,
        TextColor3 = C.muted,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Text = "",
    }, f)
    return { frame = f, label = label }
end

-- ============================================================================
-- Window chrome
-- ============================================================================

local connections = {}
local gui
local win
local unload
local api = {}

do
    local host
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then
            host = h
        end
    end
    if not host then
        local ok, h = pcall(function()
            return game:GetService("CoreGui")
        end)
        if ok and h then
            host = h
        end
    end
    if not host then
        host = LocalPlayer:WaitForChild("PlayerGui")
    end
    gui = Instance.new("ScreenGui")
    gui.Name = "SnipeHubUI"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 1000
    gui.Parent = host
end

local WIN_W, WIN_H = 660, 470
local TB_H, STATUS_H, RAIL_W = 48, 28, 140

win = make("Frame", {
    Name = "Window",
    Parent = gui,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(WIN_W, WIN_H),
    BackgroundColor3 = C.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
})
round(win, 14)
border(win, C.stroke, 1, 0.2)

unload = function()
    running = false
    state.herdShoot, state.herdWatch, state.afkBoost, state.afkAuto = false, false, false, false
    state.gunHit, state.kingHit, state.meltAuto, state.freeChest = false, false, false, false
    state.herdRun = (state.herdRun or 0) + 1
    state.herdWatchRun = (state.herdWatchRun or 0) + 1
    state.afkRun = (state.afkRun or 0) + 1
    state.afkAutoRun = (state.afkAutoRun or 0) + 1
    state.gunRun = (state.gunRun or 0) + 1
    state.kingRun = (state.kingRun or 0) + 1
    state.meltRun = (state.meltRun or 0) + 1
    state.chestRun = (state.chestRun or 0) + 1
    for _, c in ipairs(connections) do
        pcall(function()
            c:Disconnect()
        end)
    end
    if gui then
        pcall(function()
            gui:Destroy()
        end)
    end
    gui = nil
    if env.SnipeHub == api then
        env.SnipeHub = nil
    end
end

-- Title bar ----------------------------------------------------------------

local titlebar = make("Frame", {
    Name = "TitleBar",
    Parent = win,
    Size = UDim2.new(1, 0, 0, TB_H),
    BackgroundColor3 = Color3.fromRGB(23, 28, 39),
    BorderSizePixel = 0,
    ClipsDescendants = true,
    Active = true,
})
local titleGrad = Instance.new("UIGradient")
titleGrad.Color = ColorSequence.new(Color3.fromRGB(28, 34, 48), Color3.fromRGB(17, 21, 30))
titleGrad.Rotation = 20
titleGrad.Parent = titlebar

local accentLine = make("Frame", {
    Parent = titlebar,
    Position = UDim2.new(0, 0, 1, -2),
    Size = UDim2.new(1, 0, 0, 2),
    BackgroundColor3 = C.accent,
    BorderSizePixel = 0,
})
local accentGrad = Instance.new("UIGradient")
accentGrad.Color = ColorSequence.new(C.accent, C.orange)
accentGrad.Parent = accentLine

local icon = make("Frame", {
    Parent = titlebar,
    Position = UDim2.fromOffset(18, 19),
    Size = UDim2.fromOffset(10, 10),
    BackgroundColor3 = C.accent,
    BorderSizePixel = 0,
    Active = true,
})
round(icon, 3)
local iconGrad = Instance.new("UIGradient")
iconGrad.Color = ColorSequence.new(C.accent, C.orange)
iconGrad.Rotation = 45
iconGrad.Parent = icon

local titleLabel = make("TextLabel", {
    Parent = titlebar,
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(38, 0),
    Size = UDim2.fromOffset(110, TB_H),
    Font = F.black,
    TextSize = 17,
    TextColor3 = C.text,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "SNIPE HUB",
    Active = true,
})

local subLabel = make("TextLabel", {
    Parent = titlebar,
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(152, 0),
    Size = UDim2.fromOffset(360, TB_H),
    Font = F.regular,
    TextSize = 12,
    TextColor3 = C.muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "Snipe For Animals  |  place 134649509355224",
    TextTruncate = Enum.TextTruncate.AtEnd,
    Active = true,
})

local unloadBtn = attachButton(titlebar, 72, "UNLOAD", false, function()
    unload()
end)
unloadBtn.Position = UDim2.new(1, -48, 0.5, 0)
unloadBtn.TextSize = 11

local closeBtn = make("TextButton", {
    Parent = titlebar,
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -10, 0.5, 0),
    Size = UDim2.fromOffset(28, 28),
    BackgroundColor3 = Color3.fromRGB(32, 39, 52),
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = F.bold,
    TextSize = 15,
    TextColor3 = C.muted,
    Text = "x",
})
round(closeBtn, 8)
closeBtn.MouseEnter:Connect(function()
    TweenService:Create(closeBtn, TweenInfo.new(0.1), {
        BackgroundColor3 = Color3.fromRGB(122, 34, 40),
        TextColor3 = C.text,
    }):Play()
end)
closeBtn.MouseLeave:Connect(function()
    TweenService:Create(closeBtn, TweenInfo.new(0.1), {
        BackgroundColor3 = Color3.fromRGB(32, 39, 52),
        TextColor3 = C.muted,
    }):Play()
end)
closeBtn.Activated:Connect(function()
    win.Visible = false
end)

-- Drag by the title bar
local dragging = false
local dragStart, startPos
local function bindDrag(g)
    g.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = win.Position
            local endConn
            endConn = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    if endConn then
                        pcall(function()
                            endConn:Disconnect()
                        end)
                    end
                end
            end)
        end
    end)
end
bindDrag(titlebar)
bindDrag(icon)
bindDrag(titleLabel)
bindDrag(subLabel)

table.insert(connections, UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        win.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end))

table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if input.KeyCode == Enum.KeyCode.RightShift then
        win.Visible = not win.Visible
    end
end))

-- Rail, content host, status bar ---------------------------------------------

local rail = make("Frame", {
    Parent = win,
    Position = UDim2.fromOffset(0, TB_H),
    Size = UDim2.new(0, RAIL_W, 1, -(TB_H + STATUS_H)),
    BackgroundColor3 = C.rail,
    BorderSizePixel = 0,
})
local railPad = Instance.new("UIPadding")
railPad.PaddingLeft = UDim.new(0, 10)
railPad.PaddingRight = UDim.new(0, 10)
railPad.PaddingTop = UDim.new(0, 12)
railPad.Parent = rail
local railList = Instance.new("UIListLayout")
railList.Padding = UDim.new(0, 6)
railList.SortOrder = Enum.SortOrder.LayoutOrder
railList.Parent = rail

make("TextLabel", {
    Parent = rail,
    LayoutOrder = 0,
    Size = UDim2.new(1, 0, 0, 16),
    BackgroundTransparency = 1,
    Font = F.bold,
    TextSize = 10,
    TextColor3 = C.dim,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "MODULES",
})

make("Frame", {
    Parent = win,
    Position = UDim2.fromOffset(RAIL_W, TB_H),
    Size = UDim2.new(0, 1, 1, -(TB_H + STATUS_H)),
    BackgroundColor3 = C.stroke,
    BorderSizePixel = 0,
    BackgroundTransparency = 0.35,
})

local contentHost = make("Frame", {
    Parent = win,
    Position = UDim2.fromOffset(RAIL_W, TB_H),
    Size = UDim2.new(1, -RAIL_W, 1, -(TB_H + STATUS_H)),
    BackgroundColor3 = C.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
})

local statusBar = make("Frame", {
    Parent = win,
    Position = UDim2.new(0, 0, 1, -STATUS_H),
    Size = UDim2.new(1, 0, 0, STATUS_H),
    BackgroundColor3 = Color3.fromRGB(10, 13, 18),
    BorderSizePixel = 0,
})
make("Frame", {
    Parent = statusBar,
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = C.stroke,
    BorderSizePixel = 0,
    BackgroundTransparency = 0.3,
})
statusDot = make("Frame", {
    Parent = statusBar,
    Position = UDim2.fromOffset(14, 11),
    Size = UDim2.fromOffset(6, 6),
    BackgroundColor3 = C.accent,
    BorderSizePixel = 0,
})
round(statusDot, 3)
statusLabel = make("TextLabel", {
    Parent = statusBar,
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(28, 0),
    Size = UDim2.new(1, -172, 1, 0),
    Font = F.regular,
    TextSize = 12,
    TextColor3 = C.muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "Ready",
    TextTruncate = Enum.TextTruncate.AtEnd,
})
make("TextLabel", {
    Parent = statusBar,
    BackgroundTransparency = 1,
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -14, 0.5, 0),
    Size = UDim2.fromOffset(140, 16),
    Font = F.regular,
    TextSize = 11,
    TextColor3 = C.dim,
    TextXAlignment = Enum.TextXAlignment.Right,
    Text = "RShift  show / hide",
})

-- Tabs -----------------------------------------------------------------------

local tabs = {}
local activeTabId = nil

local function switchTab(id)
    local chosen = tabs[id]
    if not chosen then
        return
    end
    activeTabId = id
    for tid, tab in pairs(tabs) do
        tab.page.Visible = (tid == id)
        if tid == id then
            tab.button.BackgroundColor3 = C.accent
            tab.button.TextColor3 = C.dark
            tab.button.Font = F.bold
        else
            tab.button.BackgroundColor3 = C.rail
            tab.button.TextColor3 = C.muted
            tab.button.Font = F.medium
        end
    end
end

local function addTab(id, label, order)
    local btn = make("TextButton", {
        Parent = rail,
        Name = "Tab_" .. id,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = C.rail,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = F.medium,
        TextSize = 13,
        TextColor3 = C.muted,
        Text = label,
    })
    round(btn, 8)

    local page = Instance.new("ScrollingFrame")
    page.Name = "Page_" .. id
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.Position = UDim2.fromOffset(0, 0)
    page.Size = UDim2.fromScale(1, 1)
    page.CanvasSize = UDim2.new()
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = C.accent
    page.ScrollingDirection = Enum.ScrollingDirection.Y
    page.ElasticBehavior = Enum.ElasticBehavior.WhenScrolling
    page.ClipsDescendants = true
    page.Visible = false
    page.Parent = contentHost

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 16)
    pad.PaddingRight = UDim.new(0, 14)
    pad.PaddingTop = UDim.new(0, 10)
    pad.PaddingBottom = UDim.new(0, 20)
    pad.Parent = page

    local list = Instance.new("UIListLayout")
    list.Padding = UDim.new(0, 8)
    list.SortOrder = Enum.SortOrder.LayoutOrder
    list.Parent = page

    tabs[id] = { button = btn, page = page }
    btn.Activated:Connect(function()
        switchTab(id)
    end)
    btn.MouseEnter:Connect(function()
        if activeTabId ~= id then
            TweenService:Create(btn, TweenInfo.new(0.1), {
                BackgroundColor3 = C.railHover,
                TextColor3 = C.text,
            }):Play()
        end
    end)
    btn.MouseLeave:Connect(function()
        if activeTabId ~= id then
            TweenService:Create(btn, TweenInfo.new(0.1), {
                BackgroundColor3 = C.rail,
                TextColor3 = C.muted,
            }):Play()
        end
    end)
    return page
end

-- ============================================================================
-- Page: Herd
-- ============================================================================

do
    local page = addTab("herd", "Herd", 1)
    local o = 0
    local function N()
        o = o + 1
        return o
    end

    sectionHeader(page, "HerdShoot", "Client-reported catch. Payload: (herdId, scopeOn, tostring(counter))", N())

    toggles.herdShoot = newToggle(page, {
        title = "Auto HerdShoot",
        desc = "Fires HerdShoot at the nearest herd in view",
        default = false,
        onChange = function(on)
            if toggles.herdShoot then
                toggles.herdShoot.resetDesc()
            end
            setHerdShoot(on)
        end,
    })
    toggles.herdShoot.frame.LayoutOrder = N()

    toggles.herdScope = newToggle(page, {
        title = "Scope flag (2nd argument)",
        desc = "Boolean sent as scopeOn. Default true",
        default = true,
        onChange = function(on)
            state.herdScope = on and true or false
        end,
    })
    toggles.herdScope.frame.LayoutOrder = N()

    toggles.herdAll = newToggle(page, {
        title = "Hit every herd",
        desc = "Off = nearest herd only. On = every HerdId in view",
        default = false,
        onChange = function(on)
            state.herdAll = on and true or false
        end,
    })
    toggles.herdAll.frame.LayoutOrder = N()

    local herdInterval = newInput(page, {
        title = "Interval (seconds)",
        desc = "Delay between HerdShoot ticks",
        default = tostring(state.herdInterval),
        width = 92,
        onChanged = function(text)
            state.herdInterval = toNumber(text, state.herdInterval, 0.03, 5)
        end,
    })
    herdInterval.frame.LayoutOrder = N()

    local herdOnce = newButton(page, {
        title = "Single shot",
        desc = "Fire HerdShoot once at the nearest herd",
        text = "Fire nearest",
        width = 150,
        primary = true,
        onClick = fireHerdOnce,
    })
    herdOnce.frame.LayoutOrder = N()

    sectionHeader(page, "HerdWatch", "Tells the server which stages the camera can see. Payload: stage array", N())

    toggles.herdWatch = newToggle(page, {
        title = "Auto HerdWatch",
        desc = "Sends the stage list on every tick",
        default = false,
        onChange = function(on)
            if toggles.herdWatch then
                toggles.herdWatch.resetDesc()
            end
            setHerdWatch(on)
        end,
    })
    toggles.herdWatch.frame.LayoutOrder = N()

    local watchOnce = newButton(page, {
        title = "Single send",
        desc = "Fire HerdWatch once with the list below",
        text = "Send stages",
        width = 150,
        primary = false,
        onClick = sendWatchOnce,
    })
    watchOnce.frame.LayoutOrder = N()

    local watchInterval = newInput(page, {
        title = "Interval (seconds)",
        desc = "Delay between HerdWatch ticks",
        default = tostring(state.watchInterval),
        width = 92,
        onChanged = function(text)
            state.watchInterval = toNumber(text, state.watchInterval, 0.05, 10)
        end,
    })
    watchInterval.frame.LayoutOrder = N()

    local watchStages = newInput(page, {
        title = "Stages",
        desc = "Comma separated, 1-20, for example 1,2,3",
        default = ALL_STAGES,
        width = 248,
        align = Enum.TextXAlignment.Left,
        onChanged = function(text)
            state.watchStages = parseStages(text)
        end,
    })
    watchStages.frame.LayoutOrder = N()
end

-- ============================================================================
-- Page: Events
-- ============================================================================

do
    local page = addTab("events", "Events", 2)
    local o = 0
    local function N()
        o = o + 1
        return o
    end

    sectionHeader(page, "Gun Game", "Client hit list. Payload: (LookVector, mobIds, nil, nil, tostring(seq))", N())

    toggles.gunHit = newToggle(page, {
        title = "Auto GunGameHit",
        desc = "Reports every live mob in workspace.GunGameMobs as hit",
        default = false,
        onChange = function(on)
            if toggles.gunHit then
                toggles.gunHit.resetDesc()
            end
            setGunHit(on)
        end,
    })
    toggles.gunHit.frame.LayoutOrder = N()

    local gunInterval = newInput(page, {
        title = "Interval (seconds)",
        desc = "Delay between GunGameHit ticks",
        default = tostring(state.gunInterval),
        width = 92,
        onChanged = function(text)
            state.gunInterval = toNumber(text, state.gunInterval, 0.03, 2)
        end,
    })
    gunInterval.frame.LayoutOrder = N()

    local gunOnce = newButton(page, {
        title = "Single burst",
        desc = "Fire GunGameHit once with all live mobs",
        text = "Fire once",
        width = 150,
        primary = true,
        onClick = function()
            local n = fireGunOnce()
            if n > 0 then
                status(("GunGameHit -> %d mob(s) | seq %d"):format(n, state.gunSeq), "ok")
            end
        end,
    })
    gunOnce.frame.LayoutOrder = N()

    sectionHeader(page, "Goblin King", "Experimental. Payload: (counter, LookVector, 'King', nil, impactPos)", N())

    toggles.kingHit = newToggle(page, {
        title = "Auto King hit",
        desc = "Reports kind King along the camera ray",
        default = false,
        onChange = function(on)
            if toggles.kingHit then
                toggles.kingHit.resetDesc()
            end
            setKingHit(on)
        end,
    })
    toggles.kingHit.frame.LayoutOrder = N()

    local kingInterval = newInput(page, {
        title = "Interval (seconds)",
        desc = "Delay between GoblinKingShot ticks",
        default = tostring(state.kingInterval),
        width = 92,
        onChanged = function(text)
            state.kingInterval = toNumber(text, state.kingInterval, 0.05, 5)
        end,
    })
    kingInterval.frame.LayoutOrder = N()

    local kingOnce = newButton(page, {
        title = "Single hit",
        desc = "Fire GoblinKingShot once toward the camera ray",
        text = "Fire King",
        width = 150,
        primary = true,
        onClick = fireKingHit,
    })
    kingOnce.frame.LayoutOrder = N()

    local note = noteCard(page, N(), 76)
    note.label.Text = "Gun Game and Goblin King only do anything while the event is running and you are in it. The server decides whether the reported hit counts; watch the status bar for rejected or ignored fires."
end

-- ============================================================================
-- Page: Gold Mine
-- ============================================================================

do
    local page = addTab("goldmine", "Gold Mine", 3)
    local o = 0
    local function N()
        o = o + 1
        return o
    end

    sectionHeader(page, "Melt", "Client declares the melt result. Payload: (action, name[, bool])", N())

    local namesText = table.concat(defaultMeltNames(), ",")
    state.meltNames = parseNames(namesText)

    local namesInput = newInput(page, {
        title = "Object names",
        desc = "Comma separated. Auto-detected Spike_01..40 + Gate",
        default = namesText,
        width = 248,
        align = Enum.TextXAlignment.Left,
        onChanged = function(text)
            state.meltNames = parseNames(text)
        end,
    })
    namesInput.frame.LayoutOrder = N()

    local meltActions = newButtons(page, {
        title = "Melt actions",
        desc = "Heat flags the object; Done claims it finished",
        buttons = {
            { text = "Heat ON", onClick = function()
                sendMeltAll("heat", true)
            end },
            { text = "Heat OFF", onClick = function()
                sendMeltAll("heat", false)
            end },
            { text = "Done", primary = true, onClick = function()
                sendMeltAll("done")
            end },
        },
    })
    meltActions.frame.LayoutOrder = N()

    toggles.meltAuto = newToggle(page, {
        title = "Auto melt done",
        desc = "Sends done for every name each tick",
        default = false,
        onChange = function(on)
            if toggles.meltAuto then
                toggles.meltAuto.resetDesc()
            end
            setMeltAuto(on)
        end,
    })
    toggles.meltAuto.frame.LayoutOrder = N()

    local meltInterval = newInput(page, {
        title = "Interval (seconds)",
        desc = "Delay between auto melt cycles",
        default = tostring(state.meltInterval),
        width = 92,
        onChanged = function(text)
            state.meltInterval = toNumber(text, state.meltInterval, 0.1, 10)
        end,
    })
    meltInterval.frame.LayoutOrder = N()

    sectionHeader(page, "Coal & Torch", "GoldMineCoal('sync')  |  GoldMineTorch('fuel' | 'take')", N())

    local utility = newButtons(page, {
        title = "Camp utilities",
        desc = "Sync the coal HUD; fuel or take the torch",
        buttonWidth = 82,
        buttons = {
            { text = "Coal sync", onClick = function()
                if fire("GoldMineCoal", "sync") then
                    status("GoldMineCoal -> sync", "ok")
                end
            end },
            { text = "Torch fuel", onClick = function()
                if fire("GoldMineTorch", "fuel") then
                    status("GoldMineTorch -> fuel", "ok")
                end
            end },
            { text = "Torch take", onClick = function()
                if fire("GoldMineTorch", "take") then
                    status("GoldMineTorch -> take", "ok")
                end
            end },
        },
    })
    utility.frame.LayoutOrder = N()

    sectionHeader(page, "Slide & Warp", "GoldMineSlide('Start' | 'Hit' | 'Finish', value)  |  GoldMineWarp('Tunnel' | 'Done', id | 'Leave')", N())

    local slideFinish = newInputButton(page, {
        title = "Slide finish value",
        desc = "Number sent as the second argument of Finish",
        default = "1000",
        width = 82,
        buttonWidth = 74,
        text = "Finish",
        primary = true,
        onClick = function(text)
            local n = tonumber(text)
            if not n then
                status("Slide Finish: value must be a number", "err")
                return
            end
            if fire("GoldMineSlide", "Finish", n) then
                status(("GoldMineSlide -> Finish(%s)"):format(tostring(n)), "ok")
            end
        end,
    })
    slideFinish.frame.LayoutOrder = N()

    local slideActions = newButtons(page, {
        title = "Slide reports",
        desc = "Start and Hit are plain client reports",
        buttonWidth = 82,
        buttons = {
            { text = "Start", onClick = function()
                if fire("GoldMineSlide", "Start") then
                    status("GoldMineSlide -> Start", "ok")
                end
            end },
            { text = "Hit", onClick = function()
                if fire("GoldMineSlide", "Hit") then
                    status("GoldMineSlide -> Hit", "ok")
                end
            end },
        },
    })
    slideActions.frame.LayoutOrder = N()

    local tunnelInput = newInput(page, {
        title = "Tunnel id",
        desc = "Number sent with Tunnel and Done",
        default = tostring(state.warpId),
        width = 92,
        onChanged = function(text)
            state.warpId = toLevel(text, state.warpId, 1, 100)
        end,
    })
    tunnelInput.frame.LayoutOrder = N()

    local warpActions = newButtons(page, {
        title = "Warp actions",
        desc = "Tunnel starts a crossing; Done claims it finished",
        buttonWidth = 82,
        buttons = {
            { text = "Tunnel", onClick = function()
                if fire("GoldMineWarp", "Tunnel", state.warpId) then
                    status(("GoldMineWarp -> Tunnel(%d)"):format(state.warpId), "ok")
                end
            end },
            { text = "Done", primary = true, onClick = function()
                if fire("GoldMineWarp", "Done", state.warpId) then
                    status(("GoldMineWarp -> Done(%d)"):format(state.warpId), "ok")
                end
            end },
            { text = "Leave", onClick = function()
                if fire("GoldMineWarp", "Leave") then
                    status("GoldMineWarp -> Leave", "ok")
                end
            end },
        },
    })
    warpActions.frame.LayoutOrder = N()

    local note = noteCard(page, N(), 76)
    note.label.Text = "Only useful while the Gold Mine event is live and your client has streamed the area. Spike names are mirrored from workspace.GoldMine.Markers; edit the Object names field if the server names them differently."
end

-- ============================================================================
-- Page: AFK
-- ============================================================================

do
    local page = addTab("afk", "AFK", 4)
    local o = 0
    local function N()
        o = o + 1
        return o
    end

    sectionHeader(page, "Boost", "Payload: AfkBoost(tostring(counter))", N())

    toggles.afkBoost = newToggle(page, {
        title = "Auto AfkBoost",
        desc = "Sends an incrementing tap counter",
        default = false,
        onChange = function(on)
            if toggles.afkBoost then
                toggles.afkBoost.resetDesc()
            end
            setAfkBoost(on)
        end,
    })
    toggles.afkBoost.frame.LayoutOrder = N()

    local afkInterval = newInput(page, {
        title = "Interval (seconds)",
        desc = "Delay between AfkBoost taps",
        default = tostring(state.afkInterval),
        width = 92,
        onChanged = function(text)
            state.afkInterval = toNumber(text, state.afkInterval, 0.05, 10)
        end,
    })
    afkInterval.frame.LayoutOrder = N()

    local boostActions = newButtons(page, {
        title = "Boost actions",
        desc = "Tap once by hand, or reset the counter to 0",
        buttons = {
            { text = "Tap once", primary = true, onClick = function()
                local nextCount = state.afkCount + 1
                if fire("AfkBoost", tostring(nextCount)) then
                    state.afkCount = nextCount
                    status(("AfkBoost -> %d"):format(nextCount), "ok")
                end
            end },
            { text = "Reset", onClick = function()
                state.afkCount = 0
                status("AfkBoost counter reset to 0")
            end },
        },
    })
    boostActions.frame.LayoutOrder = N()

    sectionHeader(page, "Upgrade", "Payload: AfkUpgrade(level). Auto walks the level field up to max", N())

    ui.afkLevel = newInput(page, {
        title = "Level to send",
        desc = "Client-chosen target level",
        default = tostring(state.afkLevel),
        width = 92,
        onChanged = function(text)
            state.afkLevel = toLevel(text, state.afkLevel, 1, 100)
        end,
    })
    ui.afkLevel.frame.LayoutOrder = N()

    local upgradeOnce = newButton(page, {
        title = "Single upgrade",
        desc = "Fire AfkUpgrade once with the level above",
        text = "Upgrade",
        width = 132,
        primary = true,
        onClick = fireAfkUpgradeOnce,
    })
    upgradeOnce.frame.LayoutOrder = N()

    toggles.afkAuto = newToggle(page, {
        title = "Auto upgrade to max",
        desc = "Sends AfkUpgrade for each level from the field up to max",
        default = false,
        onChange = function(on)
            if toggles.afkAuto then
                toggles.afkAuto.resetDesc()
            end
            setAfkAuto(on)
        end,
    })
    toggles.afkAuto.frame.LayoutOrder = N()

    local afkMax = newInput(page, {
        title = "Max level",
        desc = "Last level auto sends, then switches itself off",
        default = tostring(state.afkMax),
        width = 92,
        onChanged = function(text)
            state.afkMax = toLevel(text, state.afkMax, 1, 100)
        end,
    })
    afkMax.frame.LayoutOrder = N()

    local afkAutoInterval = newInput(page, {
        title = "Auto interval (seconds)",
        desc = "Delay between auto AfkUpgrade calls",
        default = tostring(state.afkAutoInterval),
        width = 92,
        onChanged = function(text)
            state.afkAutoInterval = toNumber(text, state.afkAutoInterval, 0.2, 10)
        end,
    })
    afkAutoInterval.frame.LayoutOrder = N()
end

-- ============================================================================
-- Page: Extras
-- ============================================================================

local diagLabel

do
    local page = addTab("extras", "Extras", 5)
    local o = 0
    local function N()
        o = o + 1
        return o
    end

    sectionHeader(page, "Free Chest", "Payload: FreeChestClaim() - no arguments. Cooldown is the server's job", N())

    toggles.freeChest = newToggle(page, {
        title = "Auto FreeChestClaim",
        desc = "Repeats the claim remote at the interval below",
        default = false,
        onChange = function(on)
            if toggles.freeChest then
                toggles.freeChest.resetDesc()
            end
            setChest(on)
        end,
    })
    toggles.freeChest.frame.LayoutOrder = N()

    local chestInterval = newInput(page, {
        title = "Interval (seconds)",
        desc = "Delay between FreeChestClaim calls",
        default = tostring(state.chestInterval),
        width = 92,
        onChanged = function(text)
            state.chestInterval = toNumber(text, state.chestInterval, 0.2, 60)
        end,
    })
    chestInterval.frame.LayoutOrder = N()

    local chestOnce = newButton(page, {
        title = "Single claim",
        desc = "Fire FreeChestClaim once",
        text = "Claim once",
        width = 132,
        primary = true,
        onClick = fireChestOnce,
    })
    chestOnce.frame.LayoutOrder = N()

    sectionHeader(page, "Diagnostics", nil, N())

    local diag = noteCard(page, N(), 118)
    diagLabel = diag.label
end

-- ============================================================================
-- Boot
-- ============================================================================

do
    local watched = {
        "HerdShoot", "HerdWatch",
        "AfkBoost", "AfkUpgrade",
        "GunGameHit", "GoblinKingShot",
        "GoldMineMelt", "GoldMineCoal", "GoldMineTorch", "GoldMineSlide", "GoldMineWarp",
        "FreeChestClaim",
    }
    local found = 0
    local missing = {}
    for _, name in ipairs(watched) do
        if getRemote(name) then
            found = found + 1
        else
            table.insert(missing, name)
        end
    end
    if diagLabel then
        local tail
        if #missing == 0 then
            tail = "All mapped remotes exist on this server. The server still decides which reported results it accepts."
        else
            tail = "Missing on this server: " .. table.concat(missing, ", ") .. ". Features that need them will report an error."
        end
        diagLabel.Text = string.format("%d / %d remotes resolved.\n%s", found, #watched, tail)
    end

    api.unload = unload
    env.SnipeHub = api

    switchTab("herd")
    if found == #watched then
        status(string.format("Ready | %d/%d remotes resolved | RightShift toggles", found, #watched), "ok")
    else
        status(string.format("Ready | %d/%d remotes resolved | missing: %s", found, #watched, table.concat(missing, ", ")), "err")
    end
end
