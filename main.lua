-- language: Lua (Luau), target: Roblox / Delta executor (mobile-safe)
-- Universal Dumper — HEX theme, mobile-safe, zero fragile GUI constructs.
-- Uses ONLY confirmed-working Rayfield methods on this executor:
--   Rayfield:CreateWindow, Window:CreateTab({Name=...}), Tab:CreateToggle, Tab:CreateButton
-- Progress / log / files displayed in a single lightweight HEX panel (plain Frames + TextLabels).
-- No ScrollingFrame, no UIListLayout, no AutomaticSize, no drag handlers, no Rayfield:Notify.

local Players           = game:GetService("Players")
local Workspace         = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ReplicatedFirst   = game:GetService("ReplicatedFirst")
local StarterPlayer     = game:GetService("StarterPlayer")
local StarterGui        = game:GetService("StarterGui")
local StarterPack       = game:GetService("StarterPack")
local Lighting          = game:GetService("Lighting")
local SoundService      = game:GetService("SoundService")
local Chat              = game:GetService("Chat")
local Teams             = game:GetService("Teams")
local MarketplaceService = game:GetService("MarketplaceService")
local UserInputService  = game:GetService("UserInputService")

local function log(msg) print("[HEX] " .. tostring(msg)) end
local function notify(title, body)
    pcall(function()
        StarterGui:SetCore("SendNotification", { Title = title, Text = body, Duration = 5 })
    end)
end

-- ============================================================
-- SAFE RAYFIELD LOAD
-- ============================================================
local Rayfield
pcall(function()
    Rayfield = loadstring(game:HttpGet("https://raw.githubusercontent.com/SyncOfficialSpec/Rayfield_Gen2_Copy/main/source.lua"))()
end)

-- ============================================================
-- THEME
-- ============================================================
local BLACK = Color3.fromRGB(8, 10, 14)
local CARD  = Color3.fromRGB(14, 20, 28)
local CYAN  = Color3.fromRGB(0, 229, 255)
local WHITE = Color3.fromRGB(240, 253, 255)
local TEXT  = Color3.fromRGB(225, 240, 250)
local SUB   = Color3.fromRGB(130, 180, 200)
local GREEN = Color3.fromRGB(120, 230, 150)

local function mk(cls, props, parent)
    local o = Instance.new(cls)
    for k, v in pairs(props or {}) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end
local function corner(p, r)
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = p; return c
end
local function stroke(p, col, th, tr)
    local s = Instance.new("UIStroke")
    s.Color = col or CYAN; s.Thickness = th or 1; s.Transparency = tr or 0
    s.Parent = p; return s
end

-- ============================================================
-- GAME / SESSION
-- ============================================================
local function getGameName()
    local ok, info = pcall(function() return MarketplaceService:GetProductInfo(game.PlaceId) end)
    if ok and info and info.Name and info.Name ~= "" then return info.Name end
    return "UnknownGame"
end
local function safeName(s) return (s:gsub("[^%w%-%_ ]", "_"):gsub("%s+", "_")) end
local function fmtBytes(n)
    if n < 1024 then return n .. " B" end
    if n < 1048576 then return string.format("%.1f KB", n / 1024) end
    return string.format("%.2f MB", n / 1048576)
end
local function fmtTime(s)
    if s < 60 then return string.format("%.0fs", s) end
    if s < 3600 then return string.format("%dm %ds", math.floor(s / 60), math.floor(s % 60)) end
    return string.format("%dh %dm", math.floor(s / 3600), math.floor((s % 3600) / 60))
end

local GAME_NAME = safeName(getGameName())
local SESSION = "UniversalDump/" .. GAME_NAME .. "_" .. tostring(game.PlaceId) .. "_" .. os.date("%Y%m%d_%H%M%S")
local hasFS = (type(writefile) == "function" and type(makefolder) == "function")

local function ensureDir(path)
    if not hasFS then return end
    local acc = ""
    for seg in path:gmatch("[^/]+") do
        acc = acc == "" and seg or (acc .. "/" .. seg)
        pcall(function() makefolder(acc) end)
    end
