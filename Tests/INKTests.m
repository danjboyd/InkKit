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
// InkKit's tests: a plain tool, no test framework, so it runs the same on GNUstep and Cocoa.
// Exit status 0 when every check passes.

#import <objc/runtime.h>
#import <AppKit/AppKit.h>
#import "InkKit.h"
#import "INKStepItem.h"
#import "INKRedactItem.h"

static NSInteger gChecks = 0;
static NSInteger gFailures = 0;

static void CheckImpl(int line, BOOL ok, NSString *format, ...) NS_FORMAT_FUNCTION(3, 4);
static void CheckImpl(int line, BOOL ok, NSString *format, ...) {
    gChecks++;
    if (!ok) {
        gFailures++;
        va_list args;
        va_start(args, format);
        NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
        va_end(args);
        fprintf(stderr, "FAIL line %d: %s\n", line, message.UTF8String);
    }
}

/// CHECK(condition, format, ...): a variadic macro, so literals with commas pass through whole.
#define CHECK(...) CheckImpl(__LINE__, __VA_ARGS__)

static BOOL Near(CGFloat a, CGFloat b) {
    return fabs(a - b) < 0.001;
}

static NSColor *Red(void) {
    return [NSColor colorWithDeviceRed:1.0 green:0.0 blue:0.0 alpha:1.0];
}

/// Layers hold their undo manager weakly (the host owns it), so tests keep theirs here.
static NSMutableArray *gKeepAlive = nil;

static NSUndoManager *ManualUndo(void) {
    NSUndoManager *undo = [[NSUndoManager alloc] init];
    undo.groupsByEvent = NO;
    if (!gKeepAlive) {
        gKeepAlive = [[NSMutableArray alloc] init];
    }
    [gKeepAlive addObject:undo];
    return undo;
}

/// Runs block inside one undo group.
static void Grouped(NSUndoManager *undo, void (^block)(void)) {
    [undo beginUndoGrouping];
    block();
    [undo endUndoGrouping];
}

#pragma mark Support

static void TestColors(void) {
    NSColor *color = [NSColor colorWithDeviceRed:0.25 green:0.5 blue:0.75 alpha:0.5];
    NSString *encoded = INKEncodeColor(color);
    CHECK([encoded isEqualToString:@"0.250000,0.500000,0.750000,0.500000"], @"encoded %@", encoded);
    NSColor *decoded = INKDecodeColor(encoded, nil);
    CHECK(Near(decoded.redComponent, 0.25) && Near(decoded.alphaComponent, 0.5), @"decoded %@", decoded);
    CHECK(Near(INKDecodeColor(@"nonsense", Red()).redComponent, 1.0), @"fallback for nonsense");
    CHECK(Near(INKDecodeColor(@42, Red()).redComponent, 1.0), @"fallback for a number");
    CHECK(Near(INKDecodeColor(@"2,-1,0", nil).redComponent, 1.0), @"clamped");
    CHECK(INKTextAlignmentFromCode(INKTextAlignmentCode(NSTextAlignmentCenter)) == NSTextAlignmentCenter, @"alignment code");
}

#pragma mark Strokes

static void TestStrokeRoundTrip(void) {
    for (NSInteger type = INKStrokeTypePen; type <= INKStrokeTypeRectangle; type++) {
        INKStroke *stroke = [[INKStroke alloc] initWithType:(INKStrokeType)type color:Red() lineWidth:4.0];
        if ([stroke isShape]) {
            [stroke setStartPoint:NSMakePoint(10, 20) endPoint:NSMakePoint(110, 70)];
            stroke.outlined = YES;
        } else {
            [stroke addPoint:NSMakePoint(10, 20)];
            [stroke addPoint:NSMakePoint(30, 25)];
            [stroke addPoint:NSMakePoint(60, 40)];
        }
        NSDictionary *plist = [stroke plistRepresentation];
        INKStroke *back = [INKStroke strokeWithPlistRepresentation:plist];
        CHECK(back != nil, @"type %ld reads back", (long)type);
        CHECK(back.type == stroke.type && Near(back.lineWidth, 4.0) && back.outlined == stroke.outlined, @"type %ld fields", (long)type);
        CHECK([[back points] isEqualToArray:[stroke points]], @"type %ld points %@ vs %@", (long)type, [back points], [stroke points]);
        CHECK([[back plistRepresentation] isEqualToDictionary:plist], @"type %ld plist stable", (long)type);
    }
}

static void TestStrokeRejectsBadInput(void) {
    CHECK([INKStroke strokeWithPlistRepresentation:(NSDictionary *)@"x"] == nil, @"not a dictionary");
    CHECK([INKStroke strokeWithPlistRepresentation:@{ @"type": @0, @"points": @[] }] == nil, @"no points");
    CHECK([INKStroke strokeWithPlistRepresentation:@{ @"type": @9, @"points": @[@[@1, @2]] }] == nil, @"unknown type");
    CHECK([INKStroke strokeWithPlistRepresentation:@{ @"type": @4, @"points": @[@[@1, @2]] }] == nil, @"ScreenshotTool's step is not ink");
    CHECK([INKStroke strokeWithPlistRepresentation:@{ @"type": @0, @"points": @[@[@"a", @2]] }] == nil, @"non-numeric point");
    CHECK([INKStroke strokeWithPlistRepresentation:@{ @"kind": @"text", @"type": @0, @"points": @[@[@1, @2]] }] == nil, @"wrong kind");
    INKStroke *legacy = [INKStroke strokeWithPlistRepresentation:@{ @"type": @0, @"color": @"0,0,1,1", @"lineWidth": @3,
                                                                    @"points": @[@[@1, @2], @[@5, @6]] }];
    CHECK(legacy != nil && [legacy points].count == 2, @"ScreenshotTool's stroke form (no kind) reads");
}

static void TestStrokeHitTesting(void) {
    INKStroke *pen = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:2.0];
    [pen addPoint:NSMakePoint(0, 0)];
    [pen addPoint:NSMakePoint(100, 0)];
    CHECK([pen containsPoint:NSMakePoint(50, 3) tolerance:4.0], @"near the line");
    CHECK(![pen containsPoint:NSMakePoint(50, 10) tolerance:4.0], @"away from the line");

    INKStroke *box = [[INKStroke alloc] initWithType:INKStrokeTypeRectangle color:Red() lineWidth:2.0];
    [box setStartPoint:NSMakePoint(0, 0) endPoint:NSMakePoint(100, 50)];
    CHECK([box containsPoint:NSMakePoint(100, 25) tolerance:3.0], @"on the rectangle's side");
    CHECK(![box containsPoint:NSMakePoint(50, 25) tolerance:3.0], @"inside the rectangle is not the rectangle");

    INKStroke *arrow = [[INKStroke alloc] initWithType:INKStrokeTypeArrow color:Red() lineWidth:2.0];
    [arrow setStartPoint:NSMakePoint(0, 0) endPoint:NSMakePoint(100, 0)];
    CHECK([arrow containsPoint:NSMakePoint(97, 5) tolerance:1.0], @"the arrow's head is wider than its shaft");
    CHECK(NSContainsRect([arrow bounds], NSMakeRect(0, -4, 100, 8)), @"bounds cover the head %@", NSStringFromRect([arrow bounds]));

    [pen translateBy:NSMakePoint(10, 5)];
    CHECK(NSEqualPoints([[pen points][0] pointValue], NSMakePoint(10, 5)), @"translateBy moves the points");
}

#pragma mark Text

static void TestText(void) {
    NSFont *font = [NSFont systemFontOfSize:20.0];
    INKText *text = [[INKText alloc] initWithText:@"Hello" font:font color:Red() origin:NSMakePoint(5, 6)];
    CGFloat shortWidth = text.boxSize.width;
    text.text = @"Hello, a rather longer label";
    CHECK(text.boxSize.width > shortWidth, @"the box grows with the text (%g → %g)", shortWidth, text.boxSize.width);
    CGFloat oneLine = text.boxSize.height;
    text.widthIsFixed = YES;
    text.boxSize = NSMakeSize(60.0, 1.0);
    [text fitToText];
    CHECK(Near(text.boxSize.width, 60.0) && text.boxSize.height > oneLine, @"a fixed width wraps (%@)", NSStringFromSize(text.boxSize));
    CHECK([text containsPoint:NSMakePoint(10, 10) tolerance:0.0], @"hits the text");
    CHECK(![text containsPoint:NSMakePoint(500, 10) tolerance:0.0], @"misses far away");

    text.style = INKTextStyleBackground;
    text.alignment = NSTextAlignmentRight;
    NSDictionary *plist = [text plistRepresentation];
    INKText *back = [INKText textWithPlistRepresentation:plist];
    CHECK(back != nil, @"text reads back");
    CHECK([back.text isEqualToString:text.text] && back.style == INKTextStyleBackground && back.alignment == NSTextAlignmentRight &&
              back.widthIsFixed && Near(back.boxSize.width, 60.0) && NSEqualPoints(back.origin, text.origin) &&
              Near(back.font.pointSize, 20.0),
          @"text fields %@", [back plistRepresentation]);
    CHECK([INKText textWithPlistRepresentation:@{ @"kind": @"text" }] == nil, @"text without text");
    CHECK([INKText textWithPlistRepresentation:@{ @"kind": @"stroke", @"text": @"x" }] == nil, @"wrong kind");
}

#pragma mark Layer

static INKLayer *SampleLayer(void) {
    INKStroke *pen = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:3.0];
    [pen addPoint:NSMakePoint(0, 0)];
    [pen addPoint:NSMakePoint(50, 50)];
    INKStroke *box = [[INKStroke alloc] initWithType:INKStrokeTypeRectangle color:Red() lineWidth:2.0];
    [box setStartPoint:NSMakePoint(100, 100) endPoint:NSMakePoint(200, 150)];
    INKText *label = [[INKText alloc] initWithText:@"Note" font:[NSFont systemFontOfSize:14.0] color:Red() origin:NSMakePoint(300, 10)];
    return [[INKLayer alloc] initWithItems:@[pen, box, label]];
}

static void TestLayerSavedForm(void) {
    INKLayer *layer = SampleLayer();
    NSDictionary *plist = [layer plistRepresentation];
    CHECK([plist[@"format"] isEqual:@"InkKit"] && [plist[@"version"] isEqual:@1], @"header %@", plist);
    // Serialise rather than ask +propertyList:isValidForFormat:, which says no to everything on GNUstep.
    NSError *plistError = nil;
    NSData *xml = [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0 options:0 error:&plistError];
    CHECK(xml != nil, @"writes as an XML property list: %@", plistError);
    id reread = xml ? [NSPropertyListSerialization propertyListWithData:xml options:0 format:NULL error:&plistError] : nil;
    CHECK([INKLayer layerWithPlistRepresentation:reread error:NULL].items.count == 3, @"reads back from XML: %@", plistError);

    NSError *error = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:plist options:0 error:&error];
    CHECK(json != nil, @"JSON-safe: %@", error);
    id parsed = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:&error] : nil;
    INKLayer *back = [INKLayer layerWithPlistRepresentation:parsed error:&error];
    CHECK(back.items.count == 3, @"round trip through JSON: %@", error);
    CHECK([[back plistRepresentation] isEqualToDictionary:[[INKLayer layerWithPlistRepresentation:plist error:NULL] plistRepresentation]],
          @"JSON and plist read the same");

    error = nil;
    CHECK([INKLayer layerWithPlistRepresentation:@{ @"format": @"InkKit", @"version": @2, @"items": @[] } error:&error] == nil &&
              error.code == 2,
          @"a newer version is refused");
    CHECK([INKLayer layerWithPlistRepresentation:@{ @"items": @[] } error:&error] == nil && error.code == 1, @"not InkKit");
    CHECK([INKLayer layerWithPlistRepresentation:@[] error:NULL] == nil, @"not a dictionary");
    NSMutableDictionary *mixed = [plist mutableCopy];
    mixed[@"items"] = [plist[@"items"] arrayByAddingObject:@{ @"kind": @"sticker", @"x": @1 }];
    CHECK([INKLayer layerWithPlistRepresentation:mixed error:NULL].items.count == 3, @"unknown kinds are skipped");
}

@interface ChangeCounter : NSObject <INKLayerDelegate>
@property (nonatomic, assign) NSInteger changes;
@end

@implementation ChangeCounter
- (void)inkLayerDidChange:(INKLayer *)layer {
    self.changes++;
}
@end

static void TestLayerUndo(void) {
    INKLayer *layer = SampleLayer();
    NSArray *original = layer.items;
    NSUndoManager *undo = ManualUndo();
    layer.undoManager = undo;
    ChangeCounter *counter = [[ChangeCounter alloc] init];
    layer.delegate = counter;

    INKStroke *extra = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:1.0];
    [extra addPoint:NSMakePoint(1, 1)];
    Grouped(undo, ^{ [layer addItem:extra actionName:@"Pen"]; });
    CHECK(layer.items.count == 4 && [undo.undoActionName isEqualToString:@"Pen"], @"add, named %@", undo.undoActionName);
    [undo undo];
    CHECK(layer.items.count == 3, @"undo add");
    [undo redo];
    CHECK(layer.items.lastObject == extra, @"redo add");

    Grouped(undo, ^{ [layer removeItems:@[original[0], original[2]] actionName:@"Erase"]; });
    CHECK(layer.items.count == 2, @"remove two");
    [undo undo];
    CHECK(layer.items.count == 4 && layer.items[0] == original[0] && layer.items[2] == original[2], @"undo puts them back in place");

    NSRect before = [original[1] bounds];
    Grouped(undo, ^{ [layer moveItems:@[original[1]] by:NSMakePoint(10, -5) actionName:@"Move"]; });
    CHECK(NSEqualRects([original[1] bounds], NSOffsetRect(before, 10, -5)), @"move");
    [undo undo];
    CHECK(NSEqualRects([original[1] bounds], before), @"undo move");
    [undo redo];
    CHECK(NSEqualRects([original[1] bounds], NSOffsetRect(before, 10, -5)), @"redo move");

    INKText *edited = [original[2] copy];
    edited.text = @"Changed";
    Grouped(undo, ^{ [layer replaceItem:original[2] withItem:edited actionName:@"Edit Text"]; });
    CHECK(layer.items[2] == edited, @"replace keeps the place in the order");
    [undo undo];
    CHECK(layer.items[2] == original[2] && [((INKText *)original[2]).text isEqualToString:@"Note"], @"undo replace");

    Grouped(undo, ^{ [layer bringItemsToFront:@[original[0]] actionName:@"Bring to Front"]; });
    CHECK(layer.items.lastObject == original[0], @"bring to front");
    [undo undo];
    CHECK(layer.items.firstObject == original[0], @"undo bring to front");

    Grouped(undo, ^{ [layer removeAllItemsWithActionName:@"Clear Ink"]; });
    CHECK(layer.items.count == 0, @"clear");
    [undo undo];
    CHECK(layer.items.count == 4, @"undo clear");
    CHECK(counter.changes >= 14, @"delegate told of every change (%ld)", (long)counter.changes);

    INKLayer *quiet = SampleLayer();
    [quiet addItem:extra actionName:@"Pen"];
    CHECK(quiet.items.count == 4, @"works without an undo manager");
}

#pragma mark Overlay

static INKOverlayView *MakeOverlay(void);

@interface HostStroke : INKStroke
@property (nonatomic, assign) NSUInteger snapshotReads;
@end
@implementation HostStroke
- (NSArray<NSValue *> *)points {
    self.snapshotReads++;
    return [super points];
}
@end

@interface StrokeHost : NSObject <INKOverlayViewDelegate>
@property (nonatomic, assign) BOOL supplyStroke;
@property (nonatomic, assign) BOOL commitInHost;
@property (nonatomic, strong) INKStroke *lastStroke;
@property (nonatomic, strong) HostStroke *suppliedStroke;
@end
@implementation StrokeHost
- (INKStroke *)inkOverlay:(INKOverlayView *)overlay strokeForTool:(INKTool)tool {
    if (!self.supplyStroke) return nil;
    BOOL pen = tool == INKToolPen;
    self.suppliedStroke = [[HostStroke alloc] initWithType:(pen ? INKStrokeTypePen : INKStrokeTypeHighlighter)
                                   color:(pen ? overlay.color : overlay.highlighterColor)
                               lineWidth:(pen ? overlay.lineWidth : overlay.highlighterWidth)];
    return self.suppliedStroke;
}
- (BOOL)inkOverlay:(INKOverlayView *)overlay shouldCommitStroke:(INKStroke *)stroke {
    self.lastStroke = stroke;
    return !self.commitInHost;
}
@end

static void TestHostStrokeHooks(void) {
    INKOverlayView *overlay = MakeOverlay();
    StrokeHost *host = [[StrokeHost alloc] init];
    overlay.delegate = host;
    overlay.tool = INKToolPen;
    Grouped(overlay.inkLayer.undoManager, ^{
        [overlay pressAtViewPoint:NSMakePoint(10, 20) clickCount:1 shift:NO];
        [overlay releaseAtViewPoint:NSMakePoint(30, 40)];
    });
    CHECK(overlay.inkLayer.items.count == 1 &&
          [(NSObject *)overlay.inkLayer.items[0] isMemberOfClass:[INKStroke class]],
          @"nil factory and YES commit keep InkKit behavior");
    CHECK(host.lastStroke == overlay.inkLayer.items[0], @"commit hook receives the completed stroke");

    host.supplyStroke = YES;
    host.commitInHost = YES;
    overlay.tool = INKToolHighlighter;
    [overlay pressAtViewPoint:NSMakePoint(12, 22) clickCount:1 shift:NO];
    [overlay dragToViewPoint:NSMakePoint(24, 30)];
    [overlay releaseAtViewPoint:NSMakePoint(36, 44)];
    CHECK([host.lastStroke isKindOfClass:[HostStroke class]] && host.lastStroke.points.count == 3,
          @"custom subclass receives all drag points");
    CHECK(overlay.inkLayer.items.count == 1, @"NO commit leaves InkKit layer untouched");
}

