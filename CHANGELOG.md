# Changes

Last updated: 2026-12-31.

Versions are git tags on github.com/danjboyd/InkKit; pin a tag, not `main`. Before tagging, set `VERSION` in GNUmakefile to the tag's version.

## Unreleased (main)

Nothing yet.

## v0.4.0 (2026-12-31, f54c282)

Tested: macOS 368 checks; GNUstep 372 on Ubuntu 24.04 (GNUstep's own theme and Adwaita) and on Windows (MSYS2 CLANG64, GNUstep's own theme; WinUITheme for the drawing bar). The guide's 29 checks pass on all three.

No API was removed since v0.3.0. A host that uses `INKPalette` gets the new bar without changing its code; look at it once in your window, as its size and controls changed.

- **INKPalette, rebuilt as a one-row drawing bar for any host.**
  - Tool buttons; a "More" menu takes the tools that don't fit, and the chosen tool always stays visible.
  - A colour button opens six swatches plus any other colour.
  - Sizes S, M, L and XL: pen, arrow and rectangle 2/3/5/8, highlighter 8/12/18/24, text 14/18/24/32 world units, or sized to an image when `imageSize` is set.
  - Undo and redo go to a host's `undoTarget`, or the layer's undo manager, and dim when there's nothing to undo.
  - Colour and size are kept per tool, can be set with no overlay, and the delegate hears only the user's choices.
  - The bar centres in any height and follows light, dark and GNUstep theme changes.
  - Tool, More, undo and redo controls show ScreenshotTool's SVG icons, embedded as 1×/2× masks. Drawn by Daniel Boyd for ScreenshotTool (`GPL-2.0-or-later`), they are also licensed under `LGPL-2.1-or-later` for InkKit, by the author's permission, 2026-12-23. A host can replace tool icons through `iconForTool`; the tool's name stays the tooltip and accessibility label.
  - Every control is sized from what it shows, so the bar fits 330 points in GNUstep's own look, Adwaita and Cromatica. The colour button is a swatch of the current colour.
  - On GNUstep, the pop-ups' theme bezel is measured once per theme and font. It was measured with a new pop-up, menu and windows included, every time a size was asked for, which slowed the whole host app.
  - On GNUstep, a chosen tool's icon is drawn in a colour that can be read on what the theme puts behind it (the accent, or black or white in high contrast), not always the ordinary text colour.
  - Each control is measured once each time the bar is laid out. A bar too narrow for its tools measured every control again for each tool it tried, even while hidden.
- **Developer guide:** `Docs/GUIDE.md` covers embedding, saving, undo, your own item kinds, export and GNUstep's differences. `check-guide` compiles and runs its samples.
- **Tests:** `INK_TEST_ONLY=<name>` runs only the matching tests.
- **Fixes:**
  - Paste no longer brings back older ink after something else has been copied, and the menu item is off then. The ink kept in the process still pastes when the pasteboard is empty or its server isn't running.
  - A copy of a label keeps its box. Copying used to fit the box to the text again, so dragging a pointer on a right-aligned or centred ScreenshotTool label moved its text.
  - INKPalette's Undo takes back an arrow-key move made less than half a second ago. It used to undo the step before, and the move then landed. A host's own undo command should call `-commitNudge` first.
  - Infinite numbers in saved ink are refused or replaced, as NaN already was.

- **Drawing redraws only the stroke's area.** While you drag with the pen, highlighter, arrow or rectangle, the overlay asks to redraw only the new segment or the shape's old and new area, not the whole view. The overlay is transparent, so a whole-view redraw also repainted the host's canvas under it on every mouse event. Tested in TestLiveStrokeRedrawsOnlyItsArea.

- **Hosts can supply and commit their own strokes.** Two optional `INKOverlayViewDelegate` methods:
  - `-inkOverlay:strokeForTool:` returns the stroke for a pen, highlighter, arrow or rectangle press, so a host can draw with its own `INKStroke` subclass.
  - `-inkOverlay:shouldCommitStroke:` lets a host put a finished stroke into its own model and undo history instead of `inkLayer`.
  - Without them, nothing changes. ScreenshotTool uses them to keep its project model while its pen and highlighter move to the overlay.

- **Example:** `Examples/INKRedactItem`, ScreenshotTool's redaction as a custom item kind (`screenshottool-stroke-5`).
  - It shows the image between its corners as a mosaic of 10-pixel cells, each the average of the pixels under it, as ScreenshotTool 0.5.0 does. The host gives it the image's pixels with `-setSource:`.
  - It always draws fully opaque, whatever the layer's opacity. Without a source it draws an opaque grey block.
  - With it and `INKStepItem` registered, every entry of a ScreenshotTool project reads as a real item; none is left preserved. InkDemo registers it.

