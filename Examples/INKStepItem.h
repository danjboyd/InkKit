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

/// An example of a host's own item kind: a numbered step, drawn and saved as ScreenshotTool 0.5.0
/// draws and saves its steps (MarkupStroke type 4). It's the prototype for ScreenshotTool's step
/// item after the switch to InkKit, and lives in Examples because it's ScreenshotTool's, not InkKit's.
///
/// Register it once at launch:
///     [INKLayer registerItemClass:[INKStepItem class] forKind:INKStepItemKind];
/// ScreenshotTool projects' steps then read as INKStepItems, and save back unchanged.
@interface INKStepItem : NSObject <INKItemReading>

/// The centre of the disc (world).
@property (nonatomic, assign) NSPoint center;
/// The disc colour; the number is drawn in white or black, whichever stands out.
@property (nonatomic, copy) NSColor *color;
/// ScreenshotTool's tool width, which sets the disc's size: diameter max(22, 14 + 4 × lineWidth).
@property (nonatomic, assign) CGFloat lineWidth;
/// The number shown, from 1. Renumbering after a delete is the host's job.
@property (nonatomic, assign) NSInteger number;

- (instancetype)initWithCenter:(NSPoint)center number:(NSInteger)number color:(NSColor *)color lineWidth:(CGFloat)lineWidth;
/// The disc's diameter, without its white ring and shadow (world units).
- (CGFloat)diameter;
- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight;

@end

/// "screenshottool-stroke-4": the kind +[INKLayer layerWithScreenshotToolProject:error:] gives
/// ScreenshotTool's steps, and the one this class saves with.
extern NSString * const INKStepItemKind;

NS_ASSUME_NONNULL_END
