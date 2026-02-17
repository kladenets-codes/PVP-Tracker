# PVP Tracker

A powerful World of Warcraft addon for tracking nearby players with spell detection, faction identification, and threat prioritization.

![Version](https://img.shields.io/badge/version-1.1-blue) ![WoW](https://img.shields.io/badge/WoW-3.3.5a-orange)

## Features

- 🎯 **Real-time Player Tracking** - Automatically detects and lists nearby players from combat log, nameplates, target, and focus
- 🔍 **Spell Detection** - Identifies players with specific buffs/abilities (configurable spell IDs)
- ⚔️ **Threat Prioritization** - Color-coded sorting based on danger level:
  - 🔴 **Red** - Dangerous players within ±5 level range
  - 🟠 **Orange** - Dangerous players outside level range
  - 🟢 **Green** - PVE Mode players (safe)
  - ⚪ **Gray** - Unknown/no spell detected
- 🏰 **Faction Display** - Shows [H] Horde or [A] Alliance tags
- 📌 **Pin System** - Right-click to pin important players (stay at top, never expire)
- 🖱️ **Click to Target** - Left-click any name to target that player
- 📜 **Scrollable List** - Supports up to 50 tracked players with mouse wheel scrolling
- ⌨️ **Keybindings** - Bind keys for Scan All, Toggle, and Settings
- 💾 **Persistent Settings** - Position, size, and preferences saved across sessions

## Installation

1. Download and extract to `Interface/AddOns/PVPTracker/`
2. Restart WoW or `/reload`
3. The tracker window appears automatically

## Usage

### Slash Commands
```
/pvpt          - Open settings panel
/pvpt lock     - Lock frame position
/pvpt unlock   - Unlock frame (allow dragging)
/pvpt reset    - Reset position to default
/pvpt clear    - Clear all tracked players and pins
/pvpt show     - Show tracker
/pvpt hide     - Hide tracker
/pvpt toggle   - Toggle visibility
```

### Mouse Controls
- **Left-click** player name → Target that player
- **Right-click** player name → Pin/Unpin (pinned players stay at top)
- **Mouse wheel** → Scroll through player list
- **Drag title** → Move window (when unlocked)
- **Drag corner** → Resize window

### Keybindings
Go to `ESC → Key Bindings → PVP Tracker`:
- **Scan All Players** - Cycle through all tracked players
- **Toggle Tracker** - Show/hide the tracker window
- **Open Settings** - Open configuration panel

## Configuration

### Adding Custom Spells
Edit `PVPTracker.lua` and modify the `TRACKED_SPELLS` table:

```lua
local TRACKED_SPELLS = {
    [SPELL_ID] = { 
        name = "Spell Name", 
        colorMode = "range",    -- "range" or "faction"
        skulls = 0              -- Number of skull icons (0-2)
    },
}
```

**colorMode Options:**
- `"range"` - Red if within ±5 levels, Orange otherwise
- `"faction"` - Green for Horde, Yellow for Alliance

### Settings Panel
Access via `/pvpt` command:
- **Lock Frame Position** - Prevent accidental movement
- **Expire Time** - How long before unseen players are removed (30-300 sec)
- **Max Rows** - Maximum players to display

## Sorting Priority

Players are sorted in this order (top to bottom):
1. 📌 Pinned players
2. 🔴 Red (dangerous + in level range)
3. 🟠 Orange (dangerous + out of level range)
4. 🟢 Green (PVE Mode)
5. ⚪ Gray (no spell detected)

Within each group: Recently seen players appear higher.

## Screenshots

```
┌─────────────────────────────────┐
│        PVP Tracker              │
│     Total: 12 | Detected: 8     │
├─────────────────────────────────┤
│ ✓[H]🛡️ PinnedPlayer [60] 5s ⚔️  │
│  [A]⚔️ DangerGuy [58] 2s 💀💀🔮 │
│  [H]🛡️ SafePlayer [55] 10s 🗡️   │
│  [?]   Unknown [?] 30s          │
├─────────────────────────────────┤
│          [ Scan All ]           │
└─────────────────────────────────┘
```

## Requirements

- World of Warcraft 3.3.5a (WotLK)
- Works with Ascension WoW and similar private servers

## License

MIT License - Feel free to modify and share!

## Credits

Created by **Klad**

---

*For bugs or suggestions, feel free to reach out!*
