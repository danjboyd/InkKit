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
#import "INKText.h"
#import "INKSupport.h"
#include <float.h>

static CGFloat INKLineHeightForFont(NSFont *font) {
    if (!font) {
        return 14.0;
    }
    return ceil([font ascender] - [font descender] + [font leading]);
}

@interface INKText ()
@property (nonatomic, assign, readwrite) NSSize measuredSize;
@end

@implementation INKText

- (instancetype)initWithText:(NSString *)text font:(NSFont *)font color:(NSColor *)color origin:(NSPoint)origin {
    self = [super init];
    if (self) {
        _text = [text copy] ?: @"";
        _font = font ?: [NSFont systemFontOfSize:18.0];
        _color = [color copy] ?: [NSColor blackColor];
        _origin = origin;
        _alignment = NSTextAlignmentLeft;
        _boxSize = NSMakeSize(1.0, 1.0);
        [self fitToText];
    }
    return self;
}

- (void)setText:(NSString *)text {
    _text = [text copy] ?: @"";
    [self fitToText];
}

- (void)setFont:(NSFont *)font {
    _font = font ?: [NSFont systemFontOfSize:18.0];
    [self fitToText];
}

- (void)setColor:(NSColor *)color {
    _color = [color copy] ?: [NSColor blackColor];
}

- (void)setBoxSize:(NSSize)boxSize {
    _boxSize = NSMakeSize(MAX(1.0, boxSize.width), MAX(1.0, boxSize.height));
}

- (CGFloat)lineHeight {
    return INKLineHeightForFont(self.font);
}

- (CGFloat)pointSize {
    return self.font.pointSize > 0.0 ? self.font.pointSize : 18.0;
}

#pragma mark Layout

- (NSAttributedString *)attributedStringWithText:(NSString *)text font:(NSFont *)font color:(NSColor *)color
                                       alignment:(NSTextAlignment)alignment {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    paragraph.alignment = alignment;
    return [[NSAttributedString alloc] initWithString:text
                                           attributes:@{ NSFontAttributeName: font,
                                                         NSForegroundColorAttributeName: color,
                                                         NSParagraphStyleAttributeName: paragraph }];
}

- (NSAttributedString *)attributedString {
    return [self attributedStringWithText:self.text font:self.font color:self.color alignment:self.alignment];
}

- (NSSize)measureForWrapWidth:(CGFloat)wrapWidth {
    CGFloat lineHeight = [self lineHeight];
    if (self.text.length == 0) {
        return NSMakeSize(MAX(1.0, lineHeight * 0.8), lineHeight);
    }
    NSRect bounding = [[self attributedString] boundingRectWithSize:NSMakeSize(MAX(1.0, wrapWidth), FLT_MAX)
                                                            options:(NSStringDrawingUsesLineFragmentOrigin |
                                                                     NSStringDrawingUsesFontLeading)];
    return NSMakeSize(ceil(MAX(bounding.size.width, 1.0)), ceil(MAX(bounding.size.height, lineHeight)));
}

- (void)fitToText {
    CGFloat wrap = self.widthIsFixed ? self.boxSize.width : 1000000.0;
    NSSize measured = [self measureForWrapWidth:wrap];
    self.measuredSize = measured;
    CGFloat width = measured.width;
    if (self.widthIsFixed) {
        width = self.boxSize.width;
    } else {
        // Slack keeps a zoomed font, whose hinted advances run a little wider, from re-wrapping.
        width = measured.width + ceil([self pointSize] * 0.25) + 2.0;
    }
    _boxSize = NSMakeSize(MAX(1.0, ceil(width)), MAX(1.0, ceil(MAX(measured.height, [self lineHeight]))));
}

/// The text with a newline wherever it wraps at scale 1, so a zoomed font breaks its lines in the
/// same places.
- (NSString *)textWithLinesBrokenAsAtFullSize {
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:[self attributedString]];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    NSTextContainer *container = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(MAX(1.0, self.boxSize.width), FLT_MAX)];
    container.lineFragmentPadding = 0.0;
    [layout addTextContainer:container];
    [storage addLayoutManager:layout];
    NSString *whole = storage.string;
    NSMutableArray<NSString *> *lines = [[NSMutableArray alloc] init];
    NSUInteger glyph = 0, glyphs = [layout numberOfGlyphs];
    while (glyph < glyphs) {
        NSRange lineGlyphs = NSMakeRange(0, 0);
        [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:&lineGlyphs];
        if (lineGlyphs.length == 0) {
            break;
        }
        NSRange characters = [layout characterRangeForGlyphRange:lineGlyphs actualGlyphRange:NULL];
        NSString *line = [whole substringWithRange:characters];
        if ([line hasSuffix:@"\n"]) {
            line = [line substringToIndex:line.length - 1];
        } else {
            NSUInteger end = line.length;
            while (end > 0 && [line characterAtIndex:end - 1] == ' ') {
                end--;
            }
            line = [line substringToIndex:end];
        }
        [lines addObject:line];
        glyph = NSMaxRange(lineGlyphs);
    }
    NSString *broken = [lines componentsJoinedByString:@"\n"];
    return [whole hasSuffix:@"\n"] ? [broken stringByAppendingString:@"\n"] : broken;
}