- **ScreenshotTool labels keep their saved box.** A label read from ScreenshotTool's form (no `kind`) keeps its saved `boxSize` as it stands, and its text is measured and clipped inside it, as ScreenshotTool reopens it. v0.3.0 re-fitted the box to the text, so a project saved where fonts measure differently, or written by hand, changed size and saved back different. Editing the text or font still fits the box afresh. A headless check against ScreenshotTool 0.5.0's own label code: 16 labels, editor-made and with shortened boxes, every style and alignment, all pixel-identical.

## v0.3.0 (2026-12-19, 382279a)


- **GNUmakefile `VERSION`** is 0.3.0. The v0.2.0 tag still says 0.1.0 there, so GNUstep builds of v0.2.0 name the library 0.1.0; the code is v0.2.0's.
- **ScreenshotTool projects without loss** (5a0089a):
  - Numbered steps and redactions are no longer dropped. They read with a class registered for `screenshottool-stroke-<type>`, or are kept in place as `INKPreservedItem`.
  - New `-[INKLayer screenshotToolProjectWithImageData:imageSize:]` writes a project back.
  - Two fixture projects in `Tests/Fixtures` load and save back to the same entries.
  - Run the tests from the repository root.
- **ScreenshotTool's look** (fb093f2):
  - Its arrows and rectangles read with their white outline.
  - New `INKText.maxWidth` wraps a label that grows with its text; ScreenshotTool labels wrapped at the image's edge read with it set.
  - Pixel tests cover the outline, the arrowhead and the highlighter's alpha.
- **Accessibility:** on macOS, VoiceOver sees each item as its own element, with a description, a frame and a press that selects it. Items can describe themselves with `-inkDescription`; `+[INKOverlayView descriptionForItem:]` gives the description.
- **Undo names:** the new delegate method `inkOverlay:actionNameForChange:items:` lets a host name every undo step the overlay makes, so ScreenshotTool can keep "Draw Stroke", "Erase Stroke" and "Insert Text". Return nil to keep InkKit's name.
- **Example:** `Examples/INKStepItem`, ScreenshotTool's numbered step as a custom item kind. ScreenshotTool's step tool will start from this prototype after its switch-over; InkDemo registers it.
- **Export:** strokes map their points into an unflipped context, as ScreenshotTool's export does, instead of drawing through a flip transform. Arrows and rectangles now export pixel-for-pixel like ScreenshotTool 0.5.0 on GNUstep. Pen and highlighter edges still differ there, because on GNUstep ScreenshotTool's export paints those with its own rasterizer (`STRasterizeStrokeOntoBitmap`), not cairo; they look the same.
- **Speed:** strokes keep their points' extent as points arrive, and a hit test outside a stroke's bounds returns at once. Measured with 5,000 strokes and 500 labels on macOS, per 1,000 hit tests: 4.2 s before, 0.22 s after. Per 100 drag-selects: 200 ms before, 24 ms after. A speed test guards it with generous budgets.
- **Behaviour change:** `+layerWithScreenshotToolProject:error:` now returns steps and redactions on the layer, as `INKPreservedItem`s or your registered class, where v0.2.0 left them out. Select-all skips preserved items.

## v0.2.0 (2026-12-19, 08b3a53)

Tested: macOS 214 checks; GNUstep 213 on Debian 13 and on Windows (MSYS2 CLANG64). The one macOS-only check uses the system pasteboard.

- **Select tool:** arrow-key nudge (1 point, or 10 with Shift; one undo step per burst, `-commitNudge`), and Cmd/Ctrl+A select-all.
- **Copy, cut and paste** of ink between overlays and tables (`INKPasteboardType`), plus `-[INKLayer addItems:actionName:]`.
- **Callout pointers** on labels: `hasPointer` and `pointerTarget`, `-setPointer:forText:`, and a draggable tip handle.
- **Your own item kinds:** the `INKItemReading` protocol and `+[INKLayer registerItemClass:forKind:]`.
- **Export:** `-[INKLayer drawUnflippedWithHeight:scale:]`, with upright text.
- **Text-editing hooks** for a host's own text bar: begin and end editing, `textEditor`, restyling while typing, `-restyleSelectedTexts:actionName:`, and `inkOverlay:constrainTextOrigin:size:`.
- **Other API:** `-itemAtViewPoint:` is public, and ScreenshotTool's kind-less strokes, texts and project files read.
- **Windows:** `INK_EXPORT` exports the functions and constants from the DLL; static builds define `INK_STATIC`.
- **Fixes:**
  - the overlay clips its drawing to its bounds;
  - GNUstep: pattern colours no longer raise, Esc arrives as `-complete:` in the label editor, palette segment widths are correct on MSYS2, and the demo's events work;
  - `InkDemo --snapshot` works on all three platforms.

## v0.1.0 (2026-12-18, 5723562)

First tagged version: strokes, labels, the layer with undo and saved form, the overlay with pen, highlighter, arrow, rectangle, text, eraser and select tools, and the palette. Tested on macOS and GNUstep (Debian 13), 109 checks each.
