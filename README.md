# Background Display for Omarchy

Keep the full composition of your wallpapers on ultrawide and multi-monitor setups — with a built-in, display-matched background picker overlay and no bar icon clutter.

![Integrated background picker in Fit · Blur mode on an ultrawide display](demo/picker-blur.jpg)

## Highlights

- **Three display styles** — switch seamlessly between **Fill**, **Fit · Blur**, and **Fit · Color** with `↑` / `↓`.
- **True-to-screen previews** — the picker matches your monitor's aspect ratio and lets you tweak everything before applying (`Enter` to apply, `Esc` to discard).
- **Automatic or custom colors** — extend wallpaper edges automatically or pick any backdrop and frame color straight from your screen, with one-click fallback to your theme accent.
- **Framing & spacing** — optional theme-accent frame, adjustable inset spacing, and independent bar clearance.
- **Per-display layouts** — customize each monitor separately or apply across all displays at once.
- **Auto-cycling** — rotate through your wallpapers on a schedule, sequentially or shuffled.

![Integrated background picker in Fit · Color mode with automatic edge color matching](demo/picker-color.jpg)

## Before & After

**Fit · Blur with Frame** — instead of cropping the wallpaper on an ultrawide display:

![Fill cropping a wallpaper on an ultrawide display](demo/gruvbox_default.jpg)

the full composition is preserved over a blurred backdrop:

![Fit · Blur preserving the full wallpaper on an ultrawide display](demo/gruvbox_framed.jpg)

**Fit · Color (Auto)** — instead of cropping a centered design:

![Fill cropping a centered wallpaper on an ultrawide display](demo/lumon_default.jpg)

the sampled edge color fills the remaining space:

![Fit · Color preserving a centered wallpaper on an ultrawide display](demo/lumon_etend.jpg)

## Install

```sh
omarchy plugin add https://github.com/fchtngr/omarchy-background-display.git --yes
omarchy plugin enable io.github.fchtngr.background-display
```

Double-click the desktop to open the picker. To also bind Omarchy's wallpaper shortcut to it, add this line to `~/.config/hypr/bindings.lua`:

```lua
o.rebind("SUPER + CTRL + SPACE", "Background switcher", { panel = "io.github.fchtngr.background-display" })
```

### Shortcuts

| Key | Action |
|---|---|
| `←` / `→` | Browse wallpapers |
| `↑` / `↓` | Switch **Fill** · **Fit · Blur** · **Fit · Color** |
| `Enter` | Apply wallpaper and settings |
| `Esc` | Cancel |
| `A` | Reset backdrop to **Auto** edge color |
| `R` | Toggle **Frame** |
| `−` / `+` | Adjust spacing |
| `K` | Toggle **Bar** clearance |
| `C` / `S` | Toggle **Auto-cycle** / **Shuffle** |

## Remove

```sh
omarchy plugin disable io.github.fchtngr.background-display
omarchy plugin remove io.github.fchtngr.background-display
```

## License

[MIT](LICENSE)
