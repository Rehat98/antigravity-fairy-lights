# Antigravity Fairy Lights 🎄

Interactive spring-physics Christmas fairy lights + a tiny Repair Elf that lives on top of your **Antigravity** window on macOS.

Built with Gemini Neon in `@antigravity`. Zero external dependencies, zero Accessibility permissions, completely click-through.

![Antigravity Fairy Lights Preview](preview.png)

## Quick Run (macOS 13+)

### Option 1: One line in Terminal
```bash
git clone https://github.com/Rehat98/antigravity-fairy-lights && cd antigravity-fairy-lights && bash run.sh
```

### Option 2: Inside Antigravity
Just paste this repo URL into Antigravity and say:
> `Clone https://github.com/Rehat98/antigravity-fairy-lights and run bash run.sh`

Look for the **🎄** icon in your macOS menu bar!

---

## What It Does
- **Hover to light up:** Bulbs start off as dark smoked glass. Sweep your mouse across them to light each bulb up with rising pentatonic glass chimes and real pendulum swing physics.
- **Window drag inertia:** Drag your Antigravity window left/right and the strand sways naturally.
- **Tiny Repair Elf:** When bulbs fuse red, the elf sprints across the sagging wire and bonks each broken bulb back to life with a candy-cane wrench.
- **Works anywhere:** Tracks your Antigravity window automatically (and falls back to **Pin to Top of Screen** if Antigravity isn't open — switchable anytime in the 🎄 menu bar).

## Shortcuts (`Ctrl + Opt + Shift`)

| Shortcut | Action |
| --- | --- |
| `⌃⌥⇧D` | Play 15s Demo sequence |
| `⌃⌥⇧E` | Fuse a bulb + Elf wrench repair |
| `⌃⌥⇧T` | Thinking pulse + Elf tightrope patrol |
| `⌃⌥⇧G` | Emerald & gold celebration shimmer |
| `⌃⌥⇧S` | Strum all lights |
| `⌃⌥⇧R` | Reset all lights OFF |

You can also click **Fuse 3 Bulbs (Elf Rush)** directly from the **🎄** menu bar icon.

## Optional Live Script Hook
Write `off`, `on`, `thinking`, `fault`, `repair`, `pass`, `demo`, or `strum` to `~/.antigravity-fairy-state`:
```bash
echo "fault" > ~/.antigravity-fairy-state
echo "pass" > ~/.antigravity-fairy-state
```

## Run Tests
```bash
bash test.sh
```

## Quit / Uninstall
Click **🎄** in your menu bar → **Quit Antigravity Fairy Lights**, then delete this folder.
