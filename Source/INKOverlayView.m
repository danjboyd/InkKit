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
#import "INKOverlayView.h"
#import "INKSupport.h"

/// How near (in screen points) a press must be to an item to hit it.
NSString * const INKOverlayToolDidChangeNotification = @"INKOverlayToolDidChangeNotification";

NSString * const INKPasteboardType = @"com.github.danjboyd.InkKit.items";

/// The last ink copied in this process, and how many times it has been pasted since.
static NSArray *INKCopiedItems = nil;
static NSInteger INKPasteCount = 0;
/// YES when that copy also reached a pasteboard, which then says whether it's still the latest.
static BOOL INKCopyReachedPasteboard = NO;

static const CGFloat INKHitSlop = 5.0;
/// Arrows and rectangles shorter than this on screen are dropped as stray clicks.
static const CGFloat INKMinimumShapeLength = 3.0;
/// Arrow-key nudges this close together are one undo step.
static const NSTimeInterval INKNudgeBurstInterval = 0.5;

#if !GNUSTEP
/// One ink item as VoiceOver sees it: its description, where it is on screen, and a press that
/// selects it. (GNUstep has no NSAccessibilityElement.)
@interface INKAccessibilityItem : NSAccessibilityElement
@property (nonatomic, weak) INKOverlayView *overlay;
@property (nonatomic, weak) id<INKItem> item;
@end
#endif

@interface INKOverlayView () <NSTextViewDelegate>
@property (nonatomic, assign, readwrite) NSPoint worldOffset;
@property (nonatomic, assign, readwrite) CGFloat scale;
@property (nonatomic, strong) NSMutableArray<id<INKItem>> *selection;
/// The stroke being drawn, not yet in the layer.
@property (nonatomic, strong, nullable) INKStroke *liveStroke;
/// Items the eraser has passed over this drag; removed on release.
@property (nonatomic, strong) NSMutableArray<id<INKItem>> *pendingErase;
@property (nonatomic, assign) NSPoint lastEraserPoint;
/// The selection's move so far this drag (world), applied on release.
@property (nonatomic, assign) BOOL movingSelection;
@property (nonatomic, assign) NSPoint moveStart;
@property (nonatomic, assign) NSPoint moveDelta;
/// A pointer tip being dragged: the label, and the copy drawn in its place until release.
@property (nonatomic, strong, nullable) INKText *pointerOriginal;
@property (nonatomic, strong, nullable) INKText *pointerEdit;
/// YES while arrow-key nudges are gathering in moveDelta.
@property (nonatomic, assign) BOOL nudging;
/// Text editing: the field, and the label being edited (nil for a new one) and its origin.
@property (nonatomic, strong, nullable) NSTextView *editor;
@property (nonatomic, strong, nullable) INKText *editedText;
@property (nonatomic, assign) NSPoint editOrigin;
@property (nonatomic, assign) BOOL committingText;
/// The host restyled the label while it was being typed.
@property (nonatomic, assign) BOOL editRestyled;
#if !GNUSTEP
/// One accessibility element per item, kept while the item lives so VoiceOver's focus stays put.
@property (nonatomic, strong) NSMapTable *accessibilityItems;
- (NSRect)screenRectForItem:(id<INKItem>)item;
#endif
@end

@implementation INKOverlayView

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _inkLayer = [[INKLayer alloc] init];
        _scale = 1.0;
        _worldOffset = NSZeroPoint;
        _color = [NSColor colorWithDeviceRed:0.85 green:0.15 blue:0.15 alpha:1.0];
        _highlighterColor = [NSColor colorWithDeviceRed:1.0 green:0.85 blue:0.0 alpha:1.0];
        _lineWidth = 3.0;
        _highlighterWidth = 14.0;
        _font = [NSFont systemFontOfSize:18.0];
        _textStyle = INKTextStylePlain;
        _textAlignment = NSTextAlignmentLeft;
        _selection = [[NSMutableArray alloc] init];
        _pendingErase = [[NSMutableArray alloc] init];
        _usesPasteboard = YES;
        [self observeLayer:_inkLayer];
    }
    return self;
}

- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)isFlipped {
    return YES;
}

- (BOOL)isOpaque {
    return NO;
}

#pragma mark Layer and camera

- (void)observeLayer:(INKLayer *)layer {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:INKLayerDidChangeNotification object:nil];
    if (layer) {
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(layerDidChange:)
                                                     name:INKLayerDidChangeNotification
                                                   object:layer];
    }
}

- (void)setInkLayer:(INKLayer *)inkLayer {
    if (inkLayer == _inkLayer) {
        return;
    }
    [self endTextEditing];
    [self commitNudge];
    _inkLayer = inkLayer ?: [[INKLayer alloc] init];
    [self observeLayer:_inkLayer];
    [self.selection removeAllObjects];
    [self setNeedsDisplay:YES];
    [self selectionDidChange];
}

- (void)layerDidChange:(NSNotification *)notification {
    // Undo can take selected items away.
    NSArray *items = self.inkLayer.items;
    NSUInteger before = self.selection.count;
    NSMutableArray *kept = [[NSMutableArray alloc] init];
    for (id<INKItem> item in self.selection) {
        if ([items indexOfObjectIdenticalTo:item] != NSNotFound) {
            [kept addObject:item];
        }
    }
    self.selection = kept;
    if (kept.count != before) {
        [self selectionDidChange];
    }
    [self setNeedsDisplay:YES];
}

- (void)setWorldOffset:(NSPoint)worldOffset scale:(CGFloat)scale {
    self.worldOffset = worldOffset;
    self.scale = scale > 0.0 ? scale : 1.0;
    [self placeEditor];
    [self setNeedsDisplay:YES];
}

