--!strict
-- InventoryController: Pets panel. Grid of owned pets (equipped first, then by
-- power), tap to select, then Equip/Unequip, Fuse (5 same pet + tier) or Delete.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Util.Format)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PetMath = require(ReplicatedStorage.Shared.Util.PetMath)
local Types = require(ReplicatedStorage.Shared.Types)
local Components = require(script.Parent.Parent.UI.Components)
local Panels = require(script.Parent.Parent.UI.Panels)
local PetCard = require(script.Parent.Parent.UI.PetCard)
local Theme = require(script.Parent.Parent.UI.Theme)
local Request = require(script.Parent.Parent.Util.Request)
local StateController = require(script.Parent.StateController)

local Colors = Theme.Colors

local DELETE_CONFIRM_SECONDS = 3

local InventoryController = {}

local function sortPets(state: Types.ClientState): { Types.OwnedPet }
	local list = table.clone(state.pets)
	table.sort(list, function(a, b)
		local aEq = table.find(state.equipped, a.uid) ~= nil
		local bEq = table.find(state.equipped, b.uid) ~= nil
		if aEq ~= bEq then
			return aEq
		end
		local aPow, bPow = PetMath.petPower(a), PetMath.petPower(b)
		if aPow ~= bPow then
			return aPow > bPow
		end
		return (tonumber(a.uid) or 0) < (tonumber(b.uid) or 0)
	end)
	return list
end

local function findPet(state: Types.ClientState, uid: string?): Types.OwnedPet?
	if not uid then
		return nil
	end
	for _, pet in state.pets do
		if pet.uid == uid then
			return pet
		end
	end
	return nil
end

