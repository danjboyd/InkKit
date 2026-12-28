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
#import "INKStroke.h"
#import "INKSupport.h"
#include <math.h>

static inline CGFloat INKSquare(CGFloat value) {
    return value * value;
}

static CGFloat INKDistanceSquaredToSegment(NSPoint p, NSPoint v, NSPoint w) {
    CGFloat l2 = INKSquare(w.x - v.x) + INKSquare(w.y - v.y);
    if (l2 == 0.0) {
        return INKSquare(p.x - v.x) + INKSquare(p.y - v.y);
    }
    CGFloat t = ((p.x - v.x) * (w.x - v.x) + (p.y - v.y) * (w.y - v.y)) / l2;
    t = MAX(0.0, MIN(1.0, t));
    return INKSquare(p.x - (v.x + t * (w.x - v.x))) + INKSquare(p.y - (v.y + t * (w.y - v.y)));
}

static const CGFloat INKHighlighterAlpha = 0.35;

@interface INKStroke ()
@property (nonatomic, strong) NSMutableArray<NSValue *> *mutablePoints;
/// The points' extent, kept up to date as points arrive, so bounds and hit tests don't walk every
/// point (a busy table has thousands of strokes).
@property (nonatomic, assign) NSRect pointExtent;
@end

@implementation INKStroke

- (instancetype)initWithType:(INKStrokeType)type color:(NSColor *)color lineWidth:(CGFloat)lineWidth {
    self = [super init];
    if (self) {
        _type = type;
        _color = [color copy] ?: [NSColor blackColor];
        _lineWidth = MAX(0.5, lineWidth);
        _mutablePoints = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)setColor:(NSColor *)color {
    _color = [color copy] ?: [NSColor blackColor];
}

- (void)setLineWidth:(CGFloat)lineWidth {
    _lineWidth = MAX(0.5, lineWidth);
}

- (void)setMutablePoints:(NSMutableArray<NSValue *> *)points {
    _mutablePoints = points;
    NSRect extent = NSZeroRect;
    BOOL first = YES;
    for (NSValue *value in points) {
        extent = [self extent:extent including:value.pointValue first:first];
        first = NO;
    }
    _pointExtent = extent;
}

- (NSRect)extent:(NSRect)extent including:(NSPoint)p first:(BOOL)first {
    if (first) {
        return NSMakeRect(p.x, p.y, 0.0, 0.0);
    }
    CGFloat minX = MIN(NSMinX(extent), p.x), minY = MIN(NSMinY(extent), p.y);
    CGFloat maxX = MAX(NSMaxX(extent), p.x), maxY = MAX(NSMaxY(extent), p.y);
    return NSMakeRect(minX, minY, maxX - minX, maxY - minY);
}

- (void)appendPoint:(NSPoint)point {
    BOOL first = self.mutablePoints.count == 0;
    [self.mutablePoints addObject:[NSValue valueWithPoint:point]];
    _pointExtent = [self extent:_pointExtent including:point first:first];
}

- (NSArray<NSValue *> *)points {
    return [self.mutablePoints copy];
}

- (NSPoint)lastPoint {
    NSValue *last = self.mutablePoints.lastObject;
    return last ? last.pointValue : NSZeroPoint;
}

- (void)addPoint:(NSPoint)point {
    NSValue *last = self.mutablePoints.lastObject;
    if (last && INKSquare(last.pointValue.x - point.x) + INKSquare(last.pointValue.y - point.y) < 0.25) {
        return;
    }
    [self appendPoint:point];
}

- (void)setEndPoint:(NSPoint)point {
    NSValue *start = self.mutablePoints.firstObject;
    if (!start) {
        [self appendPoint:point];
        return;
    }
    self.mutablePoints = [[NSMutableArray alloc] initWithObjects:start, [NSValue valueWithPoint:point], nil];
}

- (void)setStartPoint:(NSPoint)start endPoint:(NSPoint)end {
    self.mutablePoints = [[NSMutableArray alloc] initWithObjects:[NSValue valueWithPoint:start], nil];
    [self setEndPoint:end];
}

- (BOOL)isShape {
    return self.type == INKStrokeTypeArrow || self.type == INKStrokeTypeRectangle;
}

- (NSRect)shapeRect {
    if (self.mutablePoints.count == 0) {
        return NSZeroRect;
    }
    NSPoint a = self.mutablePoints.firstObject.pointValue;
    NSPoint b = self.mutablePoints.lastObject.pointValue;
    return NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(b.x - a.x), fabs(b.y - a.y));
}

