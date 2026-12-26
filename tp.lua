--[[ Best Teleport - nickname scan, wall dodge, noclip fallback ]]
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Physics = game:GetService("PhysicsService")
local WS = game:GetService("Workspace")

local VER = "1.0"
local TAG = "[besttp2]"
local ERRS = 0
local STEP = "init"

local function getEnv()
 local ok, env = pcall(function()
  if getgenv then return getgenv() end
  return nil
 end)
 if ok and type(env) == "table" then return env end
 return _G
end
local ENV = getEnv()

local function log(m) pcall(function() print(TAG .. " [" .. STEP .. "] " .. tostring(m)) end) end
local function note(e) ERRS = ERRS + 1; log("swallowed " .. tostring(e)) end
local function guard(fn)
 return function(...)
  local r = table.pack(pcall(fn, ...))
  if not r[1] then note(r[2]) end
  return table.unpack(r, 2, r.n)
 end
end

if ENV.BESTTP then pcall(function() ENV.BESTTP.destroy() end) end

local REPAIR = {}
local function onRepair(name, fn) REPAIR[name] = fn end
local function repairAll()
 for name, fn in pairs(REPAIR) do
  local ok = pcall(fn)
  if not ok then note("repair " .. name) end
 end
end

local CORE = nil
do
 local ok, res = pcall(function()
  if gethui then return gethui() end
  return nil
 end)
 if ok and res then CORE = res end
end
if not CORE then CORE = game:GetService("CoreGui") end

local LP = Players.LocalPlayer
local waited = 0
while not LP and waited < 80 do
 task.wait(0.1)
 LP = Players.LocalPlayer
 waited = waited + 1
end
if not LP then error("no LocalPlayer") end

local V3 = Vector3.new
local C3 = Color3.fromRGB
local UD2 = UDim2.new
local UD = UDim.new

local function clamp(v, lo, hi)
 if v < lo then return lo end
 if v > hi then return hi end
 return v
end
local function dist2(a, b)
 local dx = a.X - b.X
 local dz = a.Z - b.Z
 return math.sqrt(dx * dx + dz * dz)
end
local function dist3(a, b)
 local dx = a.X - b.X
 local dy = a.Y - b.Y
 local dz = a.Z - b.Z
 return math.sqrt(dx * dx + dy * dy + dz * dz)
end
local function nowT() return os.clock() end
local function round(v) return math.floor(v + 0.5) end

local CFG = {
 panelW = 250,
 panelH = 300,
 chipSize = 34,
 moveSpeed = 130,
 stepRate = 1 / 60,
 arrive = 4.5,
 fanSteps = 12,
 fanSpread = 100,
 wallRay = 9,
 clearance = 2.4,
 maxTries = 260,
 errBudget = 18,
 guardTick = 0.45,
}

local ST = {
 alive = true,
 on = false,
 busy = false,
 beat = 0,
 onAt = 0,
 target = nil,
 results = {},
 noclip = false,
 dodges = 0,
 groupOk = false,
 savedParts = {},
 diag = "idle",
}

local COL = C3(214, 62, 62)
local ON = C3(58, 208, 108)
local BG = C3(14, 15, 20)
local FG = C3(232, 236, 242)
local MUT = C3(140, 146, 158)
local CHIP = C3(30, 33, 40)
local ACC = C3(120, 200, 255)
local GROUP = "BestTpGhost"

STEP = "group"
pcall(function()
 Physics:RegisterCollisionGroup(GROUP)
 ST.groupOk = true
end)
pcall(function()
 Physics:CollisionGroupSetCollidable(GROUP, "Default", false)
end)

STEP = "gui"
local gui = Instance.new("ScreenGui")
gui.Name = "BESTTP"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 876
pcall(function() gui.Parent = CORE end)
pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
pcall(function() if protectgui then protectgui(gui) end end)
onRepair("gui", function()
 if gui and gui.Parent ~= CORE then pcall(function() gui.Parent = CORE end) end
end)

local function corner(inst, r)
 local c = Instance.new("UICorner")
 c.CornerRadius = r
 c.Parent = inst
 return c
