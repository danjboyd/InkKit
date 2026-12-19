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
#import <AppKit/AppKit.h>
#import "INKItem.h"

NS_ASSUME_NONNULL_BEGIN

@class INKLayer;

/// Posted after any change to a layer's items (including undo and redo). The object is the layer.
INK_EXPORT NSString * const INKLayerDidChangeNotification;

/// The version written by -plistRepresentation. A layer reads this version and earlier.
INK_EXPORT const NSInteger INKLayerFormatVersion;

@protocol INKLayerDelegate <NSObject>
@optional
/// After any change to the items, including undo and redo: the time to save.
- (void)inkLayerDidChange:(INKLayer *)layer;
@end

/// The ink on one canvas: an ordered list of items (last drawn on top), saved as a property list.
///
/// Every change made through these methods is undoable when undoManager is set: pass the canvas's
/// own undo manager and ink and cards share one undo stack. Change items only through the layer;
/// changing an item directly bypasses undo and the change notification.
@interface INKLayer : NSObject <NSCopying>

@property (nonatomic, copy, readonly) NSArray<id<INKItem>> *items;
@property (nonatomic, weak, nullable) NSUndoManager *undoManager;
@property (nonatomic, weak, nullable) id<INKLayerDelegate> delegate;
/// Multiplies every item's alpha when drawn (0–1). Not saved: it's the host's look, not the data.
@property (nonatomic, assign) CGFloat opacity;

- (instancetype)init;
- (instancetype)initWithItems:(NSArray<id<INKItem>> *)items;

/// Draws every item whose bounds meet worldRect, into a flipped context where world point p is
/// at p × scale.
- (void)drawWorldRect:(NSRect)worldRect scale:(CGFloat)scale;
/// Draws every item into an unflipped context, such as an export bitmap, height tall: world point p
/// lands at (p.x × scale, height − p.y × scale). Text comes out upright. Translate the context first
/// to export part of the world.
- (void)drawUnflippedWithHeight:(CGFloat)height scale:(CGFloat)scale;
/// The topmost item at point (world), or nil.
- (nullable id<INKItem>)itemAtPoint:(NSPoint)point tolerance:(CGFloat)tolerance;
/// Every item whose bounds meet rect (world), bottom first.
- (NSArray<id<INKItem>> *)itemsInRect:(NSRect)rect;
/// Union of the items' bounds; NSZeroRect when empty.
- (NSRect)bounds;

// Undoable changes. actionName is the undo menu's ("Pen", "Erase"...).
- (void)addItem:(id<INKItem>)item actionName:(nullable NSString *)actionName;
/// Adds several items on top, as one undo step (a paste).
- (void)addItems:(NSArray<id<INKItem>> *)items actionName:(nullable NSString *)actionName;
- (void)removeItems:(NSArray<id<INKItem>> *)items actionName:(nullable NSString *)actionName;
- (void)moveItems:(NSArray<id<INKItem>> *)items by:(NSPoint)delta actionName:(nullable NSString *)actionName;
/// Puts replacement where item is (same place in the order).
- (void)replaceItem:(id<INKItem>)item withItem:(id<INKItem>)replacement actionName:(nullable NSString *)actionName;
/// Moves items to the top of the order.
- (void)bringItemsToFront:(NSArray<id<INKItem>> *)items actionName:(nullable NSString *)actionName;
- (void)removeAllItemsWithActionName:(nullable NSString *)actionName;

/// {"format": "InkKit", "version": 1, "items": [...]}: property-list types only (strings, numbers,
/// arrays, dictionaries), so it also round-trips through JSON.
- (NSDictionary *)plistRepresentation;
/// nil (with an error) for anything that isn't an InkKit layer or is from a newer version. Items
/// of unknown kinds are skipped, so a newer minor addition doesn't lose the rest.
+ (nullable instancetype)layerWithPlistRepresentation:(id)plist error:(NSError **)error;

/// The ink of a ScreenshotTool project file's dictionary ({"format": "screenshottool-project",
/// "version": 1, "strokes": [...], "texts": [...]}): pens, highlighters, arrows, rectangles and
/// texts with their callout pointers, texts on top. Steps and redactions aren't InkKit's and are left out;
/// the image is the host's. Errors as +layerWithPlistRepresentation:error:.
+ (nullable instancetype)layerWithScreenshotToolProject:(id)project error:(NSError **)error;

/// Reads saved items of kind with itemClass, for every layer in the process. "stroke" and "text"
/// are InkKit's and can't be replaced; nil unregisters. Register before reading layers (at launch).
+ (void)registerItemClass:(nullable Class<INKItemReading>)itemClass forKind:(NSString *)kind;

/// An item from its plist form, or nil. ScreenshotTool's stroke and text forms (no "kind") read too.
+ (nullable id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary;

@end

NS_ASSUME_NONNULL_END
