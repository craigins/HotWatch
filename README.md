# HotWatch

A resto druid **multi-target HoT tracker** for managing your hots on several tanks at once.
Up to **5 movable widgets**, each locked to a player **by name** (so it follows them wherever
they sit in the raid). Each widget shows:

```
┌──────────────────────────────┐
│ Tankadin      [W][T]      98% │  name (class-colored) + buff squares + health %
│ LB  ***  ████████████░░░  9.2s │  Lifebloom (stack dots) — bars are HoTs YOU cast
│ Rejuv    ██████████░░░░░  7.1s │  Rejuvenation
│ Regrwth  ████░░░░░░░░░░░  3.4s │  Regrowth
└──────────────────────────────┘
```

- **HoT bars** (Lifebloom / Rejuvenation / Regrowth) track only the auras **you** cast — only you
  refresh your own HoTs, so that's the set you care about. Lifebloom shows its **stack count**.
- **Squares** light up when the buff is present from **any** caster: `W` = Mark/Gift of the Wild,
  `T` = Thorns. Dim = missing.
- **Health %** on the right; shows `dead` when the target is down.

## Install
Copy the `HotWatch` folder into `World of Warcraft\_anniversary_\Interface\AddOns\`, then restart
the client. You'll see `HotWatch: loaded.` in chat. Built for **TBC (Anniversary, Interface 20505)**.

## Setting it up
1. `/hots unlock` — widget backgrounds darken and become **draggable**. Drag them where you want.
2. `/hots lock` — back to normal.
3. **Assign tanks:** target a tank and **RIGHT-CLICK** a widget to lock it to that player.
4. `/hots count 3` (or 4) — choose how many widgets to show (1–5).

### Clicking a widget
| Click | Does |
|---|---|
| **Left-click** | **Target** the assigned player (works in combat — great for snap-healing a tank) |
| **Right-click** | Set the widget to your **current target** |
| **Shift + right-click** | **Clear** the widget |

Left-click targeting uses a secure `/target <name>` macro so it works mid-fight. If you reassign a
widget *during* combat, the new left-click target takes effect when combat ends (the bars update
immediately either way). Assignments and positions are saved per character across `/reload` and logout.

## Commands
| Command | Does |
|---|---|
| `/hots` | Help + current status |
| `/hots unlock` / `/hots lock` | Toggle move mode (unlocked = drag to position) |
| `/hots set <n> <name>` | Assign widget *n* to a player by name (alternative to right-click) |
| `/hots clear <n>` | Clear widget *n* (same as shift+right-clicking it) |
| `/hots count <n>` | Show *n* widgets (1–5) |
| `/hots reset` | Reset widget positions to the default stack |

## How targeting works
Widgets follow players **by name**, resolved each update against your raid/party. So a widget set to
`Tankadin` always shows Tankadin's HoTs no matter where they are in the raid frames. If the assigned
player isn't in your group (or is out of range for aura data), the widget greys out and shows
`Name (?)`.

## Notes / limits
- Designed for a **resto druid**; the HoT bars are your own auras only.
- Aura timing uses the TBC `UnitAura` API filtered with `HELPFUL PLAYER` (your casts) for the bars
  and `HELPFUL` (any caster) for the squares.
- Spell names/icons are resolved by ID at login, so it works on non-English clients too.

## Files
- `HotWatch.lua` — everything: widgets, aura scanning, click-to-assign, slash commands.
- `HotWatch.toc` — addon manifest (loads `HotWatch.lua`).

## Ideas for later
- Right-click menu / GUI config instead of slash commands.
- Optional **Swiftmend-ready** indicator (Rejuv or Regrowth present).
- Out-of-range / line-of-sight dimming.
- A horizontal layout option, and per-widget size scaling.

## License
[MIT](LICENSE) © 2026 Brian Craig