function InventoryController.start()
	local gui = Components.screenGui("Pets", 10)
	local panel = Components.panel(gui, "Pets")
	local body = panel.body

	-- Top row: stats + Equip Best
	local stats = Components.label(body, {
		text = "",
		size = UDim2.fromScale(0.7, 0.09),
		position = UDim2.fromScale(0, 0.01),
		alignX = Enum.TextXAlignment.Left,
	})
	local equipBest = Components.button(body, {
		name = "EquipBest",
		text = "Equip Best",
		size = UDim2.fromScale(0.26, 0.12),
		position = UDim2.fromScale(1, 0),
		anchor = Vector2.new(1, 0),
	})

	local scroller = Components.scroller(body, UDim2.fromScale(1, 0.66), UDim2.fromScale(0, 0.14))
	Components.grid(scroller, 5, 0.78, 0.02)

	-- Bottom action bar
	local bar = Components.block(body, {
		name = "Actions",
		size = UDim2.fromScale(1, 0.18),
		position = UDim2.fromScale(0, 0.82),
		color = Colors.PanelSoft,
		corner = UDim.new(0.3, 0),
	})
	local selectedLabel = Components.label(bar.face, {
		text = "Tap a pet",
		size = UDim2.fromScale(0.3, 0.6),
		position = UDim2.fromScale(0.03, 0.5),
		anchor = Vector2.new(0, 0.5),
		alignX = Enum.TextXAlignment.Left,
	})
	local function actionButton(
		name: string,
		x: number,
		color: Color3?,
		textColor: Color3?
	): Components.Button
		return Components.button(bar.face, {
			name = name,
			text = name,
			size = UDim2.fromScale(0.2, 0.72),
			position = UDim2.fromScale(x, 0.5),
			anchor = Vector2.new(0, 0.5),
			color = color,
			textColor = textColor,
		})
	end
	local equipButton = actionButton("Equip", 0.34, nil, nil)
	local fuseButton = actionButton("Fuse", 0.56, Colors.Pink, Colors.White)
	local deleteButton = actionButton("Delete", 0.78, Colors.Danger, Colors.White)

	local selectedUid: string? = nil
	local deleteArmedAt = 0
	local pending = false
	local cards: { [string]: PetCard.PetCard } = {}
	local cardKeys: { [string]: string } = {} -- uid -> petId/tier the card was built for
	local dirty = true

	local function updateActions()
		local state = StateController.get()
		local pet = if state then findPet(state, selectedUid) else nil
		if not state or not pet then
			selectedUid = nil
			selectedLabel.Text = "Tap a pet"
			equipButton.setEnabled(false)
			fuseButton.setEnabled(false)
			deleteButton.setEnabled(false)
			fuseButton.setText("Fuse")
			deleteButton.setText("Delete")
			return
		end
		local def = GameConfig.Pets[pet.petId]
		local name = if def then def.name else pet.petId
		selectedLabel.Text = if pet.tier == "Normal" then name else `{pet.tier} {name}`
		local equipped = table.find(state.equipped, pet.uid) ~= nil
		equipButton.setText(if equipped then "Unequip" else "Equip")
		equipButton.setEnabled(equipped or #state.equipped < state.maxEquipped)

		local same = 0
		for _, other in state.pets do
			if other.petId == pet.petId and other.tier == pet.tier then
				same += 1
			end
		end
		local need = GameConfig.Fusion.countNeeded
		if PetMath.nextTier(pet.tier) then
			fuseButton.setText(`Fuse {math.min(same, need)}/{need}`)
			fuseButton.setEnabled(same >= need)
		else
			fuseButton.setText("Max tier")
			fuseButton.setEnabled(false)
		end
		deleteButton.setEnabled(true)
		deleteButton.setText(
			if os.clock() - deleteArmedAt < DELETE_CONFIRM_SECONDS then "Sure?" else "Delete"
		)
	end

	local function select(uid: string?)
		if selectedUid and cards[selectedUid] then
			cards[selectedUid].setSelected(false)
		end
		selectedUid = uid
		deleteArmedAt = 0
		if uid and cards[uid] then
			cards[uid].setSelected(true)
			Components.pop(cards[uid].root, 1.06)
		end
		updateActions()
	end

	local function rebuild()
		local state = StateController.get()
		if not state then
			return
		end
		dirty = false
		-- Diff by uid: keep existing cards, only build new ones and drop gone ones.
		local present: { [string]: boolean } = {}
		for i, pet in sortPets(state) do
			present[pet.uid] = true
			local key = pet.petId .. "/" .. pet.tier
			local card: PetCard.PetCard? = cards[pet.uid]
			if card and cardKeys[pet.uid] ~= key then
				card.root:Destroy()
				card = nil
			end
			local uid = pet.uid
			local live: PetCard.PetCard = card
				or PetCard.build(scroller, pet, {
					name = uid,
					size = UDim2.fromScale(1, 1),
					layoutOrder = i,
					corner = UDim.new(0.12, 0),
				})
			if live ~= card then
				live.face.Activated:Connect(function()
					select(uid)
				end)
				cards[uid] = live
				cardKeys[uid] = key
			end
			live.root.LayoutOrder = i
			live.setEquipped(table.find(state.equipped, pet.uid) ~= nil)
		end
		for uid, card in cards do
			if not present[uid] then
				card.root:Destroy()
				cards[uid] = nil
				cardKeys[uid] = nil
			end
		end
		stats.Text =
			`Power {Format.short(state.teamPower)} · Equipped {#state.equipped}/{state.maxEquipped} · Pets {#state.pets}/{state.inventoryCap}`
		if selectedUid and cards[selectedUid] then
			cards[selectedUid].setSelected(true)
		end
		updateActions()
	end

	local function send(name: "EquipPet" | "FusePet" | "DeletePet" | "EquipBest", ...: any)
		if pending then
			return
		end
		pending = true
		Request.invoke(name, ...)
		pending = false
	end

	equipButton.onClick(function()
		local state = StateController.get()
		local uid = selectedUid
		if not state or not uid then
			return
		end
		send("EquipPet", uid, table.find(state.equipped, uid) == nil)
	end)
	fuseButton.onClick(function()
		if selectedUid then
			send("FusePet", selectedUid)
		end
	end)
	deleteButton.onClick(function()
		local uid = selectedUid
		if not uid then
			return
		end
		if os.clock() - deleteArmedAt > DELETE_CONFIRM_SECONDS then
			deleteArmedAt = os.clock()
			deleteButton.setText("Sure?")
			task.delay(DELETE_CONFIRM_SECONDS, updateActions)
			return
		end
		deleteArmedAt = 0
		send("DeletePet", uid)
	end)
	equipBest.onClick(function()
		send("EquipBest")
	end)

	Panels.register("Pets", panel, function()
		if dirty then
			rebuild()
		end
	end)
	StateController.onChanged(function()
		dirty = true
		if panel.isOpen() then
			rebuild()
		end
	end)
end

return InventoryController
