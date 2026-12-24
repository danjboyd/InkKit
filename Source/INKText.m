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
#include <math.h>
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
    BOOL limited = !self.widthIsFixed && self.maxWidth > 0.0;
    CGFloat wrap = self.widthIsFixed ? self.boxSize.width : (limited ? self.maxWidth : 1000000.0);
    NSSize measured = [self measureForWrapWidth:wrap];
    self.measuredSize = measured;
    CGFloat width = measured.width;
    if (self.widthIsFixed) {
        width = self.boxSize.width;
    } else {
        // Slack keeps a zoomed font, whose hinted advances run a little wider, from re-wrapping.
        width = measured.width + ceil([self pointSize] * 0.25) + 2.0;
        if (limited) {
            width = MIN(width, self.maxWidth);
        }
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

#pragma mark Pointer

- (NSRect)decoratedTextBounds {
    CGFloat outset = [self decorationOutset];
    return NSInsetRect([self textBounds], -outset, -outset);
}

- (CGFloat)pointerLineWidth {
    return MAX(2.0, round([self pointSize] * 0.08));
}

- (CGFloat)pointerHeadLength {
    return MAX(10.0, [self pointerLineWidth] * 4.0);
}

- (NSPoint)pointerAnchor {
    NSRect box = [self decoratedTextBounds];
    NSPoint target = self.pointerTarget;
    if (NSPointInRect(target, box)) {
        return target;
    }
    NSPoint anchor = NSMakePoint(MAX(NSMinX(box), MIN(target.x, NSMaxX(box))), MAX(NSMinY(box), MIN(target.y, NSMaxY(box))));
    // From inside the box, step to the edge facing the target.
    CGFloat toLeft = fabs(anchor.x - NSMinX(box)), toRight = fabs(NSMaxX(box) - anchor.x);
    CGFloat toTop = fabs(anchor.y - NSMinY(box)), toBottom = fabs(NSMaxY(box) - anchor.y);
    if (target.y > NSMaxY(box) || target.y < NSMinY(box)) {
        anchor.y = (target.y > NSMaxY(box)) ? NSMaxY(box) : NSMinY(box);
    } else if (MIN(toLeft, toRight) <= MIN(toTop, toBottom)) {
        anchor.x = (target.x > NSMaxX(box)) ? NSMaxX(box) : NSMinX(box);
    }
    return anchor;
}

/// The pointer, drawn under the label so a box covers the tail's base. World point p lands at p × scale
/// (y measured down from the top of a context unflippedHeight tall, when that's positive).
- (void)drawPointerAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight {
    NSPoint target = self.pointerTarget;
    if (NSPointInRect(target, [self decoratedTextBounds])) {
        return;
    }
    NSPoint anchor = [self pointerAnchor];
    CGFloat dx = target.x - anchor.x, dy = target.y - anchor.y;
    CGFloat length = hypot(dx, dy);
    if (length < 1.0) {
        return;
    }
    CGFloat ux = dx / length, uy = dy / length;
    NSPoint (^at)(CGFloat, CGFloat) = ^NSPoint(CGFloat x, CGFloat y) {
        return NSMakePoint(x * scale, unflippedHeight > 0.0 ? unflippedHeight - y * scale : y * scale);
    };
    NSColor *color = INKColorWithOpacity(self.color, opacity);
    [color setFill];
    [color setStroke];
    if (self.style == INKTextStyleBackground) {
        // A tail: wide where it meets the box, pointed at the target.
        NSRect box = [self decoratedTextBounds];
        CGFloat halfBase = MIN([self backgroundPadding] * 1.2, MIN(NSWidth(box), NSHeight(box)) * 0.3);
        NSPoint base = NSMakePoint(anchor.x - ux * halfBase, anchor.y - uy * halfBase);
        NSBezierPath *tail = [NSBezierPath bezierPath];
        [tail moveToPoint:at(target.x, target.y)];
        [tail lineToPoint:at(base.x - uy * halfBase, base.y + ux * halfBase)];
        [tail lineToPoint:at(base.x + uy * halfBase, base.y - ux * halfBase)];
        [tail closePath];
        [tail fill];
        return;
    }
    CGFloat head = MIN([self pointerHeadLength], length);
    NSPoint headBase = NSMakePoint(target.x - ux * head, target.y - uy * head);
    NSPoint shaftEnd = NSMakePoint(target.x - ux * head * 0.6, target.y - uy * head * 0.6);
    NSBezierPath *line = [NSBezierPath bezierPath];
    [line setLineWidth:[self pointerLineWidth] * scale];
    [line setLineCapStyle:INKLineCapRound];
    [line moveToPoint:at(anchor.x, anchor.y)];
    [line lineToPoint:at(shaftEnd.x, shaftEnd.y)];
    [line stroke];
    CGFloat halfWidth = head * 0.5;
    NSBezierPath *tip = [NSBezierPath bezierPath];
    [tip moveToPoint:at(target.x, target.y)];
    [tip lineToPoint:at(headBase.x - uy * halfWidth, headBase.y + ux * halfWidth)];
    [tip lineToPoint:at(headBase.x + uy * halfWidth, headBase.y - ux * halfWidth)];
    [tip closePath];
    [tip fill];
}

- (NSColor *)contrastingColor {
    NSColor *color = INKDeviceRGBColor(self.color);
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
    NSRect bounds = NSInsetRect(NSUnionRect(box, [self textBounds]), -outset, -outset);
    if (self.hasPointer) {
        CGFloat reach = [self pointerHeadLength] + [self pointerLineWidth];
        NSRect target = NSMakeRect(self.pointerTarget.x - reach, self.pointerTarget.y - reach, reach * 2.0, reach * 2.0);
        bounds = NSUnionRect(bounds, target);
    }
    return bounds;
}

- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    // The text itself, not empty space in a wide box.
    CGFloat reach = [self decorationOutset] + MAX(tolerance, 0.0);
    if (NSPointInRect(point, NSInsetRect([self textBounds], -reach, -reach))) {
        return YES;
    }
    if (!self.hasPointer) {
        return NO;
    }
    // ...or the pointer, but not the empty space between the label and its target.
    NSPoint a = [self pointerAnchor], b = self.pointerTarget;
    CGFloat vx = b.x - a.x, vy = b.y - a.y;
    CGFloat lengthSquared = vx * vx + vy * vy;
    CGFloat t = lengthSquared > 0.0 ? ((point.x - a.x) * vx + (point.y - a.y) * vy) / lengthSquared : 0.0;
    t = MAX(0.0, MIN(1.0, t));
    CGFloat px = a.x + t * vx - point.x, py = a.y + t * vy - point.y;
    CGFloat pointerReach = MAX(MAX(tolerance, 0.0), [self pointerHeadLength] * 0.5);
    return (px * px + py * py) <= pointerReach * pointerReach;
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
    [self drawAtScale:scale opacity:opacity unflippedHeight:0.0];
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight {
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
    // Rects are worked out top-down, then mapped for an unflipped context (export bitmaps): text
    // drawn through a flipping transform would come out mirrored.
    NSRect (^map)(NSRect) = ^NSRect(NSRect rect) {
        if (unflippedHeight > 0.0) {
            rect.origin.y = unflippedHeight - rect.origin.y - rect.size.height;
        }
        return rect;
    };
    void (^drawGlyphs)(NSColor *, CGFloat, CGFloat) = ^(NSColor *color, CGFloat dx, CGFloat dy) {
        [[self attributedStringWithText:drawn font:font color:INKColorWithOpacity(color, opacity) alignment:self.alignment]
            drawInRect:map(NSOffsetRect(box, dx, dy))];
    };

    if (self.hasPointer) {
        [self drawPointerAtScale:scale opacity:opacity unflippedHeight:unflippedHeight];
    }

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
            [[NSBezierPath bezierPathWithRoundedRect:map(pill) xRadius:radius yRadius:radius] fill];
            break;
        }
        default:
            break;
    }
    drawGlyphs([self glyphColor], 0.0, 0.0);
}

