# Spill Patrol + Steam → Roblox gap scanner

This repo has two parts:

- **[`spill-patrol/`](spill-patrol/)**: Spill Patrol, an original co-op theme-park cleaning game
  for Roblox. Open `spill-patrol/SpillPatrol.rbxlx` in Roblox Studio to play it.
  See [spill-patrol/README.md](spill-patrol/README.md).
- **`scanner.js`**: the tool that found the idea. It's documented below.

---

## Steam → Roblox gap scanner

Finds hot new Steam games and checks whether Roblox already has a version of them.

```
node scanner.js                      # defaults: last 45 days, top 30, >= 100 live players
node scanner.js --days 30 --limit 50 --min-players 250
```

Needs Node 18+. No API keys. A run takes 1–3 minutes (SteamSpy allows one request per second).

### What it does

1. **Steam:** pools Steam's popular-new list, the newest releases, top sellers and the top-100
   most-played chart. It keeps games released in the window and ranks them by live player count.
   If the live count reads 0, it falls back to today's chart peak.
2. **Tags and rating:** pulls each game's tags (SteamSpy) and age rating (Steam store).
3. **Roblox:** searches Roblox for each title. A **copy** is a Roblox game whose name contains
   the Steam title. Results that aren't copies show how crowded the space already is.
4. **Verdict:**
   - `OPEN`: no copy.
   - `WEAK`: copies exist, but under 500 people are playing them.
   - `TAKEN`: a copy has 500+ players right now.
5. **Score** = 50% Steam heat + 30% Roblox gap + 20% Roblox audience fit.

### Output (`output/`)

- `report.html`: ranked table with filters
- `results.json`: the same data, for other tools or for picking what to build
- `history/YYYY-MM-DD.json`: one snapshot per day, to see trends
- `.cache.json`: Steam details (7 days), tags (1 day), Roblox searches (6 hours)

### Limits

- Name matching only. A Roblox game that copies the gameplay under a different name counts
  as "not a copy", so check the "biggest similar" column.
- One-word titles (HOOD, CRACK) match unrelated games. The report flags them.
- Steam and Roblox endpoints used here are public but undocumented, and can change.

### Building the game

The scan picks the opportunity. The game itself should be an original take on that mechanic,
with its own name, art and characters. Reusing a Steam game's name or assets gets Roblox
experiences taken down.
