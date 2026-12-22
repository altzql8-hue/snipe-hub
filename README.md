# Snipe Hub

Velocity executor menu for **Snipe For Animals** (place `134649509355224`). Luau, one file, no dependencies.

## Load

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/altzql8-hue/snipe-hub/main/snipe_hub.lua"))()
```

If the CDN serves a stale copy, pin the commit or append a cache-buster:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/altzql8-hue/snipe-hub/main/snipe_hub.lua?t=" .. os.time()))()
```

## Controls

- **RightShift** shows / hides the window.
- Drag the title bar to move it.
- **UNLOAD** destroys the GUI and stops every loop. Re-executing the loadstring replaces the old instance cleanly.

## Tabs

| Tab | Remote | Payload |
| --- | --- | --- |
| Herd | `HerdShoot` | `(herdId, scopeOn, tostring(counter))` |
| Herd | `HerdWatch` | `(stageArray)` |
| Events | `GunGameHit` | `(LookVector, mobIds, nil, nil, tostring(seq))` |
| Events | `GoblinKingShot` | `(counter, LookVector, "King", nil, impactPos)` |
| Gold Mine | `GoldMineMelt` | `("heat", name, bool)` / `("done", name)` |
| Gold Mine | `GoldMineCoal` | `("sync")` |
| Gold Mine | `GoldMineTorch` | `("fuel")` / `("take")` |
| Gold Mine | `GoldMineSlide` | `("Start")` / `("Hit")` / `("Finish", number)` |
| Gold Mine | `GoldMineWarp` | `("Tunnel", id)` / `("Done", id)` / `("Leave")` |
| AFK | `AfkBoost` | `(tostring(counter))` |
| AFK | `AfkUpgrade` | `(level)` |
| Extras | `FreeChestClaim` | no arguments |

Payload shapes mirror the call sites in the game's own client. Server handlers are not in the dump, so whether a reported result is accepted is up to the server. The **Extras > Diagnostics** card lists which of the 12 remotes resolved at load time.
