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
#import "INKSupport.h"
#include <math.h>

static CGFloat INKClamp01(double value) {
    if (value != value) { // NaN
        return 0.0;
    }
    return (CGFloat)MAX(0.0, MIN(1.0, value));
}

NSColor *INKDeviceRGBColor(NSColor *color) {
    if (!color) {
        return [NSColor colorWithDeviceRed:0.0 green:0.0 blue:0.0 alpha:1.0];
    }
    NSColor *device = nil;
    @try {
        device = [color colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
#if defined(GNUSTEP)
        // GNUstep's -colorUsingColorSpace: misses some spaces its name-based form handles.
        if (!device) {
            device = [color colorUsingColorSpaceName:NSDeviceRGBColorSpace];
        }
#endif
    } @catch (NSException *exception) {
        device = nil;
    }
    return device ?: [NSColor colorWithDeviceRed:0.0 green:0.0 blue:0.0 alpha:1.0];
}

NSString *INKEncodeColor(NSColor *color) {
    if (!color) {
        return @"";
    }
    NSColor *device = INKDeviceRGBColor(color);
    CGFloat r = 0.0, g = 0.0, b = 0.0, a = 1.0;
    [device getRed:&r green:&g blue:&b alpha:&a];
    return [NSString stringWithFormat:@"%.6f,%.6f,%.6f,%.6f", INKClamp01(r), INKClamp01(g), INKClamp01(b), INKClamp01(a)];
}

NSColor *INKDecodeColor(id encoded, NSColor *fallback) {
    NSColor *fallbackColor = fallback ? [fallback copy] : [NSColor blackColor];
    if (![encoded isKindOfClass:[NSString class]] || [(NSString *)encoded length] == 0) {
        return fallbackColor;
    }
    NSArray<NSString *> *components = [(NSString *)encoded componentsSeparatedByString:@","];
    if (components.count < 3) {
        return fallbackColor;
    }
    CGFloat r = INKClamp01(components[0].doubleValue);
    CGFloat g = INKClamp01(components[1].doubleValue);
    CGFloat b = INKClamp01(components[2].doubleValue);
    CGFloat a = components.count >= 4 ? INKClamp01(components[3].doubleValue) : 1.0;
    return [NSColor colorWithDeviceRed:r green:g blue:b alpha:a];
}

NSFont *INKFontWithSize(NSFont *font, CGFloat size) {
#if defined(GNUSTEP)
    NSFont *resized = [NSFont fontWithName:font.fontName size:size];
#else
    NSFont *resized = [NSFont fontWithDescriptor:font.fontDescriptor size:size];
#endif
    return resized ?: [NSFont systemFontOfSize:size];
}

NSFont *INKFontNamed(NSString *name, CGFloat size) {
    if (name.length == 0) {
        return nil;
    }
#if !defined(GNUSTEP)
    // The system font's faces are named ".AppleSystemUIFont", ".SFNS-Bold"... CoreText won't look
    // these up by name, so rebuild the face.
    if ([name hasPrefix:@"."]) {
        NSFontManager *fonts = [NSFontManager sharedFontManager];
        NSFont *font = [NSFont systemFontOfSize:size];
        if ([name rangeOfString:@"Bold"].location != NSNotFound) {
            font = [fonts convertFont:font toHaveTrait:NSBoldFontMask];
        }
        if ([name rangeOfString:@"Italic"].location != NSNotFound) {
            font = [fonts convertFont:font toHaveTrait:NSItalicFontMask];
        }
        return font;
    }
#endif
    return [NSFont fontWithName:name size:size];
}

NSInteger INKTextAlignmentCode(NSTextAlignment alignment) {
    switch (alignment) {
        case NSTextAlignmentCenter:
            return 1;
        case NSTextAlignmentRight:
            return 2;
        default:
            return 0;
    }
}

NSTextAlignment INKTextAlignmentFromCode(NSInteger code) {
    switch (code) {
        case 1:
            return NSTextAlignmentCenter;
        case 2:
            return NSTextAlignmentRight;
        default:
            return NSTextAlignmentLeft;
    }
}

NSPoint INKPointFromPair(id value, NSPoint fallback) {
    if (![value isKindOfClass:[NSArray class]] || [(NSArray *)value count] < 2) {
        return fallback;
    }
    id x = ((NSArray *)value)[0], y = ((NSArray *)value)[1];
    if (![x isKindOfClass:[NSNumber class]] || ![y isKindOfClass:[NSNumber class]]) {
        return fallback;
    }
    double px = [x doubleValue], py = [y doubleValue];
    if (!isfinite(px) || !isfinite(py)) {
        return fallback;
    }
    return NSMakePoint(px, py);
}

NSArray<NSNumber *> *INKPairFromPoint(NSPoint point) {
    return @[@(point.x), @(point.y)];
}

NSColor *INKColorWithOpacity(NSColor *color, CGFloat opacity) {
    if (opacity >= 1.0) {
        return color;
    }
    NSColor *device = INKDeviceRGBColor(color);
    return [device colorWithAlphaComponent:device.alphaComponent * MAX(0.0, opacity)];
}
