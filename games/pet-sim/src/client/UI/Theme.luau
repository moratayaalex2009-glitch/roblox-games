--!strict
-- "Candy Pop" theme: white panels, thick dark purple outlines, hot pink
-- headers, yellow buttons with dark text, chunky drop shadows.

local Theme = {}

Theme.Colors = table.freeze({
	Outline = Color3.fromHex("2a1b5e"),
	Shadow = Color3.fromHex("2a1b5e"),
	Panel = Color3.fromHex("ffffff"),
	PanelSoft = Color3.fromHex("fff0f8"),
	Header = Color3.fromHex("e0287a"),
	Button = Color3.fromHex("ffd23f"),
	ButtonText = Color3.fromHex("2a1b5e"),
	Pink = Color3.fromHex("ff5fa2"),
	Danger = Color3.fromHex("ff2e5f"),
	Good = Color3.fromHex("3ccf6e"),
	Disabled = Color3.fromHex("c9c3dd"),
	Coin = Color3.fromHex("ffd23f"),
	Gem = Color3.fromHex("4de0ff"),
	Power = Color3.fromHex("ff8fb1"),
	White = Color3.fromHex("ffffff"),
	Dim = Color3.fromHex("140c33"),
})

Theme.Rarity = table.freeze({
	Common = Color3.fromHex("5b6b8c"),
	Uncommon = Color3.fromHex("1d7a3a"),
	Rare = Color3.fromHex("1f64c9"),
	Epic = Color3.fromHex("8a3ffc"),
	Legendary = Color3.fromHex("e0a100"),
	Secret = Color3.fromHex("2a1b5e"),
} :: { [string]: Color3 })

Theme.Tier = table.freeze({
	Normal = Color3.fromHex("ffffff"),
	Golden = Color3.fromHex("fff3d6"),
	Rainbow = Color3.fromHex("fff0f8"),
} :: { [string]: Color3 })

Theme.World = table.freeze({
	Color3.fromHex("7ed957"), -- Sunny Meadow
	Color3.fromHex("ff8fb1"), -- Candy Canyon
	Color3.fromHex("a8d8ff"), -- Frost Peaks
	Color3.fromHex("ff7a2e"), -- Lava Core
	Color3.fromHex("8a3ffc"), -- Galaxy Rift
})

Theme.Font = Enum.Font.FredokaOne

Theme.Stroke = 3 -- outline thickness (px); borders are the one place Offset is right
Theme.ShadowDrop = 0.08 -- chunky shadow drop, as a fraction of element height
Theme.Corner = UDim.new(0.18, 0)
Theme.MaxText = 40 -- UITextSizeConstraint caps
Theme.MinText = 9

-- Animation vocabulary: reuse these everywhere so the UI feels coherent.
Theme.Tween = table.freeze({
	Press = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Fast = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Pop = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	Fade = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Shake = TweenInfo.new(0.075, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
	Count = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Spin = TweenInfo.new(3, Enum.EasingStyle.Linear),
})

return table.freeze(Theme)