static void TestDragReadsLastPointWithoutSnapshot(void) {
    INKOverlayView *overlay = MakeOverlay();
    StrokeHost *host = [[StrokeHost alloc] init];
    host.supplyStroke = YES;
    overlay.delegate = host;
    overlay.tool = INKToolPen;
    [overlay pressAtViewPoint:NSMakePoint(10, 10) clickCount:1 shift:NO];
    HostStroke *stroke = host.suppliedStroke;
    [overlay dragToViewPoint:NSMakePoint(20, 15)];
    CHECK(stroke.snapshotReads == 0, @"drag did not copy the subclass's points (%lu reads)",
          (unsigned long)stroke.snapshotReads);
    CHECK(Near(stroke.lastPoint.x, 20) && Near(stroke.lastPoint.y, 15),
          @"inherited lastPoint reads a subclass's live point storage");
    NSArray<NSValue *> *snapshot = [stroke points];
    [overlay dragToViewPoint:NSMakePoint(30, 20)];
    CHECK(snapshot.count == 2 && [stroke points].count == 3,
          @"-points still returns a stable snapshot after another drag");
}

@interface DirtyRecordingOverlay : INKOverlayView
@property (nonatomic, assign) NSRect dirty;
@property (nonatomic, assign) BOOL wholeView;
@end
@implementation DirtyRecordingOverlay
- (void)setNeedsDisplay:(BOOL)flag {
    if (flag) self.wholeView = YES;
    [super setNeedsDisplay:flag];
}
- (void)setNeedsDisplayInRect:(NSRect)rect {
    self.dirty = NSIsEmptyRect(self.dirty) ? rect : NSUnionRect(self.dirty, rect);
    [super setNeedsDisplayInRect:rect];
}
@end

static void TestLiveStrokeRedrawsOnlyItsArea(void) {
    DirtyRecordingOverlay *overlay = [[DirtyRecordingOverlay alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    overlay.inkLayer = [[INKLayer alloc] init];
    overlay.tool = INKToolPen;
    [overlay pressAtViewPoint:NSMakePoint(10, 10) clickCount:1 shift:NO];
    overlay.wholeView = NO;
    overlay.dirty = NSZeroRect;
    [overlay dragToViewPoint:NSMakePoint(20, 14)];
    CHECK(!overlay.wholeView, @"a pen drag doesn't redraw the whole overlay");
    CHECK(NSContainsRect(overlay.dirty, NSMakeRect(10, 10, 10, 4)) && NSWidth(overlay.dirty) < 40 && NSHeight(overlay.dirty) < 40,
          @"a pen drag redraws just the new segment %@", NSStringFromRect(overlay.dirty));

    overlay.tool = INKToolArrow;
    [overlay pressAtViewPoint:NSMakePoint(100, 100) clickCount:1 shift:NO];
    overlay.wholeView = NO;
    overlay.dirty = NSZeroRect;
    [overlay dragToViewPoint:NSMakePoint(160, 100)];
    CHECK(!overlay.wholeView && NSContainsRect(overlay.dirty, NSMakeRect(100, 100, 60, 1)) && NSWidth(overlay.dirty) < 120,
          @"an arrow drag redraws the arrow's area %@", NSStringFromRect(overlay.dirty));
}

static INKOverlayView *MakeOverlay(void) {
    INKOverlayView *overlay = [[INKOverlayView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    overlay.inkLayer = [[INKLayer alloc] init];
    overlay.inkLayer.undoManager = ManualUndo();
    overlay.color = Red();
    return overlay;
}

static void TestOverlayCamera(void) {
    INKOverlayView *overlay = MakeOverlay();
    [overlay setWorldOffset:NSMakePoint(100, 50) scale:2.0];
    NSPoint world = [overlay worldPointForViewPoint:NSMakePoint(20, 40)];
    CHECK(Near(world.x, 110) && Near(world.y, 70), @"view → world %@", NSStringFromPoint(world));
    NSPoint view = [overlay viewPointForWorldPoint:world];
    CHECK(Near(view.x, 20) && Near(view.y, 40), @"world → view %@", NSStringFromPoint(view));
    CHECK(overlay.isFlipped, @"flipped, like the world");
}

static void TestOverlayPassThrough(void) {
    NSView *canvas = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    INKOverlayView *overlay = MakeOverlay();
    [canvas addSubview:overlay];
    CHECK([overlay hitTest:NSMakePoint(50, 50)] == nil, @"no tool: everything passes through");
    overlay.tool = INKToolPen;
    CHECK([overlay hitTest:NSMakePoint(50, 50)] == overlay, @"a drawing tool takes presses");

    INKStroke *stroke = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:4.0];
    [stroke addPoint:NSMakePoint(10, 10)];
    [stroke addPoint:NSMakePoint(200, 10)];
    Grouped(overlay.inkLayer.undoManager, ^{ [overlay.inkLayer addItem:stroke actionName:nil]; });
    overlay.tool = INKToolSelect;
    NSPoint onInk = [canvas convertPoint:NSMakePoint(100, 11) fromView:overlay];
    NSPoint offInk = [canvas convertPoint:NSMakePoint(100, 200) fromView:overlay];
    CHECK([overlay hitTest:onInk] == overlay, @"select: ink takes the press");
    CHECK([overlay hitTest:offInk] == nil, @"select: away from ink passes through");
    [overlay cancelInk];
    CHECK(overlay.tool == INKToolNone, @"Esc drops back to pass-through");
}

static void TestOverlayDrawing(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    [overlay setWorldOffset:NSMakePoint(1000, 2000) scale:0.5];
    overlay.tool = INKToolPen;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(10, 10) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(50, 30)];
        [overlay releaseAtViewPoint:NSMakePoint(90, 50)];
    });
    CHECK(overlay.inkLayer.items.count == 1, @"pen adds a stroke");
    INKStroke *stroke = (INKStroke *)overlay.inkLayer.items.firstObject;
    NSPoint first = [[stroke points][0] pointValue];
    CHECK(Near(first.x, 1020) && Near(first.y, 2020), @"points are in world coordinates %@", NSStringFromPoint(first));
    CHECK([undo.undoActionName isEqualToString:@"Pen"], @"undo named Pen");
    [undo undo];
    CHECK(overlay.inkLayer.items.count == 0, @"undo removes the stroke");

    overlay.tool = INKToolArrow;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(10, 10) clickCount:1 shift:NO];
        [overlay releaseAtViewPoint:NSMakePoint(11, 11)];
    });
    CHECK(overlay.inkLayer.items.count == 0, @"a click with the arrow tool draws nothing");
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(10, 10) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(60, 10)];
        [overlay releaseAtViewPoint:NSMakePoint(110, 10)];
    });
    CHECK(overlay.inkLayer.items.count == 1 && [(INKStroke *)overlay.inkLayer.items[0] points].count == 2, @"an arrow has two points");
}

static void TestOverlayEraseSelectMove(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    for (NSInteger row = 0; row < 3; row++) {
        INKStroke *stroke = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:2.0];
        [stroke addPoint:NSMakePoint(20, 20 + row * 40)];
        [stroke addPoint:NSMakePoint(200, 20 + row * 40)];
        Grouped(overlay.inkLayer.undoManager, ^{ [overlay.inkLayer addItem:stroke actionName:nil]; });
    }
    [undo removeAllActions];
    NSArray *items = overlay.inkLayer.items;

    overlay.tool = INKToolEraser;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(100, 0) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(100, 70)]; // crosses the first two
        [overlay releaseAtViewPoint:NSMakePoint(100, 70)];
    });
    CHECK(overlay.inkLayer.items.count == 1 && overlay.inkLayer.items[0] == items[2], @"eraser takes what it crosses");
    [undo undo];
    CHECK(overlay.inkLayer.items.count == 3, @"one undo brings back the whole drag");

    overlay.tool = INKToolSelect;
    [overlay pressAtViewPoint:NSMakePoint(100, 21) clickCount:1 shift:NO];
    [overlay releaseAtViewPoint:NSMakePoint(100, 21)];
    CHECK(overlay.selectedItems.count == 1 && overlay.selectedItems[0] == items[0], @"click selects");
    [overlay pressAtViewPoint:NSMakePoint(100, 100) clickCount:1 shift:YES];
    [overlay releaseAtViewPoint:NSMakePoint(100, 100)];
    CHECK(overlay.selectedItems.count == 2, @"shift-click adds");

    NSRect before = [items[0] bounds];
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(100, 20) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(120, 25)];
        [overlay releaseAtViewPoint:NSMakePoint(130, 30)];
    });
    CHECK(NSEqualRects([items[0] bounds], NSOffsetRect(before, 30, 10)), @"drag moves the selection %@", NSStringFromRect([items[0] bounds]));
    CHECK(overlay.selectedItems.count == 2, @"dragging a selected item keeps the selection");
    [undo undo];
    CHECK(NSEqualRects([items[0] bounds], before), @"undo move");

    Grouped(undo, ^{ [overlay deleteSelection]; });
    CHECK(overlay.inkLayer.items.count == 1 && overlay.selectedItems.count == 0, @"delete removes the selection");
    [undo undo];
    CHECK(overlay.inkLayer.items.count == 3, @"undo delete");
}

static void TestOverlayText(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    [overlay setWorldOffset:NSMakePoint(10, 10) scale:2.0];
    overlay.tool = INKToolText;
    [overlay pressAtViewPoint:NSMakePoint(40, 60) clickCount:1 shift:NO];
    CHECK(overlay.isEditingText, @"a click starts a label");
    NSTextView *editor = [overlay valueForKey:@"editor"];
    CHECK(Near(editor.font.pointSize, overlay.font.pointSize * 2.0), @"the field is zoomed (%g)", editor.font.pointSize);
    editor.string = @"Ship it";
    Grouped(undo, ^{ [overlay endTextEditing]; });
    CHECK(overlay.inkLayer.items.count == 1, @"typing then leaving adds a label");
    INKText *label = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK([label.text isEqualToString:@"Ship it"] && Near(label.origin.x, 30) && Near(label.origin.y, 40), @"label %@",
          [label plistRepresentation]);

    NSPoint onLabel = [overlay viewPointForWorldPoint:NSMakePoint(label.origin.x + 5, label.origin.y + 5)];
    [overlay pressAtViewPoint:onLabel clickCount:1 shift:NO];
    editor = [overlay valueForKey:@"editor"];
    CHECK([editor.string isEqualToString:@"Ship it"], @"clicking a label edits it");
    editor.string = @"Shipped";
    Grouped(undo, ^{ [overlay endTextEditing]; });
    CHECK([((INKText *)overlay.inkLayer.items.firstObject).text isEqualToString:@"Shipped"], @"edit replaces the text");
    [undo undo];
    CHECK([((INKText *)overlay.inkLayer.items.firstObject).text isEqualToString:@"Ship it"], @"undo edit");

    [overlay pressAtViewPoint:onLabel clickCount:1 shift:NO];
    ((NSTextView *)[overlay valueForKey:@"editor"]).string = @"   ";
    Grouped(undo, ^{ [overlay endTextEditing]; });
    CHECK(overlay.inkLayer.items.count == 0, @"emptying a label deletes it");

    [overlay pressAtViewPoint:NSMakePoint(200, 200) clickCount:1 shift:NO];
    [overlay endTextEditing];
    CHECK(overlay.inkLayer.items.count == 0, @"an empty new label adds nothing");
}

#pragma mark Card Table cases

static void TestDeviceRGBColor(void) {
    NSImage *swatch = [[NSImage alloc] initWithSize:NSMakeSize(2, 2)];
    NSColor *pattern = [NSColor colorWithPatternImage:swatch];
    NSColor *safe = INKDeviceRGBColor(pattern);
    CGFloat r = -1, g = -1, b = -1, a = -1;
    [safe getRed:&r green:&g blue:&b alpha:&a];
    CHECK(r == 0.0 && a == 1.0, @"a pattern colour comes back as black, not an exception");
    CHECK([INKEncodeColor(pattern) isEqualToString:@"0.000000,0.000000,0.000000,1.000000"], @"and encodes as black");
    NSColor *white = INKDeviceRGBColor([NSColor colorWithCalibratedWhite:1.0 alpha:0.5]);
    CHECK(Near(white.redComponent, 1.0) && Near(white.alphaComponent, 0.5), @"a grey converts to RGB %@", white);
}

static void TestCameraMovesMidStroke(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    overlay.tool = INKToolPen;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(10, 10) clickCount:1 shift:NO];    // world (10, 10)
        [overlay setWorldOffset:NSMakePoint(100, 0) scale:2.0];                  // a pinch and pan mid-stroke
        [overlay dragToViewPoint:NSMakePoint(20, 20)];                           // world (110, 10)
        [overlay setWorldOffset:NSMakePoint(0, 0) scale:0.5];
        [overlay releaseAtViewPoint:NSMakePoint(100, 40)];                       // world (200, 80)
    });
    INKStroke *stroke = (INKStroke *)overlay.inkLayer.items.firstObject;
    NSArray *points = [stroke points];
    CHECK(overlay.inkLayer.items.count == 1 && points.count >= 3, @"one stroke (%lu points)", (unsigned long)points.count);
    NSPoint p0 = [points[0] pointValue], p1 = [points[1] pointValue], pn = [points.lastObject pointValue];
    CHECK(Near(p0.x, 10) && Near(p0.y, 10), @"the first point stays where it was drawn %@", NSStringFromPoint(p0));
    CHECK(Near(p1.x, 110) && Near(p1.y, 10), @"a point after the zoom lands in world %@", NSStringFromPoint(p1));
    CHECK(Near(pn.x, 200) && Near(pn.y, 80), @"the last point too %@", NSStringFromPoint(pn));

    overlay.tool = INKToolRectangle;
    [overlay setWorldOffset:NSZeroPoint scale:1.0];
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(10, 10) clickCount:1 shift:NO];
        [overlay setWorldOffset:NSMakePoint(50, 50) scale:4.0];
        [overlay releaseAtViewPoint:NSMakePoint(40, 40)]; // world (60, 60)
    });
    INKStroke *box = (INKStroke *)overlay.inkLayer.items.lastObject;
    CHECK(box.type == INKStrokeTypeRectangle && NSEqualRects([box shapeRect], NSMakeRect(10, 10, 50, 50)),
          @"a rectangle keeps its world corner across a zoom %@", NSStringFromRect([box shapeRect]));
}

static void TestTextEditingFollowsCamera(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    [overlay setWorldOffset:NSMakePoint(10, 10) scale:2.0];
    overlay.tool = INKToolText;
    [overlay pressAtViewPoint:NSMakePoint(40, 60) clickCount:1 shift:NO]; // world (30, 40)
    NSTextView *editor = [overlay valueForKey:@"editor"];
    editor.string = @"Zoomed";
    [overlay setWorldOffset:NSZeroPoint scale:4.0];
    CHECK(NSEqualPoints(editor.frame.origin, NSMakePoint(120, 160)), @"the field follows the camera %@", NSStringFromRect(editor.frame));
    CHECK(Near(editor.font.pointSize, overlay.font.pointSize * 4.0), @"and its font follows the zoom (%g)", editor.font.pointSize);
    [overlay setWorldOffset:NSMakePoint(30, 40) scale:0.5];
    CHECK(NSEqualPoints(editor.frame.origin, NSZeroPoint), @"zoomed out and panned %@", NSStringFromRect(editor.frame));
    Grouped(undo, ^{ [overlay endTextEditing]; });
    INKText *label = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK([label.text isEqualToString:@"Zoomed"] && Near(label.origin.x, 30) && Near(label.origin.y, 40),
          @"the label lands where it was started, in world %@", [label plistRepresentation]);
    CHECK(Near(label.font.pointSize, overlay.font.pointSize), @"at the unzoomed size (%g)", label.font.pointSize);
}

static void TestFixedWidthLabels(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    INKText *label = [[INKText alloc] initWithText:@"Short" font:[NSFont systemFontOfSize:14.0] color:Red() origin:NSMakePoint(20, 20)];
    label.widthIsFixed = YES;
    label.boxSize = NSMakeSize(80.0, 1.0);
    [label fitToText];
    CGFloat oneLine = label.boxSize.height;
    Grouped(undo, ^{ [overlay.inkLayer addItem:label actionName:nil]; });
    [overlay setWorldOffset:NSZeroPoint scale:2.0];
    overlay.tool = INKToolText;
    NSPoint onLabel = [overlay viewPointForWorldPoint:NSMakePoint(25, 25)];
    [overlay pressAtViewPoint:onLabel clickCount:1 shift:NO];
    NSTextView *editor = [overlay valueForKey:@"editor"];
    CHECK(editor != nil && Near(NSWidth(editor.frame), 160.0), @"the field is the box's width, zoomed (%@)", NSStringFromRect(editor.frame));
    editor.string = @"A much longer note that has to wrap inside the box";
    Grouped(undo, ^{ [overlay endTextEditing]; });
    INKText *edited = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK(edited.widthIsFixed && Near(edited.boxSize.width, 80.0), @"the edit keeps the fixed width (%@)", NSStringFromSize(edited.boxSize));
    CHECK(edited.boxSize.height > oneLine * 1.5, @"and wraps (%g vs one line %g)", edited.boxSize.height, oneLine);
    INKText *back = [INKText textWithPlistRepresentation:[edited plistRepresentation]];
    CHECK(back.widthIsFixed && Near(back.boxSize.width, 80.0) && Near(back.boxSize.height, edited.boxSize.height),
          @"a fixed-width label saves and reads back the same");
}