- (void)translateBy:(NSPoint)delta {
    self.origin = NSMakePoint(self.origin.x + delta.x, self.origin.y + delta.y);
    // The pointer moves with its label.
    self.pointerTarget = NSMakePoint(self.pointerTarget.x + delta.x, self.pointerTarget.y + delta.y);
}

- (id)copyWithZone:(NSZone *)zone {
    INKText *copy = [[[self class] allocWithZone:zone] initWithText:self.text font:self.font color:self.color origin:self.origin];
    copy.style = self.style;
    copy.alignment = self.alignment;
    copy.widthIsFixed = self.widthIsFixed;
    copy.maxWidth = self.maxWidth;
    copy.hasPointer = self.hasPointer;
    copy.pointerTarget = self.pointerTarget;
    // The box as it stands, not fitted afresh: a ScreenshotTool label keeps its saved box, and a
    // refit would shift right-aligned and centred text.
    copy.boxSize = self.boxSize;
    copy.measuredSize = self.measuredSize;
    return copy;
}

#pragma mark Accessibility

- (NSString *)inkDescription {
    NSString *text = [self.text stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    NSString *description = text.length ? [NSString stringWithFormat:@"Label: %@", text] : @"Empty label";
    return self.hasPointer ? [description stringByAppendingString:@", with pointer"] : description;
}

#pragma mark Saved form

- (NSDictionary *)plistRepresentation {
    NSDictionary *base = [self basePlistRepresentation];
    if (self.maxWidth > 0.0 && !self.widthIsFixed) {
        NSMutableDictionary *limited = [base mutableCopy];
        limited[@"maxWidth"] = @(self.maxWidth);
        base = limited;
    }
    if (!self.hasPointer) {
        return base; // no pointer keys, so labels without one save as InkKit 0.1 wrote them
    }
    NSMutableDictionary *withPointer = [base mutableCopy];
    withPointer[@"hasPointer"] = @YES;
    withPointer[@"pointerTarget"] = INKPairFromPoint(self.pointerTarget);
    return withPointer;
}

- (NSDictionary *)basePlistRepresentation {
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
    if (!isfinite(size) || size < 1.0) {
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
    text.hasPointer = [dictionary[@"hasPointer"] respondsToSelector:@selector(boolValue)] && [dictionary[@"hasPointer"] boolValue];
    text.pointerTarget = INKPointFromPair(dictionary[@"pointerTarget"], NSZeroPoint);
    id maxWidth = dictionary[@"maxWidth"];
    if ([maxWidth isKindOfClass:[NSNumber class]] && isfinite([maxWidth doubleValue]) && [maxWidth doubleValue] > 0.0) {
        text.maxWidth = [maxWidth doubleValue];
    }
    [text fitToText];
    if (!kind && !text.widthIsFixed && text.maxWidth <= 0.0) {
        // ScreenshotTool wraps a label at its saved box: narrower than its text means it was wrapped
        // (at the image's edge), so it keeps that width as its limit.
        NSPoint saved = INKPointFromPair(dictionary[@"boxSize"], NSZeroPoint);
        if (saved.x >= 1.0 && saved.x + 0.5 < text.boxSize.width) {
            text.maxWidth = saved.x;
            [text fitToText];
        }
    }
    if (!kind) {
        // ScreenshotTool reopens a label with its saved box as it stands, measuring the text inside
        // it, and draws the text clipped to that box. Do the same, so a project looks and saves the
        // same: a box saved where fonts measure differently (another platform) or by hand stays as
        // saved. Editing the text or font fits it afresh.
        NSPoint saved = INKPointFromPair(dictionary[@"boxSize"], NSZeroPoint);
        if (saved.x >= 1.0 && saved.y >= 1.0) {
            text.boxSize = NSMakeSize(saved.x, saved.y);
            text.measuredSize = [text measureForWrapWidth:saved.x];
        }
    }
    return text;
}

@end
