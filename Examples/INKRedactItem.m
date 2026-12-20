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
#import "INKRedactItem.h"
#import "INKSupport.h"

NSString * const INKRedactItemKind = @"screenshottool-stroke-5";

/// ScreenshotTool's mosaic cell (STRedactCellSize).
static const NSInteger INKRedactCell = 10;

@interface INKRedactItem ()
/// The mosaic, one RGBA (0–1) per cell, rows top down; rebuilt when the rect or source changes.
@property (nonatomic, strong, nullable) NSData *cells;
@property (nonatomic, assign) NSInteger cellLeft, cellTop, cellRight, cellBottom, columns, rows;
@end

@implementation INKRedactItem

+ (NSInteger)cellSize {
    return INKRedactCell;
}

- (instancetype)initWithStartPoint:(NSPoint)startPoint endPoint:(NSPoint)endPoint {
    self = [super init];
    if (self) {
        _startPoint = startPoint;
        _endPoint = endPoint;
        _color = [NSColor blackColor];
        _lineWidth = 1.0;
    }
    return self;
}

- (NSRect)rect {
    return NSMakeRect(MIN(self.startPoint.x, self.endPoint.x), MIN(self.startPoint.y, self.endPoint.y),
                      fabs(self.endPoint.x - self.startPoint.x), fabs(self.endPoint.y - self.startPoint.y));
}

- (void)setSource:(NSBitmapImageRep *)source {
    if (source != _source) {
        _source = source;
        self.cells = nil;
    }
}

- (NSRect)bounds {
    return [self rect];
}

- (BOOL)containsPoint:(NSPoint)point tolerance:(CGFloat)tolerance {
    NSRect reach = NSInsetRect([self rect], -tolerance, -tolerance);
    return point.x >= NSMinX(reach) && point.x <= NSMaxX(reach) && point.y >= NSMinY(reach) && point.y <= NSMaxY(reach);
}

- (void)translateBy:(NSPoint)delta {
    _startPoint = NSMakePoint(self.startPoint.x + delta.x, self.startPoint.y + delta.y);
    _endPoint = NSMakePoint(self.endPoint.x + delta.x, self.endPoint.y + delta.y);
    self.cells = nil;
}

#pragma mark The mosaic

/// One pixel of the source as RGBA 0–1: straight from its bytes when it's plain 8-bit, else
/// through NSColor (slower, any format).
static void INKRedactReadPixel(NSBitmapImageRep *rep, BOOL plain, const unsigned char *data, NSInteger x, NSInteger y,
                               double rgba[4]) {
    if (plain) {
        const unsigned char *p = data + rep.bytesPerRow * y + (rep.bitsPerPixel / 8) * x;
        BOOL alpha = rep.hasAlpha;
        BOOL gray = rep.samplesPerPixel - (alpha ? 1 : 0) == 1;
        if (gray) {
            rgba[0] = rgba[1] = rgba[2] = p[0] / 255.0;
            rgba[3] = alpha ? p[1] / 255.0 : 1.0;
        } else {
            rgba[0] = p[0] / 255.0;
            rgba[1] = p[1] / 255.0;
            rgba[2] = p[2] / 255.0;
            rgba[3] = alpha ? p[3] / 255.0 : 1.0;
        }
        return;
    }
    NSColor *c = INKDeviceRGBColor([rep colorAtX:x y:y]);
    rgba[0] = c.redComponent;
    rgba[1] = c.greenComponent;
    rgba[2] = c.blueComponent;
    rgba[3] = c.alphaComponent;
}

- (void)buildCells {
    NSBitmapImageRep *rep = self.source;
    NSRect rect = [self rect];
    NSInteger width = rep.pixelsWide, height = rep.pixelsHigh;
    // As ScreenshotTool's STRedactCellGrid: the rect rounded out to whole pixels, clamped to the image,
    // cells counted from its top-left corner.
    NSInteger left = MAX(0, (NSInteger)floor(NSMinX(rect)));
    NSInteger top = MAX(0, (NSInteger)floor(NSMinY(rect)));
    NSInteger right = MIN(width, (NSInteger)ceil(NSMaxX(rect)));
    NSInteger bottom = MIN(height, (NSInteger)ceil(NSMaxY(rect)));
    NSInteger columns = right > left ? (right - left + INKRedactCell - 1) / INKRedactCell : 0;
    NSInteger rows = bottom > top ? (bottom - top + INKRedactCell - 1) / INKRedactCell : 0;
    self.cellLeft = left;
    self.cellTop = top;
    self.cellRight = right;
    self.cellBottom = bottom;
    self.columns = columns;
    self.rows = rows;
    NSMutableData *cells = [NSMutableData dataWithLength:(NSUInteger)(MAX(0, columns * rows) * 4) * sizeof(double)];
    double *out = (double *)cells.mutableBytes;
#if defined(GNUSTEP)
    NSUInteger awkward = NSAlphaFirstBitmapFormat | NSFloatingPointSamplesBitmapFormat;
#else
    NSUInteger awkward = NSBitmapFormatAlphaFirst | NSBitmapFormatFloatingPointSamples;
#endif
    BOOL plain = rep.bitsPerSample == 8 && !rep.isPlanar && (rep.bitsPerPixel % 8) == 0 && (rep.bitmapFormat & awkward) == 0 &&
                 rep.samplesPerPixel >= 1 && rep.samplesPerPixel <= 4 && rep.bitmapData != NULL;
    const unsigned char *data = plain ? rep.bitmapData : NULL;
    for (NSInteger row = 0; row < rows; row++) {
        for (NSInteger column = 0; column < columns; column++) {
            NSInteger x0 = left + column * INKRedactCell, y0 = top + row * INKRedactCell;
            NSInteger x1 = MIN(right, x0 + INKRedactCell), y1 = MIN(bottom, y0 + INKRedactCell);
            double sums[4] = {0, 0, 0, 0};
            NSInteger count = 0;
            for (NSInteger y = y0; y < y1; y++) {
                for (NSInteger x = x0; x < x1; x++) {
                    double rgba[4];
                    INKRedactReadPixel(rep, plain, data, x, y, rgba);
                    for (int k = 0; k < 4; k++) {
                        sums[k] += rgba[k];
                    }
                    count++;
                }
            }
            double *cell = out + (row * columns + column) * 4;
            for (int k = 0; k < 4; k++) {
                // Whole 8-bit levels, as ScreenshotTool's mosaic bitmap stores them.
                cell[k] = count > 0 ? lround(sums[k] / count * 255.0) / 255.0 : 0.0;
            }
        }
    }
    self.cells = cells;
}