static void TestEraserAtScale(CGFloat scale, NSPoint offset) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    INKStroke *stroke = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:2.0];
    [stroke addPoint:NSMakePoint(0, 100)];
    [stroke addPoint:NSMakePoint(1000, 100)];
    Grouped(undo, ^{ [overlay.inkLayer addItem:stroke actionName:nil]; });
    [overlay setWorldOffset:offset scale:scale];
    NSPoint line = [overlay viewPointForWorldPoint:NSMakePoint(50, 100)];
    overlay.tool = INKToolEraser;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(line.x, line.y + 9) clickCount:1 shift:NO];
        [overlay releaseAtViewPoint:NSMakePoint(line.x + 20, line.y + 9)];
    });
    CHECK(overlay.inkLayer.items.count == 1, @"scale %g: 9 screen points away misses", scale);
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(line.x, line.y + 3) clickCount:1 shift:NO];
        [overlay releaseAtViewPoint:NSMakePoint(line.x + 2, line.y + 3)];
    });
    CHECK(overlay.inkLayer.items.count == 0, @"scale %g: 3 screen points away erases", scale);
    [undo undo];
    // A quick drag straight across: the samples between events still catch the line.
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(line.x, line.y - 100) clickCount:1 shift:NO];
        [overlay releaseAtViewPoint:NSMakePoint(line.x + 1, line.y + 100)];
    });
    CHECK(overlay.inkLayer.items.count == 0, @"scale %g: a fast drag across erases", scale);
}

static void TestEraserAtScales(void) {
    TestEraserAtScale(0.25, NSZeroPoint);  // line at view y 25
    TestEraserAtScale(4.0, NSMakePoint(0, 50)); // line at view y 200
}

static void TestSelectAtHighZoom(void) {
    NSView *canvas = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    INKOverlayView *overlay = MakeOverlay();
    [canvas addSubview:overlay];
    INKStroke *stroke = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:2.0];
    [stroke addPoint:NSMakePoint(100, 100)];
    [stroke addPoint:NSMakePoint(120, 100)];
    Grouped(overlay.inkLayer.undoManager, ^{ [overlay.inkLayer addItem:stroke actionName:nil]; });
    [overlay setWorldOffset:NSMakePoint(95, 90) scale:8.0]; // the line is 16 screen points thick, at view y 80
    overlay.tool = INKToolSelect;
    NSPoint line = [overlay viewPointForWorldPoint:NSMakePoint(110, 100)];
    CHECK([overlay hitTest:[canvas convertPoint:NSMakePoint(line.x, line.y + 7) fromView:overlay]] == overlay,
          @"inside the drawn width takes the press");
    CHECK([overlay hitTest:[canvas convertPoint:NSMakePoint(line.x, line.y + 14) fromView:overlay]] == nil,
          @"past the drawn width passes through, even zoomed in");
    [overlay pressAtViewPoint:NSMakePoint(line.x, line.y + 7) clickCount:1 shift:NO];
    [overlay releaseAtViewPoint:NSMakePoint(line.x, line.y + 7)];
    CHECK(overlay.selectedItems.count == 1, @"and selects it");
    [overlay setWorldOffset:NSMakePoint(95, 90) scale:0.1];
    NSPoint small = [overlay viewPointForWorldPoint:NSMakePoint(110, 100)];
    CHECK([overlay hitTest:[canvas convertPoint:NSMakePoint(small.x, small.y + 4) fromView:overlay]] == overlay,
          @"zoomed far out, the 5-point slop still reaches a hairline");
}

static void TestScreenshotToolStrokeForm(void) {
    // As ScreenshotTool's MarkupStroke -projectRepresentation writes them (no "kind").
    NSArray *saved = @[
        @{ @"type": @0, @"color": @"0.850000,0.150000,0.150000,1.000000", @"lineWidth": @3.5,
           @"points": @[@[@10.5, @20.25], @[@11, @22], @[@14, @30]] },
        @{ @"type": @1, @"color": @"1.000000,0.850000,0.000000,1.000000", @"lineWidth": @14,
           @"points": @[@[@0, @0], @[@50, @0]] },
        @{ @"type": @2, @"color": @"0.000000,0.000000,1.000000,1.000000", @"lineWidth": @4,
           @"points": @[@[@5, @5], @[@105, @55]] },
        @{ @"type": @3, @"color": @"0.000000,0.500000,0.000000,1.000000", @"lineWidth": @2,
           @"points": @[@[@200, @10], @[@100, @80]] },
        @{ @"type": @4, @"color": @"1,0,0,1", @"lineWidth": @3, @"points": @[@[@1, @1]], @"number": @2 },
        @{ @"type": @5, @"color": @"0,0,0,1", @"lineWidth": @3, @"points": @[@[@1, @1], @[@9, @9]] },
    ];
    NSMutableArray *read = [[NSMutableArray alloc] init];
    for (NSDictionary *entry in saved) {
        INKStroke *stroke = [INKStroke strokeWithPlistRepresentation:entry];
        if (stroke) {
            [read addObject:stroke];
        }
    }
    CHECK(read.count == 4, @"pen, highlighter, arrow and rectangle read; steps and redactions don't (%lu)", (unsigned long)read.count);
    if (read.count < 4) {
        return;
    }
    INKStroke *pen = read[0], *highlighter = read[1], *arrow = read[2], *box = read[3];
    CHECK(pen.type == INKStrokeTypePen && Near(pen.lineWidth, 3.5) && [pen points].count == 3 &&
              Near([[pen points][0] pointValue].x, 10.5) && Near([[pen points][0] pointValue].y, 20.25),
          @"pen fields");
    CHECK(Near(INKDeviceRGBColor(pen.color).redComponent, 0.85), @"pen colour %@", pen.color);
    CHECK(highlighter.type == INKStrokeTypeHighlighter && Near(highlighter.lineWidth, 14), @"highlighter");
    CHECK(arrow.type == INKStrokeTypeArrow && [arrow points].count == 2 && Near([[arrow points][1] pointValue].x, 105), @"arrow ends");
    CHECK(box.type == INKStrokeTypeRectangle && NSEqualRects([box shapeRect], NSMakeRect(100, 10, 100, 70)),
          @"a rectangle drawn right to left %@", NSStringFromRect([box shapeRect]));
    NSDictionary *layerForm = @{ @"format": @"InkKit", @"version": @1, @"items": saved };
    CHECK([INKLayer layerWithPlistRepresentation:layerForm error:NULL].items.count == 4,
          @"a layer of ScreenshotTool strokes skips what isn't ink");
}

static NSEvent *Key(unichar key, NSEventModifierFlags flags) {
    NSString *characters = [NSString stringWithCharacters:&key length:1];
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:0
                             context:nil characters:characters charactersIgnoringModifiers:characters isARepeat:NO keyCode:0];
}

static void TestNudgeAndSelectAll(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    INKLayer *sample = SampleLayer();
    for (id<INKItem> item in sample.items) {
        Grouped(undo, ^{ [overlay.inkLayer addItem:[(NSObject *)item copy] actionName:nil]; });
    }
    [undo removeAllActions];
    NSArray *items = overlay.inkLayer.items;
    [overlay setWorldOffset:NSZeroPoint scale:2.0];
    overlay.tool = INKToolSelect;

    [overlay keyDown:Key('a', NSEventModifierFlagCommand)];
    CHECK(overlay.selectedItems.count == 3, @"Cmd+A selects everything (%lu)", (unsigned long)overlay.selectedItems.count);
    [overlay selectItems:@[]];
    [overlay keyDown:Key('a', NSEventModifierFlagControl)];
    CHECK(overlay.selectedItems.count == 3, @"so does Ctrl+A");

    [overlay selectItems:@[items[1]]];
    NSRect before = [items[1] bounds];
    Grouped(undo, ^{
        [overlay keyDown:Key(NSRightArrowFunctionKey, 0)];
        [overlay keyDown:Key(NSRightArrowFunctionKey, 0)];
        [overlay keyDown:Key(NSDownArrowFunctionKey, NSEventModifierFlagShift)];
        CHECK(NSEqualRects([items[1] bounds], before), @"a burst shows at once but reaches the layer when it ends");
        [overlay commitNudge];
    });
    // Screen points at scale 2: 2 right is 1 world point; Shift-down 10 is 5.
    CHECK(NSEqualRects([items[1] bounds], NSOffsetRect(before, 1, 5)), @"three nudges %@", NSStringFromRect([items[1] bounds]));
    CHECK(NSEqualRects([items[0] bounds], [sample.items[0] bounds]), @"only the selection moves");
    [undo undo];
    CHECK(NSEqualRects([items[1] bounds], before), @"one undo takes back the whole burst");

    Grouped(undo, ^{
        [overlay keyDown:Key(NSUpArrowFunctionKey, 0)];
        [overlay pressAtViewPoint:NSMakePoint(390, 290) clickCount:1 shift:NO]; // a click ends the burst
        [overlay releaseAtViewPoint:NSMakePoint(390, 290)];
    });
    CHECK(NSEqualRects([items[1] bounds], NSOffsetRect(before, 0, -0.5)), @"a press commits a pending nudge %@",
          NSStringFromRect([items[1] bounds]));

    [overlay selectItems:@[items[0]]];
    overlay.tool = INKToolPen;
    [overlay keyDown:Key('a', NSEventModifierFlagCommand)];
    CHECK(overlay.selectedItems.count == 0, @"Cmd+A is the canvas's with a drawing tool");

    // A burst ends on its own after half a second.
    overlay.tool = INKToolSelect;
    [overlay selectItems:@[items[2]]];
    NSRect labelBefore = [items[2] bounds];
    [undo beginUndoGrouping];
    [overlay keyDown:Key(NSLeftArrowFunctionKey, 0)];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.8]];
    [undo endUndoGrouping];
    CHECK(NSEqualRects([items[2] bounds], NSOffsetRect(labelBefore, -0.5, 0)), @"the burst commits after a pause %@",
          NSStringFromRect([items[2] bounds]));
}

static void TestCopyPaste(void) {
    INKOverlayView *overlay = MakeOverlay();
#if defined(GNUSTEP)
    overlay.usesPasteboard = NO; // a headless run may have no pasteboard server
#else
    overlay.pasteboard = [NSPasteboard pasteboardWithUniqueName];
#endif
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    INKLayer *sample = SampleLayer();
    for (id<INKItem> item in sample.items) {
        Grouped(undo, ^{ [overlay.inkLayer addItem:[(NSObject *)item copy] actionName:nil]; });
    }
    [undo removeAllActions];
    NSArray *items = overlay.inkLayer.items;
    [overlay setWorldOffset:NSZeroPoint scale:2.0];
    overlay.tool = INKToolSelect;
    [overlay selectItems:@[items[0], items[2]]];

    [overlay keyDown:Key('c', NSEventModifierFlagCommand)];
#if !defined(GNUSTEP)
    NSArray *onBoard = [overlay.pasteboard propertyListForType:INKPasteboardType];
    CHECK(onBoard.count == 2 && [onBoard[1][@"kind"] isEqual:@"text"], @"copy puts the plist form on the pasteboard %@", onBoard);
#endif
    Grouped(undo, ^{ [overlay keyDown:Key('v', NSEventModifierFlagCommand)]; });
    CHECK(overlay.inkLayer.items.count == 5, @"paste adds two (%lu)", (unsigned long)overlay.inkLayer.items.count);
    NSArray *pasted = overlay.selectedItems;
    CHECK(pasted.count == 2 && pasted[0] != items[0] && overlay.inkLayer.items[3] == pasted[0], @"the copies go on top, selected");
    // 10 screen points at scale 2 is 5 world points.
    CHECK(NSEqualRects([pasted[0] bounds], NSOffsetRect([items[0] bounds], 5, 5)), @"offset by 10 screen points %@",
          NSStringFromRect([pasted[0] bounds]));
    CHECK([((INKText *)pasted[1]).text isEqualToString:@"Note"], @"text pastes as text");
    CHECK([undo.undoActionName isEqualToString:@"Paste"], @"named Paste (%@)", undo.undoActionName);
    Grouped(undo, ^{ [overlay paste:nil]; });
    CHECK(NSEqualRects([overlay.selectedItems[0] bounds], NSOffsetRect([items[0] bounds], 10, 10)), @"a second paste steps further");
    [undo undo];
    [undo undo];
    CHECK(overlay.inkLayer.items.count == 3, @"each paste is one undo step");

    [overlay selectItems:@[items[1]]];
    Grouped(undo, ^{ [overlay keyDown:Key('x', NSEventModifierFlagControl)]; });
    CHECK(overlay.inkLayer.items.count == 2 && overlay.selectedItems.count == 0, @"cut removes the selection");
    CHECK([undo.undoActionName isEqualToString:@"Cut"], @"named Cut");
    Grouped(undo, ^{ [overlay keyDown:Key('v', NSEventModifierFlagControl)]; });
    CHECK(overlay.inkLayer.items.count == 3 && NSEqualRects([overlay.selectedItems[0] bounds], NSOffsetRect([items[1] bounds], 5, 5)),
          @"and pastes back, offset");

    overlay.tool = INKToolPen;
    Grouped(undo, ^{ [overlay paste:nil]; });
    CHECK(overlay.tool == INKToolSelect && overlay.selectedItems.count == 1, @"pasting from a drawing tool switches to select");

    INKOverlayView *other = MakeOverlay();
#if defined(GNUSTEP)
    other.usesPasteboard = NO;
#else
    other.pasteboard = overlay.pasteboard;
#endif
    Grouped(other.inkLayer.undoManager, ^{ [other paste:nil]; });
    CHECK(other.inkLayer.items.count == 1, @"another overlay (another table) pastes it too");
}

/// Stands in for a pasteboard, with the methods the overlay calls: GNUstep's needs a server, which a
/// headless run may not have.
@interface TestPasteboard : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *contents;
@end
@implementation TestPasteboard
- (NSArray *)types { return self.contents.allKeys ?: @[]; }
- (NSInteger)declareTypes:(NSArray *)types owner:(id)owner {
    self.contents = [NSMutableDictionary dictionary];
    return 1;
}
- (BOOL)setPropertyList:(id)plist forType:(NSString *)type {
    self.contents[type] = plist;
    return YES;
}
- (id)propertyListForType:(NSString *)type { return self.contents[type]; }
- (NSString *)availableTypeFromArray:(NSArray *)types {
    for (NSString *type in types) {
        if (self.contents[type]) return type;
    }
    return nil;
}
@end

/// Something else copied after the ink is what the user would paste, so the old ink stays put.
static void TestPasteLeavesOlderInkAlone(void) {
    INKOverlayView *overlay = MakeOverlay();
    TestPasteboard *board = [[TestPasteboard alloc] init];
    overlay.pasteboard = (NSPasteboard *)(id)board;
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    INKStroke *stroke = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:3.0];
    [stroke addPoint:NSMakePoint(10, 10)];
    [stroke addPoint:NSMakePoint(40, 40)];
    Grouped(undo, ^{ [overlay.inkLayer addItem:stroke actionName:nil]; });
    overlay.tool = INKToolSelect;
    [overlay selectItems:@[stroke]];
    [overlay copy:nil];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@""];
    CHECK([(id)overlay validateMenuItem:item], @"copied ink can be pasted");

    board.contents = [@{ @"public.utf8-plain-text": @"words from another app" } mutableCopy];
    CHECK(![(id)overlay validateMenuItem:item], @"Paste is off once something else is on the pasteboard");
    Grouped(undo, ^{ [overlay paste:nil]; });
    CHECK(overlay.inkLayer.items.count == 1, @"and doesn't bring back the older ink (%lu)", (unsigned long)overlay.inkLayer.items.count);

    board.contents = nil;
    Grouped(undo, ^{ [overlay paste:nil]; });
    CHECK(overlay.inkLayer.items.count == 2, @"an empty pasteboard still pastes the ink kept in the process");
}

/// A ScreenshotTool label keeps its saved box, and so must its copies: a pointer drag, a pointer
/// switched on or a copied layer would otherwise shift right-aligned and centred text.
static void TestLabelCopiesKeepTheirBox(void) {
    for (NSNumber *alignment in @[@0, @1, @2]) {
        INKText *label = [INKText textWithPlistRepresentation:@{ @"text": @"Short", @"fontName": @"Helvetica", @"fontSize": @16,
            @"color": @"1,0,0,1", @"origin": @[@20, @30], @"boxSize": @[@240, @60], @"widthIsFixed": @NO, @"style": @0,
            @"alignment": alignment, @"hasPointer": @YES, @"pointerTarget": @[@10, @150] }];
        CHECK(NSEqualSizes(label.boxSize, NSMakeSize(240, 60)), @"the saved box %@", NSStringFromSize(label.boxSize));
        INKText *copy = [label copy];
        CHECK(NSEqualSizes(copy.boxSize, label.boxSize), @"alignment %@: a copy keeps the box %@", alignment, NSStringFromSize(copy.boxSize));
        CHECK(NSEqualRects([copy decoratedTextBounds], [label decoratedTextBounds]), @"alignment %@: and its text stays put", alignment);
    }
}

/// Numbers too big for a double read as infinity; an item can't be drawn or hit there.
static void TestInfiniteNumbersAreRefused(void) {
    NSNumber *huge = @(INFINITY);
    NSDictionary *stroke = @{ @"kind": @"stroke", @"type": @0, @"color": @"1,0,0,1", @"lineWidth": huge,
                              @"points": @[@[@1, @2], @[@30, @40]] };
    CHECK(isfinite([INKStroke strokeWithPlistRepresentation:stroke].lineWidth), @"an infinite line width falls back");
    NSMutableDictionary *unbounded = [stroke mutableCopy];
    unbounded[@"points"] = @[@[@1, @2], @[huge, @40]];
    CHECK([INKStroke strokeWithPlistRepresentation:unbounded] == nil, @"a stroke with an infinite point is refused");
    INKText *label = [INKText textWithPlistRepresentation:@{ @"kind": @"text", @"text": @"Note", @"fontSize": huge,
        @"origin": @[huge, @5], @"maxWidth": huge }];
    CHECK(label && isfinite(label.font.pointSize) && isfinite(label.origin.x) && isfinite(label.maxWidth), @"a label reads with finite values");
}

