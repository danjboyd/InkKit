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
@class INKPalette;

typedef NS_ENUM(NSInteger, INKPaletteSizePreset) {
    INKPaletteSizeSmall = 0,
    INKPaletteSizeMedium,
    INKPaletteSizeLarge,
    INKPaletteSizeExtraLarge
};

@protocol INKPaletteDelegate <NSObject>
@optional
/// User actions only; programmatic setters and overlay refresh do not notify.
- (void)inkPalette:(INKPalette *)palette didChooseColor:(NSColor *)color forTool:(INKTool)tool;
- (void)inkPalette:(INKPalette *)palette didChooseSizePreset:(INKPaletteSizePreset)preset forTool:(INKTool)tool;
@end

/// A transparent, single-row toolbar for an INKOverlayView; the host draws its background.
@interface INKPalette : NSView

/// Weak references; replacing or clearing overlay detaches old tool-change observation.
@property (nonatomic, weak, nullable) INKOverlayView *overlay;
@property (nonatomic, weak, nullable) id<INKPaletteDelegate> delegate;
/// Undo/redo use -undo/-redo for NSUndoManager targets, otherwise undo:/redo:.
/// With no target they use overlay.inkLayer.undoManager. Enabled state comes from canUndo/canRedo
/// for managers, NSUserInterfaceValidations for other targets that implement it, or YES otherwise.
/// -refresh updates it; manager undo-group/undo/redo notifications update it automatically.
@property (nonatomic, weak, nullable) id undoTarget;

/// The tools offered, in order (NSNumbers of INKTool). Default: select, pen, highlighter, arrow,
/// rectangle, text, eraser. INKToolNone is reached by clicking the active tool again or Esc.
/// Tools that do not fit move into More. Changes lay out on the next layout pass.
@property (nonatomic, copy) NSArray<NSNumber *> *tools;
/// Optional template image provider; nil uses InkKit's included ScreenshotTool tool icon. The tool name remains the
/// tooltip and accessibility label. Changes lay out on the next layout pass.
@property (nonatomic, copy, nullable) NSImage * _Nullable (^iconForTool)(INKTool tool);

/// Six ScreenshotTool colours by default; the colour swatch button opens a menu with a colour well.
@property (nonatomic, copy) NSArray<NSColor *> *swatchColors;
/// Active tool colour, updated on the overlay when present. Setting it does not notify the delegate.
@property (nonatomic, copy) NSColor *selectedColor;
/// S/M/L/XL choice for the active tool. Setting it does not notify the delegate.
@property (nonatomic, assign) INKPaletteSizePreset sizePreset;
/// Per-tool state survives a nil or replaced overlay. These setters never call the delegate.
- (void)setColor:(NSColor *)color forTool:(INKTool)tool;
- (NSColor *)colorForTool:(INKTool)tool;
- (void)setSizePreset:(INKPaletteSizePreset)preset forTool:(INKTool)tool;
- (INKPaletteSizePreset)sizePresetForTool:(INKTool)tool;

/// Pen, arrow and rectangle widths for S/M/L/XL in world units. Default 2, 3, 5, 8.
@property (nonatomic, copy) NSArray<NSNumber *> *lineWidths;
/// Highlighter widths for S/M/L/XL. Default 8, 12, 18, 24.
@property (nonatomic, copy) NSArray<NSNumber *> *highlighterWidths;
/// Fixed text point sizes in world units. Default 14, 18, 24, 32; nil opts into the
/// ScreenshotTool image-relative formula, which requires a nonzero imageSize.
@property (nonatomic, copy, nullable) NSArray<NSNumber *> *textPointSizes;
/// Image size for the opt-in ScreenshotTool text formula when textPointSizes is nil.
@property (nonatomic, assign) NSSize imageSize;
+ (CGFloat)textPointSizeForPreset:(INKPaletteSizePreset)preset imageSize:(NSSize)imageSize;

/// The width with all tools showing, and natural height (44 points). Controls centre in the
/// view's actual height, including 43 points. At narrow widths tools enter More, while the
/// chosen tool stays visible.
- (NSSize)preferredSize;
/// Narrowest measured width with a chosen tool, More, and undo/redo. At narrow widths colour
/// and size hide to keep the chosen tool and history controls fully visible.
- (CGFloat)minimumUsefulWidth;
/// Updates the controls from the overlay (done automatically when its tool changes). If the host
/// replaces overlay.inkLayer while using its undo manager as the fallback, call -refresh to
/// observe the new manager and update Undo/Redo.
- (void)refresh;

/// The name shown for a tool ("Pen", "Select"...).
+ (NSString *)titleForTool:(INKTool)tool;

@end

NS_ASSUME_NONNULL_END
