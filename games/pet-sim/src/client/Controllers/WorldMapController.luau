--!strict
-- WorldMapController: World Map panel. One row per world: travel if unlocked,
-- unlock if it is next (needs coins AND team power), else show what it costs.
-- The footer offers Rebirth. The server re-checks every requirement.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Util.Format)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Components = require(script.Parent.Parent.UI.Components)
local Panels = require(script.Parent.Parent.UI.Panels)
local Theme = require(script.Parent.Parent.UI.Theme)
local Request = require(script.Parent.Parent.Util.Request)
local StateController = require(script.Parent.StateController)

local Colors = Theme.Colors

local REBIRTH_CONFIRM_SECONDS = 3

type Row = { status: TextLabel, action: Components.Button }

local WorldMapController = {}

function WorldMapController.start()
	local gui = Components.screenGui("Worlds", 10)
	local panel = Components.panel(gui, "World Map")
	local body = panel.body

	local powerLabel = Components.label(body, {
		text = "",
		size = UDim2.fromScale(1, 0.08),
		alignX = Enum.TextXAlignment.Left,
	})

	local scroller = Components.scroller(body, UDim2.fromScale(1, 0.68), UDim2.fromScale(0, 0.1))
	Components.grid(scroller, 1, 7, 0.02)

	local pending = false
	local function send(name: "UnlockWorld" | "TeleportWorld" | "Rebirth", arg: number?)
		if pending then
			return
		end
		pending = true
		local result = Request.invoke(name, arg)
		pending = false
		if result.ok and name ~= "Rebirth" then
			Panels.close()
		end
	end

	local rows: { Row } = {}
	for index, world in GameConfig.Worlds do
		local block = Components.block(
			scroller,
			{ name = world.name, size = UDim2.fromScale(1, 1), layoutOrder = index }
		)
		local swatch = Instance.new("Frame")
		swatch.BackgroundColor3 = Theme.World[index]
		swatch.AnchorPoint = Vector2.new(0, 0.5)
		swatch.Position = UDim2.fromScale(0.02, 0.5)
		swatch.Size = UDim2.fromScale(0.1, 0.7)
		Components.aspect(swatch, 1)
		Components.corner(swatch, UDim.new(0.3, 0))
		Components.stroke(swatch, 2)
		swatch.Parent = block.face
		Components.label(swatch, {
			text = tostring(index),
			size = UDim2.fromScale(0.6, 0.6),
			position = UDim2.fromScale(0.5, 0.5),
			anchor = Vector2.new(0.5, 0.5),
			color = Colors.White,
			outlined = true,
		})
		Components.label(block.face, {
			text = world.name,
			size = UDim2.fromScale(0.42, 0.42),
			position = UDim2.fromScale(0.14, 0.08),
			alignX = Enum.TextXAlignment.Left,
		})
		local status = Components.label(block.face, {
			text = "",
			size = UDim2.fromScale(0.5, 0.32),
			position = UDim2.fromScale(0.14, 0.56),
			alignX = Enum.TextXAlignment.Left,
			color = Theme.Rarity.Common,
		})
		local action = Components.button(block.face, {
			name = "Action",
			text = "",
			size = UDim2.fromScale(0.24, 0.76),
			position = UDim2.fromScale(0.97, 0.5),
			anchor = Vector2.new(1, 0.5),
		})
		action.onClick(function()
			local state = StateController.get()
			if not state then
				return
			end
			if table.find(state.unlockedWorlds, index) then
				send("TeleportWorld", index)
			else
				send("UnlockWorld", index)
			end
		end)
		rows[index] = { status = status, action = action }
	end

	-- Rebirth footer
	local footer = Components.block(body, {
		name = "Rebirth",
		size = UDim2.fromScale(1, 0.2),
		position = UDim2.fromScale(0, 0.8),
		color = Colors.PanelSoft,
		corner = UDim.new(0.3, 0),
	})
	local rebirthInfo = Components.label(footer.face, {
		text = "",
		size = UDim2.fromScale(0.62, 0.6),
		position = UDim2.fromScale(0.03, 0.5),
		anchor = Vector2.new(0, 0.5),
		alignX = Enum.TextXAlignment.Left,
	})
	local rebirthButton = Components.button(footer.face, {
		name = "RebirthButton",
		text = "Rebirth",
		size = UDim2.fromScale(0.3, 0.72),
		position = UDim2.fromScale(0.97, 0.5),
		anchor = Vector2.new(1, 0.5),
		color = Colors.Header,
		textColor = Colors.White,
	})
	local rebirthArmedAt = 0

	local function refresh()
		local state = StateController.get()
		if not state then
			return
		end
		powerLabel.Text = `Team power {Format.short(state.teamPower)}`
		for index, world in GameConfig.Worlds do
			local row = rows[index]
			local unlocked = table.find(state.unlockedWorlds, index) ~= nil
			if index == state.currentWorld then
				row.status.Text = "You are here"
				row.action.setText("Here")
				row.action.setEnabled(false)
			elseif unlocked then
				row.status.Text = "Unlocked"
				row.action.setText("Go")
				row.action.setEnabled(true)
			else
				local isNext = table.find(state.unlockedWorlds, index - 1) ~= nil
				row.status.Text = `{Format.short(world.unlockCost)} coins + {Format.short(
					world.powerNeeded
				)} power`
				row.action.setText(if isNext then "Unlock" else "Locked")
				row.action.setEnabled(
					isNext
						and state.coins >= world.unlockCost
						and state.teamPower >= world.powerNeeded
				)
			end
		end
		local cost = GameConfig.rebirthCost(state.rebirths)
		local boost = math.floor(GameConfig.Rebirth.coinBoostPerRebirth * 100 + 0.5)
		rebirthInfo.Text =
			`Rebirths {state.rebirths} · next costs {Format.short(cost)} · +{boost}% coins forever, keep pets`
		local armed = os.clock() - rebirthArmedAt < REBIRTH_CONFIRM_SECONDS
		rebirthButton.setText(if armed then "Sure?" else "Rebirth")
		rebirthButton.setEnabled(state.coins >= cost)
	end

	rebirthButton.onClick(function()
		if os.clock() - rebirthArmedAt > REBIRTH_CONFIRM_SECONDS then
			rebirthArmedAt = os.clock()
			refresh()
			task.delay(REBIRTH_CONFIRM_SECONDS, refresh)
			return
		end
		rebirthArmedAt = 0
		send("Rebirth")
	end)

	Panels.register("Worlds", panel, refresh)
	StateController.onChanged(function()
		if panel.isOpen() then
			refresh()
		end
	end)
	StateController.onCurrency(function()
		if panel.isOpen() then
			refresh()
		end
	end)
end

return WorldMapController