static void TestScreenshotToolProject(void) {
    // As ScreenshotTool 0.5.0's -projectDataWithError: writes it (image left out here).
    NSDictionary *project = @{
        @"format": @"screenshottool-project", @"version": @1, @"imageSize": @[@800, @600],
        @"strokes": @[
            @{ @"type": @0, @"color": @"1.000000,0.000000,0.000000,1.000000", @"lineWidth": @3, @"points": @[@[@1, @1], @[@9, @9]] },
            @{ @"type": @4, @"color": @"1,0,0,1", @"lineWidth": @3, @"points": @[@[@50, @50]], @"number": @1 },
            @{ @"type": @5, @"color": @"0,0,0,1", @"lineWidth": @1, @"points": @[@[@10, @10], @[@90, @40]] },
        ],
        @"texts": @[
            @{ @"text": @"Look here", @"fontName": @"Helvetica-Bold", @"fontSize": @22,
               @"color": @"0.000000,0.400000,1.000000,1.000000", @"origin": @[@120, @80], @"boxSize": @[@150, @30],
               @"widthIsFixed": @YES, @"style": @3, @"alignment": @1,
               @"hasPointer": @YES, @"pointerTarget": @[@60, @200] },
        ],
    };
    NSError *error = nil;
    INKLayer *layer = [INKLayer layerWithScreenshotToolProject:project error:&error];
    CHECK(layer.items.count == 4, @"a pen, a step and a redaction kept as they were, and a label (%lu, %@)",
          (unsigned long)layer.items.count, error);
    CHECK([(NSObject *)layer.items[1] isKindOfClass:[INKPreservedItem class]] &&
              [(NSObject *)layer.items[2] isKindOfClass:[INKPreservedItem class]],
          @"the step and the redaction are kept in place, not drawn");
    INKText *label = (INKText *)layer.items.lastObject;
    CHECK([(NSObject *)label isKindOfClass:[INKText class]], @"texts on top");
    if ([(NSObject *)label isKindOfClass:[INKText class]]) {
        CHECK([label.text isEqualToString:@"Look here"] && label.style == INKTextStyleBackground &&
                  label.alignment == NSTextAlignmentCenter && label.widthIsFixed && Near(label.boxSize.width, 150) &&
                  Near(label.font.pointSize, 22) && NSEqualPoints(label.origin, NSMakePoint(120, 80)),
              @"label fields %@", [label plistRepresentation]);
        CHECK(Near(INKDeviceRGBColor(label.color).blueComponent, 1.0), @"label colour");
    }
    CHECK([INKLayer itemWithPlistRepresentation:project[@"texts"][0]] != nil, @"a ScreenshotTool text reads as an item");

    CHECK([INKLayer layerWithScreenshotToolProject:@{ @"format": @"InkKit", @"version": @1 } error:&error] == nil && error.code == 1,
          @"an InkKit layer isn't a ScreenshotTool project");
    CHECK([INKLayer layerWithScreenshotToolProject:@{ @"format": @"screenshottool-project", @"version": @2 } error:&error] == nil &&
              error.code == 2,
          @"a newer project is refused");
    CHECK([INKLayer layerWithScreenshotToolProject:@{ @"format": @"screenshottool-project", @"version": @1 } error:NULL].items.count == 0,
          @"a project with no markup is an empty layer");
}

/// A ScreenshotTool numbered step as ScreenshotTool would register it: its own saved form plus a kind.
@interface SCTStep : NSObject <INKItemReading>
@property (nonatomic, copy) NSDictionary *saved;
@end

@implementation SCTStep
- (NSRect)bounds { NSPoint p = INKPointFromPair([self.saved[@"points"] firstObject], NSZeroPoint); return NSMakeRect(p.x - 12, p.y - 12, 24, 24); }
- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance { return NSPointInRect(point, NSInsetRect([self bounds], -tolerance, -tolerance)); }
- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {}
- (void)translateBy:(NSPoint)delta {}
- (NSDictionary *)plistRepresentation {
    NSMutableDictionary *plist = [self.saved mutableCopy];
    plist[@"kind"] = @"screenshottool-stroke-4";
    return plist;
}
- (id)copyWithZone:(NSZone *)zone { SCTStep *copy = [[SCTStep alloc] init]; copy.saved = self.saved; return copy; }
+ (id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary {
    SCTStep *step = [[SCTStep alloc] init];
    NSMutableDictionary *saved = [dictionary mutableCopy];
    [saved removeObjectForKey:@"kind"];
    step.saved = saved;
    return step;
}
@end

static NSDictionary *LoadFixture(NSString *name) {
    NSString *path = [@"Tests/Fixtures" stringByAppendingPathComponent:name];
    NSData *data = [NSData dataWithContentsOfFile:path];
    id project = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    CHECK([project isKindOfClass:[NSDictionary class]], @"fixture %@ reads (run the tests from the repository root)", path);
    return [project isKindOfClass:[NSDictionary class]] ? project : nil;
}

/// The project's entries compared as ScreenshotTool reads them. A label's box is measured again on
/// load (ScreenshotTool does the same), so only a fixed width is compared; so
/// is the font name when that font isn't installed here, since both programs then use the system font.
static NSArray *Comparable(NSArray *entries) {
    NSMutableArray *result = [[NSMutableArray alloc] init];
    for (NSDictionary *entry in entries) {
        NSMutableDictionary *copy = [entry mutableCopy];
        // Labels' boxes are kept as saved, as ScreenshotTool reopens them, so every key compares.
        if ([copy[@"fontName"] isKindOfClass:[NSString class]] && !INKFontNamed(copy[@"fontName"], 12.0)) {
            [copy removeObjectForKey:@"fontName"];
        }
        [result addObject:copy];
    }
    return result;
}

#if GNUSTEP
#define INK_JSON_UNSORTED YES // GNUstep has no sorted-keys option; the object checks above still hold
#else
#define INK_JSON_UNSORTED NO
#endif

static NSData *SortedJSON(id object) {
    NSJSONWritingOptions options = 0;
#if !GNUSTEP
    options = NSJSONWritingSortedKeys;
#endif
    return [NSJSONSerialization dataWithJSONObject:object options:options error:NULL];
}

static void TestScreenshotToolProjectRoundTrip(void) {
    for (NSString *name in @[@"redaction-sample.screenshottool", @"labels-steps-redactions.screenshottool"]) {
        NSDictionary *project = LoadFixture(name);
        if (!project) {
            continue;
        }
        NSError *error = nil;
        INKLayer *layer = [INKLayer layerWithScreenshotToolProject:project error:&error];
        NSUInteger expected = [project[@"strokes"] count] + [project[@"texts"] count];
        CHECK(layer.items.count == expected, @"%@: every entry is on the layer (%lu of %lu, %@)", name,
              (unsigned long)layer.items.count, (unsigned long)expected, error);

        NSData *png = [[NSData alloc] initWithBase64EncodedString:(project[@"image"] ?: @"") options:0];
        NSArray *size = project[@"imageSize"];
        NSDictionary *saved = [layer screenshotToolProjectWithImageData:(png.length ? png : nil)
                                                              imageSize:NSMakeSize([size[0] doubleValue], [size[1] doubleValue])];
        CHECK([saved[@"format"] isEqual:@"screenshottool-project"] && [saved[@"version"] isEqual:@1], @"%@: format and version", name);
        CHECK(png.length == 0 || [saved[@"image"] isEqual:project[@"image"]], @"%@: the image comes back unchanged", name);
        CHECK([saved[@"imageSize"] isEqual:project[@"imageSize"]], @"%@: image size", name);
        CHECK([saved[@"strokes"] isEqual:project[@"strokes"]], @"%@: strokes, steps and redactions come back unchanged and in order\n%@\n%@",
              name, saved[@"strokes"], project[@"strokes"]);
        CHECK([Comparable(saved[@"texts"]) isEqual:Comparable(project[@"texts"])], @"%@: labels come back unchanged\n%@\n%@",
              name, saved[@"texts"], project[@"texts"]);
        // What ScreenshotTool would write on this machine from the same project: same bytes.
        NSMutableDictionary *reference = [project mutableCopy];
        NSMutableDictionary *mine = [saved mutableCopy];
        reference[@"texts"] = Comparable(project[@"texts"]);
        mine[@"texts"] = Comparable(saved[@"texts"]);
        CHECK([SortedJSON(mine) isEqual:SortedJSON(reference)] || INK_JSON_UNSORTED, @"%@: saved bytes match", name);

        // Load, save, load, save: stable.
        INKLayer *again = [INKLayer layerWithScreenshotToolProject:saved error:NULL];
        NSDictionary *savedAgain = [again screenshotToolProjectWithImageData:(png.length ? png : nil)
                                                                   imageSize:NSMakeSize([size[0] doubleValue], [size[1] doubleValue])];
        CHECK([savedAgain isEqual:saved], @"%@: a second load and save changes nothing", name);
    }
}

static void TestPreservedItems(void) {
    NSDictionary *step = @{ @"type": @4, @"color": @"0,0,0,1", @"lineWidth": @3, @"points": @[@[@50, @60]], @"number": @1 };
    NSDictionary *project = @{ @"format": @"screenshottool-project", @"version": @1,
                               @"strokes": @[ @{ @"type": @3, @"color": @"0,0,0,1", @"lineWidth": @3, @"points": @[@[@40, @40], @[@80, @80]] }, step ] };
    INKLayer *layer = [INKLayer layerWithScreenshotToolProject:project error:NULL];
    INKPreservedItem *kept = (INKPreservedItem *)layer.items.lastObject;
    CHECK([kept isKindOfClass:[INKPreservedItem class]] && [kept.entry isEqual:step] && [kept.listName isEqual:@"strokes"],
          @"a step with no registered class is kept as it was");
    CHECK([layer itemAtPoint:NSMakePoint(50, 60) tolerance:10] != kept && [layer itemsInRect:NSMakeRect(0, 0, 500, 500)].count == 1,
          @"a kept entry is never hit or caught by a drag-select");
    CHECK(NSEqualRects([layer bounds], [layer.items.firstObject bounds]), @"a kept entry adds nothing to the layer's bounds");

    [layer moveItems:layer.items by:NSMakePoint(-10, -20) actionName:nil];
    CHECK([kept.entry[@"points"] isEqual:@[@[@40, @40]]], @"a crop moves a kept entry with the rest (%@)", kept.entry[@"points"]);

    INKLayer *copied = [INKLayer layerWithPlistRepresentation:[layer plistRepresentation] error:NULL];
    CHECK([[copied.items.lastObject plistRepresentation] isEqual:[kept plistRepresentation]], @"kept entries survive InkKit's own saved form");

    INKOverlayView *overlay = [[INKOverlayView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)];
    overlay.inkLayer = layer;
    [overlay selectAll:nil];
    CHECK(overlay.selectedItems.count == 1, @"select all leaves out kept entries (%lu)", (unsigned long)overlay.selectedItems.count);
}

static void TestRegisteredScreenshotToolSteps(void) {
    [INKLayer registerItemClass:[SCTStep class] forKind:@"screenshottool-stroke-4"];
    NSDictionary *project = @{ @"format": @"screenshottool-project", @"version": @1,
                               @"strokes": @[ @{ @"type": @4, @"color": @"0,0,0,1", @"lineWidth": @3, @"points": @[@[@5, @6]], @"number": @1 } ] };
    INKLayer *layer = [INKLayer layerWithScreenshotToolProject:project error:NULL];
    CHECK([(NSObject *)layer.items.firstObject isKindOfClass:[SCTStep class]], @"a step reads with the host's registered class");
    NSDictionary *saved = [layer screenshotToolProjectWithImageData:nil imageSize:NSZeroSize];
    CHECK([saved[@"strokes"] count] == 1 && saved[@"strokes"][0][@"kind"] == nil && saved[@"image"] == nil && saved[@"imageSize"] == nil,
          @"its kind is dropped on save, and no image means no image keys (%@)", saved);
    [INKLayer registerItemClass:nil forKind:@"screenshottool-stroke-4"];
    CHECK([(NSObject *)[INKLayer layerWithScreenshotToolProject:project error:NULL].items.firstObject isKindOfClass:[INKPreservedItem class]],
          @"unregistered, it's kept again");
}

/// The view's own pixels: its -drawRect: into a cleared bitmap, flipped as the view is. No window
/// and no ancestor background, so it reads the same on GNUstep and macOS. (Strokes only: text would
/// need a flipped context, not just a flipped transform.)
static NSBitmapImageRep *Render(NSView *view) {
    NSRect bounds = view.bounds;
#if defined(GNUSTEP)
    // GNUstep's cairo backend copies a bitmap context back into its rep only on a flush, and that
    // flush crashes without a display; an image's focus reads back directly.
    NSImage *image = [[NSImage alloc] initWithSize:bounds.size];
    [image lockFocus];
    [[NSColor clearColor] set];
    NSRectFillUsingOperation(bounds, NSCompositeCopy);
    if (view.isFlipped) {
        NSAffineTransform *flipImage = [NSAffineTransform transform];
        [flipImage translateXBy:0.0 yBy:NSHeight(bounds)];
        [flipImage scaleXBy:1.0 yBy:-1.0];
        [flipImage concat];
    }
    [view drawRect:bounds];
    NSBitmapImageRep *focused = [[NSBitmapImageRep alloc] initWithFocusedViewRect:bounds];
    [image unlockFocus];
    return focused;
#endif
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:(NSInteger)NSWidth(bounds)
                                                                    pixelsHigh:(NSInteger)NSHeight(bounds)
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:context];
    [[NSColor clearColor] set];
    #if defined(GNUSTEP)
    NSRectFillUsingOperation(NSMakeRect(0, 0, NSWidth(bounds), NSHeight(bounds)), NSCompositeCopy);
#else
    NSRectFillUsingOperation(NSMakeRect(0, 0, NSWidth(bounds), NSHeight(bounds)), NSCompositingOperationCopy);
#endif
    if (view.isFlipped) {
        NSAffineTransform *flip = [NSAffineTransform transform];
        [flip translateXBy:0.0 yBy:NSHeight(bounds)];
        [flip scaleXBy:1.0 yBy:-1.0];
        [flip concat];
    }
    [view drawRect:bounds];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

/// The colour at a view point (flipped view: y down), from a rendering.
static NSColor *PixelAt(NSBitmapImageRep *rep, NSView *view, NSPoint point) {
    CGFloat sx = rep.pixelsWide / NSWidth(view.bounds), sy = rep.pixelsHigh / NSHeight(view.bounds);
    return [rep colorAtX:(NSInteger)(point.x * sx) y:(NSInteger)(point.y * sy)];
}

static void TestCalloutPointers(void) {
    INKText *label = [[INKText alloc] initWithText:@"Here" font:[NSFont systemFontOfSize:16.0] color:Red() origin:NSMakePoint(100, 100)];
    CHECK(![label plistRepresentation][@"hasPointer"], @"no pointer keys on a plain label (saves as 0.1 did)");
    label.hasPointer = YES;
    label.pointerTarget = NSMakePoint(100, 300);
    NSRect box = [label decoratedTextBounds];
    NSPoint anchor = [label pointerAnchor];
    CHECK(Near(anchor.y, NSMaxY(box)), @"the pointer leaves the edge facing its target %@", NSStringFromPoint(anchor));
    CHECK(NSPointInRect(NSMakePoint(100, 299), [label bounds]), @"bounds reach the target");
    CHECK([label containsPoint:NSMakePoint(anchor.x + 1, 200) tolerance:1.0], @"the pointer's line hits");
    CHECK(![label containsPoint:NSMakePoint(anchor.x + 80, 200) tolerance:1.0], @"empty space beside it doesn't");
    NSDictionary *plist = [label plistRepresentation];
    INKText *back = [INKText textWithPlistRepresentation:plist];
    CHECK(back.hasPointer && NSEqualPoints(back.pointerTarget, NSMakePoint(100, 300)), @"the pointer saves and reads back %@", plist);
    INKText *copy = [label copy];
    CHECK(copy.hasPointer && NSEqualPoints(copy.pointerTarget, label.pointerTarget), @"copies keep it");
    [copy translateBy:NSMakePoint(10, -5)];
    CHECK(NSEqualPoints(copy.pointerTarget, NSMakePoint(110, 295)), @"and it moves with its label");

    // Drawn: a pixel on the line between the label and the target.
    INKOverlayView *overlay = MakeOverlay();
    INKText *plain = [[INKText alloc] initWithText:@"x" font:[NSFont systemFontOfSize:12.0] color:Red() origin:NSMakePoint(20, 20)];
    plain.hasPointer = YES;
    plain.pointerTarget = NSMakePoint(300, 20 + [plain decoratedTextBounds].size.height * 0.5);
    Grouped(overlay.inkLayer.undoManager, ^{ [overlay.inkLayer addItem:plain actionName:nil]; });
    NSBitmapImageRep *rep = Render(overlay);
    NSPoint mid = NSMakePoint(160, plain.pointerTarget.y);
    NSColor *pixel = [PixelAt(rep, overlay, mid) colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
    CHECK(pixel.alphaComponent > 0.8 && pixel.redComponent > 0.8, @"the pointer draws: %@", pixel);
}

static void TestOverlayPointers(void) {
    NSView *canvas = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    INKOverlayView *overlay = MakeOverlay();
    [canvas addSubview:overlay];
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    INKText *label = [[INKText alloc] initWithText:@"Look" font:[NSFont systemFontOfSize:16.0] color:Red() origin:NSMakePoint(150, 40)];
    Grouped(undo, ^{ [overlay.inkLayer addItem:label actionName:nil]; });
    [undo removeAllActions];
    overlay.tool = INKToolSelect;
    [overlay selectItems:@[label]];
    Grouped(undo, ^{ [overlay setPointer:YES forText:label]; });
    INKText *pointed = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK(pointed != label && pointed.hasPointer && overlay.selectedItems.firstObject == pointed, @"a pointer is added, selection kept");
    CHECK(!NSPointInRect(pointed.pointerTarget, [pointed decoratedTextBounds]) &&
              NSPointInRect(pointed.pointerTarget, NSMakeRect(0, 0, 400, 300)),
          @"aimed outside the label, where it can be seen %@", NSStringFromPoint(pointed.pointerTarget));
    CHECK([undo.undoActionName isEqualToString:@"Add Pointer"], @"named Add Pointer");

    NSPoint tip = [overlay viewPointForWorldPoint:pointed.pointerTarget];
    CHECK([overlay hitTest:[canvas convertPoint:tip fromView:overlay]] == overlay, @"its tip takes the press");
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(tip.x + 2, tip.y) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(300, 250)];
        [overlay releaseAtViewPoint:NSMakePoint(320, 260)];
    });
    INKText *aimed = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK(NSEqualPoints(aimed.pointerTarget, NSMakePoint(320, 260)), @"dragging the tip aims it %@", NSStringFromPoint(aimed.pointerTarget));
    CHECK(NSEqualPoints(aimed.origin, label.origin), @"and leaves the label where it was");
    CHECK([undo.undoActionName isEqualToString:@"Move Pointer"] && overlay.selectedItems.firstObject == aimed, @"one undo step, still selected");
    [undo undo];
    CHECK(NSEqualPoints(((INKText *)overlay.inkLayer.items.firstObject).pointerTarget, pointed.pointerTarget), @"undo puts the tip back");
    [undo undo];
    CHECK(!((INKText *)overlay.inkLayer.items.firstObject).hasPointer, @"and then removes the pointer");
    CHECK([overlay itemAtViewPoint:NSMakePoint(160, 48)] == overlay.inkLayer.items.firstObject, @"-itemAtViewPoint: finds the label");
}