end
local function stroke(inst, col, th, tr)
 local s = Instance.new("UIStroke")
 s.Color = col
 s.Thickness = th
 s.Transparency = tr or 0
 s.Parent = inst
 return s
end

STEP = "panel"
local panel = Instance.new("Frame")
panel.Size = UD2(0, CFG.panelW, 0, CFG.panelH)
panel.Position = UD2(0, 16, 0, 100)
panel.BackgroundColor3 = BG
panel.BackgroundTransparency = 0.05
panel.BorderSizePixel = 0
panel.Active = true
panel.Parent = gui
corner(panel, UD(0, 14))
local pStroke = stroke(panel, C3(70, 78, 92), 1, 0.5)
onRepair("panel", function()
 if panel and panel.Parent ~= gui then panel.Parent = gui end
end)

local title = Instance.new("TextLabel")
title.Size = UD2(1, -34, 0, 22)
title.Position = UD2(0, 10, 0, 5)
title.BackgroundTransparency = 1
title.Text = "Teleport to Player"
title.TextColor3 = FG
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.Parent = panel

local xBtn = Instance.new("TextButton")
xBtn.Size = UD2(0, 24, 0, 22)
xBtn.Position = UD2(1, -30, 0, 5)
xBtn.BackgroundColor3 = CHIP
xBtn.BorderSizePixel = 0
xBtn.Text = "x"
xBtn.TextColor3 = C3(255, 160, 160)
xBtn.TextSize = 13
xBtn.Font = Enum.Font.GothamBold
xBtn.AutoButtonColor = false
xBtn.Parent = panel
corner(xBtn, UD(0, 7))

STEP = "search"
local searchWrap = Instance.new("Frame")
searchWrap.Size = UD2(1, -20, 0, 34)
searchWrap.Position = UD2(0, 10, 0, 32)
searchWrap.BackgroundColor3 = C3(24, 26, 32)
searchWrap.BorderSizePixel = 0
searchWrap.Parent = panel
corner(searchWrap, UD(0, 9))
local sStroke = stroke(searchWrap, C3(58, 64, 76), 1, 0.5)

local search = Instance.new("TextBox")
search.Size = UD2(1, -16, 1, -8)
search.Position = UD2(0, 8, 0, 4)
search.BackgroundTransparency = 1
search.Text = ""
search.PlaceholderText = "1 letter is enough"
search.PlaceholderColor3 = C3(96, 102, 114)
search.TextColor3 = FG
search.TextXAlignment = Enum.TextXAlignment.Center
search.Font = Enum.Font.GothamBold
search.TextSize = 13
search.ClearTextOnFocus = false
search.Parent = searchWrap
onRepair("search", function()
 if search and search.Parent ~= searchWrap then search.Parent = searchWrap end
end)

STEP = "results"
local listFrame = Instance.new("ScrollingFrame")
listFrame.Size = UD2(1, -20, 0, 148)
listFrame.Position = UD2(0, 10, 0, 72)
listFrame.BackgroundColor3 = C3(8, 9, 12)
listFrame.BorderSizePixel = 0
listFrame.ScrollBarThickness = 3
listFrame.CanvasSize = UD2(0, 0, 0, 0)
listFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
listFrame.Parent = panel
corner(listFrame, UD(0, 9))
local lList = Instance.new("UIListLayout")
lList.Padding = UD(0, 3)
lList.Parent = listFrame
local lPad = Instance.new("UIPadding")
lPad.PaddingTop = UD(0, 4)
lPad.PaddingLeft = UD(0, 4)
lPad.PaddingRight = UD(0, 4)
lPad.Parent = listFrame

local status = Instance.new("TextLabel")
status.Size = UD2(1, -20, 0, 18)
status.Position = UD2(0, 10, 0, 226)
status.BackgroundTransparency = 1
status.Text = " idle"
status.TextColor3 = MUT
status.TextXAlignment = Enum.TextXAlignment.Left
status.Font = Enum.Font.Code
status.TextSize = 10
status.Parent = panel

