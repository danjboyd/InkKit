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
#import "INKLayer.h"
#import "INKStroke.h"
#import "INKText.h"
#import "INKSupport.h"

NSString * const INKLayerDidChangeNotification = @"INKLayerDidChangeNotification";
const NSInteger INKLayerFormatVersion = 1;
static NSString * const INKLayerFormatName = @"InkKit";
static NSString * const INKErrorDomain = @"InkKit";
static NSString * const INKPreservedKind = @"preserved";
static NSString * const INKScreenshotToolStrokeKindPrefix = @"screenshottool-stroke-";

@interface INKLayer ()
@property (nonatomic, strong) NSMutableArray<id<INKItem>> *mutableItems;
@end

@implementation INKLayer

- (instancetype)init {
    return [self initWithItems:@[]];
}

- (instancetype)initWithItems:(NSArray<id<INKItem>> *)items {
    self = [super init];
    if (self) {
        _mutableItems = [items mutableCopy] ?: [[NSMutableArray alloc] init];
        _opacity = 1.0;
    }
    return self;
}

- (void)dealloc {
    [_undoManager removeAllActionsWithTarget:self];
}

- (NSArray<id<INKItem>> *)items {
    return [self.mutableItems copy];
}

- (id)copyWithZone:(NSZone *)zone {
    NSMutableArray *copies = [[NSMutableArray alloc] initWithCapacity:self.mutableItems.count];
    for (id<INKItem> item in self.mutableItems) {
        [copies addObject:[(id)item copy]];
    }
    INKLayer *copy = [[[self class] allocWithZone:zone] initWithItems:copies];
    copy.opacity = self.opacity;
    return copy;
}

#pragma mark Drawing and hit testing

- (void)drawWorldRect:(NSRect)worldRect scale:(CGFloat)scale {
    BOOL everything = NSIsEmptyRect(worldRect);
    for (id<INKItem> item in self.mutableItems) {
        if (everything || NSIntersectsRect([item bounds], worldRect)) {
            [item drawAtScale:scale opacity:self.opacity];
        }
    }
}

- (void)drawUnflippedWithHeight:(CGFloat)height scale:(CGFloat)scale {
    if (height <= 0.0 || scale <= 0.0) {
        return;
    }
    for (id<INKItem> item in self.mutableItems) {
        if ([item respondsToSelector:@selector(drawAtScale:opacity:unflippedHeight:)]) {
            [item drawAtScale:scale opacity:self.opacity unflippedHeight:height];
            continue;
        }
        [NSGraphicsContext saveGraphicsState];
        NSAffineTransform *flip = [NSAffineTransform transform];
        [flip translateXBy:0.0 yBy:height];
        [flip scaleXBy:1.0 yBy:-1.0];
        [flip concat];
        [item drawAtScale:scale opacity:self.opacity];
        [NSGraphicsContext restoreGraphicsState];
    }
}

- (id<INKItem>)itemAtPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    for (id<INKItem> item in [self.mutableItems reverseObjectEnumerator]) {
        if ([item containsPoint:point tolerance:tolerance]) {
            return item;
        }
    }
    return nil;
}

- (NSArray<id<INKItem>> *)itemsInRect:(NSRect)rect {
    NSMutableArray *found = [[NSMutableArray alloc] init];
    for (id<INKItem> item in self.mutableItems) {
        if (NSIntersectsRect([item bounds], rect)) {
            [found addObject:item];
        }
    }
    return found;
}

- (NSRect)bounds {
    NSRect total = NSZeroRect;
    for (id<INKItem> item in self.mutableItems) {
        total = NSIsEmptyRect(total) ? [item bounds] : NSUnionRect(total, [item bounds]);
    }
    return total;
}

#pragma mark Changes

- (void)didChange {
    id<INKLayerDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(inkLayerDidChange:)]) {
        [delegate inkLayerDidChange:self];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:INKLayerDidChangeNotification object:self];
}

- (void)setActionName:(NSString *)actionName {
    NSUndoManager *undo = self.undoManager;
    if (actionName.length > 0 && undo && !undo.isUndoing && !undo.isRedoing) {
        [undo setActionName:actionName];
    }
}