- (NSPoint)worldPointForViewPoint:(NSPoint)point {
    return NSMakePoint(point.x / self.scale + self.worldOffset.x, point.y / self.scale + self.worldOffset.y);
}

- (NSPoint)viewPointForWorldPoint:(NSPoint)point {
    return NSMakePoint((point.x - self.worldOffset.x) * self.scale, (point.y - self.worldOffset.y) * self.scale);
}

- (NSRect)viewRectForWorldRect:(NSRect)rect {
    NSPoint origin = [self viewPointForWorldPoint:rect.origin];
    return NSMakeRect(origin.x, origin.y, rect.size.width * self.scale, rect.size.height * self.scale);
}

- (NSRect)worldRectForViewRect:(NSRect)rect {
    NSPoint origin = [self worldPointForViewPoint:rect.origin];
    return NSMakeRect(origin.x, origin.y, rect.size.width / self.scale, rect.size.height / self.scale);
}

#pragma mark Tool

- (void)setTool:(INKTool)tool {
    if (tool == _tool) {
        return;
    }
    [self endTextEditing];
    [self commitNudge];
    [self abandonGesture];
    _tool = tool;
    if (tool != INKToolSelect && self.selection.count > 0) {
        [self.selection removeAllObjects];
        [self selectionDidChange];
    }
    NSWindow *window = self.window;
    if (tool == INKToolNone) {
        if (window.firstResponder == self) {
            [window makeFirstResponder:(self.returnResponder ?: self.superview)];
        }
    } else if (window && window.firstResponder != self) {
        [window makeFirstResponder:self];
    }
    [window invalidateCursorRectsForView:self];
    [self setNeedsDisplay:YES];
    id<INKOverlayViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(inkOverlay:didChangeTool:)]) {
        [delegate inkOverlay:self didChangeTool:tool];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:INKOverlayToolDidChangeNotification object:self];
}

- (void)abandonGesture {
    self.liveStroke = nil;
    self.pointerOriginal = nil;
    self.pointerEdit = nil;
    [self.pendingErase removeAllObjects];
    self.movingSelection = NO;
    self.moveDelta = NSZeroPoint;
}

- (void)cancelInk {
    [self endTextEditing];
    [self commitNudge];
    [self abandonGesture];
    self.tool = INKToolNone;
}

#pragma mark Selection

- (NSArray<id<INKItem>> *)selectedItems {
    return [self.selection copy];
}

- (void)selectItems:(NSArray<id<INKItem>> *)items {
    [self commitNudge];
    NSArray *all = self.inkLayer.items;
    NSMutableArray *chosen = [[NSMutableArray alloc] init];
    for (id<INKItem> item in items) {
        if ([all indexOfObjectIdenticalTo:item] != NSNotFound && [chosen indexOfObjectIdenticalTo:item] == NSNotFound) {
            [chosen addObject:item];
        }
    }
    self.selection = chosen;
    [self setNeedsDisplay:YES];
    [self selectionDidChange];
}

- (void)selectionDidChange {
    id<INKOverlayViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(inkOverlayDidChangeSelection:)]) {
        [delegate inkOverlayDidChangeSelection:self];
    }
}

- (void)deleteSelection {
    if (self.selection.count == 0) {
        return;
    }
    [self commitNudge];
    NSArray *items = [self.selection copy];
    [self.selection removeAllObjects];
    [self.inkLayer removeItems:items actionName:[self actionName:@"Delete" items:items]];
    [self selectionDidChange];
}

- (IBAction)selectAll:(id)sender {
    if (self.tool != INKToolSelect) {
        self.tool = INKToolSelect;
    }
    NSMutableArray *selectable = [[NSMutableArray alloc] init];
    for (id<INKItem> item in self.inkLayer.items) {
        if (![(NSObject *)item isKindOfClass:[INKPreservedItem class]]) {
            [selectable addObject:item];
        }
    }
    [self selectItems:selectable];
}

- (void)nudgeSelectionByViewDelta:(NSPoint)delta {
    if (self.selection.count == 0 || (self.movingSelection && !self.nudging)) {
        return;
    }
    self.nudging = YES;
    self.movingSelection = YES;
    self.moveDelta = NSMakePoint(self.moveDelta.x + delta.x / self.scale, self.moveDelta.y + delta.y / self.scale);
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(commitNudge) object:nil];
    [self performSelector:@selector(commitNudge) withObject:nil afterDelay:INKNudgeBurstInterval];
    [self setNeedsDisplay:YES];
}

- (void)commitNudge {
    if (!self.nudging) {
        return;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(commitNudge) object:nil];
    NSPoint delta = self.moveDelta;
    self.nudging = NO;
    self.movingSelection = NO;
    self.moveDelta = NSZeroPoint;
    if (delta.x != 0.0 || delta.y != 0.0) {
        [self.inkLayer moveItems:[self.selection copy] by:delta actionName:[self actionName:@"Move" items:[self.selection copy]]];
    }
    [self setNeedsDisplay:YES];
}

#pragma mark Callout pointers

