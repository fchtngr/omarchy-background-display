# Background Display for Omarchy

Omarchy's default fill mode works well for most displays, but on ultrawide monitors it can crop away large parts of a wallpaper or cut the subject in awkward places. Background Display replaces Omarchy's background renderer and pairs it with an integrated wallpaper picker overlay — no bar icon, no separate app.

- **Three display styles (`↑` / `↓`)** — **Fill** crops to cover the screen; **Fit · Blur** preserves the whole image over a blurred copy; **Fit · Color** fills the margins with automatically sampled edge colors or a custom color picked from the screen.
- **Display-matched live previews** — the picker carousel matches your monitor's aspect ratio and previews uncropped wallpapers and Fit settings as a draft before you commit.
- **Optional frame** — add a border in your theme's primary accent color or a custom color picked from the screen.
- **Independent spacing & bar clearance** — adjust inset spacing in logical pixels and toggle bar clearance independently of framing.
- **Per-display overrides** — target a single monitor or apply across all displays on multi-monitor setups.
- **Auto-cycling** — cycle backgrounds every few hours, in Omarchy's order or shuffled, counted from the last change.

## The picker

Double-click the desktop to open the integrated picker. Edits preview in place without touching your desktop until you press `Enter` or click the center card (`Esc` discards changes).

**Fit · Blur** — display-matched preview with floating style controls and top Auto-cycle bar:

![Integrated background picker in Fit · Blur mode on an ultrawide display](demo/picker-blur.jpg)

**Fit · Color** — automatic wallpaper edge-color matching (`Auto`) or screen color picking:

![Integrated background picker in Fit · Color mode with automatic edge color matching](demo/picker-color.jpg)

### Shortcuts

| Key | Action |
|---|---|
| `←` / `→` (or scroll / click slice) | Browse wallpapers |
| `↑` / `↓` (or `F` / carets) | Cycle **Fill** · **Fit · Blur** · **Fit · Color** |
| `Enter` (or click center card) | Apply wallpaper and settings |
| `Esc` (or click outside) | Cancel and discard draft changes |
| `A` | Reset backdrop to **Auto** edge color (*Fit · Color*) |
| `R` | Toggle **Frame** (*Fit*) |
| `−` / `+` (or scroll spacing pill) | Adjust spacing (*Fit*) |
| `K` | Toggle **Bar** clearance (*Fit*) |
| `C` / `S` | Toggle **Auto-cycle** / **Shuffle** |

## Wallpaper examples

**Fit · Blur with Frame** — instead of cropping a wallpaper on an ultrawide display:

![Fill cropping a wallpaper on an ultrawide display](demo/gruvbox_default.jpg)

the full composition is preserved over a blurred background:

![Fit · Blur preserving the full wallpaper on an ultrawide display](demo/gruvbox_framed.jpg)

**Fit · Color (Auto)** — instead of cropping a centered design:

![Fill cropping a centered wallpaper on an ultrawide display](demo/lumon_default.jpg)

the sampled edge color fills the remaining space:

![Fit · Color preserving a centered wallpaper on an ultrawide display](demo/lumon_etend.jpg)

## Requirements

- Omarchy 4.6+
- ImageMagick (`magick`) for automatic edge-color detection and native image sizing
- Perl for bounded, no-follow wallpaper reads
- `hyprpicker` for picking a color from the screen

These are included with a standard Omarchy installation. The plugin runs inside `omarchy-shell` with normal user permissions; it uses no network access or privilege escalation.

## Install

```sh
omarchy plugin add https://github.com/fchtngr/omarchy-background-display.git --yes
omarchy plugin enable io.github.fchtngr.background-display
```

Enabling takes over from Omarchy's built-in `omarchy.background` service (which is automatically restored if you disable this plugin).

### Opening the picker

- **Double-click the desktop** opens the integrated picker automatically.
- **IPC / CLI**: `omarchy-shell shell toggle io.github.fchtngr.background-display`
- **Optional keybinding** in `~/.config/hypr/bindings.lua` to bind Omarchy's background switcher shortcut to it:

```lua
o.rebind("SUPER + CTRL + SPACE", "Background switcher", { panel = "io.github.fchtngr.background-display" })
```

## Settings

Applying in the picker writes `~/.config/omarchy/background-display.json`, and the background service follows the file so hand-edits apply immediately too:

```json
{
  "mode": "fill",
  "background": "blur",
  "frame": false,
  "spacing": 0,
  "avoidBar": false,
  "frameColor": "",
  "backgroundColor": "",
  "displays": {
    "DP-3": {
      "mode": "fit",
      "background": "image",
      "frame": false,
      "spacing": 24,
      "avoidBar": true,
      "frameColor": "",
      "backgroundColor": ""
    }
  },
  "cycleHours": 4,
  "shuffle": false
}
```

Top-level appearance options apply to every display; `displays` holds complete appearances for displays with their own settings. Selecting **All** applies the shown appearance to all displays and clears per-display overrides. Cycling is shared.

`mode` is `fill` or `fit`. Fit's `background` is `blur`, `image` (automatic edge color), or `color` (custom hex color). Empty `frameColor` and `backgroundColor` follow the theme accent and theme background respectively. `frame` enables a 3 px border. `spacing` (0–256 logical px) insets the image from the screen edges; a frame always has at least enough room to remain visible. `avoidBar` reserves the bar's space independently. Fill ignores Fit options while remembering them when you switch back. Videos continue to use Omarchy's video background rendering. `cycleHours` `0` turns cycling off.

Old `framed` and `extend` presets, including per-display choices and custom colors, are read automatically and migrated on the next save.

## Remove

Disabling brings Omarchy's own background service back:

```sh
omarchy plugin disable io.github.fchtngr.background-display
omarchy plugin remove io.github.fchtngr.background-display
```

## Validate

```sh
omarchy plugin validate .
node --test tests/
./sample-edge-color --self-test
```

## License

[MIT](LICENSE). The background service and carousel overlay are derived from Omarchy's MIT-licensed plugins.