- (CGFloat)arrowHeadLength {
    return MAX(10.0, self.lineWidth * 4.0);
}

- (CGFloat)outlineWidth {
    return self.outlined ? MAX(1.5, self.lineWidth * 0.6) : 0.0;
}

#pragma mark Drawing

- (NSColor *)strokeColorWithOpacity:(CGFloat)opacity {
    NSColor *color = self.color;
    if (self.type == INKStrokeTypeHighlighter) {
        NSColor *device = INKDeviceRGBColor(color);
        color = [device colorWithAlphaComponent:INKHighlighterAlpha];
    }
    // GNUstep drops strokes in some colour spaces; device RGB draws everywhere.
    NSColor *device = INKDeviceRGBColor(color);
    return INKColorWithOpacity(device, opacity);
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
    [self drawAtScale:scale opacity:opacity unflippedHeight:0.0];
}

/// World point p in the context being drawn: p × scale, flipped to height − y × scale when
/// unflippedHeight is set. Mapping the points, rather than drawing through a flipping transform,
/// rasterises exports as ScreenshotTool's do.
static NSPoint INKMapPoint(NSPoint p, CGFloat scale, CGFloat unflippedHeight) {
    return NSMakePoint(p.x * scale, unflippedHeight > 0.0 ? unflippedHeight - p.y * scale : p.y * scale);
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight {
    if (self.mutablePoints.count == 0 || scale <= 0.0 || opacity <= 0.0) {
        return;
    }
    if (self.type == INKStrokeTypeArrow) {
        [self drawArrowAtScale:scale opacity:opacity unflippedHeight:unflippedHeight];
        return;
    }
    if (self.type == INKStrokeTypeRectangle) {
        [self drawRectangleAtScale:scale opacity:opacity unflippedHeight:unflippedHeight];
        return;
    }
    NSColor *color = [self strokeColorWithOpacity:opacity];
    if (self.mutablePoints.count == 1) {
        NSPoint p = INKMapPoint(self.mutablePoints.firstObject.pointValue, scale, unflippedHeight);
        CGFloat diameter = MAX(self.lineWidth * scale, 1.0);
        [color setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - diameter * 0.5, p.y - diameter * 0.5,
                                                            diameter, diameter)] fill];
        return;
    }
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setLineJoinStyle:INKLineJoinRound];
    [path setLineCapStyle:INKLineCapRound];
    [path setLineWidth:self.lineWidth * scale];
    BOOL first = YES;
    for (NSValue *value in self.mutablePoints) {
        NSPoint p = INKMapPoint(value.pointValue, scale, unflippedHeight);
        if (first) {
            [path moveToPoint:p];
            first = NO;
        } else {
            [path lineToPoint:p];
        }
    }
    [color setStroke];
    [path stroke];
}

- (void)drawArrowAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight {
    if (self.mutablePoints.count < 2) {
        return;
    }
    NSPoint start = self.mutablePoints.firstObject.pointValue;
    NSPoint end = self.mutablePoints.lastObject.pointValue;
    CGFloat dx = end.x - start.x, dy = end.y - start.y;
    CGFloat length = hypot(dx, dy);
    if (length < 0.5) {
        return;
    }
    CGFloat ux = dx / length, uy = dy / length;
    CGFloat head = MIN([self arrowHeadLength], length);
    CGFloat halfWidth = head * 0.5;
    // The shaft stops inside the head so its round cap doesn't poke through the tip.
    NSPoint base = NSMakePoint(end.x - ux * head, end.y - uy * head);
    NSPoint shaftEnd = NSMakePoint(end.x - ux * head * 0.6, end.y - uy * head * 0.6);
    NSPoint (^s)(NSPoint) = ^NSPoint(NSPoint p) {
        return INKMapPoint(p, scale, unflippedHeight);
    };

    NSBezierPath *shaft = [NSBezierPath bezierPath];
    [shaft setLineCapStyle:INKLineCapRound];
    [shaft moveToPoint:s(start)];
    [shaft lineToPoint:s(shaftEnd)];

    NSBezierPath *tip = [NSBezierPath bezierPath];
    [tip setLineJoinStyle:INKLineJoinRound];
    [tip moveToPoint:s(end)];
    [tip lineToPoint:s(NSMakePoint(base.x - uy * halfWidth, base.y + ux * halfWidth))];
    [tip lineToPoint:s(NSMakePoint(base.x + uy * halfWidth, base.y - ux * halfWidth))];
    [tip closePath];

    CGFloat tipWidth = MAX(1.0, self.lineWidth * 0.5);
    CGFloat outline = [self outlineWidth];
    NSMutableArray<NSColor *> *colors = [NSMutableArray array];
    NSMutableArray<NSNumber *> *extras = [NSMutableArray array];
    if (outline > 0.0) {
        [colors addObject:INKColorWithOpacity([NSColor whiteColor], opacity)];
        [extras addObject:@(outline * 2.0)];
    }
    [colors addObject:[self strokeColorWithOpacity:opacity]];
    [extras addObject:@0.0];
    for (NSUInteger pass = 0; pass < colors.count; pass++) {
        CGFloat extra = extras[pass].doubleValue;
        [colors[pass] setStroke];
        [colors[pass] setFill];
        [shaft setLineWidth:(self.lineWidth + extra) * scale];
        [shaft stroke];
        [tip setLineWidth:(tipWidth + extra) * scale];
        [tip fill];
        [tip stroke];
    }
}

