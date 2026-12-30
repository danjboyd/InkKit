# InkKit's design

InkKit puts ink over someone else's canvas. This page says what it's for, the rules it keeps, and what belongs somewhere else. Read it before you plan a change. The [README](README.md) says how to use InkKit, and the [guide](Docs/GUIDE.md) shows how to embed it.

## What it's for

Any canvas that zooms and pans can add a pen, highlighter, arrows, rectangles, labels, selection and an eraser, and save what people draw. It works with AppKit on macOS and with GNUstep on Linux and Windows. The host app owns the canvas, the camera, the window, the file and the undo stack; InkKit owns the ink.

## The rules it won't break

1. **It knows no host.** Nothing in `Source` detects or favors an app or a theme. The one exception is reading and writing ScreenshotTool's project format, which InkKit began as and must keep reading.
2. **Saved ink keeps opening.** Anything an earlier InkKit saved still loads and looks the same. New keys are optional. A change older versions can't read safely raises `version`. Kinds from ScreenshotTool projects that no class is registered for are kept and saved back unchanged.
3. **Ink stays put.** Items are stored in the canvas's world coordinates, y down. Zooming, panning and the window's size never change what's saved.
4. **Every change can be undone** on the host's own undo manager, and one gesture is one step.
5. **It stays out of the way.** With no tool chosen, the canvas gets every event. With a tool chosen, scrolling, pinching and the other mouse buttons still reach the canvas.
6. **It only needs Foundation and AppKit, or GNUstep.** No other libraries, and no files to find at run time: the palette's icons are compiled in.
7. **The palette is optional.** `INKPalette` uses only what any host can call, so a host can replace it with its own controls. It takes its look from the current theme.
8. **Existing hosts keep working.** Public names and defaults don't change meaning. New behavior that hosts would notice is something they turn on.
9. **Bad input never crashes it.** Damaged files, odd numbers and unknown pasteboard data are refused or skipped.

## What belongs somewhere else

| Change | Where it goes |
| --- | --- |
| A kind of item only one app needs, such as a numbered step or a redaction | That app, as its own class registered with `+[INKLayer registerItemClass:forKind:]`. `Examples` has two. |
| Colors, spacing or control shapes that look wrong in one theme | That theme |
| Zooming, panning, cards, and when to save | The host's canvas |
| File names, export formats, printing, sharing | The host app. InkKit draws into the context it's given. |
| A fault in GNUstep's drawing or events | GNUstep. InkKit may carry a small workaround, with a comment saying what it works around. |

If a host can't do something from outside, add a general way to do it to InkKit, not that host's special case.

## Sending a change

Agree on the plan with InkKit's owner first, unless it's a plain bug fix that adds nothing new. Keep it to one change, with a test in `Tests/INKTests.m` that fails without it.

- **macOS:** `make -f Makefile.macos check check-guide`
- **GNUstep:** `make check` and `make check-guide`
- **If it changes how something looks:** compare it in each theme the hosts use, at 100% and at 200%.
- **If it changes saved data:** add a file saved by the version before it, and test that it still opens the same.