- (NSIndexSet *)indexesOfItems:(NSArray<id<INKItem>> *)items {
    NSMutableIndexSet *indexes = [[NSMutableIndexSet alloc] init];
    for (id<INKItem> item in items) {
        NSUInteger index = [self.mutableItems indexOfObjectIdenticalTo:item];
        if (index != NSNotFound) {
            [indexes addIndex:index];
        }
    }
    return indexes;
}

/// The undoable primitives: each registers its own inverse.
- (void)insertItemsForUndo:(NSDictionary *)change {
    NSArray *items = change[@"items"];
    NSIndexSet *indexes = change[@"indexes"];
    if (indexes.count != items.count || (indexes.count > 0 && indexes.lastIndex >= self.mutableItems.count + items.count)) {
        return;
    }
    [self.mutableItems insertObjects:items atIndexes:indexes];
    [self.undoManager registerUndoWithTarget:self selector:@selector(removeItemsForUndo:) object:change];
    [self didChange];
}

- (void)removeItemsForUndo:(NSDictionary *)change {
    NSIndexSet *indexes = change[@"indexes"];
    if (indexes.count == 0 || indexes.lastIndex >= self.mutableItems.count) {
        return;
    }
    NSDictionary *removed = @{ @"items": [self.mutableItems objectsAtIndexes:indexes], @"indexes": indexes };
    [self.mutableItems removeObjectsAtIndexes:indexes];
    [self.undoManager registerUndoWithTarget:self selector:@selector(insertItemsForUndo:) object:removed];
    [self didChange];
}

- (void)moveItemsForUndo:(NSDictionary *)change {
    NSArray<id<INKItem>> *items = change[@"items"];
    NSPoint delta = [change[@"delta"] pointValue];
    for (id<INKItem> item in items) {
        [item translateBy:delta];
    }
    NSDictionary *inverse = @{ @"items": items, @"delta": [NSValue valueWithPoint:NSMakePoint(-delta.x, -delta.y)] };
    [self.undoManager registerUndoWithTarget:self selector:@selector(moveItemsForUndo:) object:inverse];
    [self didChange];
}

- (void)replaceItemForUndo:(NSDictionary *)change {
    id<INKItem> old = change[@"old"];
    id<INKItem> replacement = change[@"new"];
    NSUInteger index = [self.mutableItems indexOfObjectIdenticalTo:old];
    if (index == NSNotFound) {
        return;
    }
    self.mutableItems[index] = replacement;
    [self.undoManager registerUndoWithTarget:self selector:@selector(replaceItemForUndo:) object:@{ @"old": replacement, @"new": old }];
    [self didChange];
}

- (void)setOrderForUndo:(NSArray *)order {
    NSArray *previous = [self.mutableItems copy];
    self.mutableItems = [order mutableCopy];
    [self.undoManager registerUndoWithTarget:self selector:@selector(setOrderForUndo:) object:previous];
    [self didChange];
}

- (void)addItem:(id<INKItem>)item actionName:(NSString *)actionName {
    if (!item || [self.mutableItems indexOfObjectIdenticalTo:item] != NSNotFound) {
        return;
    }
    [self insertItemsForUndo:@{ @"items": @[item], @"indexes": [NSIndexSet indexSetWithIndex:self.mutableItems.count] }];
    [self setActionName:actionName];
}

- (void)addItems:(NSArray<id<INKItem>> *)items actionName:(NSString *)actionName {
    NSMutableArray *fresh = [[NSMutableArray alloc] init];
    for (id<INKItem> item in items) {
        if ([self.mutableItems indexOfObjectIdenticalTo:item] == NSNotFound && [fresh indexOfObjectIdenticalTo:item] == NSNotFound) {
            [fresh addObject:item];
        }
    }
    if (fresh.count == 0) {
        return;
    }
    NSIndexSet *indexes = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(self.mutableItems.count, fresh.count)];
    [self insertItemsForUndo:@{ @"items": fresh, @"indexes": indexes }];
    [self setActionName:actionName];
}

