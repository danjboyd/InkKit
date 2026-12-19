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

// AppKit renamed these in macOS 11; GNUstep has the older names.
#if defined(GNUSTEP)
#define INKLineJoinRound NSRoundLineJoinStyle
#define INKLineCapRound NSRoundLineCapStyle
#else
#define INKLineJoinRound NSLineJoinStyleRound
#define INKLineCapRound NSLineCapStyleRound
#endif

NS_ASSUME_NONNULL_BEGIN

/// "r,g,b,a" in device RGB, each 0–1 with six decimals. The form ScreenshotTool's project files use.
FOUNDATION_EXPORT NSString *INKEncodeColor(NSColor * _Nullable color);
/// The reverse of INKEncodeColor; fallback (or black) for anything it can't read.
FOUNDATION_EXPORT NSColor *INKDecodeColor(id _Nullable encoded, NSColor * _Nullable fallback);

/// The same face at another size; the system font at that size if the face can't be found.
FOUNDATION_EXPORT NSFont *INKFontWithSize(NSFont *font, CGFloat size);
/// A font by its PostScript name, rebuilding macOS's hidden system faces (".SFNS-Bold"...).
FOUNDATION_EXPORT NSFont * _Nullable INKFontNamed(NSString * _Nullable name, CGFloat size);

/// Left 0, centre 1, right 2: stable codes for saved data (NSTextAlignment's values differ by platform).
FOUNDATION_EXPORT NSInteger INKTextAlignmentCode(NSTextAlignment alignment);
FOUNDATION_EXPORT NSTextAlignment INKTextAlignmentFromCode(NSInteger code);

/// A point from a saved [x, y] pair, or fallback.
FOUNDATION_EXPORT NSPoint INKPointFromPair(id _Nullable value, NSPoint fallback);
FOUNDATION_EXPORT NSArray<NSNumber *> *INKPairFromPoint(NSPoint point);

/// The colour in device RGB, so -getRed:... is safe. Colours with no RGB form (patterns, some
/// catalogue colours on GNUstep) come back as opaque black rather than raising.
FOUNDATION_EXPORT NSColor *INKDeviceRGBColor(NSColor * _Nullable color);

/// The colour with its alpha multiplied by opacity (0–1).
FOUNDATION_EXPORT NSColor *INKColorWithOpacity(NSColor *color, CGFloat opacity);

NS_ASSUME_NONNULL_END
