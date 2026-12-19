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
#import "INKOverlayView.h"

NS_ASSUME_NONNULL_BEGIN

/// An optional tool bar for an INKOverlayView: the tools, a colour well and a width menu, in one
/// row. It's separate from the overlay, so a host can use its own controls instead; everything
/// here is the overlay's public API.
@interface INKPalette : NSView

/// The overlay the controls drive.
@property (nonatomic, weak, nullable) INKOverlayView *overlay;

/// The tools offered, in order (NSNumbers of INKTool). Default: select, pen, highlighter, arrow,
/// rectangle, text, eraser. INKToolNone is reached by clicking the active tool again, or Esc.
@property (nonatomic, copy) NSArray<NSNumber *> *tools;

/// Widths offered for pen, arrow and rectangle, in world units. Default 2, 3, 5, 8.
@property (nonatomic, copy) NSArray<NSNumber *> *lineWidths;

/// The height and width the palette wants.
- (NSSize)preferredSize;
/// Updates the controls from the overlay (done automatically when the overlay's tool changes).
- (void)refresh;

/// The name shown for a tool ("Pen", "Select"...).
+ (NSString *)titleForTool:(INKTool)tool;

@end

NS_ASSUME_NONNULL_END
