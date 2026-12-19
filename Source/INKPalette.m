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
#import "INKPalette.h"

static const CGFloat INKPaletteHeight = 28.0;
static const CGFloat INKPaletteGap = 8.0;

@interface INKPalette ()
@property (nonatomic, strong) NSSegmentedControl *toolControl;
@property (nonatomic, strong) NSColorWell *colorWell;
@property (nonatomic, strong) NSPopUpButton *widthMenu;
@end

@implementation INKPalette

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _tools = @[@(INKToolSelect), @(INKToolPen), @(INKToolHighlighter), @(INKToolArrow),
                   @(INKToolRectangle), @(INKToolText), @(INKToolEraser)];
        _lineWidths = @[@2.0, @3.0, @5.0, @8.0];

        _toolControl = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
        _toolControl.target = self;
        _toolControl.action = @selector(toolClicked:);
        [self addSubview:_toolControl];

        _colorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect(0.0, 0.0, 36.0, 24.0)];
        _colorWell.target = self;
        _colorWell.action = @selector(colorChanged:);
        [self addSubview:_colorWell];

        _widthMenu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0.0, 0.0, 70.0, 24.0) pullsDown:NO];
        _widthMenu.target = self;
        _widthMenu.action = @selector(widthChanged:);
        [self addSubview:_widthMenu];

        [self rebuild];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

+ (NSString *)titleForTool:(INKTool)tool {
    switch (tool) {
        case INKToolSelect: return @"Select";
        case INKToolPen: return @"Pen";
        case INKToolHighlighter: return @"Highlighter";
        case INKToolArrow: return @"Arrow";
        case INKToolRectangle: return @"Rectangle";
        case INKToolText: return @"Text";
        case INKToolEraser: return @"Eraser";
        default: return @"None";
    }
}

- (void)setOverlay:(INKOverlayView *)overlay {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center removeObserver:self name:INKOverlayToolDidChangeNotification object:nil];
    _overlay = overlay;
    if (overlay) {
        [center addObserver:self selector:@selector(overlayToolDidChange:) name:INKOverlayToolDidChangeNotification object:overlay];
    }
    [self refresh];
}

- (void)setTools:(NSArray<NSNumber *> *)tools {
    _tools = [tools copy];
    [self rebuild];
}

- (void)setLineWidths:(NSArray<NSNumber *> *)lineWidths {
    _lineWidths = [lineWidths copy];
    [self rebuild];
}

- (void)rebuild {
#if defined(GNUSTEP)
    CGFloat segmentsWidth = 0.0;
#endif
    self.toolControl.segmentCount = (NSInteger)self.tools.count;
    [self.toolControl.cell setTrackingMode:NSSegmentSwitchTrackingSelectOne];
    for (NSUInteger index = 0; index < self.tools.count; index++) {
        [self.toolControl setLabel:[INKPalette titleForTool:(INKTool)self.tools[index].integerValue] forSegment:(NSInteger)index];
#if defined(GNUSTEP)
        // GNUstep draws width-0 segments as equal shares of the control, which clips long labels
        // ("Highlighter"); give each its own width, as -cellSize measures it.
        NSString *label = [INKPalette titleForTool:(INKTool)self.tools[index].integerValue];
        NSFont *font = self.toolControl.font ?: [NSFont systemFontOfSize:0.0];
        CGFloat width = ceil([label sizeWithAttributes:@{NSFontAttributeName : font}].width) + 12.0;
        [self.toolControl setWidth:width forSegment:(NSInteger)index];
        segmentsWidth += width;
#else
        [self.toolControl setWidth:0.0 forSegment:(NSInteger)index];
#endif
    }
    [self.toolControl sizeToFit];
#if defined(GNUSTEP)
    // Some GNUstep releases (MSYS2's, for one) have no -[NSSegmentedCell cellSize] of their own, so
    // -sizeToFit shrinks the control to its border (7 x 15) and the tools don't show.
    if (NSWidth(self.toolControl.frame) < segmentsWidth) {
        NSRect frame = self.toolControl.frame;
        frame.size = NSMakeSize(segmentsWidth, MAX(NSHeight(frame), 24.0));
        self.toolControl.frame = frame;
    }
#endif

    [self.widthMenu removeAllItems];
    for (NSNumber *width in self.lineWidths) {
        [self.widthMenu addItemWithTitle:[NSString stringWithFormat:@"%g pt", width.doubleValue]];
        self.widthMenu.lastItem.representedObject = width;
    }
    [self layoutControls];
    [self refresh];
}

- (NSSize)preferredSize {
    return NSMakeSize(NSWidth(self.toolControl.frame) + INKPaletteGap + NSWidth(self.colorWell.frame) + INKPaletteGap +
                          NSWidth(self.widthMenu.frame),
                      INKPaletteHeight);
}

- (void)layoutControls {
    CGFloat x = 0.0;
    for (NSView *view in @[self.toolControl, self.colorWell, self.widthMenu]) {
        NSRect frame = view.frame;
        frame.origin = NSMakePoint(x, floor((INKPaletteHeight - NSHeight(frame)) * 0.5));
        view.frame = frame;
        x = NSMaxX(frame) + INKPaletteGap;
    }
}

- (void)refresh {
    INKOverlayView *overlay = self.overlay;
    NSUInteger index = overlay ? [self.tools indexOfObject:@(overlay.tool)] : NSNotFound;
    if (index == NSNotFound) {
        for (NSInteger segment = 0; segment < self.toolControl.segmentCount; segment++) {
            [self.toolControl setSelected:NO forSegment:segment];
        }
    } else {
        self.toolControl.selectedSegment = (NSInteger)index;
    }
    if (overlay) {
        self.colorWell.color = overlay.tool == INKToolHighlighter ? overlay.highlighterColor : overlay.color;
        NSInteger nearest = -1;
        CGFloat best = CGFLOAT_MAX;
        for (NSUInteger item = 0; item < self.lineWidths.count; item++) {
            CGFloat difference = fabs(self.lineWidths[item].doubleValue - overlay.lineWidth);
            if (difference < best) {
                best = difference;
                nearest = (NSInteger)item;
            }
        }
        if (nearest >= 0) {
            [self.widthMenu selectItemAtIndex:nearest];
        }
    }
    self.widthMenu.enabled = overlay != nil && overlay.tool != INKToolHighlighter && overlay.tool != INKToolText;
}

- (void)overlayToolDidChange:(NSNotification *)notification {
    [self refresh];
}

- (void)toolClicked:(id)sender {
    INKOverlayView *overlay = self.overlay;
    NSInteger segment = self.toolControl.selectedSegment;
    if (!overlay || segment < 0 || segment >= (NSInteger)self.tools.count) {
        return;
    }
    INKTool tool = (INKTool)self.tools[(NSUInteger)segment].integerValue;
    // Clicking the active tool again puts the ink away.
    overlay.tool = (overlay.tool == tool) ? INKToolNone : tool;
    [self refresh];
}

- (void)colorChanged:(id)sender {
    INKOverlayView *overlay = self.overlay;
    if (overlay.tool == INKToolHighlighter) {
        overlay.highlighterColor = self.colorWell.color;
    } else {
        overlay.color = self.colorWell.color;
    }
}

- (void)widthChanged:(id)sender {
    NSNumber *width = self.widthMenu.selectedItem.representedObject;
    if (width) {
        self.overlay.lineWidth = width.doubleValue;
    }
}

@end