/// A host's own item: a numbered disc, as ScreenshotTool's steps.
@interface TestStep : NSObject <INKItemReading>
@property (nonatomic, assign) NSPoint center;
@property (nonatomic, assign) NSInteger number;
@end

@implementation TestStep
- (NSRect)bounds { return NSMakeRect(self.center.x - 12, self.center.y - 12, 24, 24); }
- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    return hypot(point.x - self.center.x, point.y - self.center.y) <= 12 + tolerance;
}
- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
    [INKColorWithOpacity(Red(), opacity) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect((self.center.x - 12) * scale, (self.center.y - 12) * scale, 24 * scale, 24 * scale)] fill];
}
- (void)translateBy:(NSPoint)delta { self.center = NSMakePoint(self.center.x + delta.x, self.center.y + delta.y); }
- (NSDictionary *)plistRepresentation {
    return @{ @"kind": @"test.step", @"center": INKPairFromPoint(self.center), @"number": @(self.number) };
}
- (id)copyWithZone:(NSZone *)zone {
    TestStep *copy = [[TestStep alloc] init];
    copy.center = self.center;
    copy.number = self.number;
    return copy;
}
+ (id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary {
    if (![dictionary[@"number"] isKindOfClass:[NSNumber class]]) {
        return nil;
    }
    TestStep *step = [[TestStep alloc] init];
    step.center = INKPointFromPair(dictionary[@"center"], NSZeroPoint);
    step.number = [dictionary[@"number"] integerValue];
    return step;
}
@end

static void TestCustomItemKinds(void) {
    NSDictionary *saved = @{ @"format": @"InkKit", @"version": @1, @"items": @[
        @{ @"kind": @"stroke", @"type": @0, @"color": @"1,0,0,1", @"lineWidth": @2, @"points": @[@[@0, @0], @[@10, @0]] },
        @{ @"kind": @"test.step", @"center": @[@50, @60], @"number": @3 },
        @{ @"kind": @"test.step", @"center": @[@1, @1] }, // unreadable: no number
    ] };
    CHECK([INKLayer layerWithPlistRepresentation:saved error:NULL].items.count == 1, @"unregistered kinds are skipped");
    [INKLayer registerItemClass:[TestStep class] forKind:@"test.step"];
    [INKLayer registerItemClass:[TestStep class] forKind:@"stroke"]; // refused: InkKit's own
    INKLayer *layer = [INKLayer layerWithPlistRepresentation:saved error:NULL];
    CHECK(layer.items.count == 2 && [(NSObject *)layer.items[0] isKindOfClass:[INKStroke class]], @"a registered kind reads (%lu)",
          (unsigned long)layer.items.count);
    TestStep *step = (TestStep *)layer.items.lastObject;
    CHECK([step isKindOfClass:[TestStep class]] && step.number == 3 && NSEqualPoints(step.center, NSMakePoint(50, 60)), @"its fields");
    CHECK([[layer plistRepresentation][@"items"][1] isEqual:saved[@"items"][1]], @"and it saves back the same");

    INKOverlayView *overlay = MakeOverlay();
    overlay.inkLayer = layer;
    layer.undoManager = ManualUndo();
#if defined(GNUSTEP)
    overlay.usesPasteboard = NO;
#else
    overlay.pasteboard = [NSPasteboard pasteboardWithUniqueName];
#endif
    overlay.tool = INKToolSelect;
    [overlay pressAtViewPoint:NSMakePoint(52, 61) clickCount:1 shift:NO];
    [overlay releaseAtViewPoint:NSMakePoint(52, 61)];
    CHECK(overlay.selectedItems.firstObject == step, @"the overlay selects it like any item");
    Grouped(layer.undoManager, ^{ [overlay copy:nil]; [overlay paste:nil]; });
    CHECK(layer.items.count == 3 && [(NSObject *)layer.items.lastObject isKindOfClass:[TestStep class]], @"and copies and pastes it");
    [INKLayer registerItemClass:nil forKind:@"test.step"];
    CHECK([INKLayer layerWithPlistRepresentation:saved error:NULL].items.count == 1, @"unregistering stops reading it");
}

/// A layer exported into an unflipped bitmap, width × height at scale 1 (bitmap row 0 is the top).
static NSBitmapImageRep *RenderUnflipped(INKLayer *layer, NSSize size) {
#if defined(GNUSTEP)
    NSImage *image = [[NSImage alloc] initWithSize:size];
    [image lockFocus];
    [[NSColor clearColor] set];
    NSRectFillUsingOperation(NSMakeRect(0, 0, size.width, size.height), NSCompositeCopy);
    [layer drawUnflippedWithHeight:size.height scale:1.0];
    NSBitmapImageRep *focused = [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, size.width, size.height)];
    [image unlockFocus];
    return focused;
#endif
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)size.width
                                                                    pixelsHigh:(NSInteger)size.height bitsPerSample:8
                                                               samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [layer drawUnflippedWithHeight:size.height scale:1.0];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

static CGFloat InkInRows(NSBitmapImageRep *rep, NSRect rect) {
    CGFloat sx = rep.pixelsWide / rep.size.width, sy = rep.pixelsHigh / rep.size.height;
    CGFloat total = 0.0;
    for (NSInteger y = (NSInteger)(NSMinY(rect) * sy); y < (NSInteger)(NSMaxY(rect) * sy); y++) {
        for (NSInteger x = (NSInteger)(NSMinX(rect) * sx); x < (NSInteger)(NSMaxX(rect) * sx); x++) {
            total += [rep colorAtX:x y:y].alphaComponent;
        }
    }
    return total;
}

static void TestUnflippedExport(void) {
    INKStroke *line = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:6.0];
    [line addPoint:NSMakePoint(20, 20)];
    [line addPoint:NSMakePoint(120, 20)];
    INKText *pill = [[INKText alloc] initWithText:@"Box" font:[NSFont systemFontOfSize:20.0]
                                            color:[NSColor colorWithDeviceRed:0 green:0 blue:1 alpha:1] origin:NSMakePoint(40, 200)];
    pill.style = INKTextStyleBackground;
    INKText *tee = [[INKText alloc] initWithText:@"T" font:[NSFont systemFontOfSize:80.0] color:[NSColor blackColor]
                                          origin:NSMakePoint(220, 80)];
    INKLayer *layer = [[INKLayer alloc] initWithItems:@[line, pill, tee]];
    NSSize size = NSMakeSize(400, 300);
    NSBitmapImageRep *rep = RenderUnflipped(layer, size);
    CGFloat sx = rep.pixelsWide / size.width, sy = rep.pixelsHigh / size.height;
    NSColor *onLine = [[rep colorAtX:(NSInteger)(70 * sx) y:(NSInteger)(20 * sy)] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
    CHECK(onLine.alphaComponent > 0.9 && onLine.redComponent > 0.9, @"a stroke lands at its world y, counted from the top: %@", onLine);
    CHECK([rep colorAtX:(NSInteger)(70 * sx) y:(NSInteger)(280 * sy)].alphaComponent < 0.01, @"not at the mirrored y");
    NSRect pillText = [pill textBounds];
    NSColor *inPill = [[rep colorAtX:(NSInteger)((NSMinX(pillText) - 3) * sx) y:(NSInteger)(NSMidY(pillText) * sy)]
        colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
    CHECK(inPill.alphaComponent > 0.9 && inPill.blueComponent > 0.9, @"a label's box lands where it is: %@", inPill);
    NSRect glyph = [tee textBounds];
    CGFloat quarter = NSHeight(glyph) * 0.25;
    CGFloat top = InkInRows(rep, NSMakeRect(NSMinX(glyph), NSMinY(glyph) + quarter * 0.5, NSWidth(glyph), quarter));
    CGFloat bottom = InkInRows(rep, NSMakeRect(NSMinX(glyph), NSMaxY(glyph) - quarter * 1.5, NSWidth(glyph), quarter));
    CHECK(top > bottom * 1.5 && top > 5.0, @"text comes out upright: a T's bar is at the top (%g vs %g)", top, bottom);
}

static NSColor *DevicePixel(NSBitmapImageRep *rep, NSSize size, CGFloat x, CGFloat y) {
    CGFloat sx = rep.pixelsWide / size.width, sy = rep.pixelsHigh / size.height;
    return [[rep colorAtX:(NSInteger)(x * sx) y:(NSInteger)(y * sy)] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
}

static BOOL IsWhite(NSColor *c) { return c.alphaComponent > 0.9 && c.redComponent > 0.9 && c.greenComponent > 0.9 && c.blueComponent > 0.9; }
static BOOL IsRed(NSColor *c) { return c.alphaComponent > 0.9 && c.redComponent > 0.8 && c.greenComponent < 0.35 && c.blueComponent < 0.4; }

static void TestScreenshotToolDrawingParity(void) {
    // Shapes drawn as ScreenshotTool 0.5.0 draws them (MarkupStroke): an arrow and a rectangle over a
    // white outline max(1.5, width × 0.6) each side, a highlighter at alpha 0.35, the same arrowhead.
    NSString *red = @"0.910000,0.220000,0.310000,1.000000";
    NSDictionary *project = @{ @"format": @"screenshottool-project", @"version": @1, @"strokes": @[
        @{ @"type": @3, @"color": red, @"lineWidth": @4, @"points": @[@[@40, @40], @[@160, @120]] },
        @{ @"type": @2, @"color": red, @"lineWidth": @4, @"points": @[@[@40, @200], @[@200, @200]] },
        @{ @"type": @1, @"color": @"1.000000,0.850000,0.000000,1.000000", @"lineWidth": @18, @"points": @[@[@220, @40], @[@380, @40]] },
        @{ @"type": @0, @"color": red, @"lineWidth": @4, @"points": @[@[@220, @200], @[@380, @200]] },
    ] };
    INKLayer *layer = [INKLayer layerWithScreenshotToolProject:project error:NULL];
    CHECK([(INKStroke *)layer.items[0] outlined] && [(INKStroke *)layer.items[1] outlined] &&
              ![(INKStroke *)layer.items[2] outlined] && ![(INKStroke *)layer.items[3] outlined],
          @"ScreenshotTool's arrows and rectangles read outlined; its pens and highlighters don't");
    NSSize size = NSMakeSize(400, 300);
    NSBitmapImageRep *rep = RenderUnflipped(layer, size);
    // Line half-width 2; white outline 2.4 beyond it.
    CHECK(IsRed(DevicePixel(rep, size, 100, 40)), @"rectangle edge in its colour: %@", DevicePixel(rep, size, 100, 40));
    CHECK(IsWhite(DevicePixel(rep, size, 100, 36.8)), @"white outline outside a rectangle: %@", DevicePixel(rep, size, 100, 36.8));
    CHECK(IsWhite(DevicePixel(rep, size, 100, 43.2)), @"and inside it: %@", DevicePixel(rep, size, 100, 43.2));
    CHECK(DevicePixel(rep, size, 100, 32).alphaComponent < 0.05, @"nothing past the outline");
    CHECK(IsRed(DevicePixel(rep, size, 100, 200)) && IsWhite(DevicePixel(rep, size, 100, 196.8)),
          @"arrow shaft over a white outline: %@ / %@", DevicePixel(rep, size, 100, 200), DevicePixel(rep, size, 100, 196.8));
    // The head: 16 long (max(10, 4 × width)), 16 wide at its base, which sits 16 back from the tip.
    CHECK(IsRed(DevicePixel(rep, size, 186, 206)), @"arrowhead wing 6 below the shaft near its base: %@", DevicePixel(rep, size, 186, 206));
    CHECK(DevicePixel(rep, size, 170, 206).alphaComponent < 0.05, @"but not before the head starts: %@", DevicePixel(rep, size, 170, 206));
    NSColor *highlight = DevicePixel(rep, size, 300, 40);
    CHECK(fabs(highlight.alphaComponent - 0.35) < 0.04, @"highlighter at alpha 0.35: %@", highlight);
    CHECK(IsRed(DevicePixel(rep, size, 300, 200)) && DevicePixel(rep, size, 300, 196.8).alphaComponent < 0.05,
          @"a pen has no outline: %@", DevicePixel(rep, size, 300, 196.8));

    // InkKit's own form keeps its default: no outline unless saved with one (Card Table's ink).
    INKStroke *plain = [INKStroke strokeWithPlistRepresentation:@{ @"kind": @"stroke", @"type": @3, @"color": red, @"lineWidth": @4,
                                                                    @"points": @[@[@40, @40], @[@160, @120]] }];
    CHECK(!plain.outlined, @"an InkKit rectangle saved without an outline stays without one");
    NSDictionary *saved = [layer screenshotToolProjectWithImageData:nil imageSize:NSZeroSize];
    CHECK([saved[@"strokes"] isEqual:project[@"strokes"]], @"the outline isn't written into ScreenshotTool's form");
}

static void TestScreenshotToolWrappedLabel(void) {
    NSFont *font = [NSFont systemFontOfSize:18.0];
    NSDictionary *entry = @{ @"text": @"A label that ScreenshotTool wrapped at the edge of the image", @"fontName": font.fontName,
                             @"fontSize": @18, @"color": @"0,0,0,1", @"origin": @[@20, @20], @"boxSize": @[@120, @60],
                             @"widthIsFixed": @NO, @"style": @0, @"alignment": @0, @"hasPointer": @NO, @"pointerTarget": @[@0, @0] };
    INKText *label = (INKText *)[INKLayer itemWithPlistRepresentation:entry];
    CHECK(Near(label.maxWidth, 120) && label.boxSize.width <= 120.5, @"a wrapped ScreenshotTool label keeps its width (%g, %@)",
          label.maxWidth, NSStringFromSize(label.boxSize));
    CHECK(label.measuredSize.height > [label lineHeight] * 1.5, @"and wraps over several lines (%@)",
          NSStringFromSize(label.measuredSize));
    INKText *again = [INKText textWithPlistRepresentation:[label plistRepresentation]];
    CHECK(Near(again.maxWidth, 120) && again.boxSize.width <= 120.5 && again.measuredSize.height > [again lineHeight] * 1.5,
          @"its limit survives InkKit's form too, where the box fits the text (%@)", NSStringFromSize(again.boxSize));
    CHECK(NSEqualSizes(label.boxSize, NSMakeSize(120, 60)) &&
              [[label plistRepresentation][@"boxSize"] isEqual:@[@120, @60]],
          @"read from ScreenshotTool's form, the box stays as saved, as ScreenshotTool reopens it (%@)", NSStringFromSize(label.boxSize));

    // A box saved shorter than its text (a project from a platform whose font measures smaller):
    // ScreenshotTool draws the text clipped to the box, and so does InkKit.
    NSDictionary *squat = @{ @"text": @"Top line\nBottom line", @"fontName": font.fontName, @"fontSize": @18, @"color": @"0,0,0,1",
                             @"origin": @[@10, @10], @"boxSize": @[@120, @24], @"widthIsFixed": @NO, @"style": @0, @"alignment": @0,
                             @"hasPointer": @NO, @"pointerTarget": @[@0, @0] };
    INKLayer *squatLayer = [INKLayer layerWithScreenshotToolProject:@{ @"format": @"screenshottool-project", @"version": @1,
                                                                        @"strokes": @[], @"texts": @[squat] } error:NULL];
    INKText *squatText = (INKText *)squatLayer.items.firstObject;
    NSBitmapImageRep *squatRep = RenderUnflipped(squatLayer, NSMakeSize(200, 100));
    CHECK(NSEqualSizes(squatText.boxSize, NSMakeSize(120, 24)) && InkInRows(squatRep, NSMakeRect(10, 10, 120, 14)) > 5.0 &&
              InkInRows(squatRep, NSMakeRect(10, 36, 120, 20)) < 0.5,
          @"a box saved too short for its text stays as saved, and the text is clipped to it, as in ScreenshotTool (%@)",
          NSStringFromSize(squatText.boxSize));

    NSMutableDictionary *shortOne = [entry mutableCopy];
    shortOne[@"text"] = @"Short";
    INKText *unwrapped = (INKText *)[INKLayer itemWithPlistRepresentation:shortOne];
    CHECK(unwrapped.maxWidth == 0.0, @"a label narrower than its saved box isn't limited, so it can grow as you type");
    unwrapped.text = @"Short, then a great deal longer than one hundred and twenty points";
    [unwrapped fitToText];
    CHECK(unwrapped.boxSize.width > 200, @"and does grow (%@)", NSStringFromSize(unwrapped.boxSize));
}

static void TestAccessibility(void) {
    INKStroke *arrow = [[INKStroke alloc] initWithType:INKStrokeTypeArrow color:Red() lineWidth:3.0];
    [arrow setStartPoint:NSMakePoint(10, 10) endPoint:NSMakePoint(60, 40)];
    INKStroke *highlight = [[INKStroke alloc] initWithType:INKStrokeTypeHighlighter color:Red() lineWidth:12.0];
    [highlight addPoint:NSMakePoint(10, 100)];
    [highlight addPoint:NSMakePoint(90, 100)];
    INKText *label = [[INKText alloc] initWithText:@"Ship\nit" font:[NSFont systemFontOfSize:18.0] color:[NSColor blackColor]
                                            origin:NSMakePoint(100, 20)];
    label.hasPointer = YES;
    label.pointerTarget = NSMakePoint(80, 80);
    CHECK([[INKOverlayView descriptionForItem:arrow] isEqualToString:@"Arrow"] &&
              [[INKOverlayView descriptionForItem:highlight] isEqualToString:@"Highlight"],
          @"strokes describe themselves");
    CHECK([[INKOverlayView descriptionForItem:label] isEqualToString:@"Label: Ship it, with pointer"],
          @"a label reads its text on one line: %@", [INKOverlayView descriptionForItem:label]);
    CHECK([[INKOverlayView descriptionForItem:(id<INKItem>)[[TestStep alloc] init]] isEqualToString:@"Drawing"],
          @"an item without a description is a drawing");
#if !GNUSTEP
    INKPreservedItem *kept = [[INKPreservedItem alloc] initWithEntry:@{ @"type": @5, @"points": @[@[@0, @0], @[@5, @5]] } listName:@"strokes"];
    INKOverlayView *overlay = [[INKOverlayView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    overlay.inkLayer = [[INKLayer alloc] initWithItems:@[arrow, kept, highlight, label]];
    [overlay setWorldOffset:NSMakePoint(5, 5) scale:2.0];
    NSArray *children = [overlay accessibilityChildren];
    CHECK([overlay isAccessibilityElement] && [[overlay accessibilityLabel] isEqualToString:@"Ink"], @"the overlay is a group called Ink");
    CHECK(children.count == 3, @"one element per drawn item, kept entries left out (%lu)", (unsigned long)children.count);
    if (children.count == 3) {
        CHECK([[children[0] accessibilityLabel] isEqualToString:@"Arrow"] &&
                  [[children[2] accessibilityLabel] isEqualToString:@"Label: Ship it, with pointer"],
              @"elements carry the descriptions, in layer order");
        CHECK([children[0] accessibilityParent] == overlay, @"their parent is the overlay");
        NSRect expected = [overlay viewRectForWorldRect:[arrow bounds]];
        NSRect frame = [children[0] accessibilityFrame];
        CHECK(Near(NSWidth(frame), NSWidth(expected)) && Near(NSHeight(frame), NSHeight(expected)) && NSWidth(frame) > 100,
              @"an element's frame follows the camera (%@ vs %@)", NSStringFromRect(frame), NSStringFromRect(expected));
        CHECK([overlay accessibilityChildren][1] == children[1], @"elements are stable between calls");
        CHECK(![children[1] isAccessibilitySelected], @"not selected yet");
        CHECK([children[1] accessibilityPerformPress] && overlay.tool == INKToolSelect &&
                  overlay.selectedItems.count == 1 && overlay.selectedItems[0] == highlight && [children[1] isAccessibilitySelected],
              @"pressing an element selects its item with the select tool");
    }
#endif
}

/// A host that names undo steps as ScreenshotTool 0.5.0 does.
@interface NamingHost : NSObject <INKOverlayViewDelegate>
@property (nonatomic, assign) BOOL useInkKitNames;
@property (nonatomic, copy) NSArray *lastItems;
@end

@implementation NamingHost
- (NSString *)inkOverlay:(INKOverlayView *)overlay actionNameForChange:(NSString *)name items:(NSArray *)items {
    self.lastItems = items;
    if (self.useInkKitNames) {
        return nil;
    }
    NSDictionary *names = @{ @"Pen": @"Draw Stroke", @"Highlighter": @"Draw Stroke", @"Rectangle": @"Draw Stroke",
                             @"Arrow": @"Draw Arrow", @"Erase": @"Erase Stroke", @"Text": @"Insert Text" };
    return names[name];
}
@end

static void TestHostActionNames(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    NamingHost *host = [[NamingHost alloc] init];
    overlay.delegate = host;

    overlay.tool = INKToolPen;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(20, 20) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(120, 30)];
        [overlay releaseAtViewPoint:NSMakePoint(120, 30)];
    });
    CHECK([undo.undoActionName isEqualToString:@"Draw Stroke"], @"the host names a pen stroke (%@)", undo.undoActionName);
    CHECK(host.lastItems.count == 1 && host.lastItems[0] == overlay.inkLayer.items.lastObject, @"and is told which item");

    overlay.tool = INKToolArrow;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(20, 100) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(160, 100)];
        [overlay releaseAtViewPoint:NSMakePoint(160, 100)];
    });
    CHECK([undo.undoActionName isEqualToString:@"Draw Arrow"], @"an arrow (%@)", undo.undoActionName);

    overlay.tool = INKToolEraser;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(70, 0) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(70, 120)];
        [overlay releaseAtViewPoint:NSMakePoint(70, 120)];
    });
    CHECK(overlay.inkLayer.items.count == 0 && [undo.undoActionName isEqualToString:@"Erase Stroke"],
          @"an erase (%lu left, %@)", (unsigned long)overlay.inkLayer.items.count, undo.undoActionName);
    [undo undo];

    overlay.tool = INKToolSelect;
    [overlay selectAll:nil];
    Grouped(undo, ^{ [overlay deleteSelection]; });
    CHECK([undo.undoActionName isEqualToString:@"Delete"], @"a change the host doesn't rename keeps InkKit's name (%@)", undo.undoActionName);

    host.useInkKitNames = YES;
    [undo undo];
    overlay.tool = INKToolPen;
    Grouped(undo, ^{
        [overlay pressAtViewPoint:NSMakePoint(20, 200) clickCount:1 shift:NO];
        [overlay dragToViewPoint:NSMakePoint(120, 200)];
        [overlay releaseAtViewPoint:NSMakePoint(120, 200)];
    });
    CHECK([undo.undoActionName isEqualToString:@"Pen"], @"nil keeps InkKit's name (%@)", undo.undoActionName);
}

