---
name: ui-change
description: Rules and measurements for changing what SkillRoute Forever looks like or says on screen. Covers the route window, mini panel, buy panel, tooltips, options and map pins. Use before any change to layout, art, fonts, wording or tooltips, and when the owner asks for a mock or a redesign.
---

# Changing SkillRoute's look or wording

The owner expects a professional look that matches the game's own profession windows.
Most past feedback rounds came from one of the rules below being missed.

## Before building

- **Mock first** when the owner asks for a mock, and for any new window or a big layout
  change. Make an HTML page that shows the real sizes and art placement. Wait for
  approval, then build exactly what was approved. If the build has to differ from the
  mock, say how and why.
- If the owner is still giving feedback on a change, it isn't finished. Don't suggest
  releasing it.

## Rules for every screen

- **Use only the game's own art,** asked for by atlas name through `Look.lua`. Ship no
  images with the addon.
  - Blizzard art and fonts must never be committed. Copies for checking go in the
    git-ignored `.external/` or the scratchpad.
  - Anything the client lacks must fall back to plain colours, and `/sr check` must
    list it.
- **No website or addon names** in visible text: tooltips, windows, chat, options. The
  smoke test fails on the names it knows. Don't work round it.
- **Money always uses coin icons.** In UI.lua that's `money` / `moneyShort` / `cost`, and
  `UI.Coined` for amounts inside a sentence ("a 30s craft"); elsewhere use `UI.Coin` or
  the file's own coin helper. Never leave "12g 50s" as plain letters on screen.
- **Tooltips:** one short line per fact, in the same shape as the existing lines. No
  explanation paragraphs. A sell tip shows the Sell Price line like the others.
- **Text must fit.** The smoke test measures every text with the game font's real
  widths and must report `text fit: 0 texts overflow`. Run with `FIT_WRAPS=1` to see
  wrapped lines too.
  - If it says `skipped`, regenerate the widths with `tools/font_metrics.py` before
    trusting the layout.
  - Fix overflow by changing the layout or the wording, not by shrinking the font below
    the game's sizes.
- **Spacing:**
  - Text sits at least 12 px inside any border. The mini panel's text inset is `P = 20`.
  - Nothing touches or overlaps a border or frame line, including the scroll bar,
    which has its own bordered card.
- **Uniformity:** a new element reuses the existing pieces (`Look.Card`, `Look.SkillBar`,
  `Look.IconFrame`, `Look.Portrait`, `Look.HeaderArt`, `Look.Backdrop`, the rank header rows) instead of drawing its own version.

## Measured art geometry (build 1.60.1.71139)

The client's atlas lookup doesn't return Forever's `-c60` atlases. `Look.lua` draws those
from the files in its `FILES` table, which `tools/gen_look.py` regenerates. If a new
piece needs adding, add its atlas name to `FILES` and run the generator. Don't type
coordinates.

| Piece | Size | What to know |
|---|---|---|
| Skill bar frame | 451 x 29 | Line at x 5 and 445, y 3 and 20. The fill goes in the opening, l 6 r 445 t 4 b 20. |
| Bar fill | | Cropped to its natural aspect, not stretched. "Reach" to the cap is the same fill at alpha 0.35. Ticks: 75 / 150 / 225 / 300, with the cap in white. |
| Slot (icon) frame | 40 x 40 | Line at 1 and 37, shadow bottom-right. The opening, 3 to 35, sits on the icon: offsets -3k / +5k, k = icon width / 32. |
| Profession ring | 64 x 64 (file 8164391) | Ring 4 to 60, hole 10 to 54. The icon is masked round, with texcoords 0.1 to 0.9 to drop its own square bevel. |
| Card 9-slice | | 13 px edge in the art, drawn at 12. The owner frame draws it round an anchor, so it sits under the owner's text. |
| Header, main professions | | Wide overview card, cover crop keeping the bottom, plus an additive glow copy at 0.7. |
| Header, secondary professions (129, 185, 356) | | Tall background card. Only its drawing region {0.25, 0.98, 0.44, 0.95}, at its own aspect, at the header's right, faded left to right. Header tint `{0.165, 0.13, 0.10}`, glow 0.5. |

The smoke test checks the header art for every profession. Keep that test passing, and
extend it when adding a profession-specific piece.

## After building

- Follow the `dev-build` skill. In the report, ask the owner to look at the specific
  spots that changed, for example "the mini panel's bottom card on a secondary
  profession".
- If the owner sends screenshots back, read each one carefully. List every problem they
  point out and fix all of them in one round before the next build.