- (void)setPointer:(BOOL)on forText:(INKText *)text {
    if (!text || text.hasPointer == on || [self.inkLayer.items indexOfObjectIdenticalTo:text] == NSNotFound) {
        return;
    }
    [self commitNudge];
    INKText *changed = [text copy];
    changed.hasPointer = on;
    if (on) {
        NSRect box = [changed decoratedTextBounds];
        NSRect shown = NSInsetRect([self worldRectForViewRect:self.bounds], 12.0 / self.scale, 12.0 / self.scale);
        NSPoint target = NSMakePoint(NSMinX(box) - 40.0, NSMaxY(box) + 50.0);
        if (!NSIsEmptyRect(shown)) {
            target.x = MAX(NSMinX(shown), MIN(target.x, NSMaxX(shown)));
            target.y = MAX(NSMinY(shown), MIN(target.y, NSMaxY(shown)));
        }
        if (NSPointInRect(target, NSInsetRect(box, -4.0, -4.0))) {
            target = NSMakePoint(NSMaxX(box) + 50.0, NSMaxY(box) + 50.0);
        }
        changed.pointerTarget = target;
    }
    BOOL wasSelected = [self isSelected:text];
    [self.inkLayer replaceItem:text withItem:changed actionName:(on ? @"Add Pointer" : @"Remove Pointer")];
    // The layer's change notification has dropped the old label from the selection.
    if (wasSelected && ![self isSelected:changed]) {
        [self.selection addObject:changed];
        [self selectionDidChange];
    }
    [self setNeedsDisplay:YES];
}

/// A selected label whose pointer tip is under view point, or nil.
- (INKText *)pointerTipAtViewPoint:(NSPoint)point {
    for (id<INKItem> item in self.selection) {
        if (![(NSObject *)item isKindOfClass:[INKText class]] || !((INKText *)item).hasPointer) {
            continue;
        }
        NSPoint tip = [self viewPointForWorldPoint:((INKText *)item).pointerTarget];
        if (hypot(tip.x - point.x, tip.y - point.y) <= INKHitSlop + 3.0) {
            return (INKText *)item;
        }
    }
    return nil;
}

#pragma mark Copy and paste

- (NSPasteboard *)pasteboard {
    if (!_pasteboard) {
        _pasteboard = [NSPasteboard generalPasteboard];
    }
    return _pasteboard;
}

- (IBAction)copy:(id)sender {
    [self commitNudge];
    if (self.selection.count == 0) {
        return;
    }
    NSMutableArray *plists = [[NSMutableArray alloc] init];
    for (id<INKItem> item in self.inkLayer.items) { // layer order, so a paste keeps the stacking
        if ([self isSelected:item]) {
            [plists addObject:[item plistRepresentation]];
        }
    }
    INKCopiedItems = [plists copy];
    INKPasteCount = 0;
    INKCopyReachedPasteboard = NO;
    @try {
        if (!self.usesPasteboard) {
            return;
        }
        NSPasteboard *pasteboard = self.pasteboard;
        [pasteboard declareTypes:@[INKPasteboardType] owner:nil];
        INKCopyReachedPasteboard = [pasteboard setPropertyList:plists forType:INKPasteboardType];
    } @catch (NSException *exception) {
        // No pasteboard server: the in-process copy still pastes here.
    }
}

/// The ink kept in the process, or nil when something else has been copied since.
- (NSArray *)inkCopiedInProcess {
    if (self.usesPasteboard && INKCopyReachedPasteboard) {
        @try {
            NSPasteboard *pasteboard = self.pasteboard;
            if (pasteboard.types.count > 0 && ![pasteboard availableTypeFromArray:@[INKPasteboardType]]) {
                return nil;
            }
        } @catch (NSException *exception) {
            // No pasteboard server any more: the in-process copy is all there is.
        }
    }
    return INKCopiedItems;
}

- (IBAction)cut:(id)sender {
    if (self.selection.count == 0) {
        return;
    }
    [self copy:sender];
    NSArray *items = [self.selection copy];
    [self.selection removeAllObjects];
    [self.inkLayer removeItems:items actionName:[self actionName:@"Cut" items:items]];
    [self selectionDidChange];
}

- (IBAction)paste:(id)sender {
    [self endTextEditing];
    [self commitNudge];
    NSArray *plists = nil;
    @try {
        id stored = self.usesPasteboard ? [self.pasteboard propertyListForType:INKPasteboardType] : nil;
        if ([stored isKindOfClass:[NSArray class]]) {
            plists = stored;
        }
    } @catch (NSException *exception) {
        plists = nil;
    }
    if (!plists) {
        plists = [self inkCopiedInProcess];
    }
    if (!plists) {
        return;
    }
    if (![plists isEqual:INKCopiedItems]) {
        // Ink copied by another process (or another InkKit): start its offsets afresh.
        INKCopiedItems = [plists copy];
        INKPasteCount = 0;
    }
    NSMutableArray *items = [[NSMutableArray alloc] init];
    for (id plist in plists) {
        id<INKItem> item = [plist isKindOfClass:[NSDictionary class]] ? [INKLayer itemWithPlistRepresentation:plist] : nil;
        if (item) {
            [items addObject:item];
        }
    }
    if (items.count == 0) {
        return;
    }
    INKPasteCount++;
    CGFloat offset = 10.0 * INKPasteCount / self.scale;
    for (id<INKItem> item in items) {
        [item translateBy:NSMakePoint(offset, offset)];
    }
    [self.inkLayer addItems:items actionName:[self actionName:@"Paste" items:items]];
    if (self.tool != INKToolSelect) {
        self.tool = INKToolSelect;
    }
    [self selectItems:items];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    SEL action = item.action;
    if (action == @selector(copy:) || action == @selector(cut:)) {
        return self.selection.count > 0;
    }
    if (action == @selector(paste:)) {
        return [self inkCopiedInProcess].count > 0 ||
               (self.usesPasteboard && [self.pasteboard availableTypeFromArray:@[INKPasteboardType]] != nil);
    }
    if (action == @selector(selectAll:)) {
        return self.inkLayer.items.count > 0;
    }
    return YES;
}

- (BOOL)isSelected:(id<INKItem>)item {
    return [self.selection indexOfObjectIdenticalTo:item] != NSNotFound;
}

#pragma mark Events

