--!strict
-- EnemyView: renders the CURRENT enemy of this client's battle as a local
-- model (other players never see it, so arenas never overlap), plus pooled
-- BillboardGui damage numbers. Purely visual: HP and kills come from the server.
--
-- Model lookup (first match wins):
--   ReplicatedStorage.Assets.Enemies.<enemyId>   e.g. "CorruptedToadSage"
--   ReplicatedStorage.Assets.Enemies.<role>      "Wave" | "Elite" | "MiniBoss" | "Boss"
--   generated placeholder block figure
-- Placement: workspace.Worlds.World<N>.Arena.EnemySpawn (a BasePart), else
-- 16 studs in front of the local character.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Types = require(ReplicatedStorage.Shared.Types)
local Theme = require(script.Parent.Parent.UI.Theme)

local EnemyView = {}

local POOL_SIZE = 16
local POPUP_MAX_DISTANCE = 150
local ROLE_SIZE: { [Types.EnemyRole]: Vector3 } = {
	Wave = Vector3.new(3, 5, 2),
	Elite = Vector3.new(4, 7, 3),
	MiniBoss = Vector3.new(6, 10, 4),
	Boss = Vector3.new(9, 15, 6),
}
local ROLE_COLOR: { [Types.EnemyRole]: Color3 } = {
	Wave = Color3.fromHex("#5b4b8a"),
	Elite = Color3.fromHex("#8a3b6e"),
	MiniBoss = Color3.fromHex("#b4462b"),
	Boss = Color3.fromHex("#2b1b4f"),
}

local player = Players.LocalPlayer
local model: Model? = nil
local anchorPart: BasePart? = nil
local highlight: Highlight? = nil
local currentSerial = 0

type Popup = { gui: BillboardGui, label: TextLabel, busy: boolean }
local pool: { Popup } = {}

--------------------------------------------------------------------------------
-- Model
--------------------------------------------------------------------------------

local function findTemplate(enemyId: string, role: Types.EnemyRole): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local enemies = assets and assets:FindFirstChild("Enemies")
	if not enemies then
		return nil
	end
	local byId = enemies:FindFirstChild(enemyId)
	if byId and byId:IsA("Model") then
		return byId
	end
	local byRole = enemies:FindFirstChild(role)
	if byRole and byRole:IsA("Model") then
		return byRole
	end
	return nil
end

local function placeholder(role: Types.EnemyRole): Model
	local m = Instance.new("Model")
	local size = ROLE_SIZE[role]
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = size
	body.Color = ROLE_COLOR[role]
	body.Material = Enum.Material.SmoothPlastic
	body.Parent = m
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.one * size.X * 0.8
	head.Color = ROLE_COLOR[role]:Lerp(Color3.new(1, 1, 1), 0.2)
	head.CFrame = CFrame.new(0, size.Y / 2 + head.Size.Y / 2 - 0.2, 0)
	head.Parent = m
	m.PrimaryPart = body
	return m
end

local function spawnCFrame(world: number): CFrame?
	local worlds = workspace:FindFirstChild("Worlds")
	local folder = worlds and worlds:FindFirstChild(`World{world}`)
	local arena = folder and folder:FindFirstChild("Arena")
	local spawn = arena and arena:FindFirstChild("EnemySpawn")
	if spawn and spawn:IsA("BasePart") then
		return spawn.CFrame
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		if look.Magnitude < 0.01 then
			look = Vector3.zAxis
		end
		local origin = root.Position + look.Unit * 16 - Vector3.new(0, 3, 0)
		local facing = Vector3.new(root.Position.X, origin.Y, root.Position.Z)
		return CFrame.lookAt(origin, facing)
	end
	return nil
end

local function despawn(instant: boolean)
	local old = model
	model, anchorPart, highlight = nil, nil, nil
	if not old then
		return
	end
	if instant then
		old:Destroy()
		return
	end
	-- Death: shrink away via a tweened NumberValue driving Model:ScaleTo.
	local scale = Instance.new("NumberValue")
	scale.Value = 1
	scale.Changed:Connect(function(v)
		if old.Parent then
			old:ScaleTo(math.max(0.05, v))
		end
	end)
	local tween = TweenService:Create(scale, Theme.Tween.Close, { Value = 0.05 })
	tween.Completed:Once(function()
		old:Destroy()
		scale:Destroy()
	end)
	tween:Play()
