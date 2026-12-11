--!strict
-- BreakableService: crates/coin piles tagged "Breakable" with a World attribute.
--  * HP lives on the server (crateHealth x optional HealthScale attribute) and is
--    mirrored to HP/MaxHP attributes for health bars.
--  * The client only says which breakable it wants ("Target"). Every tick the
--    server re-checks world + distance and applies the player's team power.
--  * Coins are split by damage share and scaled by GameConfig.coinMultiplier.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local DataService = require(script.Parent.DataService)
local PetService = require(script.Parent.PetService)
local Guard = require(script.Parent.Parent.Util.Guard)

type Breakable = {
	instance: Instance,
	world: number,
	scale: number,
	maxHp: number,
	hp: number,
	damageBy: { [Player]: number },
	broken: boolean,
}

local TAG = Constants.BreakableTag
local REACH = Constants.BreakableReach
local TICK_REACH = REACH * 1.25 -- slack for movement between target and tick

local breakables: { [Instance]: Breakable } = {}
local targets: { [Player]: Breakable } = {}

local BreakableService = {}

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("Model") then
		return instance:GetPivot().Position
	elseif instance:IsA("BasePart") then
		return instance.Position
	end
	return nil
end

local function inReach(player: Player, breakable: Breakable, reach: number): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	local position = positionOf(breakable.instance)
	return position ~= nil and (root.Position - position).Magnitude <= reach
end

local function attach(instance: Instance)
	if not instance:IsDescendantOf(workspace) then
		return
	end
	local world = Guard.int(instance:GetAttribute("World"), 1, #GameConfig.Worlds)
	if not world then
		warn(
			`[BreakableService] {instance:GetFullName()} needs a World attribute (1-{#GameConfig.Worlds})`
		)
		return
	end
	local rawScale = instance:GetAttribute("HealthScale")
	local scale = if typeof(rawScale) == "number" and rawScale == rawScale
		then math.clamp(rawScale, 0.1, 100)
		else 1
	local maxHp = GameConfig.Worlds[world].crateHealth * scale
	breakables[instance] = {
		instance = instance,
		world = world,
		scale = scale,
		maxHp = maxHp,
		hp = maxHp,
		damageBy = {},
		broken = false,
	}
	instance:SetAttribute("MaxHP", maxHp)
	instance:SetAttribute("HP", maxHp)
end

local function detach(instance: Instance)
	local breakable = breakables[instance]
	if not breakable then
		return
	end
	breakables[instance] = nil
	for player, target in targets do
		if target == breakable then
			targets[player] = nil
		end
	end
end

local function payOut(breakable: Breakable)
	local position = positionOf(breakable.instance) or Vector3.zero
	local baseCoins = Constants.BaseCrateCoins * breakable.scale
	local coinsEarned = Remotes.event("CoinsEarned")
	for player, damage in breakable.damageBy do
		local profile = DataService.get(player)
		if profile and player.Parent == Players then
			local share = math.clamp(damage / breakable.maxHp, 0, 1)
			local mult = GameConfig.coinMultiplier(breakable.world, profile.rebirths)
			local coins = math.max(1, math.ceil(baseCoins * mult * share))
			profile.coins += coins
			DataService.markChanged(player, "currency")
			coinsEarned:FireClient(player, coins, position)
		end
	end
end

local function breakIt(breakable: Breakable)
	breakable.broken = true
	payOut(breakable)
	local instance = breakable.instance
	local parent = instance.Parent
	detach(instance)
	instance.Parent = nil -- hides it for everyone; the tag stays on the instance
	task.delay(Constants.BreakableRespawnSeconds, function()
		if parent and parent:IsDescendantOf(workspace) and instance.Parent == nil then
			instance.Parent = parent -- re-fires the tag's added signal -> attach() resets HP
		end
	end)
end

-- Tell the client the server is no longer attacking `instance` for it, so its
-- UI doesn't keep showing a target that isn't being hit.
local function clearTarget(player: Player, instance: Instance?)
	targets[player] = nil
	if instance and player.Parent == Players then
		Remotes.event("TargetCleared"):FireClient(player, instance)
	end
end

local function onTarget(player: Player, targetArg: unknown)
	if not Guard.allow(player, "Target", 10, 10) then
		return
	end
	if targetArg == nil then
		targets[player] = nil
		return
	end
	if typeof(targetArg) ~= "Instance" then
		return
	end
	local breakable = breakables[targetArg]
	local profile = DataService.get(player)
	if
		not breakable
		or breakable.broken
		or not profile
		or breakable.world ~= profile.currentWorld
		or not inReach(player, breakable, REACH)
	then
		-- rejected: the client already switched its UI to this target, so drop
		-- the old one too and say so
		clearTarget(player, targetArg)
		return
	end
	targets[player] = breakable
end

local function tick()
	for player, breakable in targets do
		local profile = DataService.get(player)
		if
			not profile
			or breakable.broken
			or breakable.world ~= profile.currentWorld
			or not inReach(player, breakable, TICK_REACH)
		then
			-- a broken crate is handled by the client (it retargets); other drops are announced
			clearTarget(player, if breakable.broken then nil else breakable.instance)
			continue
		end
		local damage =
			math.min(breakable.hp, math.max(Constants.MinDamage, PetService.teamPower(profile)))
		breakable.hp -= damage
		breakable.damageBy[player] = (breakable.damageBy[player] or 0) + damage
		breakable.instance:SetAttribute("HP", breakable.hp)
		if breakable.hp <= 0 then
			breakIt(breakable)
		end
	end
end

function BreakableService.init()
	Remotes.event("Target").OnServerEvent:Connect(onTarget)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(attach)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(detach)
	Players.PlayerRemoving:Connect(function(player)
		targets[player] = nil
		for _, breakable in breakables do
			breakable.damageBy[player] = nil
		end
	end)
end

function BreakableService.start()
	for _, instance in CollectionService:GetTagged(TAG) do
		attach(instance)
	end
	while true do
		task.wait(Constants.BreakableTickSeconds)
		tick()
	end
end

return BreakableService