- (NSView *)hitTest:(NSPoint)point {
    if (self.isHidden) {
        return nil;
    }
    NSView *hit = [super hitTest:point];
    if (hit && self.editor && (hit == self.editor || [hit isDescendantOf:self.editor])) {
        return hit;
    }
    if (self.tool == INKToolNone) {
        return nil;
    }
    if (hit != self) {
        return hit;
    }
    if (self.tool == INKToolSelect) {
        // Only ink: clicks elsewhere reach the canvas.
        NSPoint local = [self convertPoint:point fromView:self.superview];
        return ([self itemAtViewPoint:local] || [self pointerTipAtViewPoint:local]) ? self : nil;
    }
    return self;
}

- (id<INKItem>)itemAtViewPoint:(NSPoint)point {
    NSPoint world = [self worldPointForViewPoint:point];
    CGFloat tolerance = INKHitSlop / self.scale;
    for (id<INKItem> item in [self.inkLayer.items reverseObjectEnumerator]) {
        if (item == (id<INKItem>)self.editedText) {
            continue;
        }
        if ([item containsPoint:world tolerance:tolerance]) {
            return item;
        }
    }
    return nil;
}

- (BOOL)acceptsFirstResponder {
    return self.tool != INKToolNone;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.tool != INKToolNone && self.window.firstResponder != self && !self.editor) {
        [self.window makeFirstResponder:self];
    }
    [self pressAtViewPoint:point clickCount:event.clickCount shift:(event.modifierFlags & NSEventModifierFlagShift) != 0];
}