- (CGFloat)alignmentOffset {
    CGFloat spare = MAX(0.0, self.boxSize.width - self.measuredSize.width);
    switch (self.alignment) {
        case NSTextAlignmentCenter:
            return floor(spare * 0.5);
        case NSTextAlignmentRight:
            return spare;
        default:
            return 0.0;
    }
}

- (NSRect)textBounds {
    return NSMakeRect(self.origin.x + [self alignmentOffset], self.origin.y, self.measuredSize.width, self.measuredSize.height);
}

#pragma mark Style

- (CGFloat)outlineWidth {
    return MAX(1.0, round([self pointSize] * 0.07 * 2.0) / 2.0);
}

- (CGFloat)shadowOffset {
    return MAX(1.0, round([self pointSize] * 0.06));
}

- (CGFloat)backgroundPadding {
    return round([self pointSize] * 0.3) + 2.0;
}

- (CGFloat)decorationOutset {
    switch (self.style) {
        case INKTextStyleOutline:
            return ceil([self outlineWidth]);
        case INKTextStyleShadow:
            return ceil([self shadowOffset] * 1.5);
        case INKTextStyleBackground:
            return [self backgroundPadding];
        default:
            return 0.0;
    }
}

- (NSColor *)contrastingColor {
    NSColor *color = [self.color colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]] ?: self.color;
    CGFloat red = 1.0, green = 1.0, blue = 1.0, alpha = 1.0;
    [color getRed:&red green:&green blue:&blue alpha:&alpha];
    CGFloat luminance = (0.2126 * red) + (0.7152 * green) + (0.0722 * blue);
    return luminance > 0.55 ? [NSColor blackColor] : [NSColor whiteColor];
}

- (NSColor *)glyphColor {
    return self.style == INKTextStyleBackground ? [self contrastingColor] : self.color;
}

#pragma mark INKItem

- (NSRect)bounds {
    CGFloat outset = [self decorationOutset];
    NSRect box = NSMakeRect(self.origin.x, self.origin.y, self.boxSize.width, self.boxSize.height);
    return NSInsetRect(NSUnionRect(box, [self textBounds]), -outset, -outset);
}

- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    // The text itself, not empty space in a wide box.
    CGFloat reach = [self decorationOutset] + MAX(tolerance, 0.0);
    return NSPointInRect(point, NSInsetRect([self textBounds], -reach, -reach));
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
    if (self.text.length == 0 || scale <= 0.0 || opacity <= 0.0) {
        return;
    }
    // Lay out with a font scaled to the zoom rather than scaling glyphs through a transform:
    // hinted advances don't scale evenly and the spacing breaks.
    NSFont *font = self.font;
    NSString *drawn = self.text;
    NSRect box = NSMakeRect(self.origin.x * scale, self.origin.y * scale, self.boxSize.width * scale, self.boxSize.height * scale);
    NSRect used = NSMakeRect((self.origin.x + [self alignmentOffset]) * scale, self.origin.y * scale,
                             self.measuredSize.width * scale, self.measuredSize.height * scale);
    if (fabs(scale - 1.0) > 0.0001) {
        font = INKFontWithSize(self.font, MAX(1.0, self.font.pointSize * scale));
        drawn = [self textWithLinesBrokenAsAtFullSize];
        NSRect laidOut = [[self attributedStringWithText:drawn font:font color:[NSColor blackColor] alignment:NSTextAlignmentLeft]
            boundingRectWithSize:NSMakeSize(1000000.0, FLT_MAX)
                         options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)];
        used.size = NSMakeSize(ceil(MAX(laidOut.size.width, 1.0)), ceil(MAX(laidOut.size.height, INKLineHeightForFont(font))));
        CGFloat spare = box.size.width - used.size.width;
        if (spare < 0.0) {
            box.origin.x += (self.alignment == NSTextAlignmentRight) ? spare : (self.alignment == NSTextAlignmentCenter) ? spare * 0.5 : 0.0;
            box.size.width = used.size.width;
            spare = 0.0;
        }
        used.origin.x = NSMinX(box) + ((self.alignment == NSTextAlignmentRight) ? spare
                                       : (self.alignment == NSTextAlignmentCenter) ? floor(spare * 0.5) : 0.0);
        box.size.height = MAX(box.size.height, used.size.height);
    }
    void (^drawGlyphs)(NSColor *, CGFloat, CGFloat) = ^(NSColor *color, CGFloat dx, CGFloat dy) {
        [[self attributedStringWithText:drawn font:font color:INKColorWithOpacity(color, opacity) alignment:self.alignment]
            drawInRect:NSOffsetRect(box, dx, dy)];
    };

    switch (self.style) {
        case INKTextStyleOutline: {
            // Copies of the text in a ring round it: an outline that works with any font.
            CGFloat width = [self outlineWidth] * scale;
            NSColor *outline = [self contrastingColor];
            for (NSInteger step = 0; step < 16; step++) {
                CGFloat angle = (M_PI * 2.0 * step) / 16.0;
                drawGlyphs(outline, cos(angle) * width, sin(angle) * width);
            }
            break;
        }
        case INKTextStyleShadow: {
            CGFloat offset = [self shadowOffset] * scale;
            drawGlyphs([NSColor colorWithDeviceWhite:0.0 alpha:0.18], offset * 1.5, offset * 1.5);
            drawGlyphs([NSColor colorWithDeviceWhite:0.0 alpha:0.30], offset, offset);
            drawGlyphs([NSColor colorWithDeviceWhite:0.0 alpha:0.30], offset * 0.5, offset * 0.5);
            break;
        }
        case INKTextStyleBackground: {
            CGFloat padding = [self backgroundPadding] * scale;
            NSRect pill = NSInsetRect(used, -padding, -padding);
            CGFloat radius = MIN(padding * 1.2, pill.size.height * 0.5);
            [INKColorWithOpacity(self.color, opacity) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:radius yRadius:radius] fill];
            break;
        }
        default:
            break;
    }
    drawGlyphs([self glyphColor], 0.0, 0.0);
}

