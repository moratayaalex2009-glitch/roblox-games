--!strict
-- WorldController: world list (travel / unlock with coin + power gate, boss
-- and drop info) and the Rebirth box. Requirements shown here are hints from
-- the last snapshot; the server re-checks everything.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimeConfig = require(ReplicatedStorage.Shared.AnimeConfig)
local Net = require(script.Parent.Parent.Lib.Net)
local State = require(script.Parent.Parent.Lib.State)
local Theme = require(script.Parent.Parent.UI.Theme)
local Kit = require(script.Parent.Parent.UI.Kit)

local WorldController = {}

type Row = { frame: Frame, status: TextLabel, button: TextButton }

local panel: Kit.Panel
local rows: { Row } = {}
local rebirthInfo: TextLabel
local rebirthButton: TextButton

local function render()
	local stats = State.stats
	if not stats then
		return
	end
	for index, row in rows do
		local def = AnimeConfig.Worlds[index]
		local unlocked = table.find(stats.unlockedWorlds, index) ~= nil
		local previousUnlocked = index == 1 or table.find(stats.unlockedWorlds, index - 1) ~= nil
		local material = stats.materials[def.material.id] or 0
		if unlocked then
			row.status.Text = `{def.material.name}: {material} owned`
			if index == stats.currentWorld then
				row.button.Text = "Here"
				Kit.setButtonColor(row.button, Theme.Colors.PanelLight)
				Kit.setEnabled(row.button, true) -- tapping "Here" re-teleports to spawn
			else
				row.button.Text = "Travel"
				Kit.setButtonColor(row.button, Theme.Colors.Green)
				Kit.setEnabled(row.button, true)
			end
		else
			local powerOk = stats.teamPower >= def.powerNeeded
			local coinsOk = stats.coins >= def.unlockCost
			row.status.Text = `Needs {Kit.formatNumber(def.unlockCost)} coins + {Kit.formatNumber(def.powerNeeded)} power`
			row.status.TextColor3 = if powerOk and coinsOk then Theme.Colors.Green else Theme.Colors.Red
			row.button.Text = if previousUnlocked then "Unlock" else "Locked"
			Kit.setButtonColor(row.button, Theme.Colors.Orange)
			Kit.setEnabled(row.button, previousUnlocked and powerOk and coinsOk)
		end
		if unlocked then
			row.status.TextColor3 = Theme.Colors.Muted
		end
	end

	local cost = AnimeConfig.rebirthCost(stats.rebirths)
	local nowMult = AnimeConfig.coinMultiplier(stats.rebirths)
	local nextMult = AnimeConfig.coinMultiplier(stats.rebirths + 1)
	local slotNote = ""
	for _, needed in AnimeConfig.Team.extraSlotAtRebirths do
		if needed > stats.rebirths then
			slotNote = `\nNext team slot at rebirth {needed}`
			break
		end
	end
	rebirthInfo.Text = `Rebirths: {stats.rebirths}   Coins x{nowMult} -> x{nextMult}\nCost {Kit.formatNumber(cost)} coins (resets coins){slotNote}`
	Kit.setEnabled(rebirthButton, stats.coins >= cost)
end

function WorldController.toggle()
	panel.toggle()
end

function WorldController.init()
	local gui = Kit.screenGui("Worlds", 10)
	panel = Kit.panel(gui, "Worlds")
	local content = panel.content

	local list = Kit.frame(content, {
		name = "List",
		size = UDim2.fromScale(0.62, 1),
		transparency = 1,
		corner = 0,
	})
	Kit.list(list, Enum.FillDirection.Vertical, 0.015)

	for index, def in AnimeConfig.Worlds do
		local frame = Kit.frame(list, {
			size = UDim2.fromScale(1, 0.185),
			color = Theme.Colors.Background,
			transparency = 0.3,
			corner = 0.15,
			stroke = 2,
			order = index,
		})
		Kit.label(frame, {
			text = `{index}. {def.name}`,
			size = UDim2.fromScale(0.68, 0.36),
			pos = UDim2.fromScale(0.03, 0.05),
			font = Theme.Fonts.Heading,
			textColor = Theme.Colors.Gold,
			xAlign = Enum.TextXAlignment.Left,
			maxText = Theme.TextSize.Body,
		})
		local rewards = def.rewards
		Kit.label(frame, {
			text = `Boss: {def.boss.name} ({Kit.formatNumber(def.boss.hp)} HP, {Kit.formatTime(rewards.timeSeconds)}) - {def.material.name} {string.format("%g", rewards.materialChance * 100)}%`,
			size = UDim2.fromScale(0.68, 0.27),
			pos = UDim2.fromScale(0.03, 0.42),
			xAlign = Enum.TextXAlignment.Left,
			maxText = Theme.TextSize.Small,
		})
		local status = Kit.label(frame, {
			size = UDim2.fromScale(0.68, 0.25),
			pos = UDim2.fromScale(0.03, 0.7),
			xAlign = Enum.TextXAlignment.Left,
			textColor = Theme.Colors.Muted,
			maxText = Theme.TextSize.Small,
		})
		local button = Kit.button(frame, {
			text = "Travel",
			size = UDim2.fromScale(0.25, 0.7),
			pos = UDim2.fromScale(0.97, 0.5),
			anchor = Vector2.new(1, 0.5),
			maxText = Theme.TextSize.Body,
		})
		button.Activated:Connect(function()
			if not button.Active then
				return
			end
			local stats = State.stats
			if stats and table.find(stats.unlockedWorlds, index) then
				Net.fire("TravelWorld", index)
				panel.close()
			else
				Net.fire("UnlockWorld", index)
			end
		end)
		rows[index] = { frame = frame, status = status, button = button }
	end

	local rebirthBox = Kit.frame(content, {
		name = "Rebirth",
		size = UDim2.fromScale(0.36, 0.6),
		pos = UDim2.fromScale(0.64, 0),
		color = Theme.Colors.Background,
		transparency = 0.3,
		corner = 0.08,
		stroke = 3,
		strokeColor = Theme.Colors.Gold,
	})
	Kit.label(rebirthBox, {
		text = "REBIRTH",
		size = UDim2.fromScale(0.9, 0.18),
		pos = UDim2.fromScale(0.05, 0.03),
		font = Theme.Fonts.Heading,
		textColor = Theme.Colors.Gold,
		maxText = Theme.TextSize.Heading,
	})
	rebirthInfo = Kit.label(rebirthBox, {
		size = UDim2.fromScale(0.9, 0.42),
		pos = UDim2.fromScale(0.05, 0.23),
		maxText = Theme.TextSize.Small,
	})
	rebirthButton = Kit.button(rebirthBox, {
		text = "Rebirth",
		size = UDim2.fromScale(0.8, 0.22),
		pos = UDim2.fromScale(0.1, 0.72),
		color = Theme.Colors.Orange,
		maxText = Theme.TextSize.Body,
	})
	rebirthButton.Activated:Connect(function()
		if rebirthButton.Active then
			Net.fire("Rebirth")
		end
	end)

	panel.onOpen(render)
end

function WorldController.start()
	State.statsChanged.connect(function()
		if panel.isOpen() then
			render()
		end
	end)
end

return WorldController
