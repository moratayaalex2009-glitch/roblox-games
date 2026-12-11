--!strict
-- TargetController: tap/click a Breakable to send your pets at it. Shows one
-- health bar on the current target (reads the server's HP/MaxHP attributes).
-- When the target breaks, picks the nearest breakable in reach. The server
-- re-validates world and distance every tick, so this is only a request.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Constants = require(ReplicatedStorage.Shared.Constants)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Components = require(script.Parent.Parent.UI.Components)
local Theme = require(script.Parent.Parent.UI.Theme)
local StateController = require(script.Parent.StateController)

local TAG = Constants.BreakableTag
local CLIENT_REACH = Constants.BreakableReach * 0.95 -- stay a little inside the server limit
local RAY_LENGTH = 500

local player = Players.LocalPlayer

local TargetController = {}

local current: Instance? = nil
local connections: { RBXScriptConnection } = {}

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("Model") then
		return instance:GetPivot().Position
	elseif instance:IsA("BasePart") then
		return instance.Position
	end
	return nil
end

local function rootPosition(): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function breakableFrom(instance: Instance?): Instance?
	local node = instance
	while node and node ~= workspace do
		if CollectionService:HasTag(node, TAG) then
			return node
		end
		node = node.Parent
	end
	return nil
end

local function inMyWorld(instance: Instance): boolean
	local state = StateController.get()
	return state ~= nil and instance:GetAttribute("World") == state.currentWorld
end

-- Health bar ----------------------------------------------------------------

local billboard = Instance.new("BillboardGui")
billboard.Name = "TargetHealth"
billboard.Size = UDim2.fromScale(5, 0.8) -- studs
billboard.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
billboard.AlwaysOnTop = true
billboard.MaxDistance = 150
billboard.Enabled = false
local barBlock =
	Components.block(billboard, { size = UDim2.fromScale(1, 1), corner = UDim.new(0.5, 0) })
barBlock.face.ClipsDescendants = true
local fill = Instance.new("Frame")
fill.BorderSizePixel = 0
fill.BackgroundColor3 = Theme.Colors.Good
fill.Size = UDim2.fromScale(1, 1)
Components.corner(fill, UDim.new(0.5, 0))
fill.Parent = barBlock.face
local hpLabel = Components.label(barBlock.face, {
	text = "",
	size = UDim2.fromScale(0.9, 0.75),
	position = UDim2.fromScale(0.5, 0.5),
	anchor = Vector2.new(0.5, 0.5),
	color = Theme.Colors.White,
	outlined = true,
})

local function updateBar(instance: Instance)
	local hp = instance:GetAttribute("HP")
	local maxHp = instance:GetAttribute("MaxHP")
	if typeof(hp) ~= "number" or typeof(maxHp) ~= "number" or maxHp <= 0 then
		return
	end
	hpLabel.Text = Format.short(math.max(0, hp))
	TweenService
		:Create(fill, Theme.Tween.Fast, { Size = UDim2.fromScale(math.clamp(hp / maxHp, 0, 1), 1) })
		:Play()
end

-- Targeting -----------------------------------------------------------------

local setTarget: (instance: Instance?) -> ()

local function nearest(): Instance?
	local origin = rootPosition()
	if not origin then
		return nil
	end
	local best: Instance? = nil
	local bestDistance = CLIENT_REACH
	for _, instance in CollectionService:GetTagged(TAG) do
		if instance:IsDescendantOf(workspace) and inMyWorld(instance) then
			local position = positionOf(instance)
			if position then
				local distance = (position - origin).Magnitude
				if distance < bestDistance then
					best, bestDistance = instance, distance
				end
			end
		end
	end
	return best
end

-- Local UI only (no server request).
local function clearLocal()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	current = nil
	billboard.Enabled = false
end

setTarget = function(instance: Instance?)
	clearLocal()
	current = instance
	Remotes.event("Target"):FireServer(instance)
	if not instance then
		billboard.Enabled = false
		return
	end
	local adornee: Instance? = if instance:IsA("Model")
		then instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
		else instance
	if adornee then
		billboard.Adornee = adornee
	end
	billboard.Enabled = adornee ~= nil
	updateBar(instance)
	table.insert(
		connections,
		instance:GetAttributeChangedSignal("HP"):Connect(function()
			updateBar(instance)
		end)
	)
	table.insert(
		connections,
		instance.AncestryChanged:Connect(function()
			if current == instance and not instance:IsDescendantOf(workspace) then
				-- broken (or streamed out): move on to the next one nearby
				task.defer(function()
					if current == instance then
						setTarget(nearest())
					end
				end)
			end
		end)
	)
end

local function onInput(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if
		input.UserInputType ~= Enum.UserInputType.MouseButton1
		and input.UserInputType ~= Enum.UserInputType.Touch
	then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local ray = camera:ViewportPointToRay(input.Position.X, input.Position.Y)
	local params = RaycastParams.new()
	local character = player.Character
	params.FilterDescendantsInstances = if character then { character } else {}
	params.FilterType = Enum.RaycastFilterType.Exclude
	local hit = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, params)
	local breakable = breakableFrom(if hit then hit.Instance else nil)
	-- re-tapping the current target re-sends it on purpose: the server may have
	-- dropped it (out of reach for a moment); its rate limit covers spam
	if not breakable or not inMyWorld(breakable) then
		return
	end
	local origin = rootPosition()
	local position = positionOf(breakable)
	if origin and position and (position - origin).Magnitude <= CLIENT_REACH then
		setTarget(breakable)
	end
end

function TargetController.start()
	billboard.Parent = player:WaitForChild("PlayerGui")
	UserInputService.InputBegan:Connect(onInput)
	Remotes.event("TargetCleared").OnClientEvent:Connect(function(instance: Instance)
		if current == instance then
			clearLocal()
		end
	end)
	StateController.onChanged(function(state)
		-- teleported away: drop a target from the old world
		if current and current:GetAttribute("World") ~= state.currentWorld then
			setTarget(nil)
		end
	end)
end

return TargetController