- (void)mouseDragged:(NSEvent *)event {
    [self dragToViewPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseUp:(NSEvent *)event {
    [self releaseAtViewPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)keyDown:(NSEvent *)event {
    NSString *characters = event.charactersIgnoringModifiers;
    unichar key = characters.length > 0 ? [characters characterAtIndex:0] : 0;
    NSEventModifierFlags flags = event.modifierFlags;
    if (key == 0x1b) {
        [self cancelInk];
        return;
    }
    if (self.tool == INKToolSelect) {
        if (flags & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) {
            switch (key) {
                case 'a': case 'A': [self selectAll:nil]; return;
                case 'c': case 'C': [self copy:nil]; return;
                case 'x': case 'X': [self cut:nil]; return;
                case 'v': case 'V': [self paste:nil]; return;
                default: break;
            }
        }
        if (self.selection.count > 0) {
            CGFloat step = (flags & NSEventModifierFlagShift) ? 10.0 : 1.0;
            NSPoint delta = NSZeroPoint;
            switch (key) {
                case NSLeftArrowFunctionKey: delta.x = -step; break;
                case NSRightArrowFunctionKey: delta.x = step; break;
                case NSUpArrowFunctionKey: delta.y = -step; break;   // flipped: up is -y
                case NSDownArrowFunctionKey: delta.y = step; break;
                default: break;
            }
            if (delta.x != 0.0 || delta.y != 0.0) {
                [self nudgeSelectionByViewDelta:delta];
                return;
            }
        }
    }
    [self commitNudge];
    if ((key == NSDeleteCharacter || key == NSBackspaceCharacter || key == NSDeleteFunctionKey) && self.selection.count > 0) {
        [self deleteSelection];
        return;
    }
    [super keyDown:event];
}

- (void)cancelOperation:(id)sender {
    [self cancelInk];
}

- (void)resetCursorRects {
    NSCursor *cursor = nil;
    switch (self.tool) {
        case INKToolPen:
        case INKToolHighlighter:
        case INKToolArrow:
        case INKToolRectangle:
        case INKToolEraser:
            cursor = [NSCursor crosshairCursor];
            break;
        case INKToolText:
            cursor = [NSCursor IBeamCursor];
            break;
        default:
            break;
    }
    if (cursor) {
        [self addCursorRect:self.visibleRect cursor:cursor];
    }
}

#pragma mark Gestures

- (void)pressAtViewPoint:(NSPoint)point clickCount:(NSInteger)clickCount shift:(BOOL)shift {
    NSPoint world = [self worldPointForViewPoint:point];
    if (self.editor) {
        // A click away from the label being typed finishes it, and does nothing else.
        [self endTextEditing];
        return;
    }
    [self commitNudge];
    [self abandonGesture];
    switch (self.tool) {
        case INKToolPen:
        case INKToolHighlighter: {
            BOOL pen = self.tool == INKToolPen;
            id<INKOverlayViewDelegate> delegate = self.delegate;
            INKStroke *stroke = [delegate respondsToSelector:@selector(inkOverlay:strokeForTool:)]
                ? [delegate inkOverlay:self strokeForTool:self.tool] : nil;
            self.liveStroke = stroke ?: [[INKStroke alloc] initWithType:(pen ? INKStrokeTypePen : INKStrokeTypeHighlighter)
                                                               color:(pen ? self.color : self.highlighterColor)
                                                           lineWidth:(pen ? self.lineWidth : self.highlighterWidth)];
            [self.liveStroke addPoint:world];
            break;
        }
        case INKToolArrow:
        case INKToolRectangle: {
            id<INKOverlayViewDelegate> delegate = self.delegate;
            INKStroke *stroke = [delegate respondsToSelector:@selector(inkOverlay:strokeForTool:)]
                ? [delegate inkOverlay:self strokeForTool:self.tool] : nil;
            self.liveStroke = stroke ?: [[INKStroke alloc] initWithType:(self.tool == INKToolArrow ? INKStrokeTypeArrow : INKStrokeTypeRectangle)
                                                               color:self.color
                                                           lineWidth:self.lineWidth];
            self.liveStroke.outlined = self.outlinesShapes;
            [self.liveStroke setStartPoint:world endPoint:world];
            break;
        }
        case INKToolEraser:
            self.lastEraserPoint = point;
            [self eraseAtViewPoint:point];
            break;
        case INKToolText: {
            id<INKItem> item = [self itemAtViewPoint:point];
            if ([(NSObject *)item isKindOfClass:[INKText class]]) {
                [self beginEditingText:(INKText *)item atWorldPoint:((INKText *)item).origin];
            } else {
                [self beginEditingText:nil atWorldPoint:world];
            }
            return;
        }
        case INKToolSelect: {
            INKText *tipped = shift ? nil : [self pointerTipAtViewPoint:point];
            if (tipped) {
                self.pointerOriginal = tipped;
                self.pointerEdit = [tipped copy];
                break;
            }
            id<INKItem> item = [self itemAtViewPoint:point];
            if (!item) {
                if (!shift && self.selection.count > 0) {
                    [self.selection removeAllObjects];
                    [self selectionDidChange];
                }
                break;
            }
            if (clickCount >= 2 && [(NSObject *)item isKindOfClass:[INKText class]]) {
                [self beginEditingText:(INKText *)item atWorldPoint:((INKText *)item).origin];
                return;
            }
            if (shift) {
                if ([self isSelected:item]) {
                    [self.selection removeObjectIdenticalTo:item];
                } else {
                    [self.selection addObject:item];
                }
                [self selectionDidChange];
            } else if (![self isSelected:item]) {
                self.selection = [NSMutableArray arrayWithObject:item];
                [self selectionDidChange];
            }
            if ([self isSelected:item]) {
                self.movingSelection = YES;
                self.moveStart = world;
                self.moveDelta = NSZeroPoint;
            }
            break;
        }
        case INKToolNone:
            break;
    }
    [self setNeedsDisplay:YES];
}

- (void)dragToViewPoint:(NSPoint)point {
    NSPoint world = [self worldPointForViewPoint:point];
    if (self.liveStroke) {
        // Redraw only what the stroke covers, before and after; a long drag over a large canvas
        // would otherwise repaint the whole view, and the host's canvas under it, on every event.
        INKStroke *stroke = self.liveStroke;
        NSRect dirty;
        if ([stroke isShape]) {
            NSRect before = [stroke bounds];
            [stroke setEndPoint:world];
            dirty = NSUnionRect(before, [stroke bounds]);
        } else {
            NSPoint last = [[stroke points].lastObject pointValue];
            [stroke addPoint:world];
            CGFloat pad = MAX(stroke.lineWidth, 1.0) * 0.5;
            dirty = NSInsetRect(NSMakeRect(MIN(last.x, world.x), MIN(last.y, world.y),
                                           fabs(world.x - last.x), fabs(world.y - last.y)), -pad, -pad);
        }
        [self setNeedsDisplayInRect:NSInsetRect(NSIntegralRect([self viewRectForWorldRect:dirty]), -2.0, -2.0)];
        return;
    } else if (self.tool == INKToolEraser) {
        // Sample the path between events so a quick drag doesn't skip thin strokes.
        NSPoint from = self.lastEraserPoint;
        CGFloat distance = hypot(point.x - from.x, point.y - from.y);
        NSInteger steps = MAX(1, (NSInteger)ceil(distance / 3.0));
        for (NSInteger step = 1; step <= steps; step++) {
            CGFloat t = (CGFloat)step / (CGFloat)steps;
            [self eraseAtViewPoint:NSMakePoint(from.x + (point.x - from.x) * t, from.y + (point.y - from.y) * t)];
        }
        self.lastEraserPoint = point;
    } else if (self.pointerEdit) {
        self.pointerEdit.pointerTarget = world;
    } else if (self.movingSelection && !self.nudging) {
        self.moveDelta = NSMakePoint(world.x - self.moveStart.x, world.y - self.moveStart.y);
    }
    [self setNeedsDisplay:YES];
}

- (void)releaseAtViewPoint:(NSPoint)point {
    [self dragToViewPoint:point];
    INKStroke *stroke = self.liveStroke;
    if (stroke) {
        self.liveStroke = nil;
        BOOL keep = YES;
        if ([stroke isShape]) {
            NSArray<NSValue *> *points = [stroke points];
            NSPoint a = [self viewPointForWorldPoint:points.firstObject.pointValue];
            NSPoint b = [self viewPointForWorldPoint:points.lastObject.pointValue];
            keep = hypot(b.x - a.x, b.y - a.y) >= INKMinimumShapeLength;
        }
        if (keep) {
            id<INKOverlayViewDelegate> delegate = self.delegate;
            BOOL commit = ![delegate respondsToSelector:@selector(inkOverlay:shouldCommitStroke:)] ||
                          [delegate inkOverlay:self shouldCommitStroke:stroke];
            if (commit) {
                [self.inkLayer addItem:stroke actionName:[self actionName:[self actionNameForStroke:stroke] items:@[stroke]]];
            } else {
                // The host keeps it; the overlay stops drawing it as the live stroke.
                [self setNeedsDisplayInRect:NSInsetRect(NSIntegralRect([self viewRectForWorldRect:[stroke bounds]]), -2.0, -2.0)];
            }
        }
    } else if (self.tool == INKToolEraser && self.pendingErase.count > 0) {
        NSArray *erased = [self.pendingErase copy];
        [self.pendingErase removeAllObjects];
        [self.inkLayer removeItems:erased actionName:[self actionName:@"Erase" items:erased]];
    } else if (self.pointerEdit) {
        INKText *original = self.pointerOriginal, *edited = self.pointerEdit;
        self.pointerOriginal = nil;
        self.pointerEdit = nil;
        if (!NSEqualPoints(original.pointerTarget, edited.pointerTarget)) {
            BOOL wasSelected = [self isSelected:original];
            [self.inkLayer replaceItem:original withItem:edited actionName:[self actionName:@"Move Pointer" items:@[original]]];
            if (wasSelected && ![self isSelected:edited]) {
                [self.selection addObject:edited];
                [self selectionDidChange];
            }
        }
    } else if (self.movingSelection && !self.nudging) {
        NSPoint delta = self.moveDelta;
        self.movingSelection = NO;
        self.moveDelta = NSZeroPoint;
        [self.inkLayer moveItems:[self.selection copy] by:delta actionName:[self actionName:@"Move" items:[self.selection copy]]];
    }
    [self setNeedsDisplay:YES];
}

/// The host's name for a change, through the delegate, or InkKit's.
- (NSString *)actionName:(NSString *)name items:(NSArray<id<INKItem>> *)items {
    id<INKOverlayViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(inkOverlay:actionNameForChange:items:)]) {
        NSString *hosts = [delegate inkOverlay:self actionNameForChange:name items:items];
        if (hosts.length) {
            return hosts;
        }
    }
    return name;
}

- (NSString *)actionNameForStroke:(INKStroke *)stroke {
    switch (stroke.type) {
        case INKStrokeTypeHighlighter:
            return @"Highlighter";
        case INKStrokeTypeArrow:
            return @"Arrow";
        case INKStrokeTypeRectangle:
            return @"Rectangle";
        default:
            return @"Pen";
    }
}

- (void)eraseAtViewPoint:(NSPoint)point {
    NSPoint world = [self worldPointForViewPoint:point];
    CGFloat tolerance = INKHitSlop / self.scale;
    for (id<INKItem> item in [self.inkLayer.items reverseObjectEnumerator]) {
        if ([self.pendingErase indexOfObjectIdenticalTo:item] == NSNotFound && [item containsPoint:world tolerance:tolerance]) {
            [self.pendingErase addObject:item];
        }
    }
}

#pragma mark Text editing

- (NSTextView *)textEditor {
    return self.editor;
}

- (void)setFont:(NSFont *)font {
    _font = font ?: [NSFont systemFontOfSize:18.0];
    [self restyleEditor];
}

- (void)setColor:(NSColor *)color {
    _color = [color copy] ?: [NSColor blackColor];
    [self restyleEditor];
}

- (void)setTextStyle:(INKTextStyle)textStyle {
    _textStyle = textStyle;
    [self restyleEditor];
}

- (void)setTextAlignment:(NSTextAlignment)textAlignment {
    _textAlignment = textAlignment;
    [self restyleEditor];
}

/// While typing: the field takes the overlay's current text settings, and so will the label.
- (void)restyleEditor {
    NSTextView *editor = self.editor;
    if (!editor) {
        return;
    }
    self.editRestyled = YES;
    INKText *preview = [self styledCopyOf:self.editedText];
    editor.font = INKFontWithSize(self.font, MAX(1.0, self.font.pointSize * self.scale));
    editor.textColor = preview ? [preview glyphColor] : self.color;
    editor.insertionPointColor = editor.textColor;
    editor.alignment = self.textAlignment;
    [self placeEditor];
    [self setNeedsDisplay:YES];
}

/// A copy of text with the overlay's current font, colour, style and alignment.
- (INKText *)styledCopyOf:(INKText *)text {
    if (!text) {
        return nil;
    }
    INKText *copy = [text copy];
    copy.font = self.font;
    copy.color = self.color;
    copy.style = self.textStyle;
    copy.alignment = self.textAlignment;
    [copy fitToText];
    return copy;
}

- (void)restyleSelectedTexts:(void (^)(INKText *))change actionName:(NSString *)actionName {
    if (!change) {
        return;
    }
    [self commitNudge];
    NSArray *selected = [self.selection copy];
    NSMutableArray *kept = [[NSMutableArray alloc] init];
    NSUndoManager *undo = self.inkLayer.undoManager;
    BOOL grouped = NO;
    for (id<INKItem> item in selected) {
        if (![(NSObject *)item isKindOfClass:[INKText class]]) {
            [kept addObject:item];
            continue;
        }
        if (undo && !grouped) {
            [undo beginUndoGrouping];
            grouped = YES;
        }
        INKText *restyled = [(INKText *)item copy];
        change(restyled);
        [restyled fitToText];
        [self.inkLayer replaceItem:item withItem:restyled actionName:actionName];
        [kept addObject:restyled];
    }
    if (grouped) {
        [undo setActionName:actionName ?: @""];
        [undo endUndoGrouping];
    }
    self.selection = kept;
    [self selectionDidChange];
    [self setNeedsDisplay:YES];
}

/// The origin the host allows for a label of size at origin.
- (NSPoint)constrainedOrigin:(NSPoint)origin size:(NSSize)size {
    id<INKOverlayViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(inkOverlay:constrainTextOrigin:size:)]) {
        return [delegate inkOverlay:self constrainTextOrigin:origin size:size];
    }
    return origin;
}

