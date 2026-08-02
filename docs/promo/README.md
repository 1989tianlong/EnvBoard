# Promo assets

Marketing templates and static social images for EnvBoard.

## Tracked

| Path | Purpose |
|------|---------|
| `cards/*.html` | Source layouts (render with headless Chrome) |
| `promo-*.png` | Ready-to-post social images |
| `README.md` | This file |

## Local only (gitignored)

| Path | Purpose |
|------|---------|
| `deliverables/` | Final videos (Grok / TTS mixes) |
| `video/` | Intermediate audio & ffmpeg work |
| `frames/` | Rendered video keyframes |
| `card-*.png` | Duplicate HTML renders |

## Render a card

```bash
# example
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --window-size=1080,1350 \
  --screenshot="$PWD/promo-01-hook.png" \
  "file://$PWD/cards/card-01-hook.html"
```

Do not commit API keys or generated voice files.
