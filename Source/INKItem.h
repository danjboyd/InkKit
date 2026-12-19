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
#import "INKExport.h"

NS_ASSUME_NONNULL_BEGIN

/// Something drawn on an ink layer: a stroke or a text label.
///
/// Items live in **world coordinates, y down** (the canvas's own space, not the view's), so they
/// stay where they are as the canvas zooms and pans. They draw into a flipped context in which
/// world point p lands at p × scale; the overlay applies the pan.
@protocol INKItem <NSObject, NSCopying>

/// What it covers, in world coordinates, everything drawn included.
- (NSRect)bounds;
/// YES when point (world) is on the item, within tolerance (world units).
- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance;
/// Draws at scale, its colours' alpha multiplied by opacity (0–1).
- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity;
/// Moves the item by delta (world).
- (void)translateBy:(NSPoint)delta;
/// A property-list (and JSON-safe) dictionary, with a "kind" key.
- (NSDictionary *)plistRepresentation;

@end

NS_ASSUME_NONNULL_END
