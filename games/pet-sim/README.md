# Pet Sim

Grindy pet simulator with 5 worlds. All balance numbers are in
`src/shared/GameConfig.luau`. Limits and timings (bag size, equip slots, crate
tick and reach, base crate coins) are in `src/shared/Constants.luau`.

## Sync with Rojo

1. Install the tools: `rokit add rojo-rbx/rojo` (or `aftman`/`foreman`), plus
   the Rojo Studio plugin.
2. From this folder run `rojo serve` (it uses `default.project.json`).
3. In Studio, open your place, then click **Connect** in the Rojo plugin.

| Folder | Goes to |
| --- | --- |
| `src/shared` | `ReplicatedStorage.Shared` |
| `src/server` | `ServerScriptService.Server` (the only Script) |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` (the only LocalScript) |

Optional checks: `stylua src` (format), `selene src` (lint, needs the Roblox
std on first run). For type checks, run `rojo sourcemap -o sourcemap.json`
and then `luau-lsp analyze`.

## Build these in Studio

- **World spawns**: an anchored part named `World1Spawn` … `World5Spawn` in
  each world (anywhere under Workspace). Players are moved there when they
  join, travel or rebirth. A missing spawn is skipped. Keep the worlds apart so
  players can't walk between them. The server tracks `currentWorld` and only
  lets players hit crates in that world.
- **Breakables** (crates, coin piles): a Model or Part under Workspace with
  - the CollectionService tag `Breakable` (Tag Editor or the Properties → Tags field),
  - the attribute `World` (number 1–5),
  - optional attribute `HealthScale` (number, default 1). It multiplies both
    HP and coins, so use 3 for a big chest.

  HP = `crateHealth` of that world × HealthScale. Broken crates hide for 8 s
  and then respawn. The server writes `HP` and `MaxHP` attributes for the health bar.
- **Data**: publish the place and turn on *Game Settings → Security → Enable
  Studio Access to API Services*. In an unpublished place the game uses an
  in-memory store and prints a warning, so nothing is saved.

## How to test

1. Play Solo. You start with 0 coins and an equipped Puppy (power 1).
2. Click a World 1 crate within ~60 studs. A health bar appears, the crate
   loses 1 HP every 0.5 s, and coins pop on the HUD. When it breaks you
   switch to the nearest crate on your own.
3. **Shop**: buy a Meadow Egg (100). Check the shake → pop → card reveal. x3
   needs 300. Each LUCKY (premium) egg has its own Lucky meter on its card;
   hatching one egg never fills another egg's meter.
4. **Pets**: Equip/Unequip, Equip Best, Delete (tap twice). Fuse needs 5 of the
   same pet and tier.
5. **Worlds**: Candy Canyon needs 25K coins *and* 150 team power.
6. Rebirth costs 1M. It resets coins and worlds, keeps pets, and adds +50% coins.
7. Exploit checks (run from the client console): firing `HatchEgg` with junk
   (`nil`, `0/0`, `math.huge`, a table, an unknown egg id), equipping a uid you
   don't own, or targeting a crate in another world or far away should all be
   refused. None of them should throw errors on the server.

**Testing shortcut:** add a number attribute `DevStartCoins` to Workspace,
for example 200000000. When you join, your coins are raised to that amount.
This only works with the in-memory store (an unpublished Studio place), so it
never touches real saved data.
