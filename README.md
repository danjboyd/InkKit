# InkKit

Freehand ink and markup for zoomable, pannable canvases, in Objective-C for GNUstep and macOS (AppKit).

InkKit is a transparent layer that sits over your canvas. People can draw on it with a pen, highlighter, arrow, rectangle and text, and select, move or erase what they've drawn. The ink is kept in your canvas's world coordinates, so it stays put on the table as people zoom and pan. It saves as a small property list, which also works as JSON, and its undo steps go on your canvas's own undo stack.

It started as the markup tools of [ScreenshotTool](https://github.com/danjboyd/ScreenshotTool).

![InkDemo: ink over a table of cards, with the palette above](Docs/inkdemo.png)

## Pieces

| Class | What it is |
| --- | --- |
| `INKStroke` | Pen, highlighter, arrow or rectangle: a colour, a width and points. |
| `INKText` | A text label, which can be plain, outlined, shadowed or on a background box, with an optional callout pointer. |
| `INKLayer` | The ordered list of items. It draws them, hit-tests them, makes undoable changes and saves them. |
| `INKOverlayView` | The transparent view you put over your canvas. It handles the tools, the mouse and the camera. |
| `INKPalette` | An optional tool bar: tools, a colour swatch menu, sizes and undo/redo. You can use your own controls instead. |

## Using it

New to InkKit? Start with the [developer guide](Docs/GUIDE.md): embedding, saving, your own item kinds, export and GNUstep's differences.

```objc
#import <InkKit/InkKit.h>

INKOverlayView *ink = [[INKOverlayView alloc] initWithFrame:canvas.bounds];
ink.inkLayer = [INKLayer layerWithPlistRepresentation:saved error:NULL] ?: [[INKLayer alloc] init];
ink.inkLayer.undoManager = canvas.window.undoManager;  // one undo stack for ink and cards
ink.inkLayer.delegate = self;                           // -inkLayerDidChange: is the time to save
ink.inkLayer.opacity = 0.85;                            // your look; not saved with the data
[canvas addSubview:ink];                                // on top, framed to the canvas

// Whenever the canvas zooms or pans (including every step of an animated zoom):
[ink setWorldOffset:camera.offset scale:camera.scale];  // offset = world point at the top-left corner

// When the canvas's frame changes (if it doesn't autoresize its subviews):
ink.frame = canvas.bounds;

// Saving:
NSDictionary *plist = [ink.inkLayer plistRepresentation];
```

**Coordinates.** World coordinates are y down. The overlay is flipped. A world point `w` appears at view point `(w - worldOffset) × scale`.

**Events.**
- **`INKToolNone` (the default):** `hitTest:` returns nil, so your canvas gets every event.
- **With a tool active:** the overlay takes mouse presses and becomes first responder.
  - **Scroll wheel, pinch and other mouse buttons** go on to its next responder (the canvas), so people can zoom and pan mid-drawing.
  - **Select tool:** only presses on ink are taken; presses elsewhere still reach the canvas.
  - **Esc** finishes any typing, clears the selection, drops back to `INKToolNone`, and hands first responder back to `returnResponder` (by default, the superview).
  - **Select tool keys:** Delete removes the selection. Arrow keys nudge it 1 screen point, or 10 with Shift. Cmd+A or Ctrl+A selects everything. Cmd/Ctrl+C, X and V copy, cut and paste the selection: the copy goes on top, 10 screen points down and right, as one undo step. `-selectAll:`, `-copy:`, `-cut:` and `-paste:` do the same for an Edit menu. Copied ink travels as `INKPasteboardType` (the items' plist forms), so it pastes from one table into another.

**Labels.**
- **Width:** a label grows with its text unless `widthIsFixed` is set. `maxWidth` caps that growth: past it, the lines wrap.
- **Callout pointers:** `-setPointer:forText:` adds or removes a pointer from a label to a spot. With the select tool, drag the handle on its tip to aim it.
- **Your own text bar:** the delegate hears `inkOverlay:didBeginEditingText:inEditor:` and `inkOverlayDidEndEditingText:`.
  - While a label is being typed, setting the overlay's `font`, `color`, `textStyle` or `textAlignment` restyles it.
  - `-restyleSelectedTexts:actionName:` changes the selected labels as one undo step.
  - `inkOverlay:constrainTextOrigin:size:` lets you keep labels on the canvas.

**Accessibility.** On macOS the overlay is a group called "Ink" for VoiceOver, with one element per item: its description ("Arrow", "Label: Ship it"), its frame on screen, and a press that selects it. Your own item kinds describe themselves with `-inkDescription`; without it they're "Drawing". GNUstep has no accessibility elements, but `+[INKOverlayView descriptionForItem:]` works there too.

**Export.** `-[INKLayer drawUnflippedWithHeight:scale:]` draws the ink into an unflipped context, such as a bitmap for an exported image, with text upright.

**Undo.**
- Every change made through `INKLayer` registers its inverse with the layer's `undoManager`.
- A drag counts as one undo step: a pen stroke, an eraser pass, or a move.
- So does a burst of arrow-key nudges less than half a second apart. The move shows at once and reaches the layer when the burst ends; call `-commitNudge` before saving.
- The layer holds the undo manager weakly, so the host owns it.

**Saved form.**

```json
{"format": "InkKit", "version": 1, "items": [
  {"kind": "stroke", "type": 0, "color": "0.85,0.15,0.15,1", "lineWidth": 3, "points": [[10, 20], [30, 25]]},
  {"kind": "text", "text": "Ship it", "fontName": "Helvetica", "fontSize": 18, "color": "0,0,0,1",
   "origin": [40, 60], "boxSize": [70, 22], "widthIsFixed": false, "style": 0, "alignment": 0}
]}
```

- **Stroke types:** 0 pen, 1 highlighter, 2 arrow, 3 rectangle.
- **Text styles:** 0 plain, 1 outline, 2 shadow, 3 background.
- **Alignment:** 0 left, 1 centre, 2 right.
- **Reading:** a newer `version` is refused with an error. An item of a kind this version doesn't know is skipped, and the rest still load.
- **Your own kinds:** a class conforming to `INKItemReading` (an `INKItem` with `+itemWithPlistRepresentation:`), registered with `+[INKLayer registerItemClass:forKind:]`, reads, saves, draws, selects, moves, erases and pastes like InkKit's own.
- **ScreenshotTool projects** read and write without loss.
  - `+layerWithScreenshotToolProject:error:` reads a project file's dictionary. `-screenshotToolProjectWithImageData:imageSize:` writes one back. The image stays the host's.
  - ScreenshotTool's `MarkupStroke` and `MarkupText` forms have no `kind`; they also read one at a time through `+itemWithPlistRepresentation:`.
  - Pens, highlighters, arrows, rectangles and labels, with their callout pointers, become InkKit items. They draw as ScreenshotTool draws them: arrows and rectangles get ScreenshotTool's white outline, and a label wrapped at the image's edge keeps its width as `maxWidth`.
  - `Examples/INKStepItem` is a worked example of your own kind: ScreenshotTool's numbered step, drawn and saved as ScreenshotTool draws and saves it. `Examples/INKRedactItem` does the same for its redaction, a mosaic of the image under it. InkDemo registers both.
  - Numbered steps and redactions go to the class you register for kind `screenshottool-stroke-4` or `screenshottool-stroke-5`. If you haven't registered one, they're kept in place as `INKPreservedItem`s. These draw nothing and are never hit or selected, but they move with a crop and save back unchanged.

## On a Trellis canvas (Card Table)

Card Table's `CTCanvas` subclasses Trellis's `TRCanvasView`. These notes cover what differs from the generic steps above.

- **Camera.**
  - `TRCanvasCamera` is `{offset, scale}`, with `offset` the world point at the top-left corner: the same convention as `-setWorldOffset:scale:`.
  - Call it from the place the canvas applies a new camera, so the overlay follows every step of an animated zoom, not just the zoom and pan actions' end points. That includes a camera restored with the table.
- **Frame.** `TRCanvasView` turns off `autoresizesSubviews`, so set `ink.frame = canvas.bounds` wherever the canvas lays itself out. Autoresizing masks on the overlay won't fire.
- **Order.** Add the overlay last, so it sits above the cards. If cards are added later as subviews, re-add the overlay on top, or put it in a container above the canvas with the same frame.
- **Events.**
  - With `INKToolNone` the overlay is invisible to the mouse, so the canvas's own dragging, card selection and zoom work unchanged.
  - With a tool on, scroll and magnify events pass through to `CTCanvas`, so zoom and pan keep working mid-drawing.
  - Set `ink.returnResponder` to the canvas, so Esc gives it the keyboard back.
- **Undo.** Give the layer the same undo manager the table uses for card moves; then Cmd+Z steps back through ink and cards in order.
- **Saving.**
  - Save on `-inkLayerDidChange:`, or on the table's own save, after calling `[ink commitNudge]`.
  - The plist form is JSON-safe, so it can sit beside the table's JSON. Keep it under its own key, since the hub doesn't know the format yet.
- **Your own buttons.** `INKPalette` is optional. Trellis buttons can set `ink.tool`, `ink.color` and `ink.lineWidth` directly. Listen for `INKOverlayToolDidChangeNotification`, or the `inkOverlay:didChangeTool:` delegate method, so buttons follow Esc and clicks on the active tool.
- **Clipping.** The overlay clips its drawing to its bounds. Hosts that fill `dirtyRect` in `-drawRect:` should clip too: macOS views don't clip to their bounds by default, so a canvas can paint over a toolbar next to it.
- **GNUstep notes.**
  - Escape in a text view arrives as `-complete:`, and the label editor treats it as Esc.
  - `NSEvent` has no `-scrollingDeltaX/Y` or `-magnification`. Hosts use `-deltaX/Y`, as InkDemo does.

## Building

- **GNUstep:**
  - `make` builds a shared library;
  - `make shared=no` builds a static one;
  - `make check` runs the tests (needs a display, or Xvfb);
  - `make install` installs the library.
- **Compiling InkKit's sources into your own program** (rather than linking the library): define `INK_STATIC` for those files, for example `ADDITIONAL_OBJCFLAGS += -DINK_STATIC`. On Windows, `INK_EXPORT` otherwise means `dllimport`, and every InkKit definition warns (`-Winconsistent-dllimport`, and "locally defined symbol imported" from ld.lld). See `Source/INKExport.h`.
- **Static library with a palette named only in markup or a nib:** reference `[INKPalette class]` in compiled code so the linker includes the palette class from the archive.
- **Palette icons:** InkKit embeds 16- and 32-pixel masks generated from its dual-licensed SVGs in `Resources/Icons`. Tool, Undo/Redo and More icons follow the control text colour; clients need no runtime icon files. Set `iconForTool` to override a tool icon.
- **macOS:**
  - `make -f Makefile.macos check` builds `build/libInkKit.a` and runs the tests;
  - `make -f Makefile.macos demo` builds `build/InkDemo`.

`Examples/InkDemo.m` is a small table with cards. You can pan it by dragging or scrolling, zoom it with Ctrl+scroll or a pinch, and draw on it with the palette.

`InkDemo --snapshot out.png` draws sample ink into the window without showing it, and writes the window to a PNG; `Docs/inkdemo.png` was made that way.

## Testing drawing offscreen on GNUstep

Host apps that check InkKit's drawing in pixel tests should render differently on GNUstep than on macOS:

- **Create the application first.** Call `[NSApplication sharedApplication]` before anything touches fonts (text items, labels). Otherwise GNUstep throws "fontEnumeratorClass unset".
- **Don't draw into a `+graphicsContextWithBitmapImageRep:` context on GNUstep.** Its cairo backend copies the drawing back into the rep only on `-flushGraphics`, and that flush crashes in `XFlush` when there's no display. Without the flush, the rep stays blank.
- **Lock focus on an `NSImage` instead,** draw, and read the pixels back with `-[NSBitmapImageRep initWithFocusedViewRect:]` before `-unlockFocus`. On macOS a bitmap-rep context works as usual.

`Render()` and `RenderUnflipped()` in `Tests/INKTests.m` show both paths.

## Licence

GNU Lesser General Public License, version 2.1 or later. See `COPYING`.
