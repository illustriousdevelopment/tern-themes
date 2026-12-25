# tern-themes

Themes for the Tern terminal. One folder per theme.

| Theme | Look |
| --- | --- |
| [Slateline](#slateline) | Dark slate, hairline borders, one monospace face everywhere, blue corner marks on whatever has focus, and a chevron status bar. |

Unofficial: not made by or affiliated with Tern's authors. The themes style Tern's own interface, so a Tern update can change something they rely on. Tested with Tern 1.0.2 on macOS.

## Slateline

![Slateline: side tabs, two panes and the widget bar](slateline/screenshots/slateline.png)

![The command palette](slateline/screenshots/palette.png)

![The widget bar's chevron chain](slateline/screenshots/widget-bar.png)

Slateline has three parts:

| Part | Folder | What it is |
| --- | --- | --- |
| Palette | `slateline/theme/slateline.json` | The colours: terminal, ANSI, syntax, and the omp agent's interface. |
| Chrome | `slateline/plugin/` | A Tern plugin (style sheets and a small script) that restyles tabs, panes, the palette, popovers and the widget bar. |
| Widgets | `powerline/` | A Tern plugin that adds six widgets to the widget bar: Spotify, Kubernetes context, CPU, date, clock and hostname. Slateline draws them as the chevron chain. |

### Install

You need Tern, `git` and `python3`, on macOS or Linux.

```sh
git clone https://github.com/illustriousdevelopment/tern-themes
tern-themes/slateline/install.sh
```

Then, in each open Tern window, run **Reload settings** and **Reload plugins** from the command palette (⌘K), or restart Tern.

Slateline is a dark theme. If Tern is showing its light appearance, switch with **Toggle appearance** in the palette.

The installer copies nothing. It links the three parts from the checkout, so `git pull` updates the theme, and the checkout has to stay where it is. In Tern's `settings.json` it sets `theme_dark` to `slateline` and adds the six widgets to `widgets`; it changes nothing else, and keeps the previous values of those two keys in `slateline/.install-state.json`.

To remove it and put both settings back:

```sh
tern-themes/slateline/install.sh uninstall
```

### Install without the script

```sh
tern plugin install github.com/illustriousdevelopment/tern-themes/slateline/plugin
tern plugin install github.com/illustriousdevelopment/tern-themes/powerline
```

Copy `slateline/theme/slateline.json` into the `themes` folder inside Tern's configuration folder (create it if it isn't there): `~/Library/Application Support/Tern/themes/` on macOS, `~/.config/tern/themes/` on Linux. Pick **Slateline** under Settings › Appearance › Theme, and add the widgets with **Edit widgets…** in the palette.

### What the widgets run on your computer

The `powerline` plugin runs `powerline/collect.py` with `python3` every 5 seconds (every 10 for Spotify). A widget whose samples stop arriving says `stale` instead of keeping an old value. It reads, and sends nothing anywhere:

| Widget | Reads | Buttons in its hover card |
| --- | --- | --- |
| Spotify (macOS only) | Track, artist and album from the Spotify app, through `osascript`. Hidden while Spotify is closed or stopped. | Previous, play/pause, next. |
| Kubernetes context | `kubectl config current-context` and the list of contexts. It never contacts a cluster. | **Use** switches context with `kubectl config use-context`, which edits your kubeconfig for every shell. |
| CPU | Processor counters from the system: the load across all cores since the previous sample. | None. |
| Date, clock, host | The system clock and the computer's name. | None. |

Without `kubectl`, the Kubernetes widget shows an error; remove it with **Edit widgets…**.

### Make it yours

| To change | Edit |
| --- | --- |
| The font | `--sl-face` at the top of `slateline/plugin/slateline.css`. It falls back to your system's monospace. |
| Colours | The `--sl-*` variables in the same block, and the matching values in `slateline/theme/slateline.json`. |
| Text size in agent chats | `--sl-read-fs`, `--sl-read-lh` and `--sl-read-measure` in `slateline.css`. |
| The status bar's hover animation | `slateline/tools/gen_statusline.py`, then run it; it writes `statusline.gen.css`. |

After an edit, run `tern plugin reload slateline`.

Tab colours: a tab whose title starts with an uppercase word and a colon (`API: rate limits`) gets a colour picked from that word, so every tab of a kind matches. A colour you set from the tab's menu wins.

## Backdrop

A separate plugin, `backdrop/`, that paints one of your own pictures behind each pane, under a tint so text stays readable. The picture changes on the hour. In a split, the first pane (top-left) keeps the hour's picture and the other panes show a second one. It works with any dark theme; the repository ships no pictures.

```sh
tern-themes/backdrop/sync.py ~/Pictures/wallpapers   # any folder; subfolders are searched
tern plugin link tern-themes/backdrop
```

Run `sync.py` again (no argument needed) after adding or removing pictures. It hard-links them into `backdrop/images/`, because Tern loads a plugin's pictures only from the plugin's folder, and scales down any with a side over 2560 px (macOS only; elsewhere, keep pictures under 4096 px a side).

| To change | Edit |
| --- | --- |
| How strong the picture is | `--bd-tint` in `backdrop/backdrop.css`: a higher percentage is fainter. |
| How long a picture stays | `PERIOD` (seconds) in `backdrop/window.luau`. |

After an edit, run `tern plugin reload backdrop`. To remove it: `tern plugin unlink backdrop`.

## Working on this repository

[AGENTS.md](AGENTS.md) has the layout, the checks to run and the limits of Tern's CSS engine, written for coding agents and useful for people too.

## License

[MIT](LICENSE). Provided as is, without warranty.
