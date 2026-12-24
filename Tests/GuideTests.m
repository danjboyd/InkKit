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
// Runs the samples in Docs/GUIDE.md. The build extracts its objc blocks, in order, into
// GuideSamples.inc. Exit status 0 when every check passes.

#include "GuideSamples.inc"

static NSInteger gChecks = 0;
static NSInteger gFailures = 0;

static void Check(BOOL ok, const char *what) {
    gChecks++;
    if (!ok) {
        gFailures++;
        fprintf(stderr, "FAIL: %s\n", what);
    }
}

static void Grouped(NSUndoManager *undo, void (^block)(void)) {
    [undo beginUndoGrouping];
    block();
    [undo endUndoGrouping];
}

static StickerItem *Sticker(NSPoint center) {
    StickerItem *sticker = [[StickerItem alloc] init];
    sticker.center = center;
    sticker.radius = 10.0;
    sticker.color = [NSColor colorWithDeviceRed:0.0 green:0.0 blue:1.0 alpha:1.0];
    return sticker;
}

static TableController *Controller(NSString *path) {
    NSUndoManager *undo = [[NSUndoManager alloc] init];
    undo.groupsByEvent = NO;
    NSView *canvas = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    TableController *table = [[TableController alloc] initWithCanvas:canvas undoManager:undo];
    table.inkPath = path;
    table.ink.usesPasteboard = NO;
    return table;
}

static BOOL WriteJSON(id object, NSString *path) {
    return [[NSJSONSerialization dataWithJSONObject:object options:0 error:NULL] writeToFile:path atomically:YES];
}

static void CheckEmbeddingAndUndo(NSString *path) {
    TableController *table = Controller(path);
    Check(table.ink.superview == table.canvas && table.ink.inkLayer.delegate == table, "the overlay is on the canvas and the layer reports to its host");
    [table cameraMovedToOffset:NSMakePoint(100, 50) scale:2.0];
    Check(NSEqualPoints([table.ink viewPointForWorldPoint:NSMakePoint(110, 60)], NSMakePoint(20, 20)), "the camera convention is (world - offset) x scale");
    table.ink.tool = INKToolPen;
    Grouped(table.undoManager, ^{
        [table.ink pressAtViewPoint:NSMakePoint(20, 20) clickCount:1 shift:NO];
        [table.ink dragToViewPoint:NSMakePoint(80, 20)];
        [table.ink releaseAtViewPoint:NSMakePoint(80, 20)];
    });
    INKStroke *stroke = (INKStroke *)table.ink.inkLayer.items.firstObject;
    Check([(NSObject *)stroke isKindOfClass:[INKStroke class]] && NSEqualPoints([[stroke points][0] pointValue], NSMakePoint(110, 60)), "a stroke lands in world coordinates");

    Grouped(table.undoManager, ^{ [table recolorStroke:stroke with:[NSColor colorWithDeviceRed:0 green:1 blue:0 alpha:1]]; });
    INKStroke *changed = (INKStroke *)table.ink.inkLayer.items.firstObject;
    Check(changed != stroke && INKDeviceRGBColor(changed.color).greenComponent > 0.9, "recolouring swaps in a changed copy");
    [table undoInk:nil];
    Check(table.ink.inkLayer.items.firstObject == (id<INKItem>)stroke, "undo brings the first stroke back");

    // An arrow-key move, then Undo at once: the move is taken back, not the stroke. As in an app,
    // the undo manager groups by event, so -undoInk: has to commit the move itself.
    table.undoManager.groupsByEvent = YES;
    table.ink.tool = INKToolSelect;
    [table.ink selectItems:@[stroke]];
    NSRect before = [stroke bounds];
    [table.ink nudgeSelectionByViewDelta:NSMakePoint(4, 0)];
    [table undoInk:nil];
    Check(NSEqualRects([stroke bounds], before) && table.ink.inkLayer.items.count == 1 && table.undoManager.canRedo, "undo takes back only the move");
    [table.undoManager redo];
    Check(NSMinX([stroke bounds]) > NSMinX(before), "and redo moves it again");
    [NSObject cancelPreviousPerformRequestsWithTarget:table];
}

