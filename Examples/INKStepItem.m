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
#import "INKStepItem.h"
#import "INKSupport.h"

NSString * const INKStepItemKind = @"screenshottool-stroke-4";

@implementation INKStepItem

- (instancetype)initWithCenter:(NSPoint)center number:(NSInteger)number color:(NSColor *)color lineWidth:(CGFloat)lineWidth {
    self = [super init];
    if (self) {
        _center = center;
        _number = MAX(1, number);
        _color = [color copy] ?: [NSColor redColor];
        _lineWidth = MAX(0.5, lineWidth);
    }
    return self;
}

- (CGFloat)diameter {
    return MAX(22.0, 14.0 + self.lineWidth * 4.0);
}

/// The white ring round the disc, and the soft shadow 2 below it, 4 passes wide.
static const CGFloat INKStepRing = 2.0;
static const CGFloat INKStepDrop = 2.0;
static const NSInteger INKStepShadowPasses = 4;

- (NSRect)bounds {
    CGFloat r = self.diameter * 0.5 + INKStepRing + INKStepShadowPasses;
    return NSMakeRect(self.center.x - r, self.center.y - r, r * 2.0, r * 2.0 + INKStepDrop);
}

- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    // As ScreenshotTool: the disc and its ring, plus the tolerance.
    CGFloat reach = self.diameter * 0.5 + INKStepRing + tolerance;
    return hypot(point.x - self.center.x, point.y - self.center.y) <= reach;
}

- (void)translateBy:(NSPoint)delta {
    self.center = NSMakePoint(self.center.x + delta.x, self.center.y + delta.y);
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
    [self drawAtScale:scale opacity:opacity unflippedHeight:0.0];
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight {
    if (scale <= 0.0 || opacity <= 0.0) {
        return;
    }
    BOOL unflipped = unflippedHeight > 0.0;
    NSPoint c = NSMakePoint(self.center.x * scale, unflipped ? unflippedHeight - self.center.y * scale : self.center.y * scale);
    CGFloat radius = self.diameter * 0.5 * scale;
    CGFloat ring = INKStepRing * scale;
    CGFloat drop = (unflipped ? -INKStepDrop : INKStepDrop) * scale; // below, either way up
    for (NSInteger pass = INKStepShadowPasses; pass >= 1; pass--) {
        [[NSColor colorWithDeviceWhite:0.0 alpha:0.06 * opacity] setFill];
        CGFloat r = radius + ring + pass * scale;
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - r, c.y + drop - r, r * 2.0, r * 2.0)] fill];
    }
    [INKColorWithOpacity([NSColor whiteColor], opacity) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - radius - ring, c.y - radius - ring,
                                                        (radius + ring) * 2.0, (radius + ring) * 2.0)] fill];
    NSColor *disc = INKDeviceRGBColor(self.color);
    [INKColorWithOpacity(disc, opacity) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - radius, c.y - radius, radius * 2.0, radius * 2.0)] fill];

    CGFloat luminance = 0.2126 * disc.redComponent + 0.7152 * disc.greenComponent + 0.0722 * disc.blueComponent;
    NSColor *ink = INKColorWithOpacity(luminance > 0.6 ? [NSColor blackColor] : [NSColor whiteColor], opacity);
    NSFont *font = [NSFont boldSystemFontOfSize:MAX(9.0, radius)];
    NSString *label = [NSString stringWithFormat:@"%ld", (long)MAX(1, self.number)];
    NSDictionary *attributes = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: ink };
    NSSize size = [label sizeWithAttributes:attributes];
    [label drawAtPoint:NSMakePoint(c.x - size.width * 0.5, c.y - size.height * 0.5) withAttributes:attributes];
}

- (NSString *)inkDescription {
    return [NSString stringWithFormat:@"Step %ld", (long)MAX(1, self.number)];
}

- (id)copyWithZone:(NSZone *)zone {
    return [[[self class] allocWithZone:zone] initWithCenter:self.center number:self.number color:self.color lineWidth:self.lineWidth];
}

#pragma mark Saved form

- (NSDictionary *)plistRepresentation {
    // ScreenshotTool's MarkupStroke form for a step, plus the kind.
    return @{ @"kind": INKStepItemKind,
              @"type": @4,
              @"color": INKEncodeColor(self.color),
              @"lineWidth": @(self.lineWidth),
              @"points": @[INKPairFromPoint(self.center)],
              @"number": @(self.number) };
}

+ (id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary {
    NSArray *points = dictionary[@"points"];
    if (![points isKindOfClass:[NSArray class]] || points.count == 0) {
        return nil;
    }
    NSPoint invalid = NSMakePoint(NAN, NAN);
    NSPoint center = INKPointFromPair(points.firstObject, invalid);
    if (center.x != center.x) {
        return nil;
    }
    id width = dictionary[@"lineWidth"];
    id number = dictionary[@"number"];
    return [[self alloc] initWithCenter:center
                                 number:([number respondsToSelector:@selector(integerValue)] ? [number integerValue] : 1)
                                  color:INKDecodeColor(dictionary[@"color"], [NSColor redColor])
                              lineWidth:([width isKindOfClass:[NSNumber class]] ? [width doubleValue] : 3.0)];
}

@end