- (BOOL)isEditingText {
    return self.editor != nil;
}

- (NSFont *)editorFontForText:(INKText *)text {
    NSFont *font = (text && !self.editRestyled) ? text.font : self.font;
    return INKFontWithSize(font, MAX(1.0, font.pointSize * self.scale));
}

- (void)beginEditingText:(INKText *)text atWorldPoint:(NSPoint)world {
    [self endTextEditing];
    self.editedText = text;
    self.editOrigin = world;
    NSTextView *editor = [[NSTextView alloc] initWithFrame:NSMakeRect(0.0, 0.0, 40.0, 20.0)];
    editor.delegate = self;
    editor.richText = NO;
    editor.drawsBackground = NO;
    editor.textContainerInset = NSZeroSize;
    editor.textContainer.lineFragmentPadding = 0.0;
    editor.horizontallyResizable = YES;
    editor.verticallyResizable = YES;
    editor.textContainer.widthTracksTextView = NO;
    editor.textContainer.containerSize = NSMakeSize(1.0e6, 1.0e6);
    editor.maxSize = NSMakeSize(1.0e6, 1.0e6);
    editor.font = [self editorFontForText:text];
    editor.textColor = text ? [text glyphColor] : (self.textStyle == INKTextStyleBackground ? [NSColor blackColor] : self.color);
    editor.insertionPointColor = editor.textColor;
    editor.alignment = text ? text.alignment : self.textAlignment;
    editor.string = text ? text.text : @"";
    if (text && text.widthIsFixed) {
        editor.horizontallyResizable = NO;
        editor.textContainer.widthTracksTextView = YES;
    }
    self.editor = editor;
    [self addSubview:editor];
    [self placeEditor];
    [self.window makeFirstResponder:editor];
    [editor selectAll:nil];
    self.editRestyled = NO;
    [self setNeedsDisplay:YES];
    id<INKOverlayViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(inkOverlay:didBeginEditingText:inEditor:)]) {
        [delegate inkOverlay:self didBeginEditingText:text inEditor:editor];
    }
}

