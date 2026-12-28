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

/// The kinds of stroke. The values match ScreenshotTool's MarkupStrokeType, so saved data can move
/// between the two.
typedef NS_ENUM(NSInteger, INKStrokeType) {
    INKStrokeTypePen = 0,
    /// Drawn at 35% opacity, so what's under it shows through.
    INKStrokeTypeHighlighter = 1,
    /// A straight arrow from the first point to the last, with a filled head.
    INKStrokeTypeArrow = 2,
    /// A rectangle's outline, its corners the first point and the last.
    INKStrokeTypeRectangle = 3
};

NS_ASSUME_NONNULL_BEGIN

@interface INKStroke : NSObject <INKItem>

/// Pen, highlighter, arrow or rectangle.
@property (nonatomic, assign) INKStrokeType type;
/// The ink colour; a highlighter draws it at 35% opacity.
@property (nonatomic, copy) NSColor *color;
/// In world units.
@property (nonatomic, assign) CGFloat lineWidth;
/// Arrows and rectangles: a white edge round the shape, so it reads on any background. Off by default.
@property (nonatomic, assign) BOOL outlined;

- (instancetype)initWithType:(INKStrokeType)type color:(NSColor *)color lineWidth:(CGFloat)lineWidth;

/// Pen and highlighter: adds a point (points closer than half a unit to the last are skipped).
- (void)addPoint:(NSPoint)point;
/// Arrows and rectangles: keeps the first point and moves the end here.
- (void)setEndPoint:(NSPoint)point;
/// Arrows and rectangles: sets both points.
- (void)setStartPoint:(NSPoint)start endPoint:(NSPoint)end;
/// The points, in world coordinates (NSValues of NSPoint).
- (NSArray<NSValue *> *)points;
/// The most recent point without copying the point array; NSZeroPoint when empty.
- (NSPoint)lastPoint;
/// Arrows and rectangles are shapes: two points, drawn as a shape rather than a path.
- (BOOL)isShape;
/// A rectangle's rect, from its two corners.
- (NSRect)shapeRect;
/// Length of an arrow's head, from its tip back to its base.
- (CGFloat)arrowHeadLength;
/// Draws into an unflipped context unflippedHeight tall (see INKItem), mapping each point rather
/// than flipping the context, as ScreenshotTool's export does; 0 draws flipped, as -drawAtScale:opacity:.
- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight;

/// A stroke from its saved form (InkKit's, or ScreenshotTool's without a "kind"), or nil.
+ (nullable instancetype)strokeWithPlistRepresentation:(NSDictionary *)dictionary;

@end

NS_ASSUME_NONNULL_END
