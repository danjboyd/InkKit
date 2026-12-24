# InkKit developer guide

Last updated: 2026-12-24.

This guide takes you from an empty canvas to one people can draw on, save and export. The [README](../README.md) is the reference for each class and gesture, and the headers in `Source` document every method.

Every Objective-C sample here is compiled and run by InkKit's checks, in the order shown (see [How the samples are checked](#how-the-samples-are-checked)). They're written for ARC.

- [Add ink to your canvas](#add-ink-to-your-canvas)
- [Save and load](#save-and-load)
- [Undo](#undo)
- [Change ink from code](#change-ink-from-code)
- [Your own buttons](#your-own-buttons)
- [Your own kind of item](#your-own-kind-of-item)
- [Export an image](#export-an-image)
- [GNUstep differences](#gnustep-differences)
- [Before you ship](#before-you-ship)

## Add ink to your canvas

You need three objects: a layer (the ink), an overlay (the view that draws and edits it) and, if you want one, a palette (the tool bar). In these samples, a controller owns them and the canvas is any `NSView` that zooms and pans.

```objc
#import <AppKit/AppKit.h>
#import "InkKit.h"

@interface TableController : NSObject <INKLayerDelegate>
@property (nonatomic, strong) NSView *canvas;
@property (nonatomic, strong) INKOverlayView *ink;
@property (nonatomic, strong) NSUndoManager *undoManager; // yours to keep: InkKit holds it weakly
@property (nonatomic, copy) NSString *inkPath;
@property (nonatomic, assign) BOOL inkIsReadOnly;         // the saved ink couldn't be read in full
@end
```

Installed copies of InkKit are imported as `<InkKit/InkKit.h>`. Use `"InkKit.h"` when you compile its sources into your program.

```objc
@implementation TableController

- (instancetype)initWithCanvas:(NSView *)canvas undoManager:(NSUndoManager *)undoManager {
    self = [super init];
    if (self) {
        _canvas = canvas;
        _undoManager = undoManager;
        _ink = [[INKOverlayView alloc] initWithFrame:canvas.bounds];
        _ink.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [canvas addSubview:_ink]; // last, so it sits above everything else
        [self showLayer:[[INKLayer alloc] init]];
    }
    return self;
}

/// Shows a layer: at launch, and whenever the user switches tables.
- (void)showLayer:(INKLayer *)layer {
    layer.undoManager = self.undoManager;
    layer.delegate = self;
    self.ink.inkLayer = layer;
}

/// Call this every time the canvas's camera changes, including each step of an animated zoom.
- (void)cameraMovedToOffset:(NSPoint)offset scale:(CGFloat)scale {
    [self.ink setWorldOffset:offset scale:scale];
}

@end
```

**Coordinates.** Ink lives in world coordinates, with y pointing down. `offset` is the world point at the overlay's top-left corner, and `scale` is screen points per world unit. If your canvas has y pointing up, convert before you call `-setWorldOffset:scale:`.

**Check that it works.** Set `ink.tool = INKToolPen`, draw a line across something on the canvas, then zoom and pan. The line should stay exactly where you drew it. If it drifts, a camera change isn't reaching the overlay.

**With no tool on,** the overlay ignores the mouse and your canvas gets every event. That's the default.

## Save and load

`-plistRepresentation` returns only strings, numbers, arrays and dictionaries, so you can write it as a property list or as JSON.

```objc
@interface TableController (Saving)
- (BOOL)writeInk;
- (BOOL)finishAndSave;
- (BOOL)loadInk:(NSError **)error;
@end

@implementation TableController (Saving)

- (BOOL)writeInk {
    if (self.inkIsReadOnly) {
        return NO; // never replace a file we couldn't read in full
    }
    NSData *json = [NSJSONSerialization dataWithJSONObject:[self.ink.inkLayer plistRepresentation] options:0 error:NULL];
    return [json writeToFile:self.inkPath atomically:YES];
}

/// Before closing, printing, exporting or switching tables.
- (BOOL)finishAndSave {
    [self.ink endTextEditing]; // a label still being typed joins the layer
    [self.ink commitNudge];    // and so does an arrow-key move in progress
    return [self writeInk];
}

- (BOOL)loadInk:(NSError **)error {
    self.inkIsReadOnly = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:self.inkPath]) {
        [self showLayer:[[INKLayer alloc] init]]; // nothing saved yet
        return YES;
    }
    NSData *json = [NSData dataWithContentsOfFile:self.inkPath]; // GNUstep has no options:error: form
    if (!json) {
        if (error) {
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError
                                     userInfo:@{NSFilePathErrorKey: self.inkPath}];
        }
        self.inkIsReadOnly = YES; // it's there, but we can't read it
        return NO;
    }
    id saved = [NSJSONSerialization JSONObjectWithData:json options:0 error:error];
    INKLayer *layer = saved ? [INKLayer layerWithPlistRepresentation:saved error:error] : nil;
    if (!layer) {
        self.inkIsReadOnly = YES;
        return NO;
    }
    // Items InkKit can't read are left out, so saving would lose them for good.
    self.inkIsReadOnly = layer.items.count < [saved[@"items"] count];
    [self showLayer:layer];
    return YES;
}

@end
```

Three ways to lose ink, and what the sample does about each:

- **A file from a newer InkKit** is refused with an error. Falling back to an empty layer and then saving would erase the file, so the sample stops saving instead.
- **An item of a kind that isn't registered** is skipped without an error. The sample notices that items are missing and stops saving. Tell the user when that happens. Register your own kinds before you load anything.
- **A label being typed, or an arrow-key move less than half a second old,** isn't on the layer yet. `-finishAndSave` puts both there first.

**When to save.** `-inkLayerDidChange:` arrives after every change, including undo and redo. For a big table, wait a moment so that a run of changes becomes one write:

```objc
@interface TableController (Autosave)
@end

@implementation TableController (Autosave)

- (void)inkLayerDidChange:(INKLayer *)layer {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(writeInk) object:nil];
    [self performSelector:@selector(writeInk) withObject:nil afterDelay:0.5];
}

@end
```

Don't call `-endTextEditing` from here: it would close the label someone is typing. When you switch tables, call `-finishAndSave` and cancel the delayed save before you change `inkPath`, or the new table's ink could be written to the old file, or the reverse.

## Undo

Give the layer the undo manager your canvas already uses. Ink and everything else then share one history, and Undo steps back through both in order.

- **Keep a strong reference to the undo manager.** The layer's is weak. If nothing else owns it, undo quietly stops working.
- **Your Undo command should call `-commitNudge` first.** Otherwise, Undo right after an arrow-key move takes back the step before it. `INKPalette`'s own Undo button already does this.

```objc
@interface TableController (Undo)
- (IBAction)undoInk:(id)sender;
@end

@implementation TableController (Undo)

- (IBAction)undoInk:(id)sender {
    [self.ink commitNudge];
    if (self.undoManager.canUndo) {
        [self.undoManager undo];
    }
}

@end
```

## Change ink from code

Make changes through the layer. Setting a property on an item that's already there skips undo, the delegate and the redraw. To change an item, alter a copy and swap it in:

```objc
@interface TableController (Editing)
- (INKText *)addLabel:(NSString *)string at:(NSPoint)worldPoint;
- (void)recolorStroke:(INKStroke *)stroke with:(NSColor *)color;
@end

@implementation TableController (Editing)

- (INKText *)addLabel:(NSString *)string at:(NSPoint)worldPoint {
    INKText *label = [[INKText alloc] initWithText:string
                                              font:[NSFont systemFontOfSize:18.0]
                                             color:[NSColor blackColor]
                                            origin:worldPoint];
    [self.ink.inkLayer addItem:label actionName:@"Add Label"];
    return label;
}

- (void)recolorStroke:(INKStroke *)stroke with:(NSColor *)color {
    INKStroke *changed = [stroke copy];
    changed.color = color;
    [self.ink.inkLayer replaceItem:stroke withItem:changed actionName:@"Change Colour"];
}

@end
```

After `-recolorStroke:with:`, the layer holds the copy, not the stroke you passed in. Read `inkLayer.items` again rather than keeping old pointers.

## Your own buttons

`INKPalette` is optional. Your own buttons can set `tool`, `color` and `lineWidth` on the overlay. Esc also changes the tool, so follow the notification rather than assuming your last click still holds:

```objc
@interface PenButtonController : NSObject
@property (nonatomic, weak) INKOverlayView *ink;
@property (nonatomic, strong) NSButton *penButton;
@end

@implementation PenButtonController

- (instancetype)initWithOverlay:(INKOverlayView *)ink button:(NSButton *)button {
    self = [super init];
    if (self) {
        _ink = ink;
        _penButton = button;
        button.target = self;
        button.action = @selector(togglePen:);
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(toolChanged:)
                                                     name:INKOverlayToolDidChangeNotification
                                                   object:ink];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)togglePen:(id)sender {
    self.ink.tool = (self.ink.tool == INKToolPen) ? INKToolNone : INKToolPen;
}

- (void)toolChanged:(NSNotification *)notification {
    self.penButton.state = (self.ink.tool == INKToolPen) ? 1 : 0;
}

@end
```

## Your own kind of item

Anything that conforms to `INKItemReading` can sit on a layer beside InkKit's strokes and labels. It's selected, moved, erased, copied, pasted, undone and saved in the same way. This one is a round sticker:

```objc
static NSString * const StickerKind = @"com.example.table.sticker";

@interface StickerItem : NSObject <INKItemReading>
@property (nonatomic, assign) NSPoint center;
@property (nonatomic, assign) CGFloat radius;
@property (nonatomic, copy) NSColor *color;
@end

@implementation StickerItem

- (NSRect)bounds {
    return NSMakeRect(self.center.x - self.radius, self.center.y - self.radius, self.radius * 2.0, self.radius * 2.0);
}

- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    return hypot(point.x - self.center.x, point.y - self.center.y) <= self.radius + tolerance;
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
    NSRect box = self.bounds;
    [INKColorWithOpacity(self.color, opacity) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(box) * scale, NSMinY(box) * scale,
                                                       NSWidth(box) * scale, NSHeight(box) * scale)] fill];
}

- (void)translateBy:(NSPoint)delta {
    self.center = NSMakePoint(self.center.x + delta.x, self.center.y + delta.y);
}

- (NSString *)inkDescription {
    return @"Sticker"; // what VoiceOver says
}

- (id)copyWithZone:(NSZone *)zone {
    StickerItem *copy = [[[self class] allocWithZone:zone] init];
    copy.center = self.center;
    copy.radius = self.radius;
    copy.color = self.color;
    return copy;
}

- (NSDictionary *)plistRepresentation {
    return @{ @"kind": StickerKind,
              @"center": INKPairFromPoint(self.center),
              @"radius": @(self.radius),
              @"color": INKEncodeColor(self.color) };
}

+ (id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary {
    // Saved files can be damaged or edited by hand, so check every value.
    NSPoint center = INKPointFromPair(dictionary[@"center"], NSMakePoint(NAN, NAN));
    id radius = dictionary[@"radius"];
    if (isnan(center.x) || ![radius isKindOfClass:[NSNumber class]] || !isfinite([radius doubleValue]) || [radius doubleValue] <= 0.0) {
        return nil;
    }
    StickerItem *sticker = [[self alloc] init];
    sticker.center = center;
    sticker.radius = [radius doubleValue];
    sticker.color = INKDecodeColor(dictionary[@"color"], [NSColor redColor]);
    return sticker;
}

@end

/// Once, at launch, before any ink is loaded.
static void RegisterTableItems(void) {
    [INKLayer registerItemClass:[StickerItem class] forKind:StickerKind];
}
```

- **Name the kind after your app,** and never change it: it's in every saved file. `stroke`, `text` and `preserved` are InkKit's own.
- **`-bounds` must cover everything you draw,** shadows and outlines included. InkKit uses it to decide what to redraw, so ink outside it gets left behind on screen.
- **`-copyWithZone:` must copy every property.** Copy and paste, and copies of a layer, depend on it.
- **If your item draws text or an image,** also implement `-drawAtScale:opacity:unflippedHeight:`. Without it, InkKit exports the item through a flip, and text comes out mirrored. `Examples/INKStepItem.m` shows how.

## Export an image

`-drawUnflippedWithHeight:scale:` draws the ink into an ordinary bitmap, with text the right way up. This function exports one part of the world at any size:

```objc
/// The ink in worldRect as a bitmap, scale pixels per world unit, over an opaque background.
static NSBitmapImageRep *InkBitmap(INKLayer *layer, NSRect worldRect, CGFloat scale, NSColor *background) {
    NSSize size = NSMakeSize(ceil(NSWidth(worldRect) * scale), ceil(NSHeight(worldRect) * scale));
    if (size.width < 1.0 || size.height < 1.0) {
        return nil;
    }
    NSRect all = NSMakeRect(0.0, 0.0, size.width, size.height);
    void (^draw)(void) = ^{
        [background setFill];
        NSRectFill(all); // draw your canvas's own content here, before the ink
        NSAffineTransform *move = [NSAffineTransform transform];
        [move translateXBy:-NSMinX(worldRect) * scale yBy:NSMinY(worldRect) * scale];
        [move concat];
        [layer drawUnflippedWithHeight:size.height scale:scale];
    };
#if defined(GNUSTEP)
    NSImage *image = [[NSImage alloc] initWithSize:size];
    [image lockFocus];
    [NSGraphicsContext saveGraphicsState];
    draw();
    [NSGraphicsContext restoreGraphicsState];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:all];
    [image unlockFocus];
#else
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:(NSInteger)size.width
                                                                    pixelsHigh:(NSInteger)size.height
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    draw();
    [NSGraphicsContext restoreGraphicsState];
#endif
    return rep;
}

static NSData *InkPNG(NSBitmapImageRep *rep) {
#if defined(GNUSTEP)
    return [rep representationUsingType:NSPNGFileType properties:@{}];
#else
    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
#endif
}
```

- **To export all the ink,** pass `[layer bounds]`, with a margin if you like. It's an empty rectangle when there's no ink.
- **Call `-finishAndSave` first,** so a label being typed is included.
- **Never hide something private with ink.** A rectangle over a name can be moved or removed in the saved file, and pen and highlighter colours can be see-through. `Examples/INKRedactItem` shows a redaction that always draws opaque, but the saved project still holds the original image. Only the flat exported image is safe to share.

## GNUstep differences

| What | On macOS | On GNUstep |
| --- | --- | --- |
| Drawing offscreen | A bitmap context works | Lock focus on an `NSImage`, as in `InkBitmap` above. Drawing into a bitmap context can stay blank, and flushing it can crash: on X11 without a display, and on Windows even with one. |
| PNGs with see-through pixels | Saved as drawn | GNUstep GUI can save partly transparent pixels too dark (0.32.0, and the development version as of December 2026). Export over an opaque background, as `InkBitmap` does. |
| Fonts | Always available | Call `[NSApplication sharedApplication]` before you create a font or a label, even in a command-line tool. |
| Scroll and pinch | `scrollingDeltaX/Y`, `magnification` | `deltaX/Y` only. `Examples/InkDemo.m` handles both. |
| Text widths | – | The same font name can measure differently. Set `widthIsFixed` on labels whose line breaks must not change. |
| VoiceOver | One element per item | No accessibility elements. `+descriptionForItem:` still works. |
| Names of constants | `NSBitmapImageFileTypePNG` and other new names | Some exist only under the older names, such as `NSPNGFileType`. |

**On Windows,** define `INK_STATIC` when you compile InkKit's sources into your own program. And avoid `near` and `far` as variable names in files that include Windows headers: `windows.h` defines them as macros.

## Before you ship

- [ ] Ink stays put through zoom, pan, an animated zoom and a window resize.
- [ ] Esc gives the keyboard back to your canvas. If the canvas isn't the overlay's superview, set `returnResponder`.
- [ ] Undo steps back through ink and your own changes in the right order, including just after an arrow-key move.
- [ ] A label still being typed is saved when the window closes.
- [ ] A file with a higher `version`, or an unknown `kind`, is never overwritten.
- [ ] Your own items look right on screen and in an exported image.
- [ ] Your app includes InkKit's licence (LGPL 2.1 or later, in `COPYING`) and meets its terms.

## How the samples are checked

`Tests/GuideTests.m` includes every `objc` block in this file, in order, and runs them. If you change a sample, run the check again:

- **macOS:** `make -f Makefile.macos check-guide`
- **GNUstep:** `make check-guide` (needs a display, or Xvfb)
