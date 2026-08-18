# Spider Stick

Roblox incremental fighter. Hatch spiders from egg sacs, send them onto the
bamboo Stick to auto-fight for pesos, fuse duplicates into rarer spiders, climb
the Tower, rebirth for permanent multipliers. Framed around Philippine spider
sabong.

## Hard rule: no wagering

Roblox's Community Standards prohibit real **and simulated** gambling. Players
never bet currency on a fight outcome. Every Stick and Tower opponent is
game-generated PvE. This is not negotiable and not a style preference — it gets
the experience moderated.

## Layout

```
src/shared/     ReplicatedStorage.Shared    — Config, Types, Net, SpiderVisual
src/server/     ServerScriptService.Server  — all gameplay systems + Bootstrap
src/client/UI/  StarterPlayerScripts.UI     — Theme, Components, Screens, UIMain
```

`Bootstrap.server.luau` is the only Script. Everything else is a ModuleScript
that does nothing until Bootstrap calls its `init()`.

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

## Where to change things

- **Balance** (payouts, hatch odds, costs, tower curve): `src/shared/Config.luau`. Nowhere else.
- **How the UI looks**: `src/client/UI/Theme.luau`. Nowhere else.
- **Spider models**: drop a Model into `ReplicatedStorage.Assets.Spiders` named
  after the rarity (`Common`, `Uncommon`, `Rare`, `Epic`, `Legendary`, `Mythic`)
  with a PrimaryPart. No code changes.
- **World zones**: any ProximityPrompt whose parent has a `Screen` attribute
  gets bound automatically, including mid-playtest.

## Known gotcha

If the output prints `Saving: DISABLED (memory only)`, turn on
Home → Game Settings → Security → **Enable Studio Access to API Services**.
The game runs fine without it and silently discards every playtest.
