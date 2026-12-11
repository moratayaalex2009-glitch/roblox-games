--!strict
-- HatchController: asks the server to hatch, then plays the reveal.
-- Wind-up: eggs shake harder for ~0.6s. Pop: flash + egg bursts. Reveal: pet
-- card pops in with its rarity color. Legendary/Secret get spinning rays, a
-- gold flash, a bigger card and a small screen shake.
-- The result is decided before the animation starts; the animation is theater.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Components = require(script.Parent.Parent.UI.Components)
local PetCard = require(script.Parent.Parent.UI.PetCard)
local Theme = require(script.Parent.Parent.UI.Theme)
local Request = require(script.Parent.Parent.Util.Request)

local Colors = Theme.Colors
local Tween = Theme.Tween

local SHAKE_ANGLES = { 7, -7, 11, -11, 16, -16, 0 } -- 7 x 0.075s ~ 0.55s wind-up
local SLOT_SPACING = 0.28
local AUTO_CLOSE_SECONDS = 4
local BIG_RARITIES = { Legendary = true, Secret = true }

local gui: ScreenGui? = nil
local busy = false

local HatchController = {}

local function play(tween: Tween): Tween
	tween:Play()
	return tween
end

local function getGui(): ScreenGui
	if not gui then
		gui = Components.screenGui("Hatch", 30, true)
	end
	return gui :: ScreenGui
end

local function makeEgg(slot: Frame, color: Color3): (CanvasGroup, UIScale)
	local group = Instance.new("CanvasGroup")
	group.Name = "Egg"
	group.BackgroundTransparency = 1
	group.AnchorPoint = Vector2.new(0.5, 0.5)
	group.Position = UDim2.fromScale(0.5, 0.5)
	group.Size = UDim2.fromScale(0.75, 0.75)
	Components.aspect(group, 0.8)
	group.Parent = slot
	local scale = Instance.new("UIScale")
	scale.Parent = group

	local shell = Instance.new("Frame")
	shell.AnchorPoint = Vector2.new(0.5, 0.5)
	shell.Position = UDim2.fromScale(0.5, 0.5)
	shell.Size = UDim2.fromScale(0.9, 0.9)
	shell.BackgroundColor3 = color
	Components.corner(shell, UDim.new(0.5, 0))
	Components.stroke(shell, Theme.Stroke + 1)
	shell.Parent = group

	local shine = Instance.new("Frame")
	shine.BackgroundColor3 = Colors.White
	shine.BackgroundTransparency = 0.35
	shine.Position = UDim2.fromScale(0.22, 0.16)
	shine.Size = UDim2.fromScale(0.18, 0.24)
	Components.corner(shine, UDim.new(0.5, 0))
	shine.Parent = shell
	return group, scale
end

local function makeRays(slot: Frame, color: Color3): Frame
	local rays = Instance.new("Frame")
	rays.Name = "Rays"
	rays.BackgroundTransparency = 1
	rays.AnchorPoint = Vector2.new(0.5, 0.5)
	rays.Position = UDim2.fromScale(0.5, 0.5)
	rays.Size = UDim2.fromScale(2.2, 2.2)
	Components.aspect(rays, 1)
	for i = 0, 7 do
		local ray = Instance.new("Frame")
		ray.BorderSizePixel = 0
		ray.BackgroundColor3 = color
		ray.BackgroundTransparency = 0.35
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.fromScale(0.07, 1)
		ray.Rotation = i * 22.5
		Components.corner(ray, UDim.new(0.5, 0))
		ray.Parent = rays
	end
	rays.Parent = slot
	play(
		TweenService:Create(
			rays,
			TweenInfo.new(4, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1),
			{ Rotation = 360 }
		)
	)
	return rays
end

local function flash(parent: Instance, color: Color3, strength: number)
	local frame = Instance.new("Frame")
	frame.Name = "Flash"
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 1 - strength
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = 10
	frame.Parent = parent
	local fade = play(
		TweenService:Create(
			frame,
			TweenInfo.new(0.35, Enum.EasingStyle.Quad),
			{ BackgroundTransparency = 1 }
		)
	)
	fade.Completed:Once(function()
		frame:Destroy()
	end)
end

local function shakeStage(stage: Frame)
	for _ = 1, 6 do
		local offset = UDim2.fromScale((math.random() - 0.5) * 0.02, (math.random() - 0.5) * 0.02)
		play(TweenService:Create(stage, TweenInfo.new(0.04), { Position = offset })).Completed:Wait()
	end
	play(TweenService:Create(stage, TweenInfo.new(0.04), { Position = UDim2.new() }))
end

local function windUp(eggs: { CanvasGroup }, scales: { UIScale })
	for _, scale in scales do
		play(
			TweenService:Create(
				scale,
				TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ Scale = 1.15 }
			)
		)
	end
	for _, angle in SHAKE_ANGLES do
		local last: Tween? = nil
		for _, egg in eggs do
			last = play(TweenService:Create(egg, Tween.Shake, { Rotation = angle }))
		end
		if last then
			last.Completed:Wait()
		end
	end
end