static void TestStepItemExample(void) {
    [INKLayer registerItemClass:[INKStepItem class] forKind:INKStepItemKind];
    NSDictionary *project = LoadFixture(@"labels-steps-redactions.screenshottool");
    INKLayer *layer = project ? [INKLayer layerWithScreenshotToolProject:project error:NULL] : nil;
    NSMutableArray<INKStepItem *> *steps = [[NSMutableArray alloc] init];
    for (id<INKItem> item in layer.items) {
        if ([(NSObject *)item isKindOfClass:[INKStepItem class]]) {
            [steps addObject:(INKStepItem *)item];
        }
    }
    CHECK(steps.count == 2 && steps[0].number == 1 && steps[1].number == 2 && NSEqualPoints(steps[0].center, NSMakePoint(300, 60)),
          @"the fixture's steps read as INKStepItems (%lu)", (unsigned long)steps.count);
    NSDictionary *saved = [layer screenshotToolProjectWithImageData:nil imageSize:NSMakeSize(640, 400)];
    CHECK([saved[@"strokes"] isEqual:project[@"strokes"]], @"and save back unchanged, in place\n%@", saved[@"strokes"]);
    CHECK([[INKOverlayView descriptionForItem:steps.firstObject] isEqualToString:@"Step 1"], @"a step describes itself");

    if (steps.count == 2) {
        INKStepItem *step = steps[0];
        CHECK(Near([step diameter], 26) && [step containsPoint:NSMakePoint(313, 60) tolerance:0] &&
                  ![step containsPoint:NSMakePoint(318, 60) tolerance:0],
              @"disc 26 across for width 3, hit within the disc and its ring");
        INKLayer *alone = [[INKLayer alloc] initWithItems:@[step]];
        NSSize size = NSMakeSize(640, 400);
        NSBitmapImageRep *rep = RenderUnflipped(alone, size);
        NSColor *disc = DevicePixel(rep, size, 300 - 9, 60);
        CHECK(disc.alphaComponent > 0.9 && disc.blueComponent > 0.9 && disc.redComponent < 0.1,
              @"the disc in its colour, where it is (%@)", disc);
        CHECK(IsWhite(DevicePixel(rep, size, 300 - 14, 60)), @"a white ring round it (%@)", DevicePixel(rep, size, 300 - 14, 60));
        CHECK(DevicePixel(rep, size, 300, 60 - 24).alphaComponent < 0.05, @"nothing well outside it");
    }
    [INKLayer registerItemClass:nil forKind:INKStepItemKind];
}

/// The average of source pixels [x0,x1)×[y0,y1), taken in the source's own colour space (as
/// ScreenshotTool's mosaic is) and then shown in device RGB, 0–1.
static void AverageOf(NSBitmapImageRep *rep, NSInteger x0, NSInteger y0, NSInteger x1, NSInteger y1, double out[4]) {
    double sums[4] = {0, 0, 0, 0};
    NSInteger count = 0;
    for (NSInteger y = y0; y < y1; y++) {
        for (NSInteger x = x0; x < x1; x++) {
            NSColor *c = [rep colorAtX:x y:y];
            BOOL gray = c.numberOfComponents < 3;
            CGFloat parts[4] = {0, 0, 0, 1};
            [c getComponents:parts];
            sums[0] += parts[0];
            sums[1] += gray ? parts[0] : parts[1];
            sums[2] += gray ? parts[0] : parts[2];
            sums[3] += gray ? parts[1] : (c.numberOfComponents > 3 ? parts[3] : 1.0);
            count++;
        }
    }
    double mean[4];
    for (int k = 0; k < 4; k++) {
        mean[k] = count ? sums[k] / count : 0.0;
    }
    NSColor *average = [NSColor colorWithDeviceRed:mean[0] green:mean[1] blue:mean[2] alpha:mean[3]];
#if !defined(GNUSTEP)
    if (rep.colorSpace.colorSpaceModel == NSColorSpaceModelRGB) {
        CGFloat components[4] = { mean[0], mean[1], mean[2], mean[3] };
        average = [NSColor colorWithColorSpace:rep.colorSpace components:components count:4];
    }
#endif
    average = [average colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]] ?: average;
    out[0] = average.redComponent;
    out[1] = average.greenComponent;
    out[2] = average.blueComponent;
    out[3] = average.alphaComponent;
}

static void TestRedactItemExample(void) {
    [INKLayer registerItemClass:[INKRedactItem class] forKind:INKRedactItemKind];
    NSDictionary *project = LoadFixture(@"redaction-sample.screenshottool");
    INKLayer *layer = project ? [INKLayer layerWithScreenshotToolProject:project error:NULL] : nil;
    NSMutableArray<INKRedactItem *> *redactions = [[NSMutableArray alloc] init];
    for (id<INKItem> item in layer.items) {
        if ([(NSObject *)item isKindOfClass:[INKRedactItem class]]) {
            [redactions addObject:(INKRedactItem *)item];
        }
    }
    CHECK(redactions.count == 1 && NSEqualRects([redactions.firstObject rect], NSMakeRect(110, 38, 220, 30)),
          @"the fixture's redaction reads as an INKRedactItem (%lu)", (unsigned long)redactions.count);
    NSDictionary *saved = [layer screenshotToolProjectWithImageData:nil imageSize:NSMakeSize(600, 300)];
    CHECK([saved[@"strokes"] isEqual:project[@"strokes"]], @"and saves back unchanged, in place\n%@", saved[@"strokes"]);
    CHECK([[INKOverlayView descriptionForItem:redactions.firstObject] isEqualToString:@"Redaction"], @"a redaction describes itself");

    NSDictionary *both = LoadFixture(@"labels-steps-redactions.screenshottool");
    INKLayer *other = both ? [INKLayer layerWithScreenshotToolProject:both error:NULL] : nil;
    BOOL preserved = NO;
    for (id<INKItem> item in other.items) {
        if ([(NSObject *)item isKindOfClass:[INKRedactItem class]]) {
            continue;
        }
        NSInteger type = [[item plistRepresentation][@"type"] integerValue];
        preserved = preserved || type == 5;
    }
    CHECK(other && !preserved, @"no redaction is left as a preserved item once the class is registered");

    if (redactions.count != 1) {
        [INKLayer registerItemClass:nil forKind:INKRedactItemKind];
        return;
    }
    INKRedactItem *redaction = redactions.firstObject;
    NSData *png = [[NSData alloc] initWithBase64EncodedString:project[@"image"] options:NSDataBase64DecodingIgnoreUnknownCharacters];
    NSBitmapImageRep *source = png ? [[NSBitmapImageRep alloc] initWithData:png] : nil;
    CHECK(source.pixelsWide == 600 && source.pixelsHigh == 300, @"the fixture's image reads");
    NSSize size = NSMakeSize(600, 300);

    // Without a source: an opaque grey block, so nothing shows either way.
    INKLayer *alone = [[INKLayer alloc] initWithItems:@[redaction]];
    NSBitmapImageRep *blank = RenderUnflipped(alone, size);
    NSColor *grey = DevicePixel(blank, size, 200, 50);
    CHECK(grey.alphaComponent > 0.99 && fabs(grey.redComponent - 0.5) < 0.02, @"no source: opaque grey (%@)", grey);
    CHECK(DevicePixel(blank, size, 100, 50).alphaComponent < 0.01, @"and nothing beside it");

    // With the source: each 10-pixel cell from the rect's corner is the average under it.
    redaction.source = source;
    alone.opacity = 0.3;
    NSBitmapImageRep *rep = RenderUnflipped(alone, size);
    NSInteger worst = 0;
    BOOL opaque = YES;
    for (NSInteger row = 0; row < 3; row++) {
        for (NSInteger column = 0; column < 22; column++) {
            NSInteger x0 = 110 + column * 10, y0 = 38 + row * 10;
            double want[4];
            AverageOf(source, x0, y0, x0 + 10, y0 + 10, want);
            for (NSInteger dy = 1; dy < 10; dy += 4) {
                for (NSInteger dx = 1; dx < 10; dx += 4) {
                    NSColor *got = DevicePixel(rep, size, x0 + dx, y0 + dy);
                    worst = MAX(worst, lround(fabs(got.redComponent - want[0]) * 255.0));
                    worst = MAX(worst, lround(fabs(got.greenComponent - want[1]) * 255.0));
                    worst = MAX(worst, lround(fabs(got.blueComponent - want[2]) * 255.0));
                    opaque = opaque && got.alphaComponent > 0.99;
                }
            }
        }
    }
    CHECK(worst <= 2, @"every cell is the average of the pixels under it, as ScreenshotTool's mosaic (worst %ld levels)", (long)worst);
    CHECK(opaque, @"fully opaque even on a layer at opacity 0.3: a see-through redaction would show what it hides");
    CHECK(DevicePixel(rep, size, 105, 50).alphaComponent < 0.01 && DevicePixel(rep, size, 200, 72).alphaComponent < 0.01,
          @"nothing outside the rect");

    // Hit testing, moving, copying.
    CHECK([redaction containsPoint:NSMakePoint(200, 50) tolerance:0] && ![redaction containsPoint:NSMakePoint(200, 75) tolerance:0] &&
              [redaction containsPoint:NSMakePoint(200, 70) tolerance:3],
          @"hit anywhere inside its rect, plus the tolerance");
    INKRedactItem *copy = [redaction copy];
    CHECK(copy.source == source && NSEqualRects([copy rect], [redaction rect]), @"a copy shares the source and the rect");
    [copy translateBy:NSMakePoint(-100, 200)];
    CHECK(NSEqualPoints(copy.startPoint, NSMakePoint(10, 238)) && NSEqualPoints(copy.endPoint, NSMakePoint(230, 268)) &&
              NSEqualRects([redaction rect], NSMakeRect(110, 38, 220, 30)),
          @"moving a copy moves its corners, not the original's");
    NSBitmapImageRep *moved = RenderUnflipped([[INKLayer alloc] initWithItems:@[copy]], size);
    double want[4];
    AverageOf(source, 10, 238, 20, 248, want);
    NSColor *first = DevicePixel(moved, size, 15, 243);
    CHECK(fabs(first.redComponent - want[0]) < 0.01 && fabs(first.blueComponent - want[2]) < 0.01,
          @"and its mosaic is of the image where it now is (%@)", first);

    // Corners saved in the order drawn, even dragged up and to the left.
    INKRedactItem *backwards = [[INKRedactItem alloc] initWithStartPoint:NSMakePoint(50, 40) endPoint:NSMakePoint(20, 10)];
    NSDictionary *plist = [backwards plistRepresentation];
    INKRedactItem *read = (INKRedactItem *)[INKLayer itemWithPlistRepresentation:plist];
    CHECK([(NSObject *)read isKindOfClass:[INKRedactItem class]] && NSEqualRects([read rect], NSMakeRect(20, 10, 30, 30)) &&
              NSEqualPoints(read.startPoint, NSMakePoint(50, 40)) && [[read plistRepresentation] isEqual:plist],
          @"a redaction dragged backwards round-trips with its corners as drawn");
    [INKLayer registerItemClass:nil forKind:INKRedactItemKind];
}

static double Seconds(void (^block)(void)) {
    NSDate *start = [NSDate date];
    block();
    return -[start timeIntervalSinceNow];
}

/// The speed test's own seeded generator (0–1), the same on every platform: mingw has no drand48.
static uint64_t INKTestRandomState = 7;
static double TestRandom(void) {
    INKTestRandomState = INKTestRandomState * 6364136223846793005ULL + 1442695040888963407ULL;
    return (double)(INKTestRandomState >> 11) / (double)(1ULL << 53);
}

