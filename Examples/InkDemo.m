/*
 * InkKit - freehand ink and markup for AppKit and GNUstep canvases.
 * Copyright (C) 2025-2026 Daniel Boyd
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * This library is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with this library; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA
 * 02110-1301 USA.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
// InkDemo: a pannable, zoomable table with a few cards, InkKit's overlay on top and its palette
// above. Drag the background to pan, scroll to pan, Ctrl/Command+scroll or pinch to zoom.
// Ink is saved to InkDemo.plist in the working directory when the window closes, and read back
// on launch.
//
// InkDemo --snapshot out.png draws sample ink into the window without showing it, writes the
// window's contents as a PNG and quits (for review on machines with no screen to spare).

#import <AppKit/AppKit.h>
#import "InkKit.h"
#import "INKStepItem.h"
#import "INKRedactItem.h"

@class DemoCanvas;

@protocol DemoCanvasCameraObserver <NSObject>
- (void)canvasCameraDidChange:(DemoCanvas *)canvas;
@end

/// A stand-in for a card table: a world in y-down coordinates with its own camera.
@interface DemoCanvas : NSView
@property (nonatomic, assign) NSPoint offset; // the world point at the top-left corner
@property (nonatomic, assign) CGFloat scale;
@property (nonatomic, weak) id<DemoCanvasCameraObserver> observer;
@end

@implementation DemoCanvas {
    NSPoint _dragStart;
    NSPoint _offsetAtDragStart;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _scale = 1.0;
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)cameraChanged {
    [self setNeedsDisplay:YES];
    [self.observer canvasCameraDidChange:self];
}

- (NSRect)viewRectForWorldRect:(NSRect)rect {
    return NSMakeRect((rect.origin.x - self.offset.x) * self.scale, (rect.origin.y - self.offset.y) * self.scale,
                      rect.size.width * self.scale, rect.size.height * self.scale);
}

- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor colorWithDeviceRed:0.16 green:0.36 blue:0.24 alpha:1.0] setFill];
    NSRectFill(NSIntersectionRect(dirtyRect, self.bounds)); // macOS views no longer clip to bounds
    NSArray *cards = @[ @[@"Card A", @40, @40], @[@"Card B", @320, @80], @[@"Card C", @160, @260] ];
    for (NSArray *card in cards) {
        NSRect rect = [self viewRectForWorldRect:NSMakeRect([card[1] doubleValue], [card[2] doubleValue], 200, 120)];
        [[NSColor colorWithDeviceWhite:0.97 alpha:1.0] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:8 * self.scale yRadius:8 * self.scale] fill];
        NSDictionary *attributes = @{ NSFontAttributeName: [NSFont boldSystemFontOfSize:14 * self.scale],
                                      NSForegroundColorAttributeName: [NSColor darkGrayColor] };
        [card[0] drawAtPoint:NSMakePoint(NSMinX(rect) + 12 * self.scale, NSMinY(rect) + 10 * self.scale) withAttributes:attributes];
    }
}

- (void)mouseDown:(NSEvent *)event {
    _dragStart = [self convertPoint:event.locationInWindow fromView:nil];
    _offsetAtDragStart = self.offset;
}

- (void)mouseDragged:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    self.offset = NSMakePoint(_offsetAtDragStart.x - (point.x - _dragStart.x) / self.scale,
                              _offsetAtDragStart.y - (point.y - _dragStart.y) / self.scale);
    [self cameraChanged];
}

- (void)zoomBy:(CGFloat)factor aboutViewPoint:(NSPoint)point {
    CGFloat scale = MAX(0.2, MIN(5.0, self.scale * factor));
    NSPoint world = NSMakePoint(point.x / self.scale + self.offset.x, point.y / self.scale + self.offset.y);
    self.scale = scale;
    self.offset = NSMakePoint(world.x - point.x / scale, world.y - point.y / scale);
    [self cameraChanged];
}

- (void)scrollWheel:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
#if defined(GNUSTEP)
    // GNUstep's NSEvent has no -scrollingDeltaX/Y; a wheel notch is about one line.
    CGFloat dx = event.deltaX * 10.0, dy = event.deltaY * 10.0;
#else
    CGFloat dx = event.scrollingDeltaX, dy = event.scrollingDeltaY;
#endif
    if (event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagCommand)) {
        [self zoomBy:(dy > 0 ? 1.1 : 1.0 / 1.1) aboutViewPoint:point];
        return;
    }
    self.offset = NSMakePoint(self.offset.x - dx / self.scale, self.offset.y - dy / self.scale);
    [self cameraChanged];
}

#if !defined(GNUSTEP)
// Trackpad pinch. GNUstep's NSEvent has no -magnification.
- (void)magnifyWithEvent:(NSEvent *)event {
    [self zoomBy:1.0 + event.magnification aboutViewPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}
#endif

@end

@interface DemoController : NSObject <NSApplicationDelegate, NSWindowDelegate, DemoCanvasCameraObserver>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) DemoCanvas *canvas;
@property (nonatomic, strong) INKOverlayView *overlay;
@property (nonatomic, strong) INKPalette *palette;
/// Set for --snapshot: where to write the PNG.
@property (nonatomic, copy) NSString *snapshotPath;
@end

@implementation DemoController

- (NSString *)savePath {
    return [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"InkDemo.plist"];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    // A host's own item kind (Examples/INKStepItem): ScreenshotTool's numbered steps read and draw.
    [INKLayer registerItemClass:[INKStepItem class] forKind:INKStepItemKind];
    [INKLayer registerItemClass:[INKRedactItem class] forKind:INKRedactItemKind];
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 900, 640)
                                              styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                         NSWindowStyleMaskResizable)
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"InkDemo";
    self.window.delegate = self;
    NSView *content = self.window.contentView;

    self.palette = [[INKPalette alloc] initWithFrame:NSZeroRect];
    NSSize paletteSize = [self.palette preferredSize];
    self.palette.frame = NSMakeRect(8, NSHeight(content.bounds) - paletteSize.height - 6, paletteSize.width, paletteSize.height);
    self.palette.autoresizingMask = NSViewMinYMargin;
    [content addSubview:self.palette];

    self.canvas = [[DemoCanvas alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(content.bounds), NSMinY(self.palette.frame) - 6)];
    self.canvas.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.canvas.observer = self;
    [content addSubview:self.canvas];

    self.overlay = [[INKOverlayView alloc] initWithFrame:self.canvas.bounds];
    self.overlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    NSDictionary *saved = self.snapshotPath ? nil : [NSDictionary dictionaryWithContentsOfFile:[self savePath]];
    INKLayer *layer = saved ? [INKLayer layerWithPlistRepresentation:saved error:NULL] : nil;
    self.overlay.inkLayer = layer ?: [[INKLayer alloc] init];
    self.overlay.inkLayer.undoManager = self.window.undoManager;
    self.overlay.inkLayer.opacity = 0.9;
    [self.canvas addSubview:self.overlay];
    self.palette.overlay = self.overlay;
    [self canvasCameraDidChange:self.canvas];

    if (self.snapshotPath) {
        [self writeSnapshot];
        return;
    }
    [self buildMenu];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

/// Sample ink over the demo's cards, the camera zoomed a little, one item selected.
- (void)addSampleInk {
    INKLayer *layer = self.overlay.inkLayer;
    NSColor *red = [NSColor colorWithDeviceRed:0.85 green:0.15 blue:0.15 alpha:1.0];
    NSColor *blue = [NSColor colorWithDeviceRed:0.1 green:0.35 blue:0.85 alpha:1.0];

    INKStroke *highlight = [[INKStroke alloc] initWithType:INKStrokeTypeHighlighter
                                                     color:[NSColor colorWithDeviceRed:1.0 green:0.85 blue:0.0 alpha:1.0]
                                                 lineWidth:14.0];
    [highlight addPoint:NSMakePoint(50, 58)];
    [highlight addPoint:NSMakePoint(110, 58)];
    [layer addItem:highlight actionName:nil];

    INKStroke *squiggle = [[INKStroke alloc] initWithType:INKStrokeTypePen color:red lineWidth:3.0];
    for (NSInteger i = 0; i <= 40; i++) {
        CGFloat x = 60 + i * 4.0;
        [squiggle addPoint:NSMakePoint(x, 125 + sin(i * 0.45) * 10.0)];
    }
    [layer addItem:squiggle actionName:nil];

    INKStroke *arrow = [[INKStroke alloc] initWithType:INKStrokeTypeArrow color:blue lineWidth:4.0];
    [arrow setStartPoint:NSMakePoint(250, 230) endPoint:NSMakePoint(330, 150)];
    arrow.outlined = YES;
    [layer addItem:arrow actionName:nil];

    INKStroke *box = [[INKStroke alloc] initWithType:INKStrokeTypeRectangle color:red lineWidth:3.0];
    [box setStartPoint:NSMakePoint(150, 250) endPoint:NSMakePoint(370, 390)];
    [layer addItem:box actionName:nil];

    INKText *note = [[INKText alloc] initWithText:@"Ship this one first" font:[NSFont boldSystemFontOfSize:18.0]
                                            color:blue origin:NSMakePoint(330, 220)];
    note.style = INKTextStyleOutline;
    [layer addItem:note actionName:nil];

    INKText *sticky = [[INKText alloc] initWithText:@"InkKit draws in world coordinates, so ink stays on the cards as you pan and zoom."
                                               font:[NSFont systemFontOfSize:13.0]
                                              color:[NSColor colorWithDeviceRed:1.0 green:0.93 blue:0.55 alpha:1.0]
                                             origin:NSMakePoint(560, 60)];
    sticky.style = INKTextStyleBackground;
    sticky.widthIsFixed = YES;
    sticky.boxSize = NSMakeSize(180.0, 1.0);
    [sticky fitToText];
    [layer addItem:sticky actionName:nil];

    self.canvas.offset = NSMakePoint(10, -10);
    self.canvas.scale = 1.15;
    [self canvasCameraDidChange:self.canvas];
    self.overlay.tool = INKToolSelect;
    [self.overlay selectItems:@[arrow]];
}

- (void)writeSnapshot {
    [self addSampleInk];
    NSView *content = self.window.contentView;
    [content layoutSubtreeIfNeeded];
#if defined(GNUSTEP)
    // GNUstep's NSImage asks a bitmap context's destination for -deviceDescription, which
    // NSBitmapImageRep doesn't have, so the palette's images raise. Draw the (unshown) window's own
    // backing store and read it back instead.
    [content display];
    [content lockFocus];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:content.bounds];
    [content unlockFocus];
#else
    NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:context];
    [[NSColor windowBackgroundColor] setFill];
    NSRectFill(content.bounds);
    [NSGraphicsContext restoreGraphicsState];
    // Controls draw through this path in an offscreen window; -cacheDisplayInRect: leaves them out.
    [content displayRectIgnoringOpacity:content.bounds inContext:context];
#endif
#if defined(GNUSTEP)
    NSData *png = [rep representationUsingType:NSPNGFileType properties:@{}];
#else
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
#endif
    BOOL ok = [png writeToFile:self.snapshotPath atomically:YES];
    fprintf(ok ? stdout : stderr, "%s %s\n", ok ? "wrote" : "could not write", self.snapshotPath.UTF8String);
    exit(ok ? 0 : 1);
}

- (void)buildMenu {
    NSMenu *bar = [[NSMenu alloc] init];
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"Quit InkDemo" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    [bar addItem:appItem];
    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"Z"];
    editItem.submenu = editMenu;
    [bar addItem:editItem];
    NSApp.mainMenu = bar;
}

- (void)canvasCameraDidChange:(DemoCanvas *)canvas {
    [self.overlay setWorldOffset:canvas.offset scale:canvas.scale];
}

- (void)windowWillClose:(NSNotification *)notification {
    [[self.overlay.inkLayer plistRepresentation] writeToFile:[self savePath] atomically:YES];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
#if !defined(GNUSTEP)
        // GNUstep's NSApplication has no activationPolicy; its apps are always regular.
        app.activationPolicy = NSApplicationActivationPolicyRegular;
#endif
        DemoController *controller = [[DemoController alloc] init];
        NSArray<NSString *> *arguments = [[NSProcessInfo processInfo] arguments];
        NSUInteger flag = [arguments indexOfObject:@"--snapshot"];
        if (flag != NSNotFound && flag + 1 < arguments.count) {
            controller.snapshotPath = arguments[flag + 1];
#if !defined(GNUSTEP)
            // No Dock icon, no window on screen.
            app.activationPolicy = NSApplicationActivationPolicyProhibited;
#endif
        }
        app.delegate = controller;
        [app run];
    }
    return 0;
}