- (void)placeEditor {
    NSTextView *editor = self.editor;
    if (!editor) {
        return;
    }
    INKText *text = self.editedText;
    editor.font = [self editorFontForText:text];
    NSPoint origin = [self viewPointForWorldPoint:text ? text.origin : self.editOrigin];
    CGFloat lineHeight = ceil(editor.font.ascender - editor.font.descender + editor.font.leading);
    if (text && text.widthIsFixed) {
        [editor setFrame:NSMakeRect(origin.x, origin.y, text.boxSize.width * self.scale, MAX(lineHeight, text.boxSize.height * self.scale))];
    } else {
        [editor setFrameOrigin:origin];
        [editor sizeToFit];
        NSRect frame = editor.frame;
        frame.size.width = MAX(frame.size.width, lineHeight);
        frame.size.height = MAX(frame.size.height, lineHeight);
        [editor setFrame:frame];
    }
}

- (void)textDidChange:(NSNotification *)notification {
    [self placeEditor];
}

- (BOOL)textView:(NSTextView *)textView doCommandBySelector:(SEL)selector {
    // Esc: AppKit sends -cancelOperation:; GNUstep's default key bindings map Escape to -complete:.
    if (selector == @selector(cancelOperation:) || selector == @selector(complete:)) {
        [self endTextEditing];
        return YES;
    }
    return NO;
}

- (void)textDidEndEditing:(NSNotification *)notification {
    [self endTextEditing];
}

- (void)endTextEditing {
    NSTextView *editor = self.editor;
    if (!editor || self.committingText) {
        return;
    }
    self.committingText = YES;
    NSString *typed = [editor.string copy] ?: @"";
    INKText *original = self.editedText;
    NSPoint origin = self.editOrigin;
    BOOL editorHadFocus = self.window.firstResponder == editor;
    self.editor = nil;
    self.editedText = nil;
    editor.delegate = nil;
    [editor removeFromSuperview];

    BOOL blank = [[typed stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0;
    BOOL restyled = self.editRestyled;
    self.editRestyled = NO;
    if (!original) {
        if (!blank) {
            INKText *label = [[INKText alloc] initWithText:typed font:self.font color:self.color origin:origin];
            label.style = self.textStyle;
            label.alignment = self.textAlignment;
            [label fitToText];
            label.origin = [self constrainedOrigin:label.origin size:label.boxSize];
            [self.inkLayer addItem:label actionName:[self actionName:@"Text" items:@[label]]];
        }
    } else if (blank) {
        [self.inkLayer removeItems:@[original] actionName:[self actionName:@"Delete Text" items:@[original]]];
    } else if (restyled || ![typed isEqualToString:original.text]) {
        INKText *edited = restyled ? [self styledCopyOf:original] : [original copy];
        edited.text = typed;
        NSPoint constrained = [self constrainedOrigin:edited.origin size:edited.boxSize];
        [edited translateBy:NSMakePoint(constrained.x - edited.origin.x, constrained.y - edited.origin.y)];
        [self.inkLayer replaceItem:original withItem:edited actionName:[self actionName:@"Edit Text" items:@[original]]];
    }
    if (editorHadFocus && self.tool != INKToolNone) {
        [self.window makeFirstResponder:self];
    }
    self.committingText = NO;
    [self setNeedsDisplay:YES];
    id<INKOverlayViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(inkOverlayDidEndEditingText:)]) {
        [delegate inkOverlayDidEndEditingText:self];
    }
}

#pragma mark Drawing