STEP = "button"
local mainBtn = Instance.new("TextButton")
mainBtn.Size = UD2(1, -20, 0, 40)
mainBtn.Position = UD2(0, 10, 0, 248)
mainBtn.BackgroundColor3 = COL
mainBtn.BorderSizePixel = 0
mainBtn.Text = "off"
mainBtn.TextColor3 = C3(255, 255, 255)
mainBtn.Font = Enum.Font.GothamBold
mainBtn.TextSize = 14
mainBtn.AutoButtonColor = false
mainBtn.Parent = panel
corner(mainBtn, UD(0, 11))

STEP = "chip"
local chip = Instance.new("TextButton")
chip.Size = UD2(0, CFG.chipSize, 0, CFG.chipSize)
chip.Position = UD2(0, 16, 0, 100)
chip.BackgroundColor3 = BG
chip.Text = "T"
chip.TextColor3 = ACC
chip.TextSize = 13
chip.Font = Enum.Font.GothamBold
chip.BorderSizePixel = 0
chip.AutoButtonColor = false
chip.Visible = false
chip.Parent = gui
corner(chip, UD(1, 0))
stroke(chip, C3(70, 78, 92), 1, 0.4)
onRepair("chip", function()
 if chip and chip.Parent ~= gui then chip.Parent = gui end
end)

STEP = "drag"
local function drag(frame)
 local held, sp, si = false, nil, nil
 frame.InputBegan:Connect(guard(function(i)
  if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
   held, sp, si = true, frame.Position, i.Position
  end
 end))
 UIS.InputChanged:Connect(guard(function(i)
  if not held then return end
  if i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch then
   local d = i.Position - si
   frame.Position = UD2(0, sp.X.Offset + d.X, 0, sp.Y.Offset + d.Y)
  end
 end))
 UIS.InputEnded:Connect(guard(function(i)
  if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
   held = false
  end
 end))
end
drag(panel)
drag(chip)

local function say(t, col)
 pcall(function()
  status.Text = " " .. tostring(t)
  status.TextColor3 = col or MUT
 end)
end

xBtn.MouseButton1Click:Connect(guard(function()
 panel.Visible = false
 chip.Visible = true
 chip.Position = UD2(0, panel.Position.X.Offset, 0, panel.Position.Y.Offset)
end))
chip.MouseButton1Click:Connect(guard(function()
 chip.Visible = false
 panel.Visible = true
 panel.Position = UD2(0, chip.Position.X.Offset, 0, chip.Position.Y.Offset)
end))

STEP = "match"
local function subseq(q, t)
 local qi = 1
 for i = 1, #t do
  if t:sub(i, i) == q:sub(qi, qi) then
   qi = qi + 1
   if qi > #q then return true end
  end
 end
 return false
end