static void TestSpeedWithManyItems(void) {
    // 5,000 pen strokes of 40 points and 500 labels across a 4000 × 3000 table.
    NSMutableArray *items = [[NSMutableArray alloc] init];
    INKTestRandomState = 7;
    for (NSInteger i = 0; i < 5000; i++) {
        INKStroke *stroke = [[INKStroke alloc] initWithType:(INKStrokeType)(i % 4) color:Red() lineWidth:3.0];
        NSPoint p = NSMakePoint(TestRandom() * 3900, TestRandom() * 2900);
        if ([stroke isShape]) {
            [stroke setStartPoint:p endPoint:NSMakePoint(p.x + 60, p.y + 40)];
        } else {
            for (NSInteger k = 0; k < 40; k++) {
                [stroke addPoint:NSMakePoint(p.x + k * 2.0, p.y + sin(k * 0.3) * 10.0)];
            }
        }
        [items addObject:stroke];
    }
    for (NSInteger i = 0; i < 500; i++) {
        INKText *label = [[INKText alloc] initWithText:[NSString stringWithFormat:@"Card note %ld", (long)i]
                                                  font:[NSFont systemFontOfSize:16.0] color:[NSColor blackColor]
                                                origin:NSMakePoint(TestRandom() * 3800, TestRandom() * 2900)];
        label.style = (INKTextStyle)(i % 4);
        [items addObject:label];
    }
    INKLayer *layer = [[INKLayer alloc] initWithItems:items];
    INKOverlayView *overlay = [[INKOverlayView alloc] initWithFrame:NSMakeRect(0, 0, 1200, 800)];
    overlay.inkLayer = layer;
    [overlay setWorldOffset:NSMakePoint(1000, 800) scale:1.0];

    // -drawRect: into an image's focus, as Render() does: no window, so it runs headless on
    // GNUstep too (-cacheDisplayInRect: needs a window there).
    NSImage *canvas = [[NSImage alloc] initWithSize:overlay.bounds.size];
    [canvas lockFocus];
    NSAffineTransform *flip = [NSAffineTransform transform];
    [flip translateXBy:0.0 yBy:NSHeight(overlay.bounds)];
    [flip scaleXBy:1.0 yBy:-1.0];
    [flip concat];
    double full = Seconds(^{ [overlay drawRect:overlay.bounds]; });
    double small = Seconds(^{
        for (NSInteger i = 0; i < 20; i++) {
            [overlay drawRect:NSMakeRect(500, 300, 40, 40)];
        }
    });
    [canvas unlockFocus];
    __block NSUInteger hits = 0;
    double hitTests = Seconds(^{
        for (NSInteger i = 0; i < 1000; i++) {
            if ([layer itemAtPoint:NSMakePoint(TestRandom() * 4000, TestRandom() * 3000) tolerance:4.0]) {
                hits++;
            }
        }
    });
    double marquee = Seconds(^{
        for (NSInteger i = 0; i < 100; i++) {
            (void)[layer itemsInRect:NSMakeRect(TestRandom() * 3500, TestRandom() * 2500, 400, 300)];
        }
    });
    double saved = Seconds(^{ (void)[INKLayer layerWithPlistRepresentation:[layer plistRepresentation] error:NULL]; });
    NSLog(@"speed, 5,500 items: one view of 1200x800 %.0f ms; 20 small redraws %.0f ms; 1,000 hit tests %.0f ms (%lu hits); "
          @"100 drag-selects %.0f ms; save and load %.0f ms",
          full * 1000, small * 1000, hitTests * 1000, (unsigned long)hits, marquee * 1000, saved * 1000);
    // Generous budgets, for slow CI machines and GNUstep: these catch an accidental O(n²), not a few percent.
    CHECK(full < 1.0, @"a full view of a busy table draws in under a second (%.3f s)", full);
    CHECK(small / 20 < full * 0.5 + 0.01, @"a small redraw costs much less than a full one (%.4f vs %.3f s)", small / 20, full);
    // Measured 2026-12-19: macOS 0.22 s, MSYS2 VM 0.35–0.45 s, Linux under Xvfb 1.1–1.3 s. Before the
    // stroke-extent cache it was 4.2 s on the Mac, so 3 s still catches that.
    CHECK(hitTests < 3.0, @"1,000 hit tests in under three seconds (%.3f s)", hitTests);
    CHECK(marquee < 0.5, @"100 drag-selects in under half a second (%.3f s)", marquee);
    CHECK(saved < 3.0, @"saving and loading 5,500 items in under three seconds (%.3f s)", saved);
}

@interface TextHost : NSObject <INKOverlayViewDelegate>
@property (nonatomic, assign) NSInteger began, ended;
@property (nonatomic, strong) NSTextView *editor;
@property (nonatomic, assign) BOOL beganOnExisting;
@end

@implementation TextHost
- (void)inkOverlay:(INKOverlayView *)overlay didBeginEditingText:(INKText *)text inEditor:(NSTextView *)editor {
    self.began++;
    self.editor = editor;
    self.beganOnExisting = text != nil;
}
- (void)inkOverlayDidEndEditingText:(INKOverlayView *)overlay {
    self.ended++;
}
- (NSPoint)inkOverlay:(INKOverlayView *)overlay constrainTextOrigin:(NSPoint)origin size:(NSSize)size {
    // Keep labels inside a 300 × 200 canvas.
    return NSMakePoint(MAX(0, MIN(origin.x, 300 - size.width)), MAX(0, MIN(origin.y, 200 - size.height)));
}
@end

static void TestTextEditingHooks(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = overlay.inkLayer.undoManager;
    TextHost *host = [[TextHost alloc] init];
    overlay.delegate = host;
    overlay.tool = INKToolText;
    overlay.textAlignment = NSTextAlignmentCenter;
    [overlay pressAtViewPoint:NSMakePoint(290, 190) clickCount:1 shift:NO];
    CHECK(host.began == 1 && !host.beganOnExisting && host.editor == overlay.textEditor && overlay.textEditor != nil,
          @"the host hears typing begin, with the field");
    overlay.textEditor.string = @"Near the edge";
    overlay.font = [NSFont systemFontOfSize:30.0]; // the host's text bar, while typing
    overlay.textStyle = INKTextStyleShadow;
    CHECK(Near(overlay.textEditor.font.pointSize, 30.0), @"the field takes the new font (%g)", overlay.textEditor.font.pointSize);
    Grouped(undo, ^{ [overlay endTextEditing]; });
    CHECK(host.ended == 1 && overlay.textEditor == nil, @"and hears it end");
    INKText *label = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK(Near(label.font.pointSize, 30.0) && label.style == INKTextStyleShadow && label.alignment == NSTextAlignmentCenter,
          @"the label has the settings chosen while typing %@", [label plistRepresentation]);
    CHECK(NSMaxX(NSMakeRect(label.origin.x, label.origin.y, label.boxSize.width, label.boxSize.height)) <= 300.5 &&
              label.origin.y + label.boxSize.height <= 200.5,
          @"the host kept it on the canvas %@ %@", NSStringFromPoint(label.origin), NSStringFromSize(label.boxSize));

    // Restyling an existing label while typing in it, without changing its words.
    NSPoint onLabel = [overlay viewPointForWorldPoint:NSMakePoint(NSMidX([label textBounds]), NSMidY([label textBounds]))];
    [overlay pressAtViewPoint:onLabel clickCount:1 shift:NO];
    CHECK(host.began == 2 && host.beganOnExisting, @"editing an existing label");
    overlay.color = [NSColor colorWithDeviceRed:0 green:0 blue:1 alpha:1];
    Grouped(undo, ^{ [overlay endTextEditing]; });
    INKText *recoloured = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK(recoloured != label && Near(INKDeviceRGBColor(recoloured.color).blueComponent, 1.0) &&
              [recoloured.text isEqualToString:@"Near the edge"],
          @"a restyle alone replaces the label");
    [undo undo];
    CHECK(overlay.inkLayer.items.firstObject == label, @"as one undo step");

    // Restyling selected labels.
    overlay.tool = INKToolSelect;
    INKStroke *pen = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:2.0];
    [pen addPoint:NSMakePoint(5, 5)];
    Grouped(undo, ^{ [overlay.inkLayer addItem:pen actionName:nil]; });
    [overlay selectItems:overlay.inkLayer.items];
    Grouped(undo, ^{ [overlay restyleSelectedTexts:^(INKText *text) { text.style = INKTextStyleOutline; } actionName:@"Outline"]; });
    INKText *outlined = (INKText *)overlay.inkLayer.items.firstObject;
    CHECK(outlined.style == INKTextStyleOutline && overlay.inkLayer.items.lastObject == pen, @"selected labels restyle; strokes stay");
    CHECK(overlay.selectedItems.count == 2 && [overlay.selectedItems containsObject:outlined], @"the selection follows the new labels");
    [undo undo];
    CHECK(((INKText *)overlay.inkLayer.items.firstObject).style == INKTextStyleShadow, @"one undo restores them");
}

static void TestOverlayRendering(void) {
    INKOverlayView *overlay = MakeOverlay();
    INKStroke *stroke = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:6.0];
    [stroke addPoint:NSMakePoint(110, 60)];
    [stroke addPoint:NSMakePoint(160, 60)];
    Grouped(overlay.inkLayer.undoManager, ^{ [overlay.inkLayer addItem:stroke actionName:nil]; });
    [overlay setWorldOffset:NSMakePoint(100, 50) scale:2.0]; // world (110,60) → view (20,20); (160,60) → (120,20)

    NSBitmapImageRep *rep = Render(overlay);
    NSColor *on = [PixelAt(rep, overlay, NSMakePoint(70, 20)) colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
    NSColor *off = PixelAt(rep, overlay, NSMakePoint(70, 100));
    CHECK(on.alphaComponent > 0.9 && on.redComponent > 0.9 && on.greenComponent < 0.25, @"the stroke draws where the camera puts it: %@", on);
    CHECK(off.alphaComponent < 0.01, @"the rest stays transparent: %@", off);

    overlay.inkLayer.opacity = 0.5;
    rep = Render(overlay);
    CGFloat alpha = PixelAt(rep, overlay, NSMakePoint(70, 20)).alphaComponent;
    CHECK(alpha > 0.4 && alpha < 0.6, @"layer opacity applies (%g)", alpha);
}

@interface PaletteHost : NSObject <INKPaletteDelegate>
@property (nonatomic, assign) NSInteger colorChanges;
@property (nonatomic, assign) NSInteger sizeChanges;
@property (nonatomic, assign) NSInteger undos;
@property (nonatomic, assign) NSInteger redos;
@property (nonatomic, assign) BOOL allowUndo;
@end
@implementation PaletteHost
- (void)inkPalette:(INKPalette *)palette didChooseColor:(NSColor *)color forTool:(INKTool)tool { self.colorChanges++; }
- (void)inkPalette:(INKPalette *)palette didChooseSizePreset:(INKPaletteSizePreset)preset forTool:(INKTool)tool { self.sizeChanges++; }
- (void)undo:(id)sender { self.undos++; }
- (void)redo:(id)sender { self.redos++; }
- (BOOL)validateUserInterfaceItem:(id)item { return self.allowUndo; }
- (void)mark:(id)sender { }
@end

@interface PalettePlainUndoTarget : NSObject
@end
@implementation PalettePlainUndoTarget
- (void)undo:(id)sender { }
- (void)redo:(id)sender { }
@end

#if defined(GNUSTEP)
// Each pop-up GNUstep makes has a menu with windows of its own, so measuring the bar mustn't make any.
static void TestPaletteMeasuresWithoutPopUps(void) {
    INKPalette *palette = [[INKPalette alloc] initWithFrame:NSMakeRect(0, 0, 420, 43)];
    CGFloat width = [palette preferredSize].width;
    __block int made = 0;
    SEL sel = @selector(initTextCell:pullsDown:);
    Method method = class_getInstanceMethod([NSPopUpButtonCell class], sel);
    IMP real = method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^id(id cell, NSString *title, BOOL pullsDown) {
        made++;
        return ((id (*)(id, SEL, NSString *, BOOL))real)(cell, sel, title, pullsDown);
    }));
    CGFloat again = width;
    for (int i = 0; i < 20; i++) again = [palette preferredSize].width;
    method_setImplementation(method, real);
    CHECK(made == 0, @"measuring the palette 20 times makes no pop-ups (%d)", made);
    CHECK(Near(again, width), @"and its width stays the same (%g, then %g)", width, again);

    // The kept number is only the bezel; a new title or font must still change the width.
    NSPopUpButtonCell *sizeCell = [[palette valueForKey:@"sizeButton"] cell];
    NSFont *font = sizeCell.font;
    CGFloat shortWidth = [sizeCell cellSize].width;
    made = 0;
    method_setImplementation(method, imp_implementationWithBlock(^id(id cell, NSString *title, BOOL pullsDown) {
        made++;
        return ((id (*)(id, SEL, NSString *, BOOL))real)(cell, sel, title, pullsDown);
    }));
    [sizeCell setValue:@"Highlighter" forKey:@"fittingTitle"];
    CGFloat longWidth = [sizeCell cellSize].width;
    CGFloat titleGrowth = [@"Highlighter" sizeWithAttributes:@{NSFontAttributeName: font}].width
        - [@"XL" sizeWithAttributes:@{NSFontAttributeName: font}].width;
    int madeForTitle = made;
    sizeCell.font = [NSFont systemFontOfSize:font.pointSize + 6.0];
    CGFloat biggerWidth = [sizeCell cellSize].width;
    for (int i = 0; i < 5; i++) [sizeCell cellSize];
    int madeForFont = made - madeForTitle;
    method_setImplementation(method, real);
    sizeCell.font = font;
    [sizeCell setValue:@"XL" forKey:@"fittingTitle"];
    CHECK(madeForTitle == 0 && fabs(longWidth - shortWidth - titleGrowth) <= 1.0,
          @"a longer title widens the kept measure by the title alone (%g to %g, title +%g, %d pop-ups)",
          shortWidth, longWidth, titleGrowth, madeForTitle);
    CHECK(madeForFont == 1 && biggerWidth > longWidth,
          @"a new font is measured once, then kept (%d pop-ups, %g to %g)", madeForFont, longWidth, biggerWidth);
    CHECK(Near([sizeCell cellSize].width, shortWidth), @"the old title and font give the old width again");
}

// A narrow bar tries a set per tool. Each try measured every control again, and a theme may take milliseconds
// for one: opening a window with the bar hidden in it stood still for 0.3 s.
static void TestPaletteMeasuresEachControlOnce(void) {
    INKPalette *palette = [[INKPalette alloc] initWithFrame:NSMakeRect(0, 0, 420, 43)];
    NSCountedSet *asked = [NSCountedSet set]; // by cell: a sum could hide one asked many times. It keeps them: a theme may measure with one it lets go at once
    Method popUp = class_getInstanceMethod([NSPopUpButtonCell class], @selector(cellSize));
    IMP real = method_getImplementation(popUp);
    NSUInteger most = 0, cells = 0, outside = 0;
    method_setImplementation(popUp, imp_implementationWithBlock(^NSSize(id cell) {
        [asked addObject:cell];
        return ((NSSize (*)(id, SEL))real)(cell, @selector(cellSize));
    }));
    @try {
        palette.frame = NSMakeRect(0, 0, 400, 43);
        cells = asked.count;
        for (id cell in asked) most = MAX(most, [asked countForObject:cell]);
        [asked removeAllObjects];
        [palette preferredSize];
        outside = asked.count;
    } @finally {
        method_setImplementation(popUp, real);
    }
    // GNUstep's -setFrame: lays out from -setFrameSize: too, so one move can be two passes.
    CHECK(cells > 0 && most <= 2, @"placing a narrow bar asks each pop-up for its size once per pass (%lu pop-ups, at most %lu times)",
          (unsigned long)cells, (unsigned long)most);
    CHECK(outside > 0, @"and the next measure asks again, as the theme or font may have changed (%lu)", (unsigned long)outside);
}
#endif

#if defined(GNUSTEP)
/* The most contrast (WCAG's ratio) between what's inside a drawn button and its fill. */
static CGFloat ButtonContrast(NSButton *button) {
    [button lockFocus];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:button.bounds];
    [button unlockFocus];
    CGFloat lum[2] = {1.0, 0.0};
    for (NSInteger y = 7; y < rep.pixelsHigh - 7; y++) for (NSInteger x = 7; x < rep.pixelsWide - 7; x++) {
        NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSDeviceRGBColorSpace];
        CGFloat v[3] = {c.redComponent, c.greenComponent, c.blueComponent};
        for (int i = 0; i < 3; i++) v[i] = v[i] <= 0.03928 ? v[i] / 12.92 : pow((v[i] + 0.055) / 1.055, 2.4);
        CGFloat l = 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
        lum[0] = MIN(lum[0], l); lum[1] = MAX(lum[1], l);
    }
    return (lum[1] + 0.05) / (lum[0] + 0.05);
}

/* Whatever the theme draws behind a chosen tool, its icon can be seen. */
static void TestPaletteChosenTool(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(40, 40, 700, 44)
                                                   styleMask:NSBorderlessWindowMask backing:NSBackingStoreBuffered defer:NO];
    INKPalette *palette = [[INKPalette alloc] initWithFrame:NSMakeRect(0, 0, 700, 44)];
    window.contentView = palette;
    palette.overlay = overlay;
    [window orderFront:nil];
    NSArray<NSButton *> *tools = [palette valueForKey:@"toolButtons"];
    NSImage *off = tools[1].image;
    [tools[1] performClick:nil];
    [window display];
    CHECK(overlay.tool == INKToolPen && tools[1].state == NSOnState, @"a click chooses the pen");
    CGFloat contrast = ButtonContrast(tools[1]);
    CHECK(contrast >= 4.5, @"the chosen tool's icon can be seen (%.1f to 1)", contrast);
    [tools[2] performClick:nil];
    CHECK(tools[1].state == NSOffState && tools[1].image == off, @"a tool no longer chosen gets its ordinary icon back");
    [window orderOut:nil];
}
#endif

