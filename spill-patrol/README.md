# Spill Patrol

A co-op cleaning game for Roblox, set in a theme park after closing time. The scanner found
the idea: co-op "clean it up" games are hot on Steam (Moon Sweepers) and do well on Roblox,
but nobody has made one with shared progress and automation yet. Spill Patrol is an original
take: its own setting, name and characters, and no assets from any other game.

## Play it

1. Install **Roblox Studio** (free): https://create.roblox.com
2. Double-click `SpillPatrol.rbxlx`.
3. Press **Play** (F5). The park builds itself when the server starts.

To test co-op: **Test** tab → **Clients and Servers** → 2 players → **Start**.

## How it plays

- **Scrub:** hold click on a spill to clean it, which fills your bucket. Bigger spills need more
  ⚡ Scrubber Power: soda and ice cream need 1, mud 2, slime 3, glitter 6, mystery goo 10.
- **Sell:** stand on a green Dumpster pad to turn your bucket into coins.
- **Upgrade:** spend coins on Scrubber Power, Bucket Size and Sneakers. These are saved.
- **Park Fund (co-op):** every sale also adds 50% to a fund the whole server shares. Anyone can
  spend it to:
  - open the **Food Court** (1,000) and the **Splash Zone** (6,000)
  - hire up to 8 **Robo-Sweepers**, which clean by themselves, pay into the fund and give every
    player coins
  - buy **Messier Guests**, which makes more spills appear
- **Parades** every 4 minutes drop a burst of spills.

All the numbers are in `src/shared/Config.luau`.

## Edit it

| File | What it does |
|---|---|
| `src/shared/Config.luau` | Spill types, zones, prices, balance (used by server and client) |
| `src/server/Main.server.luau` | Startup and checks on every client request |
| `src/server/World.luau` | Builds the park from parts: zones, decor, gates, dumpsters, lighting |
| `src/server/Messes.luau` | Spawning and scrubbing spills |
| `src/server/PlayerData.luau` | Coins, bucket, upgrades, saving |
| `src/server/Park.luau` | Shared Park Fund and park upgrades |
| `src/server/Robots.luau` | Robo-Sweepers |
| `src/server/ScrubberTool.luau` | The brush every player holds |
| `src/client/Main.client.luau` | HUD, shops, aiming and scrubbing, effects |

After editing, rebuild the place file:

```
node build.js
```

Or use [Rojo](https://rojo.space): `rojo serve` syncs `src/` into Studio live. `default.project.json`
is included.

## Saving and publishing

Progress saves with DataStores. They only work once the game is published:
1. **File → Publish to Roblox**.
2. **Game Settings → Security → Enable Studio Access to API Services**.

Before that, the game runs normally but doesn't save. You'll see one warning in Output.

## Status

- All scripts compile with Luau 0.748, and the price and formatting logic is tested.
- It has **not been played in Studio yet**. Expect to adjust:
  - how the brush sits in the hand (`Grip` in `ScrubberTool.luau`)
  - UI sizes on phones
  - game balance
- It has no sound or music: Roblox audio needs asset IDs from your own account or the Creator
  Store.