#pragma mark Drawing

/// A cell's colour in the source's own colour space, as ScreenshotTool tags its mosaic, so the
/// mosaic converts to the screen or export just as the image under it does.
static NSColor *INKRedactCellColor(NSBitmapImageRep *source, const double *cell) {
#if !defined(GNUSTEP)
    NSColorSpace *space = source.colorSpace;
    if (space.colorSpaceModel == NSColorSpaceModelRGB) {
        CGFloat components[4] = { cell[0], cell[1], cell[2], cell[3] };
        return [NSColor colorWithColorSpace:space components:components count:4];
    }
    if (space.colorSpaceModel == NSColorSpaceModelGray) {
        CGFloat components[2] = { cell[0], cell[3] };
        return [NSColor colorWithColorSpace:space components:components count:2];
    }
#endif
    return [NSColor colorWithDeviceRed:cell[0] green:cell[1] blue:cell[2] alpha:cell[3]];
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity {
    [self drawAtScale:scale opacity:opacity unflippedHeight:0.0];
}

- (void)drawAtScale:(CGFloat)scale opacity:(CGFloat)opacity unflippedHeight:(CGFloat)unflippedHeight {
    // opacity is ignored on purpose: a see-through redaction would show what it hides.
    (void)opacity;
    if (scale <= 0.0) {
        return;
    }
    BOOL unflipped = unflippedHeight > 0.0;
    NSRect (^place)(NSRect) = ^NSRect(NSRect world) {
        CGFloat y = unflipped ? unflippedHeight - NSMaxY(world) * scale : NSMinY(world) * scale;
        return NSMakeRect(NSMinX(world) * scale, y, NSWidth(world) * scale, NSHeight(world) * scale);
    };

    [NSGraphicsContext saveGraphicsState];
    // Cells edge to edge, with no anti-aliased seams between them.
    [[NSGraphicsContext currentContext] setShouldAntialias:NO];
    if (!self.source) {
        [[NSColor colorWithDeviceWhite:0.5 alpha:1.0] setFill];
        [NSBezierPath fillRect:place([self rect])];
        [NSGraphicsContext restoreGraphicsState];
        return;
    }
    if (!self.cells) {
        [self buildCells];
    }
    const double *cells = (const double *)self.cells.bytes;
    for (NSInteger row = 0; row < self.rows; row++) {
        for (NSInteger column = 0; column < self.columns; column++) {
            const double *cell = cells + (row * self.columns + column) * 4;
            NSInteger x0 = self.cellLeft + column * INKRedactCell, y0 = self.cellTop + row * INKRedactCell;
            NSRect world = NSMakeRect(x0, y0, MIN(self.cellRight, x0 + INKRedactCell) - x0,
                                      MIN(self.cellBottom, y0 + INKRedactCell) - y0);
            [INKRedactCellColor(self.source, cell) setFill];
            [NSBezierPath fillRect:place(world)];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
}

- (NSString *)inkDescription {
    return @"Redaction";
}

- (id)copyWithZone:(NSZone *)zone {
    INKRedactItem *copy = [[[self class] allocWithZone:zone] initWithStartPoint:self.startPoint endPoint:self.endPoint];
    copy.color = self.color;
    copy.lineWidth = self.lineWidth;
    copy.source = self.source;
    return copy;
}

#pragma mark Saved form

- (NSDictionary *)plistRepresentation {
    // ScreenshotTool's MarkupStroke form for a redaction, plus the kind.
    return @{ @"kind": INKRedactItemKind,
              @"type": @5,
              @"color": INKEncodeColor(self.color),
              @"lineWidth": @(self.lineWidth),
              @"points": @[INKPairFromPoint(self.startPoint), INKPairFromPoint(self.endPoint)] };
}

+ (id<INKItem>)itemWithPlistRepresentation:(NSDictionary *)dictionary {
    NSArray *points = dictionary[@"points"];
    if (![points isKindOfClass:[NSArray class]] || points.count == 0) {
        return nil;
    }
    NSPoint invalid = NSMakePoint(NAN, NAN);
    NSPoint start = INKPointFromPair(points.firstObject, invalid);
    NSPoint end = INKPointFromPair(points.lastObject, invalid);
    if (start.x != start.x || end.x != end.x) {
        return nil;
    }
    INKRedactItem *item = [[self alloc] initWithStartPoint:start endPoint:end];
    item.color = INKDecodeColor(dictionary[@"color"], [NSColor blackColor]);
    id width = dictionary[@"lineWidth"];
    item.lineWidth = [width isKindOfClass:[NSNumber class]] ? MAX(0.5, [width doubleValue]) : 1.0;
    return item;
}

@end