local function scoreIn(q, t)
 if q == "" then return 0 end
 local ql = string.lower(q)
 local tl = string.lower(t)
 if tl == ql then return 1200 end
 if string.sub(tl, 1, #ql) == ql then return 900 - #tl end
 local pos = string.find(tl, ql, 1, true)
 if pos then return 700 - pos end
 if subseq(ql, tl) then return 400 - #tl * 0.5 end
 return 0
end

-- nickname first, real name only if the nickname gave nothing
local function scorePlayer(q, plr)
 local nick = scoreIn(q, plr.DisplayName) * 1.0
 if nick > 0 then return nick end
 local real = scoreIn(q, plr.Name) * 0.85
 if real > 0 then return real end
 return scoreIn(q, tostring(plr.UserId)) * 0.6
end

STEP = "scan"
local function scan()
 for _, c in ipairs(listFrame:GetChildren()) do
  if c:IsA("TextButton") then c:Destroy() end
 end
 ST.results = {}
 local q = search.Text
 if q == "" then
  say("type something")
  return 0
 end
 local found = {}
 for _, p in ipairs(Players:GetPlayers()) do
  if p ~= LP then
   local sc = scorePlayer(q, p)
   if sc > 0 then table.insert(found, { plr = p, score = sc }) end
  end
 end
 table.sort(found, function(a, b) return a.score > b.score end)
 for i, e in ipairs(found) do
  if i > 14 then break end
  local b = Instance.new("TextButton")
  b.Size = UD2(1, -8, 0, 26)
  b.BackgroundColor3 = C3(22, 24, 30)
  b.BorderSizePixel = 0
  b.Text = "  " .. e.plr.DisplayName .. "  (" .. e.plr.Name .. ")"
  b.TextColor3 = C3(226, 232, 240)
  b.TextXAlignment = Enum.TextXAlignment.Left
  b.Font = Enum.Font.Gotham
  b.TextSize = 10
  b.LayoutOrder = i
  b.Parent = listFrame
  corner(b, UD(0, 7))
  b.MouseButton1Click:Connect(guard(function()
   ST.target = e.plr
   for _, c in ipairs(listFrame:GetChildren()) do
    if c:IsA("TextButton") then c.BackgroundColor3 = C3(22, 24, 30) end
   end
   b.BackgroundColor3 = C3(34, 52, 42)
   say("picked " .. e.plr.Name, ACC)
  end))
  table.insert(ST.results, e.plr)
 end
 if #found == 0 then
  say("no match", C3(255, 170, 120))
 else
  ST.target = found[1].plr
  say(#found .. " found, tap one", ACC)
 end
 return #found
end

search:GetPropertyChangedSignal("Text"):Connect(guard(function()
 scan()
end))

STEP = "noclip"
local function noclipOn()
 if ST.noclip then return end
 ST.noclip = true
 ST.savedParts = {}
 local char = LP.Character
 if not char then return end
 for _, d in ipairs(char:GetDescendants()) do
  if d:IsA("BasePart") then
   ST.savedParts[d] = d.CanCollide
   pcall(function()
    d.CanCollide = false
    if ST.groupOk then d.CollisionGroup = GROUP end
   end)
  end
 end
end

local function noclipOff()
 if not ST.noclip then return end
 ST.noclip = false
 for part, col in pairs(ST.savedParts) do
  pcall(function()
   if part and part.Parent then
    part.CanCollide = col
    part.CollisionGroup = "Default"
   end
  end)
 end
 ST.savedParts = {}
end

STEP = "ray"
local function rayParams()
 local p = RaycastParams.new()
 p.FilterType = Enum.RaycastFilterType.Exclude
 local ex = {}
 if LP.Character then table.insert(ex, LP.Character) end
 p.FilterDescendantsInstances = ex
 p.IgnoreWater = true
 return p
end

local function blocked(from, to)
 local ok, hit = pcall(function()
  return WS:Raycast(from, to - from, rayParams())
 end)
 if not ok then return false end
 return hit ~= nil
end

STEP = "dodge"
local function dodge(from, to)
 local span = to - from
 local len = span.Magnitude
 if len < 0.3 then return nil end
 local dir = span.Unit
 local up = V3(0, 1, 0)
 local right = dir:Cross(up)
 if right.Magnitude < 0.01 then right = V3(1, 0, 0) end
 right = right.Unit
 local baseY = math.max(from.Y, to.Y) + CFG.clearance
 for step = 1, CFG.fanSteps do
  local ang = math.rad(CFG.fanSpread) * (step / CFG.fanSteps)
  for _, side in ipairs({ 1, -1 }) do
   local rot = CFrame.Angles(0, ang * side, 0)
   local cand = from + rot:VectorToWorldSpace(dir * len)
   cand = V3(cand.X, baseY, cand.Z)
   if not blocked(from, cand) and not blocked(cand, V3(to.X, baseY, to.Z)) then
    ST.dodges = ST.dodges + 1
    return V3(cand.X, to.Y, cand.Z)
   end
  end
 end
 local high = V3(to.X, baseY + 7, to.Z)
 if not blocked(from, high) then
  ST.dodges = ST.dodges + 1
  return high
 end
 return nil
end

STEP = "travel"
local function rootOf()
 local char = LP.Character
 if not char then return nil end
 return char:FindFirstChild("HumanoidRootPart")
end

local function targetPos(plr)
 if not plr or not plr.Parent then return nil end
 local char = plr.Character
 if not char then return nil end
 local r = char:FindFirstChild("HumanoidRootPart")
 if not r then return nil end
 return r.Position
end

local function travel(plr)
 local tries = 0
 ST.dodges = 0
 while ST.alive and tries < CFG.maxTries do
  tries = tries + 1
  local root = rootOf()
  if not root then
   say("body gone", C3(255, 170, 120))
   noclipOff()
   return false
  end
  local dest = targetPos(plr)
  if not dest then
   say("target gone", C3(255, 170, 120))
   noclipOff()
   return false
  end
  if dist3(root.Position, dest) <= CFG.arrive then
   say("arrived, " .. ST.dodges .. " dodges", ON)
   noclipOff()
   return true
  end
  local stepLen = math.min(CFG.moveSpeed * CFG.stepRate, dist3(root.Position, dest))
  local dir = (dest - root.Position).Unit
  local nextPos = root.Position + dir * stepLen
  if blocked(root.Position, nextPos) then
   local around = dodge(root.Position, nextPos)
   if around then
    nextPos = around
    if ST.noclip then noclipOff() end
    say("dodging wall " .. ST.dodges, C3(255, 210, 140))
   else
    noclipOn()
    say("boxed, noclip through", C3(140, 230, 255))
   end
  else
   if ST.noclip then noclipOff() end
  end
  local cf = CFrame.lookAt(nextPos, V3(dest.X, nextPos.Y, dest.Z))
  pcall(function()
   root.CFrame = cf
   root.AssemblyLinearVelocity = V3(0, 0, 0)
  end)
  RunService.RenderStepped:Wait()
 end
 noclipOff()
 say("gave up after " .. tries, C3(255, 170, 120))
 return false
end

STEP = "action"
local function run()
 if ST.busy then return end
 if search.Text == "" then
  say("type a name first", C3(255, 190, 130))
  return
 end
 if not ST.target or not ST.target.Parent then
  local n = scan()
  if n == 0 then return end
 end
 if not ST.target then
  say("no target", C3(255, 190, 130))
  return
 end
 ST.busy = true
 ST.onAt = nowT()
 pcall(function()
  mainBtn.BackgroundColor3 = ON
  mainBtn.Text = "moving"
  pStroke.Color = ON
  pStroke.Thickness = 2
 end)
 say("moving to " .. ST.target.Name, ON)
 local ok = pcall(travel, ST.target)
 if not ok then note("travel") end
 pcall(function()
  mainBtn.BackgroundColor3 = COL
  mainBtn.Text = "off"
  pStroke.Color = C3(70, 78, 92)
  pStroke.Thickness = 1
 end)
 ST.busy = false
end

mainBtn.MouseButton1Click:Connect(guard(run))

STEP = "loops"
local function supervise(name, body)
 task.spawn(function()
  while ST.alive do
   local ok = pcall(body)
   if not ok and ST.alive then
    note(name .. " loop died")
    task.wait(0.6)
   else
    task.wait(0.04)
   end
  end
 end)
end

supervise("guardian", function()
 ST.beat = ST.beat + 1
 if not gui.Parent then pcall(function() gui.Parent = CORE end) end
 if not panel.Visible and not chip.Visible then panel.Visible = true end
 if ST.beat % 7 == 0 then repairAll() end
 if ERRS > CFG.errBudget then
  ERRS = 0
  ST.busy = false
  say("recovered", ON)
 end
 task.wait(CFG.guardTick)
end)

supervise("watchdog", function()
 if ST.busy and nowT() - ST.onAt > 20 then
  ST.busy = false
  noclipOff()
  say("unlocked", C3(255, 200, 140))
 end
 if not ST.busy and ST.noclip then noclipOff() end
 task.wait(0.8)
end)

LP.CharacterRemoving:Connect(guard(function()
 ST.savedParts = {}
 ST.noclip = false
end))

STEP = "teardown"
local function destroy()
 ST.alive = false
 ST.busy = false
 pcall(noclipOff)
 pcall(function() gui:Destroy() end)
 ENV.BESTTP = nil
 log("unloaded")
end
ENV.BESTTP = { destroy = destroy, version = VER }

STEP = "ready"
say("idle", MUT)
log("loaded v" .. VER)
