--!strict
-- Toast: short message at the top of the screen ("Not enough coins").

local TweenService = game:GetService("TweenService")

local Components = require(script.Parent.Components)
local Theme = require(script.Parent.Theme)

local holder: CanvasGroup? = nil
local textLabel: TextLabel? = nil
local hideThread: thread? = nil
local fadeTween: Tween? = nil

local function build(): (CanvasGroup, TextLabel)
	if holder and textLabel then
		return holder, textLabel
	end
	local screen = Components.screenGui("Toast", 50)
	local group = Instance.new("CanvasGroup")
	group.Name = "Toast"
	group.BackgroundTransparency = 1
	group.AnchorPoint = Vector2.new(0.5, 0)
	group.Position = UDim2.fromScale(0.5, 0.12)
	group.Size = UDim2.fromScale(0.42, 0.09)
	group.GroupTransparency = 1
	Components.aspect(group, 6)
	group.Parent = screen
	local block = Components.block(group, {
		size = UDim2.fromScale(0.97, 0.92),
		position = UDim2.fromScale(0.015, 0.04),
		corner = UDim.new(0.5, 0),
	})
	local label = Components.label(block.face, {
		text = "",
		size = UDim2.fromScale(0.9, 0.62),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		maxText = 28,
	})
	holder, textLabel = group, label
	return group, label
end

local Toast = {}

function Toast.show(message: string, color: Color3?)
	local group, label = build()
	label.Text = message
	label.TextColor3 = color or Theme.Colors.Outline
	if fadeTween then
		fadeTween:Cancel()
	end
	if hideThread then
		task.cancel(hideThread)
	end
	group.GroupTransparency = 0
	Components.pop(group, 1.1)
	hideThread = task.delay(2, function()
		hideThread = nil
		local tween = TweenService:Create(group, Theme.Tween.Fade, { GroupTransparency = 1 })
		fadeTween = tween
		tween:Play()
	end)
end

return Toast