- (void)drawRectangleAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight {
    NSRect rect = [self shapeRect];
    if (NSWidth(rect) < 0.5 && NSHeight(rect) < 0.5) {
        return;
    }
    NSRect scaled = NSMakeRect(rect.origin.x * scale, rect.origin.y * scale, rect.size.width * scale, rect.size.height * scale);
    if (unflippedHeight > 0.0) {
        scaled.origin.y = unflippedHeight - NSMaxY(scaled);
    }
    CGFloat radius = MIN(4.0 * scale, MIN(NSWidth(scaled), NSHeight(scaled)) * 0.5);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:scaled xRadius:radius yRadius:radius];
    [path setLineJoinStyle:INKLineJoinRound];
    CGFloat outline = [self outlineWidth];
    if (outline > 0.0) {
        [INKColorWithOpacity([NSColor whiteColor], opacity) setStroke];
        [path setLineWidth:(self.lineWidth + outline * 2.0) * scale];
        [path stroke];
    }
    [[self strokeColorWithOpacity:opacity] setStroke];
    [path setLineWidth:self.lineWidth * scale];
    [path stroke];
}

#pragma mark Geometry

- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    if (self.mutablePoints.count == 0) {
        return NO;
    }
    CGFloat reach2 = INKSquare(MAX(tolerance, self.lineWidth * 0.5 + [self outlineWidth]));
    // Nothing outside the bounds (which cover the head and outline) can be on the stroke.
    CGFloat slack = MAX(tolerance, 0.0);
    if (!NSPointInRect(point, NSInsetRect([self bounds], -slack, -slack))) {
        return NO;
    }
    if (self.type == INKStrokeTypeRectangle) {
        NSRect rect = [self shapeRect];
        NSPoint corners[4] = { NSMakePoint(NSMinX(rect), NSMinY(rect)), NSMakePoint(NSMaxX(rect), NSMinY(rect)),
                               NSMakePoint(NSMaxX(rect), NSMaxY(rect)), NSMakePoint(NSMinX(rect), NSMaxY(rect)) };
        for (NSInteger side = 0; side < 4; side++) {
            if (INKDistanceSquaredToSegment(point, corners[side], corners[(side + 1) % 4]) <= reach2) {
                return YES;
            }
        }
        return NO;
    }
    if (self.mutablePoints.count == 1) {
        NSPoint only = self.mutablePoints.firstObject.pointValue;
        return INKSquare(point.x - only.x) + INKSquare(point.y - only.y) <= reach2;
    }
    for (NSUInteger index = 0; index + 1 < self.mutablePoints.count; index++) {
        if (INKDistanceSquaredToSegment(point, self.mutablePoints[index].pointValue, self.mutablePoints[index + 1].pointValue) <= reach2) {
            return YES;
        }
    }
    if (self.type == INKStrokeTypeArrow) {
        // The head is wider than the shaft.
        NSPoint end = self.mutablePoints.lastObject.pointValue;
        CGFloat reach = [self arrowHeadLength] * 0.6 + tolerance;
        return INKSquare(point.x - end.x) + INKSquare(point.y - end.y) <= INKSquare(reach);
    }
    return NO;
}