- (void)translateBy:(NSPoint)delta {
    self.origin = NSMakePoint(self.origin.x + delta.x, self.origin.y + delta.y);
}

- (id)copyWithZone:(NSZone *)zone {
    INKText *copy = [[[self class] allocWithZone:zone] initWithText:self.text font:self.font color:self.color origin:self.origin];
    copy.style = self.style;
    copy.alignment = self.alignment;
    copy.widthIsFixed = self.widthIsFixed;
    copy.boxSize = self.boxSize;
    [copy fitToText];
    return copy;
}

#pragma mark Saved form

- (NSDictionary *)plistRepresentation {
    return @{ @"kind": @"text",
              @"text": self.text,
              @"fontName": self.font.fontName ?: @"",
              @"fontSize": @(self.font.pointSize),
              @"color": INKEncodeColor(self.color),
              @"origin": INKPairFromPoint(self.origin),
              @"boxSize": INKPairFromPoint(NSMakePoint(self.boxSize.width, self.boxSize.height)),
              @"widthIsFixed": @(self.widthIsFixed),
              @"style": @(self.style),
              @"alignment": @(INKTextAlignmentCode(self.alignment)) };
}

+ (instancetype)textWithPlistRepresentation:(NSDictionary *)dictionary {
    if (![dictionary isKindOfClass:[NSDictionary class]] || ![dictionary[@"text"] isKindOfClass:[NSString class]]) {
        return nil;
    }
    id kind = dictionary[@"kind"];
    if (kind && ![kind isEqual:@"text"]) {
        return nil;
    }
    id sizeValue = dictionary[@"fontSize"];
    double size = [sizeValue isKindOfClass:[NSNumber class]] ? [sizeValue doubleValue] : 18.0;
    if (size != size || size < 1.0) {
        size = 18.0;
    }
    NSString *fontName = [dictionary[@"fontName"] isKindOfClass:[NSString class]] ? dictionary[@"fontName"] : @"";
    NSFont *font = INKFontNamed(fontName, size) ?: [NSFont systemFontOfSize:size];
    INKText *text = [[self alloc] initWithText:dictionary[@"text"]
                                          font:font
                                         color:INKDecodeColor(dictionary[@"color"], [NSColor blackColor])
                                        origin:INKPointFromPair(dictionary[@"origin"], NSZeroPoint)];
    NSInteger style = [dictionary[@"style"] respondsToSelector:@selector(integerValue)] ? [dictionary[@"style"] integerValue] : 0;
    text.style = (style >= INKTextStylePlain && style <= INKTextStyleBackground) ? (INKTextStyle)style : INKTextStylePlain;
    NSInteger alignment = [dictionary[@"alignment"] respondsToSelector:@selector(integerValue)] ? [dictionary[@"alignment"] integerValue] : 0;
    text.alignment = INKTextAlignmentFromCode(alignment);
    text.widthIsFixed = [dictionary[@"widthIsFixed"] respondsToSelector:@selector(boolValue)] && [dictionary[@"widthIsFixed"] boolValue];
    if (text.widthIsFixed) {
        NSPoint box = INKPointFromPair(dictionary[@"boxSize"], NSMakePoint(200.0, 1.0));
        text.boxSize = NSMakeSize(box.x, box.y);
    }
    [text fitToText];
    return text;
}

@end
