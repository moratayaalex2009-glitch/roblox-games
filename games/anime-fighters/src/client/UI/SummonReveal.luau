--!strict
-- Summon reveal: wind-up (shaking orb that tints toward the best rarity),
-- white flash, then rarity-colored cards popping in one by one. Legendary and
-- Mythic pulls get a longer wind-up, screen shake, spinning rays, a colored
-- flash and a banner. play() yields until the player taps Continue.
-- Everything shown here was already decided by the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Theme = require(script.Parent.Theme)
local Kit = require(script.Parent.Kit)
local FighterCard = require(script.Parent.FighterCard)

local SummonReveal = {}

local WIND_UP = 0.9
local BIG_WIND_UP = 1.6
local CARD_STAGGER = 0.08
local SHAKE_STEP = TweenInfo.new(0.05, Enum.EasingStyle.Linear)
local RAY_SPIN = TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1)

local gui: ScreenGui? = nil

local function getGui(): ScreenGui
	if gui then
		return gui
	end
	local g = Kit.screenGui("SummonReveal", 50)
	g.IgnoreGuiInset = true -- full-bleed overlay
	gui = g
	return g
end

local function bestRarity(results: { Types.OwnedFighter }): Types.Rarity
	local best: Types.Rarity = "Common"
	for _, owned in results do
		local def = AnimeConfig.Fighters[owned.fighterId]
		if def and AnimeConfig.rarityRank(def.rarity) > AnimeConfig.rarityRank(best) then
			best = def.rarity
		end
	end
	return best
end

local function shake(target: GuiObject, seconds: number, strength: number)
	local origin = target.Position
	local steps = math.floor(seconds / SHAKE_STEP.Time)
	for i = 1, steps do
		local fade = 1 - i / steps * 0.5
		local offset = UDim2.fromScale((math.random() - 0.5) * strength * fade, (math.random() - 0.5) * strength * fade)
		TweenService:Create(target, SHAKE_STEP, { Position = origin + offset }):Play()
		task.wait(SHAKE_STEP.Time)
	end
	target.Position = origin
end

local function makeRays(parent: Instance, color: Color3): Frame
	local holder = Kit.frame(parent, {
		name = "Rays",
		size = UDim2.fromScale(0.9, 0.9),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		transparency = 1,
		corner = 0,
		aspect = 1,
		z = 2,
	})
	for i = 1, 8 do
		local ray = Kit.frame(holder, {
			size = UDim2.fromScale(0.06, 1),
			pos = UDim2.fromScale(0.5, 0.5),
			anchor = Vector2.new(0.5, 0.5),
			color = color,
			transparency = 0.55,
			corner = 0.5,
			z = 2,
		})
		ray.Rotation = i * 22.5
	end
	TweenService:Create(holder, RAY_SPIN, { Rotation = 360 }):Play()
	return holder
end

function SummonReveal.play(results: { Types.OwnedFighter })
	local screen = getGui()
	local best = bestRarity(results)
	local big = AnimeConfig.rarityRank(best) >= AnimeConfig.rarityRank("Legendary")
	local bestColor = Theme.Rarity[best]

	local root = Kit.frame(screen, {
		name = "Reveal",
		color = Theme.Colors.Background,
		transparency = 0.1,
		corner = 0,
	})
	root.Active = true -- swallow taps behind the overlay

	-- 1. Wind-up: orb pulses, shakes and drifts toward the best rarity color.
	local orb = Kit.frame(root, {
		name = "Orb",
		size = UDim2.fromScale(0.22, 0.22),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Theme.Colors.White,
		corner = 0.5,
		stroke = 5,
		strokeColor = Theme.Colors.Gold,
		aspect = 1,
		z = 3,
	})
	local windUp = if big then BIG_WIND_UP else WIND_UP
	local tint = if AnimeConfig.rarityRank(best) >= AnimeConfig.rarityRank("Epic") then bestColor else Theme.Colors.Orange
	TweenService:Create(orb, TweenInfo.new(windUp, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundColor3 = tint }):Play()
	TweenService:Create(Kit.scaleOf(orb), TweenInfo.new(windUp, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 1.5 }):Play()
	if big then
		makeRays(root, bestColor)
		task.spawn(shake, root, windUp, 0.02)
	end
	shake(orb, windUp, 0.04)
	orb:Destroy()

	-- 2. Flash.
	local flash = Kit.frame(root, {
		name = "Flash",
		color = if big then bestColor else Theme.Colors.White,
		corner = 0,
		z = 20,
	})
	TweenService:Create(flash, Theme.Tween.Flash, { BackgroundTransparency = 1 }):Play()
	task.delay(Theme.Tween.Flash.Time, function()
		flash:Destroy()
	end)

	-- 3. Cards.
	local single = #results == 1
	local holder = Kit.frame(root, {
		name = "Cards",
		size = if single then UDim2.fromScale(0.3, 0.55) else UDim2.fromScale(0.8, 0.62),
		pos = UDim2.fromScale(0.5, 0.45),
		anchor = Vector2.new(0.5, 0.5),
		transparency = 1,
		corner = 0,
		z = 5,
	})
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = if single then UDim2.fromScale(1, 1) else UDim2.fromScale(0.18, 0.47)
	grid.CellPadding = UDim2.fromScale(0.02, 0.04)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Center
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = holder
	local cellRatio = Instance.new("UIAspectRatioConstraint")
	cellRatio.AspectRatio = 0.72
	cellRatio.Parent = grid

	for i, owned in results do
		local card = FighterCard.new(holder, owned, false, { order = i, z = 6 })
		local scale = Kit.scaleOf(card)
		scale.Scale = 0
		local def = AnimeConfig.Fighters[owned.fighterId]
		local isBig = def ~= nil and AnimeConfig.rarityRank(def.rarity) >= AnimeConfig.rarityRank("Legendary")
		TweenService:Create(scale, Theme.Tween.Open, { Scale = if isBig then 1.08 else 1 }):Play()
		if isBig and def then
			local glow = Instance.new("UIStroke")
			glow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			glow.Thickness = 8
			glow.Color = Theme.Rarity[def.rarity]
			glow.Parent = card
			TweenService:Create(glow, TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Thickness = 3 }):Play()
		end
		task.wait(if isBig then 0.4 else CARD_STAGGER)
	end

	if big then
		local banner = Kit.label(root, {
			text = `{string.upper(best)}!`,
			size = UDim2.fromScale(0.6, 0.12),
			pos = UDim2.fromScale(0.5, 0.08),
			anchor = Vector2.new(0.5, 0),
			font = Theme.Fonts.Heading,
			textColor = bestColor,
			maxText = Theme.TextSize.Huge,
			z = 8,
		})
		Kit.scaleOf(banner).Scale = 0
		TweenService:Create(Kit.scaleOf(banner), Theme.Tween.Open, { Scale = 1 }):Play()
		task.spawn(shake, holder, 0.4, 0.015)
	end

	-- 4. Wait for the player.
	local continueButton = Kit.button(root, {
		text = "Continue",
		size = UDim2.fromScale(0.22, 0.1),
		pos = UDim2.fromScale(0.5, 0.95),
		anchor = Vector2.new(0.5, 1),
		color = Theme.Colors.Orange,
		maxText = Theme.TextSize.Heading,
		z = 9,
	})
	continueButton.Activated:Wait()
	root:Destroy()
end

return SummonReveal
