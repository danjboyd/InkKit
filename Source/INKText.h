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

/// How a text label stands out from what's behind it. Values match ScreenshotTool's MarkupTextStyle.
typedef NS_ENUM(NSInteger, INKTextStyle) {
    INKTextStylePlain = 0,
    /// A contrasting edge round the glyphs.
    INKTextStyleOutline = 1,
    /// A soft dark shadow below and to the right.
    INKTextStyleShadow = 2,
    /// A rounded box in the text colour behind contrasting glyphs.
    INKTextStyleBackground = 3,
};

/// A text label in world coordinates: its top-left corner at origin, wrapping at boxSize.width when
/// widthIsFixed, otherwise as wide as its longest line.
@interface INKText : NSObject <INKItem>

/// What the label says; newlines break lines.
@property (nonatomic, copy) NSString *text;
/// The font at scale 1 (world units).
@property (nonatomic, strong) NSFont *font;
/// The text colour, or the box colour on a Background label.
@property (nonatomic, copy) NSColor *color;
/// The box's top-left corner (world, y down).
@property (nonatomic, assign) NSPoint origin;
/// The box (world units). -fitToText sets it from the text unless widthIsFixed, when only its height follows.
@property (nonatomic, assign) NSSize boxSize;
/// YES: the box keeps its width and the lines wrap inside it. NO (the default): it grows with the text.
@property (nonatomic, assign) BOOL widthIsFixed;
/// For a label whose width follows its text: the widest it grows before its lines wrap (world
/// units); 0, the default, means no limit. A host keeps labels inside its canvas this way, as
/// ScreenshotTool does, and a ScreenshotTool label that was wrapped there reads back with it set.
@property (nonatomic, assign) CGFloat maxWidth;
/// Plain, outline, shadow or background.
@property (nonatomic, assign) INKTextStyle style;
/// Left, centre or right within the box.
@property (nonatomic, assign) NSTextAlignment alignment;
/// A callout pointer from the label to pointerTarget (world). On a Background label it's a tail in
/// the box colour; otherwise a line with an arrowhead. Same as ScreenshotTool's (#33).
@property (nonatomic, assign) BOOL hasPointer;
/// Where the pointer aims (world). Kept while the pointer is off, so turning it back on restores it.
@property (nonatomic, assign) NSPoint pointerTarget;
/// The laid-out text's size at scale 1.
@property (nonatomic, assign, readonly) NSSize measuredSize;

/// A plain, left-aligned label sized to its text.
- (instancetype)initWithText:(NSString *)text font:(NSFont *)font color:(NSColor *)color origin:(NSPoint)origin;

/// Sizes the box to the text: as wide as its longest line unless widthIsFixed, as tall as its lines.
- (void)fitToText;
/// The colour the glyphs are drawn in: the text colour, or a contrasting one on a Background label.
- (NSColor *)glyphColor;
/// How far the style draws outside the text, in world units.
- (CGFloat)decorationOutset;
/// The text plus its outline, shadow or background (not the pointer).
- (NSRect)decoratedTextBounds;
/// Where the pointer leaves the label: the point on its edge nearest the target.
- (NSPoint)pointerAnchor;
/// The text's own area (narrower than a fixed-width box when the lines are short).
- (NSRect)textBounds;
/// One line's height in the label's font, at scale 1.
- (CGFloat)lineHeight;
/// Draws into an unflipped context unflippedHeight tall (see INKItem); 0 draws flipped, as -drawAtScale:opacity:.
- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight;
/// The text, font and colour as attributes, at scale 1.
- (NSAttributedString *)attributedString;

/// A label from its saved form (InkKit's, or ScreenshotTool's without a "kind"), or nil.
+ (nullable instancetype)textWithPlistRepresentation:(NSDictionary *)dictionary;

@end

NS_ASSUME_NONNULL_END