end
local function writeFile(path, data)
    if not hasFS then return false end
    return (pcall(function() writefile(path, data) end))
end
local function serializeValue(v, depth)
    depth = depth or 0
    if depth > 4 then return tostring(v) end
    local t = typeof(v)
    if t == "string" then return string.format("%q", v)
    elseif t == "number" or t == "boolean" then return tostring(v)
    elseif t == "Instance" then return string.format("game:FindFirstChild(\"%s\", true)", v.Name)
    elseif t == "table" then
        local parts = {}
        for k, val in pairs(v) do
            if type(k) == "string" and k:match("^[%a_][%w_]*$") then
                parts[#parts + 1] = string.format("%s=%s", k, serializeValue(val, depth + 1))
            else
                parts[#parts + 1] = string.format("[%s]=%s", serializeValue(k, depth + 1), serializeValue(val, depth + 1))
            end
        end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif t == "Vector3" then return string.format("Vector3.new(%g,%g,%g)", v.X, v.Y, v.Z)
    elseif t == "CFrame" then local p = v.Position; return string.format("CFrame.new(%g,%g,%g)", p.X, p.Y, p.Z)
    elseif t == "Color3" then return string.format("Color3.fromRGB(%d,%d,%d)", v.R*255, v.G*255, v.B*255)
    else return string.format("%q", tostring(v)) end
end

-- ============================================================
-- STATE
-- ============================================================
local Cfg = {
    dumpScripts = true, dumpAttributes = true, dumpGuis = true,
    dumpAssets = true, extractStrings = true, maxPayloadLog = 2000,
}
local Dump = {
    running = false, stopRequested = false,
    total = 0, processed = 0,
    scripts = 0, readableScripts = 0, remotes = 0, instances = 0,
    attributes = 0, assets = 0, strings = 0,
    filesWritten = 0, filesTotal = 0, bytesWritten = 0,
    stage = "Idle", startedAt = 0,
}
local Sniffer = { active = false, count = 0, file = nil }
local startToggleRef = nil

-- ============================================================
-- LIGHTWEIGHT HEX OVERLAY PANEL (plain Frames + TextLabels)
-- ============================================================
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local old = playerGui:FindFirstChild("HexDumpPanel")
if old then pcall(function() old:Destroy() end) end

local SG = mk("ScreenGui", {
    Name = "HexDumpPanel",
    ResetOnSpawn = false,
    DisplayOrder = 50,
    ZIndexBehavior = Enum.ZIndexBehavior.Global,
}, playerGui)

local panel = mk("Frame", {
    Size = UDim2.new(0, 320, 0, 150),
    Position = UDim2.new(0, 12, 0, 72),
    BackgroundColor3 = BLACK,
    BackgroundTransparency = 0.08,
    BorderSizePixel = 0,
    Active = false,
    ZIndex = 50,
}, SG)
corner(panel, 10)
stroke(panel, CYAN, 1.5, 0.25)

local topStrip = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 3),
    Position = UDim2.new(0, 0, 0, 0),
    BackgroundColor3 = CYAN,
    BorderSizePixel = 0,
    ZIndex = 51,
}, panel)

local titleLbl = mk("TextLabel", {
    Size = UDim2.new(1, -16, 0, 20),
    Position = UDim2.new(0, 8, 0, 6),
    BackgroundTransparency = 1,
    Text = "UNIVERSAL DUMPER  ·  " .. GAME_NAME,
    Font = Enum.Font.GothamBold,
    TextSize = 11,
    TextColor3 = CYAN,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 51,
}, panel)

local barBg = mk("Frame", {
    Size = UDim2.new(1, -16, 0, 10),
    Position = UDim2.new(0, 8, 0, 30),
    BackgroundColor3 = CARD,
    BorderSizePixel = 0,
    ZIndex = 51,
}, panel)
corner(barBg, 4)