- (NSRect)bounds {
    if (self.mutablePoints.count == 0) {
        return NSZeroRect;
    }
    NSRect extent = self.pointExtent;
    CGFloat minX = NSMinX(extent), maxX = NSMaxX(extent), minY = NSMinY(extent), maxY = NSMaxY(extent);
    CGFloat inset = MAX(self.lineWidth, 1.0) * 0.5 + [self outlineWidth];
    if (self.type == INKStrokeTypeArrow) {
        inset = MAX(inset, [self arrowHeadLength] * 0.5 + 1.0 + [self outlineWidth]); // the head's wings
    }
    return NSMakeRect(minX - inset, minY - inset, (maxX - minX) + inset * 2.0, (maxY - minY) + inset * 2.0);
}

- (void)translateBy:(NSPoint)delta {
    NSMutableArray<NSValue *> *moved = [[NSMutableArray alloc] initWithCapacity:self.mutablePoints.count];
    for (NSValue *value in self.mutablePoints) {
        [moved addObject:[NSValue valueWithPoint:NSMakePoint(value.pointValue.x + delta.x, value.pointValue.y + delta.y)]];
    }
    self.mutablePoints = moved;
}

- (id)copyWithZone:(NSZone *)zone {
    INKStroke *copy = [[[self class] allocWithZone:zone] initWithType:self.type color:self.color lineWidth:self.lineWidth];
    copy.outlined = self.outlined;
    copy.mutablePoints = [self.mutablePoints mutableCopy];
    return copy;
}

#pragma mark Accessibility

- (NSString *)inkDescription {
    switch (self.type) {
        case INKStrokeTypeHighlighter: return @"Highlight";
        case INKStrokeTypeArrow: return @"Arrow";
        case INKStrokeTypeRectangle: return @"Rectangle";
        case INKStrokeTypePen:
        default: return @"Pen stroke";
    }
}

#pragma mark Saved form

- (NSDictionary *)plistRepresentation {
    NSMutableArray *points = [[NSMutableArray alloc] initWithCapacity:self.mutablePoints.count];
    for (NSValue *value in self.mutablePoints) {
        [points addObject:INKPairFromPoint(value.pointValue)];
    }
    NSMutableDictionary *plist = [@{ @"kind": @"stroke",
                                     @"type": @(self.type),
                                     @"color": INKEncodeColor(self.color),
                                     @"lineWidth": @(self.lineWidth),
                                     @"points": points } mutableCopy];
    if (self.outlined) {
        plist[@"outlined"] = @YES;
    }
    return plist;
}

+ (instancetype)strokeWithPlistRepresentation:(NSDictionary *)dictionary {
    if (![dictionary isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    id kind = dictionary[@"kind"];
    if (kind && ![kind isEqual:@"stroke"]) {
        return nil;
    }
    id typeValue = dictionary[@"type"];
    NSArray *points = dictionary[@"points"];
    if (![typeValue isKindOfClass:[NSNumber class]] || ![points isKindOfClass:[NSArray class]] || points.count == 0) {
        return nil;
    }
    NSInteger type = [typeValue integerValue];
    if (type < INKStrokeTypePen || type > INKStrokeTypeRectangle) {
        return nil;
    }
    id widthValue = dictionary[@"lineWidth"];
    CGFloat width = [widthValue isKindOfClass:[NSNumber class]] ? [widthValue doubleValue] : 2.0;
    INKStroke *stroke = [[self alloc] initWithType:(INKStrokeType)type
                                             color:INKDecodeColor(dictionary[@"color"], [NSColor blackColor])
                                         lineWidth:(isfinite(width) ? width : 2.0)];
    if (!kind && !dictionary[@"outlined"]) {
        // ScreenshotTool draws every arrow and rectangle over a white outline, and doesn't save it.
        stroke.outlined = (type == INKStrokeTypeArrow || type == INKStrokeTypeRectangle);
    } else {
        stroke.outlined = [dictionary[@"outlined"] respondsToSelector:@selector(boolValue)] && [dictionary[@"outlined"] boolValue];
    }
    NSPoint invalid = NSMakePoint(NAN, NAN);
    for (id pair in points) {
        NSPoint p = INKPointFromPair(pair, invalid);
        if (p.x != p.x) {
            return nil;
        }
        if ([stroke isShape] && stroke.mutablePoints.count >= 1) {
            [stroke setEndPoint:p];
        } else {
            [stroke addPoint:p];
        }
    }
    return stroke;
}

@end