- (void)removeItems:(NSArray<id<INKItem>> *)items actionName:(NSString *)actionName {
    NSIndexSet *indexes = [self indexesOfItems:items];
    if (indexes.count == 0) {
        return;
    }
    [self removeItemsForUndo:@{ @"indexes": indexes }];
    [self setActionName:actionName];
}

- (void)moveItems:(NSArray<id<INKItem>> *)items by:(NSPoint)delta actionName:(NSString *)actionName {
    NSArray *present = [self.mutableItems objectsAtIndexes:[self indexesOfItems:items]];
    if (present.count == 0 || (delta.x == 0.0 && delta.y == 0.0)) {
        return;
    }
    [self moveItemsForUndo:@{ @"items": present, @"delta": [NSValue valueWithPoint:delta] }];
    [self setActionName:actionName];
}

- (void)replaceItem:(id<INKItem>)item withItem:(id<INKItem>)replacement actionName:(NSString *)actionName {
    if (!replacement || item == replacement || [self.mutableItems indexOfObjectIdenticalTo:item] == NSNotFound) {
        return;
    }
    [self replaceItemForUndo:@{ @"old": item, @"new": replacement }];
    [self setActionName:actionName];
}

- (void)bringItemsToFront:(NSArray<id<INKItem>> *)items actionName:(NSString *)actionName {
    NSIndexSet *indexes = [self indexesOfItems:items];
    if (indexes.count == 0) {
        return;
    }
    NSMutableArray *order = [self.mutableItems mutableCopy];
    NSArray *moving = [order objectsAtIndexes:indexes];
    [order removeObjectsAtIndexes:indexes];
    [order addObjectsFromArray:moving];
    if ([order isEqualToArray:self.mutableItems]) {
        return;
    }
    [self setOrderForUndo:order];
    [self setActionName:actionName];
}

- (void)removeAllItemsWithActionName:(NSString *)actionName {
    [self removeItems:[self.mutableItems copy] actionName:actionName];
}

#pragma mark Saved form

- (NSDictionary *)plistRepresentation {
    NSMutableArray *items = [[NSMutableArray alloc] initWithCapacity:self.mutableItems.count];
    for (id<INKItem> item in self.mutableItems) {
        [items addObject:[item plistRepresentation]];
    }
    return @{ @"format": INKLayerFormatName, @"version": @(INKLayerFormatVersion), @"items": items };
}

static NSError *INKError(NSInteger code, NSString *message);

static NSMutableDictionary<NSString *, Class> *INKRegisteredKinds(void) {
    static NSMutableDictionary *kinds = nil;
    if (!kinds) {
        kinds = [[NSMutableDictionary alloc] init];
    }
    return kinds;
}

+ (void)registerItemClass:(Class<INKItemReading>)itemClass forKind:(NSString *)kind {
    if (kind.length == 0 || [kind isEqual:@"stroke"] || [kind isEqual:@"text"] || [kind isEqual:INKPreservedKind]) {
        return;
    }
    @synchronized (self) {
        if (itemClass) {
            INKRegisteredKinds()[kind] = itemClass;
        } else {
            [INKRegisteredKinds() removeObjectForKey:kind];
        }
    }
}

