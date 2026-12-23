# Palette icon sources

These icons were drawn by Daniel Boyd for ScreenshotTool (`GPL-2.0-or-later`) and
are also licensed under `LGPL-2.1-or-later` for InkKit, by their author's
permission, 2026-12-23. Their SPDX expression is
`GPL-2.0-or-later OR LGPL-2.1-or-later`.

`Tools/render_palette_icon_masks.py` renders the central 18 units of each 24-unit
viewBox at 16 and 32 pixels, using `rsvg-convert` and ImageMagick. It writes the
checked-in `Source/INKPaletteIconMasks.inc` for the seven palette tools, Undo/Redo
and More.
The library uses those alpha masks with the current control text colour, so static
library clients need no icon file at runtime. `iconForTool` remains a host override.
