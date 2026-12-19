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

/// The items, bottom first.
@property (nonatomic, copy, readonly) NSArray<id<INKItem>> *items;
/// Where changes register their undo. Held weakly: the host owns it. nil means no undo.
@property (nonatomic, weak, nullable) NSUndoManager *undoManager;
/// Told after every change, including undo and redo (also posted as INKLayerDidChangeNotification).
@property (nonatomic, weak, nullable) id<INKLayerDelegate> delegate;
/// Multiplies every item's alpha when drawn (0–1). Not saved: it's the host's look, not the data.
@property (nonatomic, assign) CGFloat opacity;

/// An empty layer.
- (instancetype)init;
/// A layer holding items, bottom first. Not an undo step.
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
/// Adds item on top.
- (void)addItem:(id<INKItem>)item actionName:(nullable NSString *)actionName;
/// Adds several items on top, as one undo step (a paste).
- (void)addItems:(NSArray<id<INKItem>> *)items actionName:(nullable NSString *)actionName;
/// Removes items; undo puts each back in its place in the order.
- (void)removeItems:(NSArray<id<INKItem>> *)items actionName:(nullable NSString *)actionName;
/// Moves items by delta (world) as one step: a drag, a nudge burst, or a crop of everything.
- (void)moveItems:(NSArray<id<INKItem>> *)items by:(NSPoint)delta actionName:(nullable NSString *)actionName;
/// Puts replacement where item is (same place in the order).
- (void)replaceItem:(id<INKItem>)item withItem:(id<INKItem>)replacement actionName:(nullable NSString *)actionName;
/// Moves items to the top of the order.
- (void)bringItemsToFront:(NSArray<id<INKItem>> *)items actionName:(nullable NSString *)actionName;
/// Clears the layer as one undo step.
- (void)removeAllItemsWithActionName:(nullable NSString *)actionName;

/// {"format": "InkKit", "version": 1, "items": [...]}: property-list types only (strings, numbers,
/// arrays, dictionaries), so it also round-trips through JSON.
- (NSDictionary *)plistRepresentation;
/// nil (with an error) for anything that isn't an InkKit layer or is from a newer version. Items
/// of unknown kinds are skipped, so a newer minor addition doesn't lose the rest.
+ (nullable instancetype)layerWithPlistRepresentation:(id)plist error:(NSError **)error;

/// The ink of a ScreenshotTool project file's dictionary ({"format": "screenshottool-project",
/// "version": 1, "strokes": [...], "texts": [...]}): pens, highlighters, arrows, rectangles and
/// texts with their callout pointers, texts on top. The image is the host's. Errors as
/// +layerWithPlistRepresentation:error:.
///
/// Entries InkKit doesn't draw (ScreenshotTool's numbered steps, type 4, and redactions, type 5)
/// are read by the class registered for kind "screenshottool-stroke-<type>" if there is one, and
/// are otherwise kept in place as INKPreservedItems, so that loading and saving loses nothing.
+ (nullable instancetype)layerWithScreenshotToolProject:(id)project error:(NSError **)error;

/// The layer as a ScreenshotTool project file's dictionary, the reverse of
/// +layerWithScreenshotToolProject:error:. Texts go in "texts" and everything else in "strokes",
/// each in layer order, in ScreenshotTool's form (no "kind"; labels always carry "hasPointer" and
/// "pointerTarget"). imageData is the host's PNG, saved base64 under "image" (nil leaves it out);
/// imageSize goes under "imageSize" unless both are empty. Items of a registered kind are saved with their kind removed when it starts with
/// "screenshottool-"; other kinds that ScreenshotTool can't read are left out.
- (NSDictionary *)screenshotToolProjectWithImageData:(nullable NSData *)imageData imageSize:(NSSize)imageSize;

/// Reads saved items of kind with itemClass, for every layer in the process. "stroke" and "text"
/// are InkKit's and can't be replaced; nil unregisters. Register before reading layers (at launch).
+ (void)registerItemClass:(nullable Class<INKItemReading>)itemClass forKind:(NSString *)kind;

/// An item from its plist form, or nil. ScreenshotTool's stroke and text forms (no "kind") read too.
+ (nullable id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary;

@end

/// A saved entry InkKit can't draw, kept in its place on the layer so that saving gives it back
/// unchanged (a ScreenshotTool step or redaction, when the host hasn't registered a class for it).
/// It draws nothing and is never hit, selected or erased; -translateBy: moves its "points" and
/// "pointerTarget", so a crop that moves every item keeps it lined up with the rest.
@interface INKPreservedItem : NSObject <INKItemReading>
/// The entry as it was read, moved by any -translateBy:.
@property (nonatomic, copy, readonly) NSDictionary *entry;
/// The project list it came from ("strokes" or "texts").
@property (nonatomic, copy, readonly) NSString *listName;
/// Keeps entry, from the project list listName ("strokes" or "texts").
- (instancetype)initWithEntry:(NSDictionary *)entry listName:(NSString *)listName;
@end

NS_ASSUME_NONNULL_END