- (void)drawRect:(NSRect)dirtyRect {
    CGFloat scale = self.scale;
    NSRect worldDirty = [self worldRectForViewRect:dirtyRect];
    CGFloat opacity = self.inkLayer.opacity;

    // macOS 10.14+ views don't clip to their bounds; ink past the edge mustn't paint over the
    // host's toolbars or neighbouring views.
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(self.bounds);
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *pan = [NSAffineTransform transform];
    [pan translateXBy:-self.worldOffset.x * scale yBy:-self.worldOffset.y * scale];
    [pan concat];
    for (id<INKItem> item in self.inkLayer.items) {
        if (item == (id<INKItem>)self.editedText || [self.pendingErase indexOfObjectIdenticalTo:item] != NSNotFound) {
            continue;
        }
        if (item == (id<INKItem>)self.pointerOriginal && self.pointerEdit) {
            [self.pointerEdit drawAtScale:scale opacity:opacity];
            continue;
        }
        BOOL moving = self.movingSelection && [self isSelected:item];
        NSRect bounds = [item bounds];
        if (moving) {
            bounds = NSOffsetRect(bounds, self.moveDelta.x, self.moveDelta.y);
        }
        if (!NSIntersectsRect(bounds, worldDirty)) {
            continue;
        }
        if (moving) {
            [NSGraphicsContext saveGraphicsState];
            NSAffineTransform *shift = [NSAffineTransform transform];
            [shift translateXBy:self.moveDelta.x * scale yBy:self.moveDelta.y * scale];
            [shift concat];
            [item drawAtScale:scale opacity:opacity];
            [NSGraphicsContext restoreGraphicsState];
        } else {
            [item drawAtScale:scale opacity:opacity];
        }
    }
    [self.liveStroke drawAtScale:scale opacity:opacity];
    [NSGraphicsContext restoreGraphicsState];

    // Selection: a dashed outline round each selected item, in screen points.
    if (self.selection.count > 0) {
        for (id<INKItem> item in self.selection) {
            id<INKItem> shown = (item == (id<INKItem>)self.pointerOriginal && self.pointerEdit) ? self.pointerEdit : item;
            NSRect bounds = [shown bounds];
            if (self.movingSelection) {
                bounds = NSOffsetRect(bounds, self.moveDelta.x, self.moveDelta.y);
            }
            if ([(NSObject *)shown isKindOfClass:[INKText class]] && ((INKText *)shown).hasPointer) {
                // A handle on the pointer's tip, for aiming it.
                NSPoint tip = ((INKText *)shown).pointerTarget;
                if (self.movingSelection) {
                    tip = NSMakePoint(tip.x + self.moveDelta.x, tip.y + self.moveDelta.y);
                }
                NSPoint at = [self viewPointForWorldPoint:tip];
                NSBezierPath *handle = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(at.x - 5.0, at.y - 5.0, 10.0, 10.0)];
                [[NSColor whiteColor] setFill];
                [handle fill];
                [handle setLineWidth:1.5];
                [[NSColor colorWithDeviceRed:0.1 green:0.45 blue:0.95 alpha:1.0] setStroke];
                [handle stroke];
            }
            NSRect rect = NSInsetRect(NSIntegralRect([self viewRectForWorldRect:bounds]), -3.5, -3.5);
            NSBezierPath *outline = [NSBezierPath bezierPathWithRect:rect];
            CGFloat dash[2] = { 4.0, 3.0 };
            [outline setLineWidth:1.0];
            [[NSColor colorWithDeviceWhite:1.0 alpha:0.9] setStroke];
            [outline stroke];
            [outline setLineDash:dash count:2 phase:0.0];
            [[NSColor colorWithDeviceRed:0.1 green:0.45 blue:0.95 alpha:1.0] setStroke];
            [outline stroke];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
}

#pragma mark Accessibility

+ (NSString *)descriptionForItem:(id<INKItem>)item {
    NSString *description = [(NSObject *)item respondsToSelector:@selector(inkDescription)] ? [item inkDescription] : nil;
    return description.length ? description : @"Drawing";
}

#if !GNUSTEP
- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityGroupRole;
}

- (NSString *)accessibilityLabel {
    return @"Ink";
}

- (NSArray *)accessibilityChildren {
    if (!self.accessibilityItems) {
        self.accessibilityItems = [NSMapTable weakToStrongObjectsMapTable];
    }
    NSMutableArray *children = [[NSMutableArray alloc] init];
    for (id<INKItem> item in self.inkLayer.items) {
        if ([(NSObject *)item isKindOfClass:[INKPreservedItem class]]) {
            continue; // nothing drawn, so nothing to describe
        }
        INKAccessibilityItem *element = [self.accessibilityItems objectForKey:item];
        if (!element) {
            element = [[INKAccessibilityItem alloc] init];
            element.overlay = self;
            element.item = item;
            [self.accessibilityItems setObject:element forKey:item];
        }
        [children addObject:element];
    }
    NSArray *base = [super accessibilityChildren];
    return base.count ? [children arrayByAddingObjectsFromArray:base] : children; // the label editor, while typing
}

/// An item's frame on screen, for VoiceOver's cursor.
- (NSRect)screenRectForItem:(id<INKItem>)item {
    NSRect rect = [self viewRectForWorldRect:[item bounds]];
    if (NSIsEmptyRect(rect)) {
        rect = NSInsetRect(rect, -1.0, -1.0);
    }
    NSRect inWindow = [self convertRect:rect toView:nil];
    return self.window ? [self.window convertRectToScreen:inWindow] : inWindow;
}
#endif

@end

#if !GNUSTEP
@implementation INKAccessibilityItem

- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityImageRole;
}

- (NSString *)accessibilityRoleDescription {
    return @"drawing";
}

- (NSString *)accessibilityLabel {
    id<INKItem> item = self.item;
    return item ? [INKOverlayView descriptionForItem:item] : @"";
}

- (id)accessibilityParent {
    return self.overlay;
}

- (NSRect)accessibilityFrame {
    id<INKItem> item = self.item;
    return (item && self.overlay) ? [self.overlay screenRectForItem:item] : NSZeroRect;
}

- (BOOL)isAccessibilitySelected {
    id<INKItem> item = self.item;
    return item && [self.overlay.selectedItems indexOfObjectIdenticalTo:item] != NSNotFound;
}

- (BOOL)accessibilityPerformPress {
    // Selects the item, with the select tool, so the keyboard can move, copy or delete it.
    INKOverlayView *overlay = self.overlay;
    id<INKItem> item = self.item;
    if (!overlay || !item) {
        return NO;
    }
    if (overlay.tool != INKToolSelect) {
        overlay.tool = INKToolSelect;
    }
    [overlay selectItems:@[item]];
    return YES;
}

@end
#endif