static void TestPalette(void) {
    INKOverlayView *overlay = MakeOverlay();
    INKPalette *palette = [[INKPalette alloc] initWithFrame:NSMakeRect(0, 0, 1300, 43)];
    palette.overlay = overlay;
    CGFloat allToolsWidth = [palette preferredSize].width;
    CHECK(allToolsWidth > 330 && Near([palette preferredSize].height, 44), @"the palette has one natural row");
    NSArray<NSButton *> *tools = [palette valueForKey:@"toolButtons"];
#if defined(GNUSTEP)
    CHECK(allToolsWidth < 700.0, @"seven named tools fit a useful preferred width (%g)", allToolsWidth);
#endif
    CHECK([tools[0].toolTip isEqualToString:@"Select"] && [tools[2].toolTip isEqualToString:@"Highlighter"]
          && tools[0].image != nil && tools[2].image != nil,
          @"default tool icons retain the full names as help");
#if defined(GNUSTEP)
    CHECK(tools[0].image != nil, @"GNUstep draws a focused default glyph image");
#else
    CHECK(tools[0].image.representations.count >= 2,
          @"default glyph has separate 1x and 2x bitmap representations");
#endif
    CGFloat placedWidth = 8.0;
    NSUInteger placedCount = 0;
    BOOL cellsFit = YES;
    for (NSView *view in palette.subviews) {
        if ([view isHidden] || ![view isKindOfClass:[NSControl class]]) continue;
        NSControl *control = (NSControl *)view;
        placedWidth += NSWidth(control.frame);
        placedCount++;
        if (NSWidth(control.frame) + 0.01 < [[control cell] cellSize].width) cellsFit = NO;
    }
#if defined(GNUSTEP)
    placedWidth += (placedCount - 1) * 2.0;
#else
    placedWidth += (placedCount - 1) * 3.0;
#endif
    CHECK(cellsFit, @"every visible control is at least as wide as its fitted cell");
    CHECK(Near(placedWidth, allToolsWidth), @"preferredSize sums fitted control widths and gaps (%g, %g)", placedWidth, allToolsWidth);
    NSButton *pen = tools[1];
    [palette performSelector:@selector(toolClicked:) withObject:pen];
    CHECK(overlay.tool == INKToolPen, @"clicking Pen picks the pen");
    [palette performSelector:@selector(toolClicked:) withObject:pen];
    CHECK(overlay.tool == INKToolNone, @"clicking the active tool again puts the ink away");
    overlay.tool = INKToolEraser;
    palette.frame = NSMakeRect(0, 0, 330, 43);
    CHECK(![tools[6] isHidden] && [[palette valueForKey:@"moreButton"] isHidden] == NO,
          @"at 330 the chosen tool stays visible and other tools move into More");
#if defined(GNUSTEP)
    CHECK(![[palette valueForKey:@"colorButton"] isHidden] && ![[palette valueForKey:@"sizeButton"] isHidden]
          && ![[palette valueForKey:@"undoButton"] isHidden] && ![[palette valueForKey:@"redoButton"] isHidden],
          @"at 330 colour, size and history remain visible beside the chosen tool and More");
#endif
    CHECK(Near(NSMidY(tools[6].frame), 21.0), @"controls centre in a 43-point row");
    palette.frame = NSMakeRect(0, 0, 280, 43);
    CHECK(![tools[6] isHidden] && ![[palette valueForKey:@"moreButton"] isHidden],
          @"at 280 the chosen last tool stays visible beside More");
    BOOL narrowCellsFit = YES;
    CGFloat narrowRightEdge = 0.0;
    for (NSView *view in palette.subviews) {
        if ([view isHidden] || ![view isKindOfClass:[NSControl class]]) continue;
        NSControl *control = (NSControl *)view;
        if (NSWidth(control.frame) + 0.01 < [[control cell] cellSize].width) narrowCellsFit = NO;
        narrowRightEdge = MAX(narrowRightEdge, NSMaxX(control.frame));
    }
    CHECK(narrowCellsFit && narrowRightEdge <= 280.0,
          @"280-point row keeps full controls on screen (right edge %g)", narrowRightEdge);
    overlay.tool = INKToolHighlighter;
    narrowRightEdge = 0.0;
    for (NSView *view in palette.subviews)
        if (![view isHidden]) narrowRightEdge = MAX(narrowRightEdge, NSMaxX(view.frame));
    CHECK(![tools[2] isHidden] && narrowRightEdge <= 280.0,
          @"280-point row keeps the longest chosen tool visible (right edge %g)", narrowRightEdge);
    overlay.tool = INKToolEraser;
    NSPopUpButton *more = [palette valueForKey:@"moreButton"];
    BOOL displacedToolIsInMore = NO;
    for (NSUInteger index = 0; index < tools.count; index++) {
        if ([tools[index] isHidden] && [more.menu itemWithTitle:[INKPalette titleForTool:(INKTool)tools[index].tag]])
            displacedToolIsInMore = YES;
    }
    CHECK(displacedToolIsInMore, @"More contains a tool displaced from the row");
#if defined(GNUSTEP)
    NSImage *moreImage = [[more cell] valueForKey:@"headerIcon"];
    NSMenuItem *moreHeader = (NSMenuItem *)[more itemAtIndex:0];
    NSImage *headerImageBeforeDraw = moreHeader.image;
    NSUInteger moreItemCount = more.numberOfItems;
    NSImage *moreDrawing = [[NSImage alloc] initWithSize:more.bounds.size];
    [moreDrawing lockFocus];
    [[more cell] drawWithFrame:more.bounds inView:more];
    [moreDrawing unlockFocus];
    CHECK(moreHeader == (NSMenuItem *)[more itemAtIndex:0]
          && moreHeader.image == headerImageBeforeDraw && moreHeader.image != moreImage
          && more.numberOfItems == moreItemCount,
          @"drawing More leaves the menu and its header unchanged");
#else
    NSImage *moreImage = ((NSMenuItem *)[more itemAtIndex:0]).image;
#endif
    CHECK(moreImage != nil && [more.toolTip isEqualToString:@"More tools"],
          @"More uses its symbolic icon with a full help name");
    NSButton *colors = [palette valueForKey:@"colorButton"];
    CHECK(colors.menu.itemArray.count == 8, @"six swatches plus colour well live in one menu");

    palette.overlay = nil;
    [palette setColor:[NSColor blueColor] forTool:INKToolPen];
    // The active colour appears on the pull-down header, even before an overlay is attached.
    overlay.tool = INKToolPen;
    palette.overlay = overlay;
    NSBitmapImageRep *colorRep = [[NSBitmapImageRep alloc] initWithData:[[colors image] TIFFRepresentation]];
    NSColor *swatchCenter = [colorRep colorAtX:8 y:8];
    CHECK(colorRep != nil && swatchCenter.blueComponent > 0.9 && swatchCenter.redComponent < 0.1,
          @"colour button image follows the selected colour (%@)", swatchCenter);
    palette.overlay = nil;
    [palette setSizePreset:INKPaletteSizeLarge forTool:INKToolPen];
    [palette setColor:[NSColor yellowColor] forTool:INKToolHighlighter];
    [palette setSizePreset:INKPaletteSizeExtraLarge forTool:INKToolHighlighter];
    overlay.tool = INKToolPen;
    palette.overlay = overlay;
    CHECK(overlay.lineWidth == 5.0 && [[palette colorForTool:INKToolPen] isEqual:[NSColor blueColor]],
          @"per-tool pen colour and width restore after nil overlay");
    overlay.tool = INKToolHighlighter;
    CHECK(overlay.highlighterWidth == 24.0 && [[palette colorForTool:INKToolHighlighter] isEqual:[NSColor yellowColor]],
          @"tool change restores highlighter colour and its separate size");
    [palette setSizePreset:INKPaletteSizeExtraLarge forTool:INKToolText];
    overlay.tool = INKToolText;
    CHECK(Near(overlay.font.pointSize, 32.0), @"fixed text size remains in world units");
    palette.textPointSizes = nil;
    palette.imageSize = NSMakeSize(1000, 1000);
    [palette setSizePreset:INKPaletteSizeMedium forTool:INKToolText];
    CHECK(Near(overlay.font.pointSize, 19.0), @"image-relative text size is opt-in");

    PaletteHost *host = [[PaletteHost alloc] init];
    palette.delegate = host;
    [palette setColor:[NSColor greenColor] forTool:INKToolPen];
    [palette setSizePreset:INKPaletteSizeSmall forTool:INKToolPen];
    CHECK(host.colorChanges == 0 && host.sizeChanges == 0, @"programmatic setters do not notify");
    NSMenuItem *swatch = [[NSMenuItem alloc] initWithTitle:@"red" action:nil keyEquivalent:@""];
    swatch.tag = 0;
    [palette performSelector:@selector(swatchChosen:) withObject:swatch];
    NSPopUpButton *sizes = [palette valueForKey:@"sizeButton"];
    [sizes selectItemAtIndex:2];
    [palette performSelector:@selector(sizeChosen:) withObject:sizes];
    CHECK(host.colorChanges == 1 && host.sizeChanges == 1, @"user colour and size actions notify once");

    NSButton *undoButton = [palette valueForKey:@"undoButton"];
    NSButton *redoButton = [palette valueForKey:@"redoButton"];
    CHECK(undoButton.image != nil && redoButton.image != nil && [undoButton.toolTip isEqualToString:@"Undo"],
          @"history buttons have symbolic arrows and full help names");
    NSMutableArray<NSImage *> *defaultIcons = [NSMutableArray array];
    for (NSButton *button in tools) if (button.image) [defaultIcons addObject:button.image];
    if (moreImage) [defaultIcons addObject:moreImage];
    if (undoButton.image) [defaultIcons addObject:undoButton.image];
    if (redoButton.image) [defaultIcons addObject:redoButton.image];
    BOOL allMasksPresent = defaultIcons.count == 10;
    for (NSImage *image in defaultIcons) {
        BOOL oneX = NO, twoX = NO, hasInk = NO;
        for (NSImageRep *representation in image.representations) {
            if (![representation isKindOfClass:[NSBitmapImageRep class]]) continue;
            NSBitmapImageRep *bitmap = (NSBitmapImageRep *)representation;
            if (bitmap.pixelsWide == 16 && bitmap.pixelsHigh == 16) {
                oneX = YES;
                for (NSInteger y = 0; y < 16 && !hasInk; y++)
                    for (NSInteger x = 0; x < 16 && !hasInk; x++)
                        hasInk = [bitmap colorAtX:x y:y].alphaComponent > 0.1;
            }
            if (bitmap.pixelsWide == 32 && bitmap.pixelsHigh == 32) twoX = YES;
        }
        if (!oneX || !twoX || !hasInk) allMasksPresent = NO;
    }
    CHECK(allMasksPresent, @"all ten default icons have nonblank 1x and 2x masks");
    host.allowUndo = NO;
    palette.undoTarget = host;
    CHECK(![undoButton isEnabled] && ![redoButton isEnabled], @"custom validating target can disable undo and redo");
    host.allowUndo = YES;
    [palette refresh];
    CHECK([undoButton isEnabled] && [redoButton isEnabled], @"custom validating target enables undo and redo");
    [palette performSelector:@selector(undoPressed:) withObject:nil];
    [palette performSelector:@selector(redoPressed:) withObject:nil];
    CHECK(host.undos == 1 && host.redos == 1, @"undo/redo actions reach the custom target");

    PalettePlainUndoTarget *plain = [[PalettePlainUndoTarget alloc] init];
    palette.undoTarget = plain;
    CHECK([undoButton isEnabled] && [redoButton isEnabled], @"non-validating target with actions stays enabled");

    NSUndoManager *manager = [[NSUndoManager alloc] init];
    palette.undoTarget = manager;
    CHECK(![undoButton isEnabled] && ![redoButton isEnabled], @"empty manager disables both actions");
    [manager beginUndoGrouping];
    [[manager prepareWithInvocationTarget:host] mark:nil];
    [manager endUndoGrouping];
    CHECK([undoButton isEnabled], @"manager target observes closed undo group and uses canUndo");
    CHECK(Near([INKPalette textPointSizeForPreset:INKPaletteSizeMedium imageSize:NSMakeSize(1000, 1000)], 19.0),
          @"opt-in ScreenshotTool image-relative text value");

    __block NSInteger iconRequests = 0;
    NSImage *hostPenIcon = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    palette.iconForTool = ^NSImage *(INKTool tool) { iconRequests++; return tool == INKToolPen ? hostPenIcon : nil; };
    NSArray<NSButton *> *hostIconButtons = [palette valueForKey:@"toolButtons"];
    CHECK(iconRequests == 7 && hostIconButtons[1].image == hostPenIcon && [hostIconButtons[1].toolTip isEqualToString:@"Pen"],
          @"host icon overrides the default while names remain available to assistive help");
    palette.tools = @[@(INKToolSelect), @(INKToolPen)];
    CHECK([[palette valueForKey:@"toolButtons"] count] == 2 && [palette preferredSize].width < allToolsWidth,
          @"host can choose its ordered tool subset");
    INKOverlayView *replacement = MakeOverlay();
    replacement.tool = INKToolPen;
    palette.overlay = replacement;
    overlay.tool = INKToolEraser;
    CHECK(palette.overlay == replacement && [palette colorForTool:INKToolPen] != nil,
          @"replacing overlay leaves no stale state or crash");
    palette.undoTarget = nil;
    replacement.inkLayer = [[INKLayer alloc] init];
    NSUndoManager *newLayerUndo = [[NSUndoManager alloc] init];
    replacement.inkLayer.undoManager = newLayerUndo;
    [palette refresh];
    [newLayerUndo beginUndoGrouping];
    [[newLayerUndo prepareWithInvocationTarget:host] mark:nil];
    [newLayerUndo endUndoGrouping];
    CHECK([undoButton isEnabled], @"refresh rebinds fallback undo after a host replaces inkLayer");
}

/// Undo pressed within half a second of an arrow key takes back that move, not the step before it.
static void TestPaletteUndoTakesBackANudge(void) {
    INKOverlayView *overlay = MakeOverlay();
    NSUndoManager *undo = [[NSUndoManager alloc] init]; // groups by event, as a window's does
    [gKeepAlive addObject:undo];
    overlay.inkLayer.undoManager = undo;
    INKPalette *palette = [[INKPalette alloc] initWithFrame:NSMakeRect(0, 0, 900, 44)];
    palette.overlay = overlay;
    INKStroke *stroke = [[INKStroke alloc] initWithType:INKStrokeTypePen color:Red() lineWidth:3.0];
    [stroke addPoint:NSMakePoint(10, 10)];
    [stroke addPoint:NSMakePoint(40, 40)];
    [overlay.inkLayer addItem:stroke actionName:@"Pen"];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]; // closes that event's group
    while (undo.groupingLevel > 0) [undo endUndoGrouping];
    NSRect before = [stroke bounds];
    overlay.tool = INKToolSelect;
    [overlay selectItems:@[stroke]];
    [overlay nudgeSelectionByViewDelta:NSMakePoint(10, 0)];
    [palette performSelector:@selector(undoPressed:) withObject:nil];
    CHECK(overlay.inkLayer.items.count == 1, @"the stroke is still there (%lu)", (unsigned long)overlay.inkLayer.items.count);
    CHECK(NSEqualRects([stroke bounds], before), @"back where it was %@", NSStringFromRect([stroke bounds]));
    CHECK(undo.canRedo && undo.canUndo, @"the move can be redone, and the stroke still undone");
}

/// Runs one test; an exception fails it and the run carries on (GNUstep would otherwise put up
/// a modal panel and hang a headless run).
static void RunTest(const char *name, void (*test)(void)) {
    const char *only = getenv("INK_TEST_ONLY");
    if (only && strcmp(only, name) != 0) return;
    @try {
        test();
    } @catch (NSException *exception) {
        gChecks++;
        gFailures++;
        fprintf(stderr, "FAIL %s: exception %s: %s\n", name, exception.name.UTF8String, exception.reason.UTF8String);
    }
}

#define RUN(test) RunTest(#test, test)

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        RUN(TestColors);
        RUN(TestStrokeRoundTrip);
        RUN(TestStrokeRejectsBadInput);
        RUN(TestStrokeHitTesting);
        RUN(TestText);
        RUN(TestLayerSavedForm);
        RUN(TestLayerUndo);
        RUN(TestOverlayCamera);
        RUN(TestOverlayPassThrough);
        RUN(TestOverlayDrawing);
        RUN(TestHostStrokeHooks);
        RUN(TestDragReadsLastPointWithoutSnapshot);
        RUN(TestLiveStrokeRedrawsOnlyItsArea);
        RUN(TestOverlayEraseSelectMove);
        RUN(TestOverlayText);
        RUN(TestOverlayRendering);
#if defined(GNUSTEP)
        RUN(TestPaletteChosenTool);
#endif
        RUN(TestPalette);
        RUN(TestPaletteUndoTakesBackANudge);
#if defined(GNUSTEP)
        RUN(TestPaletteMeasuresWithoutPopUps);
        RUN(TestPaletteMeasuresEachControlOnce);
#endif
        RUN(TestDeviceRGBColor);
        RUN(TestCameraMovesMidStroke);
        RUN(TestTextEditingFollowsCamera);
        RUN(TestFixedWidthLabels);
        RUN(TestEraserAtScales);
        RUN(TestSelectAtHighZoom);
        RUN(TestScreenshotToolStrokeForm);
        RUN(TestNudgeAndSelectAll);
        RUN(TestCopyPaste);
        RUN(TestPasteLeavesOlderInkAlone);
        RUN(TestLabelCopiesKeepTheirBox);
        RUN(TestInfiniteNumbersAreRefused);
        RUN(TestScreenshotToolProject);
        RUN(TestScreenshotToolProjectRoundTrip);
        RUN(TestPreservedItems);
        RUN(TestRegisteredScreenshotToolSteps);
        RUN(TestCalloutPointers);
        RUN(TestOverlayPointers);
        RUN(TestCustomItemKinds);
        RUN(TestUnflippedExport);
        RUN(TestScreenshotToolDrawingParity);
        RUN(TestScreenshotToolWrappedLabel);
        RUN(TestAccessibility);
        RUN(TestHostActionNames);
        RUN(TestStepItemExample);
        RUN(TestRedactItemExample);
        RUN(TestSpeedWithManyItems);
        RUN(TestTextEditingHooks);
        printf("%ld checks, %ld failed\n", (long)gChecks, (long)gFailures);
    }
    return gFailures == 0 ? 0 : 1;
}
