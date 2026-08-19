# Spider Stick

Roblox incremental fighter. Hatch spiders from egg sacs, send them onto the
Stick to auto-fight for cash, fuse duplicates into rarer spiders, climb the
Tower, rebirth for permanent multipliers.

## Hard rules

**No wagering.** Roblox's Community Standards prohibit real **and simulated**
gambling. Players never bet currency on a fight outcome. Every Stick and Tower
opponent is game-generated PvE. This is not a style preference — breaking it
gets the experience moderated.

**Hatch odds must stay disclosed.** Roblox's paid-random-items policy applies
*indirectly*: selling Robux → Cash, where Cash buys a random egg sac, counts as
a paid random item. Two things follow, and both are already built:

- Percentages (summing to exactly 100) are rendered on the Egg Sacs screen for
  every sac, derived from `SpiderService.effectiveWeights` — the *same*
  function the roll uses, so the disclosed number cannot drift from the real
  one. Never hardcode odds into the UI.
- `MonetizationService.isRandomRestricted` checks `PolicyService` per player
  and hides the Cash packs from restricted accounts. It fails *closed*.

## Layout

```
src/shared/     ReplicatedStorage.Shared    — Config, Types, Net, SpiderVisual
src/server/     ServerScriptService.Server  — all gameplay systems + Bootstrap
src/client/UI/  StarterPlayerScripts.UI     — Theme, Components, Screens, UIMain
```

`Bootstrap.server.luau` is the only Script. Everything else is a ModuleScript
that does nothing until Bootstrap calls its `init()`.

### Server systems

| Module | Owns |
|---|---|
| `DataService` | DataStore load/save, session locking, schema reconcile |
| `EconomyService` | the **only** place currency moves; multipliers; passive income |
| `SpiderService` | hatch, fuse, sell, equip; **owns the odds maths** |
| `CombatService` | Stick and Tower resolution (PvE only, by design) |
| `ProgressionService` | rebirth cost and reset |
| `BoostService` | timed Luck/Cash multipliers |
| `RewardService` | daily streak, playtime chests, free-egg timer |
| `CodeService` | promo code redemption |
| `MonetizationService` | gamepasses, products, receipts, policy gate |
| `LeaderboardService` | in-server ranking broadcast |
| `RemoteRouter` | the only client↔server surface; rate limits and validation |
| `WorldService` | binds world ProximityPrompts to UI screens |
| `SpiderDisplay` | welds the equipped spider beside the player |

## Architecture rules that are load-bearing

1. **The client is never trusted.** Every remote argument is re-validated in
   `RemoteRouter`. All currency, RNG and combat resolves server-side.
2. **Screens render, they do not compute.** A screen reads `state.derived` and
   draws it. If you find yourself doing arithmetic in `Screens.luau`, the
   number belongs on the server.
3. **Never call a remote from inside `refresh()`.** `refresh` runs on every
   server push. A remote call there re-triggers the push that called it and
   loops until the rate limiter stops it. The Shop screen did exactly this;
   read handlers are now marked `{ silent = true }` *and* the shop payload
   ships inside `state.derived`.
4. **Boosts are absolute expiry stamps, never countdowns.** Countdowns drift
   across disconnects and are trivially exploitable.
5. **All balance lives in `Config.luau`.** Nowhere else.

## Not in this repo, on purpose

| Lives only in the place file | Why |
|---|---|
| `ReplicatedStorage.Assets.Spiders` | Spider models — binary, artist edits in Studio |
| `Workspace.World` | Zone models — same |
| `ReplicatedStorage.Remotes` | Created at runtime by `Net.build()` |

Rojo leaves anything not listed in `default.project.json` alone. Back these up
by **publishing a place revision**, not by git.

## Running it

```bash
rokit install     # first time only
rojo serve
```

Then hit Connect in the Rojo Studio plugin.

Before your first Connect on a place that already has scripts in it, run
`rojo build -o test.rbxlx` and open that instead — Rojo syncs disk → Studio and
will delete anything in `Shared`, `Server`, or `UI` that isn't on disk here.

If `rojo serve` says the port is in use, a previous server is still running:
`netstat -ano | findstr 34872`, then `taskkill /PID <pid> /F`.

## Where to change things

- **Balance** (payouts, hatch odds, costs, tower curve, reward ladders, boost
  strength, codes, shop prices): `src/shared/Config.luau`. Nowhere else.
- **How the UI looks**: `src/client/UI/Theme.luau`. Nowhere else.
- **Spider models**: drop a Model into `ReplicatedStorage.Assets.Spiders` named
  after the rarity (`Common` … `Mythic`) with a PrimaryPart. No code changes.
- **World zones**: any ProximityPrompt whose parent has a `Screen` attribute
  gets bound automatically, including mid-playtest.
- **New promo code**: add one line to `Config.Codes`. No code changes.

## Going live with monetization

Every `assetId` in `Config.Shop` is `0`, which the code treats as "not created
yet" — the shop shows **SOON** and the server refuses the purchase. To go live:

1. Create the gamepass / dev product on the Roblox site.
2. Paste its id into the matching entry in `Config.Shop`.
3. Nothing else. `MonetizationService` picks it up.

`ProcessReceipt` only returns `PurchaseGranted` after the grant has been
**saved**. If the save fails it returns `NotProcessedYet`, so Roblox retries and
the player keeps their Robux in the meantime. Do not "simplify" that.

## Known gotcha

If the output prints `Saving: DISABLED (memory only)`, turn on
**File → Experience Settings → Security → Enable Studio Access to API
Services**. The game runs fine without it and silently discards every playtest.
Turn it back off before a real launch — Studio otherwise reads and writes the
same live DataStores as real players.