static void CheckSaving(NSString *path) {
    TableController *table = Controller(path);
    Check([table loadInk:NULL] && !table.inkIsReadOnly, "no file yet is an empty table");
    Grouped(table.undoManager, ^{
        [table addLabel:@"Ship it" at:NSMakePoint(30, 40)];
        [table.ink.inkLayer addItem:Sticker(NSMakePoint(200, 100)) actionName:@"Add Sticker"];
    });
    [table.ink selectItems:@[table.ink.inkLayer.items.lastObject]];
    __block BOOL saved = NO;
    [table.ink nudgeSelectionByViewDelta:NSMakePoint(5, 0)];
    Grouped(table.undoManager, ^{ saved = [table finishAndSave]; });
    Check(saved, "the ink is written");

    TableController *again = Controller(path);
    Check([again loadInk:NULL] && again.ink.inkLayer.items.count == 2 && !again.inkIsReadOnly, "both items load");
    StickerItem *sticker = (StickerItem *)again.ink.inkLayer.items.lastObject;
    Check([sticker isKindOfClass:[StickerItem class]] && NSEqualPoints(sticker.center, NSMakePoint(205, 100)), "a move in progress was saved");

    // Without the kind registered, the sticker is skipped, and the file must survive.
    NSData *original = [NSData dataWithContentsOfFile:path];
    [INKLayer registerItemClass:nil forKind:StickerKind];
    TableController *unregistered = Controller(path);
    Check([unregistered loadInk:NULL] && unregistered.inkIsReadOnly && unregistered.ink.inkLayer.items.count == 1, "missing items are noticed");
    Check(![unregistered finishAndSave] && [[NSData dataWithContentsOfFile:path] isEqual:original], "and the file isn't overwritten");
    RegisterTableItems();

    WriteJSON(@{ @"format": @"InkKit", @"version": @(INKLayerFormatVersion + 1), @"items": @[] }, path);
    original = [NSData dataWithContentsOfFile:path];
    TableController *newer = Controller(path);
    NSError *error = nil;
    Check(![newer loadInk:&error] && error != nil && newer.inkIsReadOnly, "a newer version is refused with an error");
    Check(![newer finishAndSave] && [[NSData dataWithContentsOfFile:path] isEqual:original], "and isn't overwritten");

    [[@"{ not json" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path atomically:YES];
    TableController *damaged = Controller(path);
    Check(![damaged loadInk:NULL] && damaged.inkIsReadOnly, "a damaged file is refused");

    // A folder where the file should be: it's there, but it can't be read.
    TableController *unreadable = Controller(NSTemporaryDirectory());
    error = nil;
    Check(![unreadable loadInk:&error] && error != nil && unreadable.inkIsReadOnly, "a file that can't be read gives an error");
    for (TableController *each in @[table, again, unregistered, newer, damaged, unreadable]) {
        [NSObject cancelPreviousPerformRequestsWithTarget:each];
    }
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

static void CheckAutosave(NSString *path) {
    TableController *table = Controller(path);
    Grouped(table.undoManager, ^{ [table addLabel:@"Later" at:NSMakePoint(10, 10)]; });
    Check(![[NSFileManager defaultManager] fileExistsAtPath:path], "autosave waits");
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];
    while (![[NSFileManager defaultManager] fileExistsAtPath:path] && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    Check([[NSFileManager defaultManager] fileExistsAtPath:path], "then writes the file");
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

static void CheckButton(void) {
    INKOverlayView *ink = [[INKOverlayView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 60, 24)];
#if defined(GNUSTEP)
    [button setButtonType:NSPushOnPushOffButton];
#else
    [button setButtonType:NSButtonTypePushOnPushOff];
#endif
    PenButtonController *controller = [[PenButtonController alloc] initWithOverlay:ink button:button];
    [controller togglePen:button];
    Check(ink.tool == INKToolPen && button.state == 1, "the button turns the pen on");
    [ink cancelInk];
    Check(ink.tool == INKToolNone && button.state == 0, "and follows Esc");
}

static void CheckSticker(void) {
    StickerItem *sticker = Sticker(NSMakePoint(50, 60));
    Check([[[sticker copy] plistRepresentation] isEqual:[sticker plistRepresentation]], "a copy keeps every property");
    Check([StickerItem itemWithPlistRepresentation:@{ @"kind": StickerKind, @"radius": @5 }] == nil, "no centre is refused");
    Check([StickerItem itemWithPlistRepresentation:@{ @"kind": StickerKind, @"center": @[@1, @2], @"radius": @(INFINITY) }] == nil, "an infinite radius is refused");
    Check([[INKOverlayView descriptionForItem:sticker] isEqualToString:@"Sticker"], "it describes itself");
}

static void CheckExport(void) {
    INKLayer *layer = [[INKLayer alloc] initWithItems:@[Sticker(NSMakePoint(120, 70))]];
    NSColor *white = [NSColor colorWithDeviceRed:1.0 green:1.0 blue:1.0 alpha:1.0];
    // The sticker is 20 right and 20 down in this part of the world, so at (40, 40) at twice the size.
    NSBitmapImageRep *rep = InkBitmap(layer, NSMakeRect(100, 50, 100, 80), 2.0, white);
    CGFloat sx = rep.pixelsWide / 200.0, sy = rep.pixelsHigh / 160.0;
    NSColor *on = INKDeviceRGBColor([rep colorAtX:(NSInteger)(40 * sx) y:(NSInteger)(40 * sy)]);
    NSColor *off = INKDeviceRGBColor([rep colorAtX:(NSInteger)(40 * sx) y:(NSInteger)(120 * sy)]);
    Check(on.blueComponent > 0.9 && on.redComponent < 0.2, "the sticker lands where it should, counted from the top");
    Check(off.redComponent > 0.9 && off.alphaComponent > 0.99, "the mirrored spot is background");
    NSBitmapImageRep *back = [NSBitmapImageRep imageRepWithData:InkPNG(rep)];
    Check(back.pixelsWide == rep.pixelsWide && back.pixelsHigh == rep.pixelsHigh, "the PNG reads back at the same size");
    Check(InkBitmap(layer, NSZeroRect, 2.0, white) == nil, "nothing to export gives nil");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *name = [NSString stringWithFormat:@"InkKitGuide-%@.json", [[NSProcessInfo processInfo] globallyUniqueString]];
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
        @try {
            RegisterTableItems();
            CheckEmbeddingAndUndo(path);
            CheckSaving(path);
            CheckAutosave(path);
            CheckButton();
            CheckSticker();
            CheckExport();
        } @catch (NSException *exception) {
            Check(NO, [[NSString stringWithFormat:@"exception %@: %@", exception.name, exception.reason] UTF8String]);
        }
        printf("guide: %ld checks, %ld failed\n", (long)gChecks, (long)gFailures);
    }
    return gFailures == 0 ? 0 : 1;
}