local barFill = mk("Frame", {
    Size = UDim2.new(0, 0, 1, 0),
    BackgroundColor3 = CYAN,
    BorderSizePixel = 0,
    ZIndex = 52,
}, barBg)
corner(barFill, 4)

local statsLbl = mk("TextLabel", {
    Size = UDim2.new(1, -16, 0, 90),
    Position = UDim2.new(0, 8, 0, 46),
    BackgroundTransparency = 1,
    Text = "Stage: Idle\nInstances: 0 / 0   Scripts: 0\nRemotes: 0   Files: 0\n0 B written   ETA --",
    Font = Enum.Font.Code,
    TextSize = 10,
    TextColor3 = TEXT,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    ZIndex = 51,
}, panel)

local overlayVisible = true
local function setOverlayVisible(v)
    overlayVisible = v and true or false
    SG.Enabled = overlayVisible
end

-- ============================================================
-- REFRESH OVERLAY
-- ============================================================
local function refreshUI()
    local pct = Dump.total > 0 and math.clamp(Dump.processed / Dump.total, 0, 1) or 0
    barFill.Size = UDim2.new(pct, 0, 1, 0)
    local elapsed = Dump.startedAt > 0 and (tick() - Dump.startedAt) or 0
    local speed = elapsed > 0 and (Dump.processed / elapsed) or 0
    local eta = (Dump.total > Dump.processed and speed > 0) and ((Dump.total - Dump.processed) / speed) or 0
    statsLbl.Text = string.format(
        "Stage: %s  (%d%%)\nInst: %d/%d   Scripts: %d (%d readable)\nRemotes: %d   Files: %d   Bytes: %s\nSpeed: %.0f/s   ETA: %s   Elapsed: %s",
        Dump.stage, math.floor(pct * 100),
        Dump.processed, Dump.total,
        Dump.scripts, Dump.readableScripts,
        Dump.remotes, Dump.filesWritten, fmtBytes(Dump.bytesWritten),
        speed, Dump.running and fmtTime(eta) or "--", fmtTime(elapsed))
end