end

function EnemyView.show(state: Types.BattleState)
	if state.enemySerial == currentSerial or state.enemySerial == 0 then
		return
	end
	currentSerial = state.enemySerial
	despawn(false)

	local cf = spawnCFrame(state.world)
	if not cf then
		return
	end
	local template = findTemplate(state.enemyId, state.enemyRole)
	local m = if template then template:Clone() else placeholder(state.enemyRole)
	m.Name = "LocalEnemy"
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	local _, size = m:GetBoundingBox()
	m:PivotTo(cf + Vector3.new(0, size.Y / 2, 0))

	local h = Instance.new("Highlight")
	h.FillColor = Theme.Colors.White
	h.FillTransparency = 1
	h.OutlineColor = if state.enemyRole == "Boss" or state.enemyRole == "MiniBoss" then Theme.Colors.Orange else Theme.Colors.White
	h.Parent = m
	m.Parent = workspace

	model = m
	highlight = h
	anchorPart = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
	if m.PrimaryPart == nil and anchorPart then
		m.PrimaryPart = anchorPart
	end
end

function EnemyView.clear()
	currentSerial = 0
	despawn(true)
end

function EnemyView.kill()
	currentSerial = 0
	despawn(false)
end

--------------------------------------------------------------------------------
-- Damage numbers (pooled billboards)
--------------------------------------------------------------------------------

local function newPopup(): Popup
	local gui = Instance.new("BillboardGui")
	gui.Name = "DamagePopup"
	gui.Size = UDim2.fromScale(4, 1.6)
	gui.AlwaysOnTop = true
	gui.MaxDistance = POPUP_MAX_DISTANCE
	gui.LightInfluence = 0
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Theme.Fonts.Heading
	label.TextStrokeTransparency = 0
	label.TextStrokeColor3 = Theme.Colors.Outline
	label.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	return { gui = gui, label = label, busy = false }
end

local function takePopup(): Popup?
	for _, popup in pool do
		if not popup.busy then
			return popup
		end
	end
	if #pool < POOL_SIZE then
		local popup = newPopup()
		table.insert(pool, popup)
		return popup
	end
	return nil -- pool exhausted: drop this number rather than allocate more
end

-- flags: 1 crit, 2 ultimate, 4 miss. `mine` = the local player's hit.
function EnemyView.hit(text: string, flags: number, mine: boolean)
	local part = anchorPart
	local m = model
	if not part or not m or not m.Parent then
		return
	end
	local isUlt = bit32.band(flags, 2) ~= 0
	local isCrit = bit32.band(flags, 1) ~= 0
	local isMiss = bit32.band(flags, 4) ~= 0

	local h = highlight
	if h and not isMiss then
		h.FillTransparency = 0.4
		TweenService:Create(h, Theme.Tween.Flash, { FillTransparency = 1 }):Play()
	end

	local popup = takePopup()
	if not popup then
		return
	end
	popup.busy = true
	local scale = if isUlt then 2 elseif isCrit then 1.5 elseif mine then 1 else 0.7
	popup.gui.Size = UDim2.fromScale(4 * scale, 1.6 * scale)
	popup.label.Text = text
	popup.label.TextColor3 = if isMiss then Theme.Colors.Muted
		elseif isUlt then Theme.Colors.Orange
		elseif isCrit then Theme.Colors.Gold
		else Theme.Colors.White
	popup.label.TextTransparency = if mine then 0 else 0.3
	popup.label.TextStrokeTransparency = 0
	local _, size = m:GetBoundingBox()
	local start = Vector3.new((math.random() - 0.5) * size.X, size.Y * 0.35, (math.random() - 0.5) * 1)
	popup.gui.Adornee = part
	popup.gui.StudsOffsetWorldSpace = start
	popup.gui.Enabled = true

	local float = TweenService:Create(popup.gui, Theme.Tween.Float, { StudsOffsetWorldSpace = start + Vector3.new(0, 3, 0) })
	TweenService:Create(popup.label, Theme.Tween.Float, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	float.Completed:Once(function()
		popup.gui.Enabled = false
		popup.gui.Adornee = nil
		popup.busy = false
	end)
	float:Play()
end

return EnemyView
