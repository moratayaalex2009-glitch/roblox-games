--!strict
-- Limits and timings that are not balance numbers (those live in GameConfig).
-- Replicated to clients for display; the server enforces every one of them.

return table.freeze({
	InventoryCap = 200,
	MaxEquipped = 4,
	HatchCounts = table.freeze({ 1, 3 }),
	StarterPetId = "Puppy",

	BreakableTag = "Breakable",
	BreakableTickSeconds = 0.5, -- pets hit their target this often
	BreakableReach = 60, -- studs from HumanoidRootPart to the breakable
	BreakableRespawnSeconds = 8,
	BaseCrateCoins = 5, -- coins per crate before GameConfig.coinMultiplier and HealthScale
	MinDamage = 1, -- a player with no pets equipped still chips crates
})