-- ============================================================
-- LOG BUFFER (in-memory + console; optional file)
-- ============================================================
local logLines = {}
local function pushLog(line)
    local stamped = os.date("%H:%M:%S") .. "  " .. line
    logLines[#logLines + 1] = stamped
    if #logLines > 500 then table.remove(logLines, 1) end
    print("[HEX] " .. line)
end

-- ============================================================
-- DUMP RUNNER
-- ============================================================
local SERVICES = {
    Workspace, ReplicatedStorage, ReplicatedFirst, StarterPlayer,
    StarterGui, StarterPack, Lighting, SoundService, Chat, Teams,
}
local function isRemote(i)
    return i:IsA("RemoteEvent") or i:IsA("RemoteFunction") or i:IsA("UnreliableRemoteEvent")
        or i:IsA("BindableEvent") or i:IsA("BindableFunction")
end
local function isScript(i)
    return i:IsA("Script") or i:IsA("LocalScript") or i:IsA("ModuleScript")
end

local function runDump()
    if Dump.running then
        notify("Dumper", "Already running.")
        return
    end
    Dump.running = true
    Dump.stopRequested = false
    Dump.total, Dump.processed = 0, 0
    Dump.scripts, Dump.readableScripts, Dump.remotes, Dump.instances = 0, 0, 0, 0
    Dump.attributes, Dump.assets, Dump.strings = 0, 0, 0
    Dump.filesWritten, Dump.filesTotal, Dump.bytesWritten = 0, 0, 0
    Dump.stage = "Preparing"
    Dump.startedAt = tick()
    refreshUI()
    pushLog("Dump started — " .. SESSION)
    notify("Dump started", GAME_NAME)

    if not hasFS then
        pushLog("WARNING: writefile/makefolder missing — saving to console only")
    end

    for _, sub in ipairs({"", "/scripts", "/remotes", "/instances", "/meta", "/gui", "/assets", "/strings"}) do
        ensureDir(SESSION .. sub)
    end

    Dump.stage = "Scanning"
    refreshUI()
    local all = {}
    for _, svc in ipairs(SERVICES) do
        all[#all + 1] = svc
        for _, d in ipairs(svc:GetDescendants()) do all[#all + 1] = d end
    end
    local lp = Players.LocalPlayer
    for _, cn in ipairs({"PlayerGui", "Backpack", "PlayerScripts"}) do
        local c = lp:FindFirstChild(cn)
        if c then
            all[#all + 1] = c
            for _, d in ipairs(c:GetDescendants()) do all[#all + 1] = d end
        end
    end
    Dump.total = #all
    refreshUI()
    pushLog("Tree scanned: " .. Dump.total .. " instances")

    Dump.stage = "Walking"
    local scriptRecs, remoteRecs, instanceRecs = {}, {}, {}
    local attrRecs, valueRecs, assetRecs, guiRecs, stringRecs = {}, {}, {}, {}, {}
    local lastPump = tick()

    for i, inst in ipairs(all) do
        if Dump.stopRequested then break end
        pcall(function()
            local cls = inst.ClassName
            local fn = inst:GetFullName()
            local par = inst.Parent and inst.Parent:GetFullName() or "nil"

            instanceRecs[#instanceRecs + 1] = { className = cls, name = inst.Name, fullName = fn, parent = par }
            Dump.instances = Dump.instances + 1

            if isRemote(inst) then
                remoteRecs[#remoteRecs + 1] = {
                    className = cls, name = inst.Name, fullName = fn,
                    parentClass = inst.Parent and inst.Parent.ClassName or "nil",
                }
                Dump.remotes = Dump.remotes + 1
            end

            if Cfg.dumpScripts and isScript(inst) then
                local okS, src = pcall(function() return inst.Source end)
                local readable = okS and type(src) == "string"
                scriptRecs[#scriptRecs + 1] = {
                    path = fn, className = cls,
                    source = readable and src or nil, readable = readable,
                    reason = (not readable) and tostring(src) or nil,
                }
                Dump.scripts = Dump.scripts + 1
                if readable then Dump.readableScripts = Dump.readableScripts + 1 end
            end

            if Cfg.dumpAttributes then
                local okA, attrs = pcall(function() return inst:GetAttributes() end)
                if okA and next(attrs) then
                    attrRecs[#attrRecs + 1] = { path = fn, attrs = attrs }
                end
            end

            if inst:IsA("ValueBase") then
                local okV, val = pcall(function() return inst.Value end)
                if okV then valueRecs[#valueRecs + 1] = { path = fn, className = cls, value = val } end
            end

            if Cfg.dumpGuis and inst:IsA("GuiObject") then
                local okV, vis = pcall(function() return inst.Visible end)
                local okT, txt = pcall(function() return inst.Text end)
                guiRecs[#guiRecs + 1] = {
                    path = fn, className = cls, name = inst.Name,
                    visible = okV and vis or nil, text = okT and txt or nil,
                }
            end

            if Cfg.dumpAssets then
                local okP, props = pcall(function()
                    return {
                        SoundId = inst:IsA("Sound") and inst.SoundId or nil,
                        Texture = (inst:IsA("Decal") or inst:IsA("Texture")) and inst.Texture or nil,
                        Image = inst:IsA("ImageLabel") and inst.Image or nil,
                        MeshId = inst:IsA("SpecialMesh") and inst.MeshId or nil,
                        AnimationId = inst:IsA("Animation") and inst.AnimationId or nil,
                    }
                end)
                if okP and props then
                    for k, v in pairs(props) do
                        if v and v ~= "" then assetRecs[#assetRecs + 1] = { path = fn, kind = k, id = v } end
                    end
                end
            end
        end)

        Dump.processed = i
        if (i % 30 == 0) or (tick() - lastPump > 0.08) then
            refreshUI()
            lastPump = tick()
            task.wait()
        end
    end

    Dump.attributes = #attrRecs
    Dump.assets = #assetRecs

    if Cfg.extractStrings then
        Dump.stage = "Strings"
        refreshUI()
        for _, s in ipairs(scriptRecs) do
            if s.readable and s.source then
                for str in s.source:gmatch('"([^"\n]+)"') do
                    if #str >= 4 and #str <= 120 then stringRecs[#stringRecs + 1] = { script = s.path, value = str } end
                end
                for url in s.source:gmatch("https?://[%w%-_%.%/%?&=:]+") do
                    stringRecs[#stringRecs + 1] = { script = s.path, value = "URL: " .. url }
                end
            end
            if #stringRecs > 5000 then break end
        end
    end
    Dump.strings = #stringRecs
    refreshUI()

    local function emit(path, content)
        Dump.filesTotal = Dump.filesTotal + 1
        local ok = writeFile(path, content)
        if ok then
            Dump.filesWritten = Dump.filesWritten + 1
            Dump.bytesWritten = Dump.bytesWritten + #content
        end
    end

    Dump.stage = "Scripts"
    refreshUI()
    for i, s in ipairs(scriptRecs) do
        if Dump.stopRequested then break end
        local fname = SESSION .. "/scripts/" .. i .. "_" .. safeName(s.path:sub(-80)) .. ".lua"
        if s.readable and s.source then
            emit(fname, "-- PATH: " .. s.path .. "\n-- CLASS: " .. s.className .. "\n-- READABLE: yes\n\n" .. s.source)
        else
            emit(fname, "-- PATH: " .. s.path .. "\n-- CLASS: " .. s.className ..
                "\n-- READABLE: no\n-- REASON: " .. tostring(s.reason or "not replicated") .. "\n")
        end
        if i % 15 == 0 then
            refreshUI()
            task.wait()
        end
    end

    Dump.stage = "Remotes"
    refreshUI()
    local rl = { "# " .. GAME_NAME .. " — remotes", "# ClassName | FullName | ParentClass", "" }
    for _, r in ipairs(remoteRecs) do
        rl[#rl + 1] = string.format("%s | %s | %s", r.className, r.fullName, r.parentClass)
    end
    emit(SESSION .. "/remotes/remotes.txt", table.concat(rl, "\n"))
    emit(SESSION .. "/remotes/remotes.lua", "return " .. serializeValue(remoteRecs))

    Dump.stage = "Instances"
    refreshUI()
    emit(SESSION .. "/instances/instances.lua", "return " .. serializeValue(instanceRecs))

    if #attrRecs > 0 then
        local al = { "# attributes", "" }
        for _, a in ipairs(attrRecs) do
            al[#al + 1] = a.path
            for k, v in pairs(a.attrs) do al[#al + 1] = "  " .. k .. " = " .. tostring(v) end
        end
        emit(SESSION .. "/instances/attributes.txt", table.concat(al, "\n"))
    end
    if #valueRecs > 0 then
        local vl = { "# ValueBase", "" }
        for _, v in ipairs(valueRecs) do
            vl[#vl + 1] = string.format("%s | %s | %s", v.className, v.path, tostring(v.value))
        end
        emit(SESSION .. "/instances/values.txt", table.concat(vl, "\n"))
    end
    if #guiRecs > 0 then
        local gl = { "# gui", "" }
        for _, g in ipairs(guiRecs) do
            gl[#gl + 1] = string.format("%s | %s | visible=%s | text=%s",
                g.className, g.path, tostring(g.visible), tostring(g.text))
        end
        emit(SESSION .. "/gui/gui_tree.txt", table.concat(gl, "\n"))
    end
    if #assetRecs > 0 then
        local al = { "# assets", "" }
        for _, a in ipairs(assetRecs) do
            al[#al + 1] = string.format("%s | %s | %s", a.kind, a.id, a.path)
        end
        emit(SESSION .. "/assets/asset_ids.txt", table.concat(al, "\n"))
    end
    if #stringRecs > 0 then
        local seen, sl = {}, { "# strings", "" }
        for _, s in ipairs(stringRecs) do
            if not seen[s.value] then
                seen[s.value] = true
                sl[#sl + 1] = string.format("%s  -- from %s", s.value, s.script)
            end
        end
        emit(SESSION .. "/strings/strings.txt", table.concat(sl, "\n"))
    end

    local sm = {
        "Game: " .. GAME_NAME, "PlaceId: " .. tostring(game.PlaceId),
        "Timestamp: " .. os.date("%Y-%m-%d %H:%M:%S"), "Session: " .. SESSION, "",
        "Instances walked: " .. Dump.total, "Instances indexed: " .. Dump.instances,
        "Scripts found: " .. Dump.scripts, "Scripts readable: " .. Dump.readableScripts,
        "Remotes found: " .. Dump.remotes,
        "Attributes: " .. #attrRecs, "Values: " .. #valueRecs,
        "GUIs: " .. #guiRecs, "Assets: " .. #assetRecs, "Strings: " .. #stringRecs,
    }
    emit(SESSION .. "/meta/summary.txt", table.concat(sm, "\n"))

    Dump.running = false
    Dump.stage = Dump.stopRequested and "Stopped" or "Done"
    refreshUI()
    pushLog(string.format("Complete — %d files, %s → %s", Dump.filesWritten, fmtBytes(Dump.bytesWritten), SESSION))
    notify("Dump complete", string.format("%d files · %s", Dump.filesWritten, fmtBytes(Dump.bytesWritten)))
    if startToggleRef then pcall(function() startToggleRef.set(false) end) end
end

-- ============================================================
-- SNIFFER
-- ============================================================
local function snifferLog(inst, method, args)
    Sniffer.count = Sniffer.count + 1
    if Sniffer.count > Cfg.maxPayloadLog then return end
    local parts = {}
    for i = 1, math.min(#args, 8) do
        local v = args[i]; local t = typeof(v)
        if t == "Instance" then parts[#parts + 1] = v:GetFullName()
        elseif t == "string" then parts[#parts + 1] = string.format("%q", v:sub(1, 100))
        elseif t == "table" then parts[#parts + 1] = "{table}"
        else parts[#parts + 1] = tostring(v) end
    end
    local line = string.format("[%s] %s.%s | %s | [%s]",
        os.date("%H:%M:%S"), inst.ClassName, method, inst:GetFullName(), table.concat(parts, ", "))
    pushLog("SNIFF " .. line)
    if Sniffer.file and type(appendfile) == "function" then
        pcall(function() appendfile(Sniffer.file, line .. "\n") end)
    end
end

local function startSniffer()
    if Sniffer.active then return end
    ensureDir(SESSION .. "/remotes")
    Sniffer.file = SESSION .. "/remotes/payloads.log"
    writeFile(Sniffer.file, "# payload log — " .. os.date("%Y-%m-%d %H:%M:%S") .. "\n")
    local ok = pcall(function()
        local mt = getrawmetatable(game)
        local old = mt.__namecall
        setreadonly(mt, false)
        mt.__namecall = newcclosure(function(self, ...)
            if Sniffer.active then
                local m = getnamecallmethod()
                if m == "FireServer" or m == "InvokeServer" or m == "Fire" or m == "Invoke" then
                    pcall(snifferLog, self, m, { ... })
                end
            end
            return old(self, ...)
        end)
        setreadonly(mt, true)
    end)
    if ok then
        Sniffer.active = true
        pushLog("Sniffer ON")
        notify("Sniffer", "Live payload capture ON")
    else
        pushLog("Sniffer unavailable — no hookmetamethod")
        notify("Sniffer", "Executor lacks hookmetamethod")
    end
end

local function stopSniffer()
    if not Sniffer.active then return end
    Sniffer.active = false
    pushLog("Sniffer OFF — " .. Sniffer.count .. " captured")
end

-- ============================================================
-- RAYFIELD UI — ONLY confirmed-working widgets
-- ============================================================
local Window
if Rayfield then
    local okW, w = pcall(function()
        return Rayfield:CreateWindow({
            Name = "Universal Dumper",
            Subtitle = "HEX · " .. GAME_NAME,
            LoadingTitle = "Universal Dumper",
        })
    end)
    if okW then Window = w end
end

local function makeToggle(tab, name, flag, def, callback)
    if not tab then return nil end
    local ref = { set = function() end }
    pcall(function()
        local item = tab:CreateToggle({
            Name = name,
            Flag = flag,
            CurrentValue = def,
            Callback = function(v)
                pcall(callback, v)
            end,
        })
        if item and type(item.Set) == "function" then
            ref.set = function(v) pcall(function() item:Set(v) end) end
        end
    end)
    return ref
end

local function makeButton(tab, name, callback)
    if not tab then return end
    pcall(function()
        tab:CreateButton({
            Name = name,
            Callback = function()
                pcall(callback)
            end,
        })
    end)
end

if Window then
    local dumpTab = nil
    local sniffTab = nil
    local cfgTab = nil

    pcall(function() dumpTab = Window:CreateTab({ Name = "DUMP" }) end)
    pcall(function() sniffTab = Window:CreateTab({ Name = "SNIFFER" }) end)
    pcall(function() cfgTab = Window:CreateTab({ Name = "CONFIG" }) end)

    startToggleRef = makeToggle(dumpTab, "Start Dumping", "DumpEnabled", false, function(on)
        if on then
            task.spawn(function()
                local ok, err = pcall(runDump)
                if not ok then pushLog("Dump error: " .. tostring(err)) end
            end)
        else
            Dump.stopRequested = true
            Dump.stage = "Stop requested"
            refreshUI()
        end
    end)

    makeButton(dumpTab, "Stop Dump", function()
        Dump.stopRequested = true
        Dump.stage = "Stop requested"
        refreshUI()
        pushLog("Stop requested")
    end)

    makeButton(dumpTab, "Copy Session Path", function()
        local ok = pcall(function() setclipboard(SESSION) end)
        if ok then
            pushLog("Copied: " .. SESSION)
            notify("Copied", SESSION)
        else
            pushLog("setclipboard unavailable — " .. SESSION)
        end
    end)

    makeButton(dumpTab, "Show / Hide HEX Panel", function()
        setOverlayVisible(not overlayVisible)
        notify("HEX Panel", overlayVisible and "Visible" or "Hidden")
    end)

    makeButton(dumpTab, "Print Summary to Console", function()
        local ok, data = pcall(function() return readfile(SESSION .. "/meta/summary.txt") end)
        if ok and data then print(data) else pushLog("No summary yet.") end
    end)

    makeToggle(sniffTab, "Live Payload Sniffer", "SniffEnabled", false, function(on)
        if on then startSniffer() else stopSniffer() end
    end)

    makeButton(sniffTab, "Print Sniffer Count", function()
        pushLog("Sniffer captured: " .. Sniffer.count)
        notify("Sniffer", Sniffer.count .. " payloads captured")
    end)

    makeToggle(cfgTab, "Collect Scripts", "cfgScripts", true, function(v) Cfg.dumpScripts = v end)
    makeToggle(cfgTab, "Collect Attributes", "cfgAttr", true, function(v) Cfg.dumpAttributes = v end)
    makeToggle(cfgTab, "Collect GUIs", "cfgGui", true, function(v) Cfg.dumpGuis = v end)
    makeToggle(cfgTab, "Collect Assets", "cfgAssets", true, function(v) Cfg.dumpAssets = v end)
    makeToggle(cfgTab, "Extract Strings", "cfgStrings", true, function(v) Cfg.extractStrings = v end)
else
    log("Rayfield failed to load — HEX overlay + keybind active")
end

-- Keybind: RightControl toggles HEX panel
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightControl then
        setOverlayVisible(not overlayVisible)
    end
end)

-- ============================================================
-- BOOT
-- ============================================================
refreshUI()
pushLog("HEX UI ready — " .. GAME_NAME .. " (" .. tostring(game.PlaceId) .. ")")
pushLog("Output → " .. SESSION)
notify("Universal Dumper", "Ready. Start Dumping in DUMP tab.")
log("BOOT COMPLETE")
