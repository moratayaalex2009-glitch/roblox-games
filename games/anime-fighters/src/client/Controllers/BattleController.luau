--!strict
-- BattleController: Fight / Join buttons when idle; while fighting, the battle
-- HUD (wave counter, enemy name + role, HP bar with damage trail, boss timer,
-- ability effect chips, callouts), Ultimate button with cooldown fill, Auto
-- toggle, Leave, and the results card. Damage numbers go through EnemyView.
-- The client only REQUESTS start/join/leave/auto/ultimate; every number shown
-- comes from the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(script.Parent.Parent.Lib.Net)
local State = require(script.Parent.Parent.Lib.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Kit = require(script.Parent.Parent.UI.Kit)
local EnemyView = require(script.Parent.Parent.Battle.EnemyView)

local BattleController = {}

local HUD_REFRESH = 0.1 -- 10 Hz for timers/cooldowns; no per-frame work
local RESULTS_SECONDS = 4
local ULT_PRESS_LOCK = 0.6
local MAX_JOIN_ROWS = 3

local ROLE_TAG: { [Types.EnemyRole]: string } = { Wave = "", Elite = "ELITE", MiniBoss = "MINI-BOSS", Boss = "BOSS" }
local ROLE_COLOR: { [Types.EnemyRole]: Color3 } = {
	Wave = Theme.Colors.White,
	Elite = Theme.Rarity.Epic,
	MiniBoss = Theme.Colors.Orange,
	Boss = Theme.Colors.Red,
}
local EFFECT_TEXT: { [Types.EffectId]: string } = {
	Stunned = "KNOCKED BACK",
	Burned = "BURNED -50%",
	Copied = "COPIED",
	Vulnerable = "OPEN x2",
	Dodge = "DODGE 30%",
	Rage = "RAGE -50%",
}
local EFFECT_COLOR: { [Types.EffectId]: Color3 } = {
	Stunned = Theme.Colors.Muted,
	Burned = Theme.Colors.Orange,
	Copied = Theme.Rarity.Epic,
	Vulnerable = Theme.Colors.Green,
	Dodge = Theme.Colors.Blue,
	Rage = Theme.Colors.Red,
}

local player = Players.LocalPlayer

local gui: ScreenGui
local idleFrame: Frame
local fightButton: TextButton
local joinList: Frame
local hud: Frame
local waveLabel: TextLabel
local rightLabel: TextLabel
local nameLabel: TextLabel
local abilityLabel: TextLabel
local hpFill: Frame
local hpTrail: Frame
local hpText: TextLabel
local effectsRow: Frame
local calloutLabel: TextLabel
local controls: Frame
local ultButton: TextButton
local ultCooldown: Frame
local ultLabel: TextLabel
local autoButton: TextButton
local partyLabel: TextLabel
local resultsFrame: Frame
local resultsTitle: TextLabel
local resultsBody: TextLabel

local current: Types.BattleState? = nil
local inBattle = false
local ticker: RBXScriptConnection? = nil
local tickAccumulator = 0
local ultLockedUntil = 0
local resultsToken = 0
local calloutTween: Tween? = nil
local lastWorld = 0

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

--------------------------------------------------------------------------------
-- HUD rendering
--------------------------------------------------------------------------------

local function setHp(hp: number, maxHp: number, instant: boolean)
	local fraction = math.clamp(hp / math.max(1, maxHp), 0, 1)
	local size = UDim2.fromScale(fraction, 1)
	if instant then
		hpFill.Size = size
		hpTrail.Size = size
	else
		TweenService:Create(hpFill, Theme.Tween.Fast, { Size = size }):Play()
		TweenService:Create(hpTrail, Theme.Tween.Trail, { Size = size }):Play()
	end
	hpText.Text = `{Kit.formatNumber(hp)} / {Kit.formatNumber(maxHp)}`
end

local function renderEffects(state: Types.BattleState)
	for _, child in effectsRow:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local t = serverNow()
	for i, effect in state.effects do
		if effect.endsAt == 0 or effect.endsAt > t then
			local chip = Kit.label(effectsRow, {
				name = effect.id,
				text = EFFECT_TEXT[effect.id],
				size = UDim2.fromScale(0.24, 1),
				color = EFFECT_COLOR[effect.id],
				transparency = 0.1,
				corner = 0.5,
				font = Theme.Fonts.Heading,
				maxText = Theme.TextSize.Small,
				order = i,
			})
			chip:SetAttribute("EndsAt", effect.endsAt)
			Kit.pop(chip, 1.15)
		end
	end
end

local function callout(text: string)
	calloutLabel.Text = text
	calloutLabel.Visible = true
	calloutLabel.TextTransparency = 0
	calloutLabel.TextStrokeTransparency = 0.2
	Kit.pop(calloutLabel, 1.25)
	if calloutTween then
		calloutTween:Cancel()
	end
	local fade = TweenService:Create(calloutLabel, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.4), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	calloutTween = fade
	fade:Play()
end

-- Timers, cooldowns and effect chip expiry. Runs at 10 Hz while in battle.
local function refreshTimers()
	local state = current
	if not state then
		return
	end
	local t = serverNow()
	if state.phase == "Boss" and state.bossEndsAt then
		local left = state.bossEndsAt - t
		rightLabel.Text = Kit.formatTime(left)
		rightLabel.TextColor3 = if left <= 15 then Theme.Colors.Red else Theme.Colors.White
	end
	local cooldownLeft = state.ultimateReadyAt - t
	local fraction = math.clamp(cooldownLeft / AnimeConfig.Battle.ultimateCooldown, 0, 1)
	ultCooldown.Size = UDim2.fromScale(1, fraction)
	ultLabel.Text = if cooldownLeft > 0 then tostring(math.ceil(cooldownLeft)) else "ULT"
	for _, chip in effectsRow:GetChildren() do
		local endsAt = chip:GetAttribute("EndsAt")
		if typeof(endsAt) == "number" and endsAt > 0 and endsAt <= t then
			chip:Destroy()
		end
	end
end

local function setTicker(on: boolean)
	if on and not ticker then
		ticker = RunService.Heartbeat:Connect(function(dt)
			tickAccumulator += dt
			if tickAccumulator >= HUD_REFRESH then
				tickAccumulator = 0
				refreshTimers()
			end
		end)
	elseif not on and ticker then
		ticker:Disconnect()
		ticker = nil
	end
end

local function renderHud(state: Types.BattleState, enemyChanged: boolean)
	local waves = AnimeConfig.Battle.waves
	if state.phase == "Boss" then
		waveLabel.Text = `WAVE {waves}/{waves}`
		waveLabel.TextColor3 = Theme.Colors.Red
	else
		waveLabel.Text = `WAVE {math.min(state.wave, waves)}/{waves}`
		waveLabel.TextColor3 = Theme.Colors.Gold
		rightLabel.Text = if state.enemiesLeft > 0 then `{state.enemiesLeft} LEFT` else ""
		rightLabel.TextColor3 = Theme.Colors.White
	end
	local tag = ROLE_TAG[state.enemyRole]
	nameLabel.Text = if tag ~= "" then `[{tag}] {state.enemyName}` else state.enemyName
	nameLabel.TextColor3 = ROLE_COLOR[state.enemyRole]
	abilityLabel.Text = AnimeConfig.abilityText(state.enemyAbility) or ""
	setHp(state.enemyHp, state.enemyMaxHp, enemyChanged)
	if enemyChanged then
		Kit.pop(nameLabel, 1.15)
	end
	renderEffects(state)

	autoButton.Text = if state.auto then "AUTO: ON" else "AUTO: OFF"
	Kit.setButtonColor(autoButton, if state.auto then Theme.Colors.Green else Theme.Colors.PanelLight)
	partyLabel.Text = if #state.partyUserIds > 1 then `Party {#state.partyUserIds}/{AnimeConfig.Battle.maxPartySize}` else ""
	refreshTimers()
end

--------------------------------------------------------------------------------
-- Idle (Fight / Join)
--------------------------------------------------------------------------------

local function refreshJoinList()
	for _, child in joinList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local stats = State.stats
	if inBattle or not stats then
		return
	end
	local rowsShown = 0
	for _, other in Players:GetPlayers() do
		if rowsShown >= MAX_JOIN_ROWS then
			break
		end
		local hostingWorld = other:GetAttribute("BattleHosting")
		local partySize = other:GetAttribute("BattlePartySize")
		if other ~= player and hostingWorld == stats.currentWorld and typeof(partySize) == "number" and partySize < AnimeConfig.Battle.maxPartySize then
			rowsShown += 1
			local userId = other.UserId
			local button = Kit.button(joinList, {
				text = `Join {other.DisplayName} ({partySize}/{AnimeConfig.Battle.maxPartySize})`,
				size = UDim2.fromScale(1, 0.3),
				color = Theme.Colors.Blue,
				order = rowsShown,
				maxText = Theme.TextSize.Small,
			})
			button.Activated:Connect(function()
				Net.fire("JoinBattle", userId)
			end)
		end
	end
end

local function showIdle()
	idleFrame.Visible = true
	refreshJoinList()
end

local function enterBattle()
	inBattle = true
	idleFrame.Visible = false
	hud.Visible = true
	controls.Visible = true
	refreshJoinList()
	setTicker(true)
end

local function exitBattle(keepResults: boolean)
	inBattle = false
	hud.Visible = false
	controls.Visible = false
	if not keepResults then
		resultsFrame.Visible = false
	end
	setTicker(false)
	showIdle()
end

local function showResults(state: Types.BattleState)
	resultsToken += 1
	local token = resultsToken
	local cleared = state.phase == "Cleared"
	resultsTitle.Text = if cleared then "BOSS DEFEATED!" else "TIME UP!"
	resultsTitle.TextColor3 = if cleared then Theme.Colors.Gold else Theme.Colors.Red
	local rewards = state.rewards
	local lines: { string } = {}
	if rewards then
		table.insert(lines, `+{Kit.formatNumber(rewards.coins)} coins   +{rewards.gems} gems`)
		if rewards.material then
			table.insert(lines, `+{rewards.materialCount} {rewards.material}!`)
		end
	elseif not cleared then
		table.insert(lines, "Get stronger and try again. Wave coins were kept.")
	end
	if state.auto then
		table.insert(lines, `Next run in {AnimeConfig.Battle.autoRestartSeconds}s (Auto)`)
	end
	resultsBody.Text = table.concat(lines, "\n")
	resultsFrame.Visible = true
	Kit.scaleOf(resultsFrame).Scale = 0.6
	TweenService:Create(Kit.scaleOf(resultsFrame), Theme.Tween.Open, { Scale = 1 }):Play()
	task.delay(RESULTS_SECONDS, function()
		if resultsToken == token then
			resultsFrame.Visible = false
		end
	end)
end

--------------------------------------------------------------------------------
-- Server events
--------------------------------------------------------------------------------

local function onState(state: Types.BattleState)
	local previous = current
	if state.phase == "Ended" then
		if previous and previous.sessionId == state.sessionId then
			current = nil
			EnemyView.clear()
			exitBattle(false)
		end
		return
	end

	local enemyChanged = not previous or previous.enemySerial ~= state.enemySerial
	current = state
	if not inBattle then
		enterBattle()
	end
	if state.event then
		callout(state.event)
	end

	if state.phase == "Cleared" or state.phase == "Failed" then
		if state.phase == "Cleared" then
			EnemyView.kill()
		end
		setHp(0, state.enemyMaxHp, false)
		showResults(state)
		if not state.auto then
			-- The server closed the session; offer "Fight" again.
			current = nil
			exitBattle(true)
		end
		return
	end

	resultsFrame.Visible = false
	renderHud(state, enemyChanged)
	EnemyView.show(state)
end

local function onHit(hit: Types.BattleHit)
	local state = current
	if not state or hit.sessionId ~= state.sessionId or hit.enemySerial ~= state.enemySerial then
		return
	end
	state.enemyHp = hit.enemyHp
	setHp(hit.enemyHp, state.enemyMaxHp, false)
	for _, entry in hit.hits do
		local userId, damage, flags = entry[1], entry[2], entry[3]
		local mine = userId == player.UserId
		local text = if bit32.band(flags, 4) ~= 0 then "MISS"
			elseif bit32.band(flags, 2) ~= 0 then `ULTIMATE {Kit.formatNumber(damage)}!`
			elseif bit32.band(flags, 1) ~= 0 then `CRIT {Kit.formatNumber(damage)}`
			else Kit.formatNumber(damage)
		EnemyView.hit(text, flags, mine)
		if mine and bit32.band(flags, 2) ~= 0 then
			Kit.pop(hud, 1.04)
		end
	end
end

--------------------------------------------------------------------------------
-- Build
--------------------------------------------------------------------------------

function BattleController.init()
	gui = Kit.screenGui("Battle", 2)

	-- Idle: Fight + join list.
	idleFrame = Kit.frame(gui, {
		name = "Idle",
		size = UDim2.fromScale(0.32, 0.36),
		pos = UDim2.fromScale(0.5, 0.97),
		anchor = Vector2.new(0.5, 1),
		transparency = 1,
		corner = 0,
	})
	joinList = Kit.frame(idleFrame, {
		name = "Join",
		size = UDim2.fromScale(1, 0.55),
		transparency = 1,
		corner = 0,
	})
	local joinLayout = Kit.list(joinList, Enum.FillDirection.Vertical, 0.04)
	joinLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	fightButton = Kit.button(idleFrame, {
		name = "Fight",
		text = "FIGHT!",
		size = UDim2.fromScale(0.8, 0.38),
		pos = UDim2.fromScale(0.5, 1),
		anchor = Vector2.new(0.5, 1),
		color = Theme.Colors.Orange,
		maxText = Theme.TextSize.Huge,
	})
	fightButton.Activated:Connect(function()
		if not inBattle then
			Net.fire("StartBattle")
		end
	end)

	-- Top HUD.
	hud = Kit.frame(gui, {
		name = "BattleHud",
		size = UDim2.fromScale(0.5, 0.22),
		pos = UDim2.fromScale(0.5, 0.13),
		anchor = Vector2.new(0.5, 0),
		transparency = 1,
		corner = 0,
		visible = false,
	})
	waveLabel = Kit.label(hud, {
		size = UDim2.fromScale(0.35, 0.2),
		font = Theme.Fonts.Heading,
		textColor = Theme.Colors.Gold,
		xAlign = Enum.TextXAlignment.Left,
		maxText = Theme.TextSize.Body,
	})
	rightLabel = Kit.label(hud, {
		size = UDim2.fromScale(0.35, 0.2),
		pos = UDim2.fromScale(0.65, 0),
		font = Theme.Fonts.Heading,
		xAlign = Enum.TextXAlignment.Right,
		maxText = Theme.TextSize.Body,
	})
	nameLabel = Kit.label(hud, {
		size = UDim2.fromScale(1, 0.2),
		pos = UDim2.fromScale(0, 0.2),
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Body,
	})
	local _, fill = Kit.bar(hud, { size = UDim2.fromScale(1, 0.18), pos = UDim2.fromScale(0, 0.42) }, Theme.Colors.Red)
	hpFill = fill
	hpFill.ZIndex = 3
	hpTrail = Kit.frame(fill.Parent :: Instance, {
		name = "Trail",
		size = UDim2.fromScale(1, 1),
		color = Theme.Colors.White,
		corner = 0.5,
		z = 2,
	})
	hpText = Kit.label(fill.Parent :: Instance, {
		size = UDim2.fromScale(1, 0.9),
		pos = UDim2.fromScale(0, 0.05),
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Small,
		z = 4,
	})
	abilityLabel = Kit.label(hud, {
		size = UDim2.fromScale(1, 0.14),
		pos = UDim2.fromScale(0, 0.61),
		textColor = Theme.Colors.Muted,
		maxText = Theme.TextSize.Small,
	})
	effectsRow = Kit.frame(hud, {
		name = "Effects",
		size = UDim2.fromScale(1, 0.18),
		pos = UDim2.fromScale(0, 0.8),
		transparency = 1,
		corner = 0,
	})
	Kit.list(effectsRow, Enum.FillDirection.Horizontal, 0.02)

	calloutLabel = Kit.label(gui, {
		name = "Callout",
		size = UDim2.fromScale(0.6, 0.08),
		pos = UDim2.fromScale(0.5, 0.4),
		anchor = Vector2.new(0.5, 0.5),
		font = Theme.Fonts.Heading,
		textColor = Theme.Colors.Gold,
		maxText = Theme.TextSize.Heading,
		visible = false,
		z = 10,
	})

	-- Bottom-right controls (thumb zone on phones).
	controls = Kit.frame(gui, {
		name = "Controls",
		size = UDim2.fromScale(0.34, 0.34),
		pos = UDim2.fromScale(0.985, 0.97),
		anchor = Vector2.new(1, 1),
		transparency = 1,
		corner = 0,
		visible = false,
	})
	ultButton = Kit.button(controls, {
		name = "Ultimate",
		text = "",
		size = UDim2.fromScale(0.5, 0.75),
		pos = UDim2.fromScale(1, 1),
		anchor = Vector2.new(1, 1),
		color = Theme.Colors.Orange,
		corner = 0.5,
		stroke = 4,
		strokeColor = Theme.Colors.Gold,
		aspect = 1,
	})
	ultButton.ClipsDescendants = true
	ultCooldown = Kit.frame(ultButton, {
		name = "Cooldown",
		size = UDim2.fromScale(1, 0),
		pos = UDim2.fromScale(0, 1),
		anchor = Vector2.new(0, 1),
		color = Theme.Colors.Background,
		transparency = 0.35,
		corner = 0,
		z = 2,
	})
	ultLabel = Kit.label(ultButton, {
		text = "ULT",
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Heading,
		z = 3,
	})
	autoButton = Kit.button(controls, {
		name = "Auto",
		text = "AUTO: OFF",
		size = UDim2.fromScale(0.44, 0.2),
		pos = UDim2.fromScale(0.46, 1),
		anchor = Vector2.new(1, 1),
		color = Theme.Colors.PanelLight,
		maxText = Theme.TextSize.Small,
	})
	local leaveButton = Kit.button(controls, {
		name = "Leave",
		text = "LEAVE",
		size = UDim2.fromScale(0.44, 0.18),
		pos = UDim2.fromScale(0.46, 0.76),
		anchor = Vector2.new(1, 1),
		color = Theme.Colors.Red,
		maxText = Theme.TextSize.Small,
	})
	partyLabel = Kit.label(controls, {
		size = UDim2.fromScale(0.44, 0.14),
		pos = UDim2.fromScale(0.46, 0.55),
		anchor = Vector2.new(1, 1),
		textColor = Theme.Colors.Blue,
		maxText = Theme.TextSize.Small,
	})

	ultButton.Activated:Connect(function()
		local state = current
		if not state or (state.phase ~= "Waves" and state.phase ~= "Boss") or os.clock() < ultLockedUntil then
			return
		end
		if serverNow() < state.ultimateReadyAt then
			Kit.pop(ultButton, 0.9) -- not ready: "nope" squish
			return
		end
		ultLockedUntil = os.clock() + ULT_PRESS_LOCK
		Net.fire("UseUltimate")
	end)
	autoButton.Activated:Connect(function()
		local state = current
		if state then
			Net.fire("SetAuto", not state.auto)
		end
	end)
	leaveButton.Activated:Connect(function()
		Net.fire("LeaveBattle")
	end)

	-- Results card.
	resultsFrame = Kit.frame(gui, {
		name = "Results",
		size = UDim2.fromScale(0.4, 0.26),
		pos = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		color = Theme.Colors.Panel,
		corner = 0.1,
		stroke = 4,
		strokeColor = Theme.Colors.Gold,
		visible = false,
		z = 8,
	})
	resultsTitle = Kit.label(resultsFrame, {
		size = UDim2.fromScale(0.9, 0.36),
		pos = UDim2.fromScale(0.05, 0.06),
		font = Theme.Fonts.Heading,
		maxText = Theme.TextSize.Heading,
		z = 9,
	})
	resultsBody = Kit.label(resultsFrame, {
		size = UDim2.fromScale(0.9, 0.5),
		pos = UDim2.fromScale(0.05, 0.45),
		maxText = Theme.TextSize.Body,
		z = 9,
	})
end

function BattleController.start()
	Net.on("BattleState", onState)
	Net.on("BattleHit", onHit)

	-- Join list follows other players' hosting attributes (no polling).
	local function watch(other: Player)
		other.AttributeChanged:Connect(function(attribute)
			if attribute == "BattleHosting" or attribute == "BattlePartySize" then
				refreshJoinList()
			end
		end)
	end
	for _, other in Players:GetPlayers() do
		watch(other)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function()
		task.defer(refreshJoinList)
	end)
	State.statsChanged.connect(function(stats: Types.StatsSnapshot)
		-- Only the current world matters for the join list.
		if stats.currentWorld ~= lastWorld then
			lastWorld = stats.currentWorld
			refreshJoinList()
		end
	end)

	-- If our character respawns, re-place the enemy.
	player.CharacterAdded:Connect(function()
		local state = current
		if state then
			EnemyView.clear()
			EnemyView.show(state)
		end
	end)
	showIdle()
end

return BattleController