+ (id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary {
    if (![dictionary isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    id kind = dictionary[@"kind"];
    if ([kind isEqual:@"stroke"]) {
        return [INKStroke strokeWithPlistRepresentation:dictionary];
    }
    if ([kind isEqual:@"text"]) {
        return [INKText textWithPlistRepresentation:dictionary];
    }
    if ([kind isEqual:INKPreservedKind]) {
        return [INKPreservedItem itemWithPlistRepresentation:dictionary];
    }
    if ([kind isKindOfClass:[NSString class]]) {
        Class registered = nil;
        @synchronized (self) {
            registered = INKRegisteredKinds()[kind];
        }
        id<INKItem> item = nil;
        @try {
            item = [(Class<INKItemReading>)registered itemWithPlistRepresentation:dictionary];
        } @catch (NSException *exception) {
            item = nil; // a host's reader that throws loses that item, not the layer
        }
        return [(NSObject *)item conformsToProtocol:@protocol(INKItem)] ? item : nil;
    }
    if (!kind && dictionary[@"points"]) {
        // ScreenshotTool's MarkupStroke form has no kind; its ink types read, steps and redactions don't.
        return [INKStroke strokeWithPlistRepresentation:dictionary];
    }
    if (!kind && [dictionary[@"text"] isKindOfClass:[NSString class]]) {
        // ScreenshotTool's MarkupText form: the same keys, pointer included, no kind.
        return [INKText textWithPlistRepresentation:dictionary];
    }
    return nil;
}

+ (instancetype)layerWithScreenshotToolProject:(id)project error:(NSError **)error {
    if (![project isKindOfClass:[NSDictionary class]] || ![project[@"format"] isEqual:@"screenshottool-project"]) {
        if (error) {
            *error = INKError(1, @"This isn't a ScreenshotTool project.");
        }
        return nil;
    }
    id version = project[@"version"];
    if (![version isKindOfClass:[NSNumber class]] || [version integerValue] > 1) {
        if (error) {
            *error = INKError(2, @"This project was saved by a newer version of ScreenshotTool.");
        }
        return nil;
    }
    NSMutableArray *items = [[NSMutableArray alloc] init];
    for (NSString *key in @[@"strokes", @"texts"]) { // ScreenshotTool draws texts above strokes
        id list = project[key];
        for (id entry in ([list isKindOfClass:[NSArray class]] ? list : @[])) {
            if (![entry isKindOfClass:[NSDictionary class]] || entry[@"kind"]) {
                continue;
            }
            id<INKItem> item = nil;
            id type = entry[@"type"];
            if ([key isEqual:@"strokes"] && [type isKindOfClass:[NSNumber class]] &&
                ([type integerValue] < INKStrokeTypePen || [type integerValue] > INKStrokeTypeRectangle)) {
                // A step or a redaction: the host's class if it registered one.
                NSMutableDictionary *tagged = [entry mutableCopy];
                tagged[@"kind"] = [NSString stringWithFormat:@"%@%ld", INKScreenshotToolStrokeKindPrefix, (long)[type integerValue]];
                item = [self itemWithPlistRepresentation:tagged];
            } else {
                item = [self itemWithPlistRepresentation:entry];
            }
            [items addObject:item ?: [[INKPreservedItem alloc] initWithEntry:entry listName:key]];
        }
    }
    return [[self alloc] initWithItems:items];
}

- (NSDictionary *)screenshotToolProjectWithImageData:(NSData *)imageData imageSize:(NSSize)imageSize {
    NSMutableArray *strokes = [[NSMutableArray alloc] init];
    NSMutableArray *texts = [[NSMutableArray alloc] init];
    for (id<INKItem> item in self.mutableItems) {
        if ([(NSObject *)item isKindOfClass:[INKPreservedItem class]]) {
            INKPreservedItem *kept = (INKPreservedItem *)item;
            [([kept.listName isEqual:@"texts"] ? texts : strokes) addObject:kept.entry];
            continue;
        }
        NSMutableDictionary *entry = [[item plistRepresentation] mutableCopy];
        id kind = entry[@"kind"];
        [entry removeObjectForKey:@"kind"];
        if ([(NSObject *)item isKindOfClass:[INKText class]]) {
            // ScreenshotTool always writes the pointer, and keeps its target while it's switched off.
            INKText *label = (INKText *)item;
            entry[@"hasPointer"] = @(label.hasPointer);
            entry[@"pointerTarget"] = INKPairFromPoint(label.pointerTarget);
            [entry removeObjectForKey:@"maxWidth"]; // ScreenshotTool wraps at the saved box instead
            [texts addObject:entry];
        } else if ([kind isEqual:@"stroke"]) {
            // ScreenshotTool outlines every arrow and rectangle and nothing else, so it isn't saved.
            [entry removeObjectForKey:@"outlined"];
            [strokes addObject:entry];
        } else if ([kind isKindOfClass:[NSString class]] && [kind hasPrefix:@"screenshottool-"]) {
            [([kind hasPrefix:@"screenshottool-text"] ? texts : strokes) addObject:entry];
        }
    }
    NSMutableDictionary *project = [@{ @"format": @"screenshottool-project",
                                       @"version": @1,
                                       @"strokes": strokes,
                                       @"texts": texts } mutableCopy];
    if (imageData) {
        project[@"image"] = [imageData base64EncodedStringWithOptions:0];
    }
    if (imageData || imageSize.width > 0 || imageSize.height > 0) {
        project[@"imageSize"] = @[@(imageSize.width), @(imageSize.height)];
    }
    return project;
}

static NSError *INKError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:INKErrorDomain code:code userInfo:@{ NSLocalizedDescriptionKey: message }];
}

+ (instancetype)layerWithPlistRepresentation:(id)plist error:(NSError **)error {
    if (![plist isKindOfClass:[NSDictionary class]] || ![[(NSDictionary *)plist objectForKey:@"format"] isEqual:INKLayerFormatName]) {
        if (error) {
            *error = INKError(1, @"Not InkKit ink.");
        }
        return nil;
    }
    id version = plist[@"version"];
    if (![version isKindOfClass:[NSNumber class]] || [version integerValue] < 1 || [version integerValue] > INKLayerFormatVersion) {
        if (error) {
            *error = INKError(2, [NSString stringWithFormat:@"InkKit ink version %@ is not supported (this InkKit reads up to %ld).",
                                                            version, (long)INKLayerFormatVersion]);
        }
        return nil;
    }
    NSArray *entries = plist[@"items"];
    if (entries && ![entries isKindOfClass:[NSArray class]]) {
        if (error) {
            *error = INKError(3, @"InkKit ink has no item list.");
        }
        return nil;
    }
    NSMutableArray *items = [[NSMutableArray alloc] init];
    for (id entry in entries) {
        id<INKItem> item = [self itemWithPlistRepresentation:entry];
        if (item) {
            [items addObject:item];
        }
    }
    return [[self alloc] initWithItems:items];
}

@end

#pragma mark - Preserved entries

@implementation INKPreservedItem

- (instancetype)initWithEntry:(NSDictionary *)entry listName:(NSString *)listName {
    self = [super init];
    if (self) {
        _entry = [entry copy] ?: @{};
        _listName = [listName copy] ?: @"strokes";
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    return [[[self class] allocWithZone:zone] initWithEntry:self.entry listName:self.listName];
}

- (NSRect)bounds {
    return NSZeroRect; // nothing drawn, so nothing to select or redraw
}

- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    return NO;
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
}

static id INKMovedPair(id pair, NSPoint delta) {
    NSPoint invalid = NSMakePoint(NAN, NAN);
    NSPoint p = INKPointFromPair(pair, invalid);
    return p.x == p.x ? INKPairFromPoint(NSMakePoint(p.x + delta.x, p.y + delta.y)) : pair;
}

- (void)translateBy:(NSPoint)delta {
    NSMutableDictionary *moved = [self.entry mutableCopy];
    id points = moved[@"points"];
    if ([points isKindOfClass:[NSArray class]]) {
        NSMutableArray *shifted = [[NSMutableArray alloc] initWithCapacity:[points count]];
        for (id pair in points) {
            [shifted addObject:INKMovedPair(pair, delta)];
        }
        moved[@"points"] = shifted;
    }
    for (NSString *key in @[@"origin", @"pointerTarget"]) {
        if (moved[key]) {
            moved[key] = INKMovedPair(moved[key], delta);
        }
    }
    _entry = [moved copy];
}

- (NSDictionary *)plistRepresentation {
    return @{ @"kind": INKPreservedKind, @"list": self.listName, @"entry": self.entry };
}

+ (id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary {
    id entry = dictionary[@"entry"];
    id list = dictionary[@"list"];
    if (![entry isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    return [[self alloc] initWithEntry:entry listName:([list isEqual:@"texts"] ? @"texts" : @"strokes")];
}

@end
