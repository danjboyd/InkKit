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

/// An example of a host's own item kind: a redaction, drawn and saved as ScreenshotTool 0.5.0 draws
/// and saves its redactions (MarkupStroke type 5). The image between its two corners is shown as a
/// mosaic of 10-pixel cells, each the average of the pixels under it. It's the prototype for
/// ScreenshotTool's redaction after the switch to InkKit, and lives in Examples because it's
/// ScreenshotTool's, not InkKit's.
///
/// Register it once at launch:
///     [INKLayer registerItemClass:[INKRedactItem class] forKind:INKRedactItemKind];
/// ScreenshotTool projects' redactions then read as INKRedactItems, and save back unchanged.
///
/// A redaction needs the image it hides: give each one the image's pixels with -setSource:. World
/// units are taken to be the source's pixels, as in ScreenshotTool. Without a source it draws an
/// opaque grey block, so nothing under it shows either way.
///
/// It always draws fully opaque, whatever the layer's opacity: a see-through redaction would show
/// what it hides. A host that dims the whole overlay (a view alpha) must leave redactions out of that.
@interface INKRedactItem : NSObject <INKItemReading>

/// The two corners as drawn (world), in the order they were saved. The covered rect spans them.
@property (nonatomic, readonly) NSPoint startPoint;
@property (nonatomic, readonly) NSPoint endPoint;
/// Kept only so the saved form round-trips; ScreenshotTool saves black, width 1.
@property (nonatomic, copy) NSColor *color;
@property (nonatomic, assign) CGFloat lineWidth;
/// The image's pixels, top row first, as the host has them. Not saved. Copies share it.
@property (nonatomic, strong, nullable) NSBitmapImageRep *source;

- (instancetype)initWithStartPoint:(NSPoint)startPoint endPoint:(NSPoint)endPoint;
/// The covered rect (world), from the corners.
- (NSRect)rect;
/// The mosaic cell, in source pixels: 10, as ScreenshotTool.
+ (NSInteger)cellSize;
- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight;

@end

/// "screenshottool-stroke-5": the kind +[INKLayer layerWithScreenshotToolProject:error:] gives
/// ScreenshotTool's redactions, and the one this class saves with.
extern NSString * const INKRedactItemKind;

NS_ASSUME_NONNULL_END
