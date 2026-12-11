--!strict
-- Look and motion vocabulary. Dark navy, orange + gold accents, white
-- outlines, comic fonts. Every UI file pulls colors, fonts and TweenInfos
-- from here so the whole game feels coherent.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

local Theme = {}

Theme.Colors = table.freeze({
	Background = Color3.fromHex("#12122a"),
	Panel = Color3.fromHex("#1e1b4b"),
	PanelLight = Color3.fromHex("#2e2a6e"),
	Orange = Color3.fromHex("#ff8a1f"),
	Gold = Color3.fromHex("#ffd23f"),
	White = Color3.fromHex("#ffffff"),
	Muted = Color3.fromHex("#a6a3d6"),
	Outline = Color3.fromHex("#0b0b1a"),
	Red = Color3.fromHex("#ff4d5e"),
	Green = Color3.fromHex("#3ddc84"),
	Blue = Color3.fromHex("#38bdf8"),
	Disabled = Color3.fromHex("#4a4870"),
})

Theme.Rarity = table.freeze({
	Common = Color3.fromHex("#b8c0cc"),
	Uncommon = Color3.fromHex("#3ddc84"),
	Rare = Color3.fromHex("#38bdf8"),
	Epic = Color3.fromHex("#b45cff"),
	Legendary = Color3.fromHex("#ffd23f"),
	Mythic = Color3.fromHex("#ff3d8b"),
} :: { [Types.Rarity]: Color3 })

-- LuckiestGuy for headings and buttons (comic feel), FredokaOne for body text.
Theme.Fonts = table.freeze({
	Heading = Enum.Font.LuckiestGuy,
	Body = Enum.Font.FredokaOne,
})

Theme.TextSize = table.freeze({
	Small = 18,
	Body = 24,
	Heading = 36,
	Huge = 72,
})

Theme.Tween = table.freeze({
	Fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Press = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Pop = TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	Open = TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	Close = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
	Bar = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Trail = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
	Float = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Slow = TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
	Flash = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
})

return Theme
