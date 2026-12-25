# Crossed Performance MP

Unofficial multiplayer performance patch for the Project Zomboid (Build 42) mod [Project Crossed](https://steamcommunity.com/sharedfiles/filedetails/?id=3850167515).

- Steam Workshop: https://steamcommunity.com/sharedfiles/filedetails/?id=3862953474
- Needs Project Crossed 0.1.30-beta and [CrossedMP](https://steamcommunity.com/sharedfiles/filedetails/?id=3852353596) 1.2.0
- The server and all players need the mod. Load order: Crossed, CrossedMP, CrossedPerfMP

This repository holds the whole mod, one Lua file does the work: `42/media/lua/shared/CrossedPerfMP.lua`. It contains no code from Project Crossed or CrossedMP.

## How it works

Project Crossed runs about 20 script checks for every zombie on every update. The patch puts itself in front of them:

- up to 15 tiles from any player: every frame; checks that already have their own timers run about 10 times a second
- 15 to 30 tiles: about 12 times a second
- further away: about 3 times a second
- zombies that are attacking, thumping, climbing, falling, hanging on a car or were just hit: every frame

Zombie count, damage and network messages are not changed. If a Crossed update changes the functions the patch relies on, it turns itself off and writes `[CrossedPerf] ... patch is off` to the log.

Measured on one PC (i5-13400F, RTX 4060 Ti) with a large horde close to the player: 39 FPS with the patch, 26 without. It has not been tested with several players at once yet.

## Check the published file

SHA-256 of `CrossedPerfMP.lua` in version 1.0.0:

```
55cf7f6ec0417eb0774ded10f7213eb1bcce6bcf1df5dc862c631e05380d6193
```

On Windows: `certutil -hashfile CrossedPerfMP.lua SHA256`
