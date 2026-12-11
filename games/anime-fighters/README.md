# Anime Fighters (working title)

A grindy, hard-but-fair anime fighter collecting game. Players summon original
fighters from banners, equip a team, and clear 10-wave runs (wave 10 is a timed
boss) across 5 worlds. All gameplay is server-authoritative `--!strict` Luau.

## Layout

```text
default.project.json          Rojo project
src/shared/   -> ReplicatedStorage.Shared   (public: the client can read all of it)
  AnimeConfig.luau            worlds, fighters, enemies + abilities, banners, odds,
                              rollSummon, pity, awakening, battle and rebirth numbers
  Types.luau                  profile + remote payload types
  Remotes.luau                the one list of remote names
src/server/   -> ServerScriptService.Server
  init.server.luau            the only Script: init() every service, then start()
  Lib/Net.luau                creates remotes, per-player rate limits
  Lib/Guard.luau              argument validation (type, NaN, range)
  Services/DataService        DataStore load/save, session lock, autosave, BindToClose
  Services/SummonService      x1 / x10 summons, cost, inventory cap, pity
  Services/TeamService        equip / unequip / equip best / release
  Services/BattleService      waves, enemy abilities, boss timer, Ultimate, Auto, parties
  Services/AwakenService      stars from materials + duplicates
  Services/WorldService       unlock gate + travel
  Services/RebirthService     reset coins for +50% coins and team slots
  Services/DevService         Studio-only `!dev` chat commands for testing
src/client/   -> StarterPlayer.StarterPlayerScripts.Client
  init.client.luau            the only LocalScript: init() every controller, then start()
  Lib/                        Net (client side), State (snapshot mirror), Signal
  UI/                         Theme, Kit (themed builders + panels), FighterCard, SummonReveal
  Battle/EnemyView.luau       local enemy models + pooled damage-number billboards
  Controllers/                Hud, Summon, Team, World, Battle
```

## Rojo sync

1. Install Rojo 7.x (Rokit/Aftman: `rokit add rojo-rbx/rojo`, or the VS Code
   extension) and the Rojo plugin in Studio.
2. From this folder: `rojo serve` and click **Connect** in the Studio plugin.
   Or build a place file: `rojo build -o anime-fighters.rbxlx`.
3. Rojo only manages `ReplicatedStorage.Shared`, `ServerScriptService.Server`
   and `StarterPlayerScripts.Client`. Everything you build by hand (Workspace,
   `ReplicatedStorage.Assets`) is left alone.
4. Game Settings > Security > **Enable Studio Access to API Services** so
   DataStores work in Studio. Without it the server warns and uses an
   in-memory store (nothing saves).

## Build in Studio

All of this is optional for a first playtest: with nothing built, players
spawn at the default SpawnLocation and enemies show up as placeholder block
figures 16 studs in front of the player.

**Worlds.** In Workspace make a folder `Worlds` with `World1` ... `World5`
(Folder or Model). In each:

- `Spawn`: an anchored Part where players land after travel or respawn.
- `Arena` (Folder/Model) holding `EnemySpawn`: an anchored, invisible,
  CanCollide-off Part on the arena floor, front face toward the players.
  Enemies are placed on top of it.
- Arena dressing: floor, walls, props. Keep parts anchored. Theme each world
  (Leaf Village, Pirate Cove, Demon Forest, Spirit City, Saiyan Planet).
- Put a normal `SpawnLocation` inside World1 for first joins.
- Set `ModelStreamingMode = Persistent` on each `Arena` so `EnemySpawn` is
  always streamed in.

**Enemy and boss models.** Put Models in `ReplicatedStorage.Assets.Enemies`.
The client clones them locally (other players never see your enemies), so they
need no scripts. Set a `PrimaryPart`. Name them by enemy id:

| World | Wave | Elite | Mini-boss | Boss |
| --- | --- | --- | --- | --- |
| 1 | RogueGenin | ShadowTwinClone | CorruptedCopySensei | CorruptedToadSage |
| 2 | MarineGrunt, BountyHunter, SeaBrute | | | AdmiralFrostbeard |
| 3 | LostRecruit | BoarMaskBrute | CorruptedFlamePillar | MoonDemon |
| 4 | LostHollow, CurseWisp, MaskedHollow | | | HollowKing |
| 5 | RogueMonk | CorruptedGreenSage | SpikyPrince | CorruptedSilverInstinct |

A model named after a role (`Wave`, `Elite`, `MiniBoss`, `Boss`) is the
fallback for any id without its own model.

**Art still needed.** Fighter portraits (cards show a two-letter monogram),
currency icons (pills show C / G / P), sounds for summon, hits and Ultimate.

## How to test

Studio: Test > **Start** (play solo), or **Clients and Servers** with 2-3
players to test parties. Dev chat commands only work in Studio:

```text
!dev coins 1e9        !dev gems 5000       !dev worlds 5
!dev mats 20          !dev fighter ToadSage 3
!dev pity 149 1499    (next gem summon is forced Epic/Legendary)
```

Checklist:

1. **Join**: 100 gems, a Genin Kid equipped, World 1. Rejoin: data persists
   (API access on).
2. **Summon**: x1 and x10 on the Leaf Village gem banner. The reveal plays and
   the Lucky meter moves. `!dev pity 149 0` then x1: Epic. The coin banner never
   moves the meter. Buttons grey out when you can't afford.
3. **Team**: Equip / Unequip / Equip Best, team power updates. Release needs
   two taps and refuses equipped fighters.
4. **Battle**: FIGHT. Waves 1-9 mix Wave and Elite enemies, the Mini-boss is the
   last enemy of wave 5, the Boss is wave 10 with a timer. Damage numbers float
   off the enemy, crits are gold, Ultimate is orange.
   - World 1: Rogue Genin come 5 at a time. Shadow Twin Clone splits at half HP.
     Copy Sensei triggers a "COPIED" chip. Toad Sage stomps every 20s.
   - World 3: Boar Mask Brute shows "OPEN x2" after charging. Flame Pillar burns.
     Moon Demon heals once at half HP.
   - World 5: Green Sage heals the other enemies every 8s. Spiky Prince shows
     RAGE below 30%. Silver Instinct shows "MISS" during Dodge Stance.
   - Ultimate: press it, then spam it. The server enforces the 20s cooldown.
   - Auto: Ultimates fire on cooldown and the run restarts 3s after it ends.
   - Let the boss timer run out: "TIME UP", and the wave coins are kept.
5. **Party**: a second client in the same world sees "Join <name>" above FIGHT
   while the host is on waves 1-9. Both earn rewards.
6. **Awaken**: `!dev mats 20` and `!dev fighter GeninKid 5`. Awaken the
   equipped Genin Kid: it gains a star, unequipped duplicates are used up.
7. **Worlds**: `!dev coins 1e9`, then make sure your team power is at least 150
   (Equip Best after `!dev fighter ToadSage 3`). Unlock Pirate Cove and you
   travel there. Locked worlds show their requirements.
8. **Rebirth**: `!dev coins 2e6`, Rebirth: coins go to 0, the coin bonus is
   +50%, and you get a 4th team slot.
9. **Security**: from the command bar on the client, fire `Summon` with
   `"W5_Gems", 1e9`, `UseUltimate` 100 times, or `EquipFighter` with an id you
   don't own. Nothing should happen beyond rate-limit drops.
10. **Phone**: use the Studio device emulator (small phone, tablet). Panels
    keep their aspect ratio, and the FIGHT / ULT buttons sit in the thumb zone.