local function waitForDismiss(overlay: TextButton)
	local done = false
	local connection = overlay.Activated:Connect(function()
		done = true
	end)
	local deadline = os.clock() + AUTO_CLOSE_SECONDS
	while not done and os.clock() < deadline do
		task.wait()
	end
	connection:Disconnect()
end

local function makeOverlay(): TextButton
	local overlay = Instance.new("TextButton")
	overlay.Name = "Overlay"
	overlay.Text = ""
	overlay.AutoButtonColor = false
	overlay.BorderSizePixel = 0
	overlay.BackgroundColor3 = Colors.Dim
	overlay.BackgroundTransparency = 1
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.Parent = getGui()
	return overlay
end

-- Everything the reveal creates lives under `overlay`; the caller destroys it
-- even if this errors, so a failed reveal can never leave the screen blocked.
local function playReveal(overlay: TextButton, eggId: string, pets: { Types.OwnedPet })
	local egg = GameConfig.Eggs[eggId]
	play(TweenService:Create(overlay, Tween.Fade, { BackgroundTransparency = 0.35 }))

	local stage = Instance.new("Frame")
	stage.Name = "Stage"
	stage.BackgroundTransparency = 1
	stage.Size = UDim2.fromScale(1, 1)
	stage.Parent = overlay

	local slots: { Frame } = {}
	local eggs: { CanvasGroup } = {}
	local scales: { UIScale } = {}
	for i = 1, #pets do
		local slot = Instance.new("Frame")
		slot.Name = `Slot{i}`
		slot.BackgroundTransparency = 1
		slot.AnchorPoint = Vector2.new(0.5, 0.5)
		slot.Position = UDim2.fromScale(0.5 + (i - (#pets + 1) / 2) * SLOT_SPACING, 0.48)
		slot.Size = UDim2.fromScale(0.24, 0.5)
		Components.aspect(slot, 0.75)
		slot.Parent = stage
		local eggGroup, eggScale =
			makeEgg(slot, if egg then Theme.World[egg.world] else Colors.Pink)
		table.insert(slots, slot)
		table.insert(eggs, eggGroup)
		table.insert(scales, eggScale)
	end

	windUp(eggs, scales)

	-- Pop: eggs burst, cards appear
	local anyBig = false
	for _, pet in pets do
		local def = GameConfig.Pets[pet.petId]
		if def and BIG_RARITIES[def.rarity] then
			anyBig = true
		end
	end
	flash(overlay, if anyBig then Colors.Coin else Colors.White, if anyBig then 0.9 else 0.7)
	for i, eggGroup in eggs do
		play(TweenService:Create(scales[i], Tween.Fast, { Scale = 1.7 }))
		play(TweenService:Create(eggGroup, Tween.Fast, { GroupTransparency = 1 })).Completed:Once(
			function()
				eggGroup:Destroy()
			end
		)
	end

	local cards: { CanvasGroup } = {}
	for i, pet in pets do
		local def = GameConfig.Pets[pet.petId]
		local big = def ~= nil and BIG_RARITIES[def.rarity] == true
		if big and def then
			makeRays(slots[i], Theme.Rarity[def.rarity] or Colors.Coin)
		end
		local group = Instance.new("CanvasGroup")
		group.Name = "Card"
		group.BackgroundTransparency = 1
		group.Size = UDim2.fromScale(1, 1)
		group.Parent = slots[i]
		local scale = Instance.new("UIScale")
		scale.Scale = 0
		scale.Parent = group
		PetCard.build(group, pet, {
			size = UDim2.fromScale(0.94, 0.94),
			position = UDim2.fromScale(0.03, 0.03),
			corner = UDim.new(0.1, 0),
		})
		play(TweenService:Create(scale, Tween.Pop, { Scale = if big then 1.25 else 1 }))
		table.insert(cards, group)
	end
	if anyBig then
		task.spawn(shakeStage, stage)
	end

	task.wait(0.5)
	local hint = Components.label(overlay, {
		text = "Tap to continue",
		size = UDim2.fromScale(0.4, 0.06),
		position = UDim2.fromScale(0.5, 0.9),
		anchor = Vector2.new(0.5, 0.5),
		color = Colors.White,
		outlined = true,
	})
	hint.TextTransparency = 1
	play(TweenService:Create(hint, Tween.Fade, { TextTransparency = 0 }))

	waitForDismiss(overlay)

	for _, card in cards do
		play(TweenService:Create(card, Tween.Fade, { GroupTransparency = 1 }))
	end
	hint.Visible = false
	play(TweenService:Create(overlay, Tween.Fade, { BackgroundTransparency = 1 })).Completed:Wait()
end

-- Called by the Egg Shop. One hatch at a time; the server rate-limits anyway.
function HatchController.hatch(eggId: string, count: number)
	if busy then
		return
	end
	busy = true
	local result = Request.invoke("HatchEgg", eggId, count)
	local pets = result.pets
	if result.ok == true and typeof(pets) == "table" then
		local overlay = makeOverlay()
		local ok, err = pcall(function()
			playReveal(overlay, eggId, pets :: { Types.OwnedPet })
		end)
		overlay:Destroy()
		if not ok then
			warn("[HatchController] reveal failed:", err)
		end
	end
	busy = false
end

return HatchController
