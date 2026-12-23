/*
 * InkKit - freehand ink and markup for AppKit and GNUstep canvases.
 * Copyright (C) 2025-2026 Daniel Boyd
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#import "INKPalette.h"
#include <math.h>

static const CGFloat INKPaletteNaturalHeight = 44.0;
static const CGFloat INKPaletteInset = 4.0;
#if defined(GNUSTEP)
static const CGFloat INKPaletteGap = 2.0;
#else
static const CGFloat INKPaletteGap = 3.0;
#endif
// A cell's measured width may leave its text against a theme bezel. Keep a little breathing room.
static const CGFloat INKPaletteThemePadding = 5.0;

#if defined(GNUSTEP)
static CGFloat INKPaletteTitleWidth(NSString *title, NSFont *font) {
    return [title sizeWithAttributes:@{NSFontAttributeName: font ?: [NSFont systemFontOfSize:12.0]}].width;
}

// GNUstep themes may give every button the same broad minimum. Measure the theme's bezel with a
// long sample title, then apply that inset to the title actually displayed by this button.
@interface INKPaletteButtonCell : NSButtonCell
@end
@implementation INKPaletteButtonCell
- (NSSize)cellSize {
    NSSize size = [super cellSize];
    if (self.image && self.imagePosition == NSImageOnly) {
        size.width = 28.0; // 16-point glyph with six points of themed bezel on either side.
        return size;
    }
    NSString *original = self.title;
    NSString *sample = @"Highlighter";
    self.title = sample;
    CGFloat chrome = [super cellSize].width - INKPaletteTitleWidth(sample, self.font);
    self.title = original;
    CGFloat content = INKPaletteTitleWidth(original, self.font);
    size.width = ceil(content + MAX(12.0, chrome));
    return size;
}
@end

// A pop-up's ordinary cellSize includes its longest menu item. The bar displays only the header
// (or selected size) and an arrow; the long tool and colour names belong in the opened menu.
@interface INKPalettePopUpCell : NSPopUpButtonCell
@property (nonatomic, copy) NSString *fittingTitle;
@property (nonatomic, assign) CGFloat fittingImageWidth;
@end
@implementation INKPalettePopUpCell
- (NSSize)cellSize {
    NSSize size = [super cellSize];
    NSString *sample = @"Highlighter";
    NSPopUpButtonCell *probe = [[NSPopUpButtonCell alloc] initTextCell:sample pullsDown:[self pullsDown]];
    [probe addItemWithTitle:sample];
    probe.font = self.font;
    CGFloat chrome = [probe cellSize].width - INKPaletteTitleWidth(sample, self.font);
    CGFloat content = self.fittingImageWidth > 0.0 ? self.fittingImageWidth
        : INKPaletteTitleWidth(self.fittingTitle ?: @"More", self.font);
    size.width = ceil(content + MAX(18.0, chrome));
    return size;
}
@end
#endif

typedef NS_ENUM(NSInteger, INKPaletteGlyph) {
    INKPaletteGlyphUndo = 100,
    INKPaletteGlyphRedo = 101
};

static void INKPaletteStroke(NSPoint a, NSPoint b, CGFloat width) {
    NSBezierPath *line = [NSBezierPath bezierPath];
    line.lineWidth = width;
    [line moveToPoint:a];
    [line lineToPoint:b];
    [line stroke];
}

static void INKPaletteDrawGlyph(NSInteger glyph) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    path.lineWidth = 1.5;
    if (glyph == INKToolSelect) {
        [path moveToPoint:NSMakePoint(2.5, 1.5)];
        [path lineToPoint:NSMakePoint(2.5, 14)];
        [path lineToPoint:NSMakePoint(5.5, 10.5)];
        [path lineToPoint:NSMakePoint(8, 14)];
        [path lineToPoint:NSMakePoint(10, 12.5)];
        [path lineToPoint:NSMakePoint(7.5, 9)];
        [path lineToPoint:NSMakePoint(12.5, 8.5)];
        [path closePath]; [path stroke];
    } else if (glyph == INKToolPen) {
        [path moveToPoint:NSMakePoint(2, 2)];
        [path lineToPoint:NSMakePoint(5, 7)];
        [path lineToPoint:NSMakePoint(10.5, 12.5)];
        [path lineToPoint:NSMakePoint(13.5, 9.5)];
        [path lineToPoint:NSMakePoint(8, 4)];
        [path closePath]; [path stroke];
        INKPaletteStroke(NSMakePoint(2, 2), NSMakePoint(7.7, 7.7), 1.2);
        NSRectFill(NSMakeRect(1.5, 1.5, 1.5, 1.5));
    } else if (glyph == INKToolHighlighter) {
        [path moveToPoint:NSMakePoint(3, 8)];
        [path lineToPoint:NSMakePoint(7, 13.5)];
        [path lineToPoint:NSMakePoint(12.5, 9.5)];
        [path lineToPoint:NSMakePoint(8.5, 4)];
        [path closePath]; [path stroke];
        INKPaletteStroke(NSMakePoint(2, 2), NSMakePoint(14, 2), 2.5);
    } else if (glyph == INKToolArrow) {
        INKPaletteStroke(NSMakePoint(2, 3), NSMakePoint(13, 13), 1.6);
        [path moveToPoint:NSMakePoint(7.5, 13)];
        [path lineToPoint:NSMakePoint(13, 13)];
        [path lineToPoint:NSMakePoint(12.5, 7.5)];
        [path stroke];
    } else if (glyph == INKToolRectangle) {
        [path appendBezierPathWithRect:NSMakeRect(2.5, 3, 11, 10)];
        [path stroke];
    } else if (glyph == INKToolText) {
        INKPaletteStroke(NSMakePoint(2.5, 12.5), NSMakePoint(13.5, 12.5), 1.7);
        INKPaletteStroke(NSMakePoint(8, 12.5), NSMakePoint(8, 2), 1.7);
        INKPaletteStroke(NSMakePoint(5, 2), NSMakePoint(11, 2), 1.7);
    } else if (glyph == INKToolEraser) {
        [path moveToPoint:NSMakePoint(2, 5)];
        [path lineToPoint:NSMakePoint(8, 12)];
        [path lineToPoint:NSMakePoint(14, 7)];
        [path lineToPoint:NSMakePoint(8, 1.5)];
        [path closePath]; [path stroke];
        INKPaletteStroke(NSMakePoint(5, 2), NSMakePoint(13, 2), 1.2);
    } else if (glyph == INKPaletteGlyphUndo || glyph == INKPaletteGlyphRedo) {
        BOOL redo = glyph == INKPaletteGlyphRedo;
        NSAffineTransform *flip = nil;
        if (redo) {
            flip = [NSAffineTransform transform];
            [flip translateXBy:16 yBy:0];
            [flip scaleXBy:-1 yBy:1];
            [flip concat];
        }
        [path moveToPoint:NSMakePoint(13.5, 3.5)];
        [path curveToPoint:NSMakePoint(3.5, 8) controlPoint1:NSMakePoint(14, 14)
               controlPoint2:NSMakePoint(5.5, 14)];
        [path stroke];
        [path removeAllPoints];
        [path moveToPoint:NSMakePoint(7.5, 11.5)];
        [path lineToPoint:NSMakePoint(3, 8)];
        [path lineToPoint:NSMakePoint(7.5, 5)];
        [path stroke];
        if (flip) [flip invert];
    }
}

static NSImage *INKPaletteGlyphImage(NSInteger glyph) {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
#if defined(GNUSTEP)
    // The GNUstep backend draws these paths through NSImage focus, not a bitmap rep context.
    [image lockFocus];
    [[NSColor controlTextColor] set];
    INKPaletteDrawGlyph(glyph);
    [image unlockFocus];
    return image;
#endif
    for (NSInteger scale = 1; scale <= 2; scale++) {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:16 * scale pixelsHigh:16 * scale bitsPerSample:8 samplesPerPixel:4
            hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace
            bytesPerRow:0 bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        NSAffineTransform *transform = [NSAffineTransform transform];
        [transform scaleXBy:scale yBy:scale];
        [transform concat];
        [[NSColor controlTextColor] set];
        INKPaletteDrawGlyph(glyph);
        [NSGraphicsContext restoreGraphicsState];
        [image addRepresentation:rep];
    }
#if !defined(GNUSTEP)
    image.template = YES;
#endif
    return image;
}

typedef NS_ENUM(NSInteger, INKPaletteControlKind) {
    INKPaletteControlUndo,
    INKPaletteControlRedo
};

@protocol INKPaletteUndoActions <NSObject>
- (void)undo:(id)sender;
- (void)redo:(id)sender;
@end
@protocol INKPaletteUndoValidation <NSObject>
- (BOOL)validateUserInterfaceItem:(id)item;
@end

@interface INKPalette ()
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSColor *> *storedColors;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *storedSizes;
@property (nonatomic, strong) NSMutableArray<NSButton *> *toolButtons;
@property (nonatomic, strong) NSPopUpButton *moreButton;
@property (nonatomic, strong) NSButton *colorButton;
@property (nonatomic, strong) NSColorWell *colorWell;
@property (nonatomic, strong) NSPopUpButton *sizeButton;
@property (nonatomic, strong) NSButton *undoButton;
@property (nonatomic, strong) NSButton *redoButton;
@property (nonatomic, weak) NSUndoManager *observedUndoManager;
@property (nonatomic, assign) INKTool selectedTool;
@end

@implementation INKPalette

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

+ (CGFloat)textPointSizeForPreset:(INKPaletteSizePreset)preset imageSize:(NSSize)imageSize {
    static const CGFloat multipliers[] = {0.7, 1.0, 1.45, 2.1};
    static const CGFloat minima[] = {11.0, 14.0, 20.0, 28.0};
    NSInteger index = MAX(0, MIN((NSInteger)preset, 3));
    CGFloat area = sqrt(MAX(imageSize.width, 1.0) * MAX(imageSize.height, 1.0));
    return MIN(240.0, MAX(minima[index], round(area * 0.019 * multipliers[index])));
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _tools = @[@(INKToolSelect), @(INKToolPen), @(INKToolHighlighter), @(INKToolArrow),
               @(INKToolRectangle), @(INKToolText), @(INKToolEraser)];
    _lineWidths = @[@2.0, @3.0, @5.0, @8.0];
    _highlighterWidths = @[@8.0, @12.0, @18.0, @24.0];
    _textPointSizes = @[@14.0, @18.0, @24.0, @32.0];
    _swatchColors = @[[NSColor colorWithDeviceRed:0.90 green:0.11 blue:0.14 alpha:1.0],
                      [NSColor colorWithDeviceRed:0.96 green:0.83 blue:0.18 alpha:1.0],
                      [NSColor colorWithDeviceRed:0.21 green:0.52 blue:0.89 alpha:1.0],
                      [NSColor colorWithDeviceRed:0.18 green:0.76 blue:0.49 alpha:1.0],
                      [NSColor blackColor], [NSColor whiteColor]];
    _storedColors = [[NSMutableDictionary alloc] init];
    _storedSizes = [[NSMutableDictionary alloc] init];
    _toolButtons = [[NSMutableArray alloc] init];
    _selectedTool = INKToolSelect;
    for (NSNumber *tool in _tools) _storedSizes[tool] = @(INKPaletteSizeMedium);
    _storedColors[@(INKToolHighlighter)] = [NSColor colorWithDeviceRed:1.0 green:0.85 blue:0.0 alpha:1.0];
    _storedColors[@(INKToolPen)] = [NSColor colorWithDeviceRed:0.85 green:0.15 blue:0.15 alpha:1.0];

    _moreButton = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
#if defined(GNUSTEP)
    INKPalettePopUpCell *moreCell = [[INKPalettePopUpCell alloc] initTextCell:@"More" pullsDown:YES];
    moreCell.fittingTitle = @"More";
    [_moreButton setCell:moreCell];
#endif
    _moreButton.toolTip = @"More tools";
    [_moreButton addItemWithTitle:@"More"];
    [self addSubview:_moreButton];
    _colorButton = [self actionButtonWithTitle:@"" toolTip:@"Colour" action:@selector(colorMenuPressed:)];
    _colorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect(0, 0, 92, 26)];
    _colorWell.target = self;
    _colorWell.action = @selector(colorWellChanged:);
    _sizeButton = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
#if defined(GNUSTEP)
    INKPalettePopUpCell *sizeCell = [[INKPalettePopUpCell alloc] initTextCell:@"XL" pullsDown:NO];
    sizeCell.fittingTitle = @"XL";
    [_sizeButton setCell:sizeCell];
#endif
    _sizeButton.toolTip = @"Size";
    _sizeButton.target = self;
    _sizeButton.action = @selector(sizeChosen:);
    for (NSString *title in @[@"S", @"M", @"L", @"XL"]) [_sizeButton addItemWithTitle:title];
    [self addSubview:_sizeButton];
#if defined(GNUSTEP)
    _undoButton = [self actionButtonWithTitle:@"Undo" toolTip:@"Undo" action:@selector(undoPressed:)];
    _redoButton = [self actionButtonWithTitle:@"Redo" toolTip:@"Redo" action:@selector(redoPressed:)];
#else
    _undoButton = [self actionButtonWithTitle:@"↶" toolTip:@"Undo" action:@selector(undoPressed:)];
    _redoButton = [self actionButtonWithTitle:@"↷" toolTip:@"Redo" action:@selector(redoPressed:)];
#endif
    [self refreshHistoryIcons];
    [self rebuildColorMenu];
    [self rebuildToolButtons];
    [self refresh];
#if defined(GNUSTEP)
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged:)
                                                 name:@"GSThemeDidActivateNotification" object:nil];
#endif
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSButton *)actionButtonWithTitle:(NSString *)title toolTip:(NSString *)tip action:(SEL)action {
    NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
#if defined(GNUSTEP)
    [button setCell:[[INKPaletteButtonCell alloc] init]];
#endif
    button.title = title;
    button.toolTip = tip;
    button.target = self;
    button.action = action;
#if defined(GNUSTEP)
    [button setBezelStyle:NSRoundedBezelStyle];
#else
    [button setBezelStyle:NSBezelStylePush];
#endif
#if !defined(GNUSTEP)
    button.accessibilityLabel = tip;
#endif
    [self addSubview:button];
    return button;
}

- (void)refreshHistoryIcons {
    self.undoButton.image = INKPaletteGlyphImage(INKPaletteGlyphUndo);
    self.redoButton.image = INKPaletteGlyphImage(INKPaletteGlyphRedo);
    self.undoButton.imagePosition = NSImageOnly;
    self.redoButton.imagePosition = NSImageOnly;
    self.undoButton.title = @"";
    self.redoButton.title = @"";
}

- (void)setOverlay:(INKOverlayView *)overlay {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:INKOverlayToolDidChangeNotification object:_overlay];
    _overlay = overlay;
    if (overlay) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(overlayToolDidChange:)
                                                     name:INKOverlayToolDidChangeNotification object:overlay];
        if (overlay.tool != INKToolNone) _selectedTool = overlay.tool;
        [self applyStoredValuesForTool:_selectedTool];
    }
    [self observeUndoManager];
    [self refresh];
}

- (void)setUndoTarget:(id)undoTarget {
    _undoTarget = undoTarget;
    [self observeUndoManager];
    [self refresh];
}

- (NSUndoManager *)effectiveUndoManager {
    if ([_undoTarget isKindOfClass:[NSUndoManager class]]) return _undoTarget;
    return _undoTarget ? nil : self.overlay.inkLayer.undoManager;
}

#if defined(GNUSTEP)
// gnustep-base has no DidClose; it posts WillClose while the group is still open, and its canUndo
// already counts an open group's actions.
#define INKUndoGroupClosedNotification NSUndoManagerWillCloseUndoGroupNotification
#else
#define INKUndoGroupClosedNotification NSUndoManagerDidCloseUndoGroupNotification
#endif

- (void)observeUndoManager {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    if (_observedUndoManager) {
        for (NSString *name in @[INKUndoGroupClosedNotification,
                                 NSUndoManagerDidUndoChangeNotification,
                                 NSUndoManagerDidRedoChangeNotification]) {
            [center removeObserver:self name:name object:_observedUndoManager];
        }
    }
    _observedUndoManager = [self effectiveUndoManager];
    if (_observedUndoManager) {
        for (NSString *name in @[INKUndoGroupClosedNotification,
                                 NSUndoManagerDidUndoChangeNotification,
                                 NSUndoManagerDidRedoChangeNotification]) {
            [center addObserver:self selector:@selector(undoChanged:) name:name object:_observedUndoManager];
        }
    }
}

- (void)undoChanged:(NSNotification *)notification { [self refresh]; }
- (void)overlayToolDidChange:(NSNotification *)notification {
    if (self.overlay.tool != INKToolNone) _selectedTool = self.overlay.tool;
    [self applyStoredValuesForTool:_selectedTool];
    [self layoutControls];
    [self refresh];
}

- (void)setTools:(NSArray<NSNumber *> *)tools {
    _tools = [tools copy] ?: @[];
    [self rebuildToolButtons];
    [self layoutControls];
    [self refresh];
}

- (void)setIconForTool:(NSImage * _Nullable (^)(INKTool))iconForTool {
    _iconForTool = [iconForTool copy];
    [self rebuildToolButtons];
    [self layoutControls];
}

- (void)setSwatchColors:(NSArray<NSColor *> *)swatchColors {
    _swatchColors = [swatchColors copy] ?: @[];
    [self rebuildColorMenu];
}

- (void)setLineWidths:(NSArray<NSNumber *> *)lineWidths { _lineWidths = [lineWidths copy] ?: @[]; [self applyStoredValuesForTool:_selectedTool]; }
- (void)setHighlighterWidths:(NSArray<NSNumber *> *)highlighterWidths { _highlighterWidths = [highlighterWidths copy] ?: @[]; [self applyStoredValuesForTool:_selectedTool]; }
- (void)setTextPointSizes:(NSArray<NSNumber *> *)textPointSizes { _textPointSizes = [textPointSizes copy]; [self applyStoredValuesForTool:_selectedTool]; }
- (void)setImageSize:(NSSize)imageSize { _imageSize = imageSize; [self applyStoredValuesForTool:_selectedTool]; }

- (NSColor *)colorForTool:(INKTool)tool {
    return self.storedColors[@(tool)] ?: self.storedColors[@(INKToolPen)] ?: [NSColor blackColor];
}
- (void)setColor:(NSColor *)color forTool:(INKTool)tool {
    if (!color) return;
    self.storedColors[@(tool)] = [color copy];
    if (tool == _selectedTool) { [self applyStoredValuesForTool:tool]; [self refresh]; }
}
- (INKPaletteSizePreset)sizePresetForTool:(INKTool)tool {
    return (INKPaletteSizePreset)[self.storedSizes[@(tool)] integerValue];
}
- (void)setSizePreset:(INKPaletteSizePreset)preset forTool:(INKTool)tool {
    if (preset < INKPaletteSizeSmall || preset > INKPaletteSizeExtraLarge) return;
    self.storedSizes[@(tool)] = @(preset);
    if (tool == _selectedTool) { [self applyStoredValuesForTool:tool]; [self refresh]; }
}
- (NSColor *)selectedColor { return [self colorForTool:_selectedTool]; }
- (void)setSelectedColor:(NSColor *)selectedColor { [self setColor:selectedColor forTool:_selectedTool]; }
- (INKPaletteSizePreset)sizePreset { return [self sizePresetForTool:_selectedTool]; }
- (void)setSizePreset:(INKPaletteSizePreset)sizePreset { [self setSizePreset:sizePreset forTool:_selectedTool]; }

- (void)applyStoredValuesForTool:(INKTool)tool {
    INKOverlayView *overlay = self.overlay;
    if (!overlay || overlay.tool != tool) return;
    NSColor *color = [self colorForTool:tool];
    if (tool == INKToolHighlighter) overlay.highlighterColor = color;
    else if (tool == INKToolPen || tool == INKToolArrow || tool == INKToolRectangle || tool == INKToolText) overlay.color = color;
    NSInteger index = MAX(0, MIN((NSInteger)[self sizePresetForTool:tool], 3));
    if (tool == INKToolHighlighter) {
        if (self.highlighterWidths.count > (NSUInteger)index) overlay.highlighterWidth = self.highlighterWidths[(NSUInteger)index].doubleValue;
    } else if (tool == INKToolPen || tool == INKToolArrow || tool == INKToolRectangle) {
        if (self.lineWidths.count > (NSUInteger)index) overlay.lineWidth = self.lineWidths[(NSUInteger)index].doubleValue;
    } else if (tool == INKToolText) {
        static const CGFloat fallback[] = {14.0, 18.0, 24.0, 32.0};
        CGFloat points = self.textPointSizes.count > (NSUInteger)index ? self.textPointSizes[(NSUInteger)index].doubleValue
            : (self.imageSize.width > 0.0 && self.imageSize.height > 0.0
               ? [INKPalette textPointSizeForPreset:(INKPaletteSizePreset)index imageSize:self.imageSize]
               : fallback[index]);
        NSFont *font = [NSFont fontWithName:overlay.font.fontName size:points] ?: [NSFont systemFontOfSize:points];
        overlay.font = font;
    }
}

- (void)rebuildToolButtons {
    for (NSButton *button in self.toolButtons) [button removeFromSuperview];
    [self.toolButtons removeAllObjects];
    for (NSNumber *number in self.tools) {
        INKTool tool = (INKTool)number.integerValue;
        NSButton *button = [self actionButtonWithTitle:[INKPalette titleForTool:tool]
                                            toolTip:[INKPalette titleForTool:tool] action:@selector(toolClicked:)];
#if defined(GNUSTEP)
        [button setButtonType:NSPushOnPushOffButton];
#else
        [button setButtonType:NSButtonTypeToggle];
#endif
        button.tag = tool;
        NSImage *icon = self.iconForTool ? self.iconForTool(tool) : nil;
        if (!icon) icon = INKPaletteGlyphImage(tool);
        if (icon) {
#if !defined(GNUSTEP)
            icon.template = YES;
#endif
            button.image = icon;
            button.imagePosition = NSImageOnly;
            button.title = @"";
        }
        [self.toolButtons addObject:button];
    }
    [self layoutControls];
}

- (NSImage *)swatchImageForColor:(NSColor *)color {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(16.0, 16.0)];
#if defined(GNUSTEP)
    NSColor *rgb = [color colorUsingColorSpaceName:NSDeviceRGBColorSpace] ?: color;
#else
    NSColor *rgb = [color colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]] ?: color;
#endif
    CGFloat brightness = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent
                       + 0.0722 * rgb.blueComponent;
    NSColor *border = brightness > 0.55 ? [NSColor colorWithDeviceWhite:0.22 alpha:1.0]
                                       : [NSColor colorWithDeviceWhite:0.88 alpha:1.0];
    [image lockFocus];
    NSBezierPath *rounded = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0.5, 0.5, 15.0, 15.0)
                                                           xRadius:3.0 yRadius:3.0];
    [color setFill];
    [rounded fill];
    [border setStroke];
    rounded.lineWidth = 1.0;
    [rounded stroke];
    [image unlockFocus];
    return image;
}

- (void)updateColorSwatch {
    NSImage *image = [self swatchImageForColor:[self colorForTool:_selectedTool]];
    self.colorButton.image = image;
    self.colorButton.imagePosition = NSImageOnly;
}

- (void)rebuildColorMenu {
    NSMenu *menu = self.colorButton.menu ?: [[NSMenu alloc] initWithTitle:@"Colour"];
    while (menu.numberOfItems > 0) [menu removeItemAtIndex:0];
    NSMenuItem *heading = [[NSMenuItem alloc] initWithTitle:@"Colour" action:nil keyEquivalent:@""];
    heading.enabled = NO;
    [menu addItem:heading];
    NSArray *names = @[@"Red", @"Yellow", @"Blue", @"Green", @"Black", @"White"];
    for (NSUInteger index = 0; index < self.swatchColors.count; index++) {
        NSString *name = index < names.count ? names[index] : [NSString stringWithFormat:@"Colour %lu", (unsigned long)(index + 1)];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:name action:@selector(swatchChosen:) keyEquivalent:@""];
        item.tag = (NSInteger)index;
        item.target = self;
        [menu addItem:item];
    }
#if defined(GNUSTEP)
    // GNUstep menus cannot host views: the item opens the colour panel through the well instead.
    NSMenuItem *wellItem = [[NSMenuItem alloc] initWithTitle:@"Other colour\u2026" action:@selector(otherColourChosen:) keyEquivalent:@""];
    wellItem.target = self;
#else
    NSMenuItem *wellItem = [[NSMenuItem alloc] initWithTitle:@"Other colour" action:nil keyEquivalent:@""];
    wellItem.view = self.colorWell;
#endif
    [menu addItem:wellItem];
    self.colorButton.menu = menu;
    [self updateColorSwatch];
}

- (void)colorMenuPressed:(id)sender {
    NSEvent *event = [NSApp currentEvent];
    if (event) [NSMenu popUpContextMenu:self.colorButton.menu withEvent:event forView:self.colorButton];
}

- (void)toolClicked:(NSButton *)sender { [self chooseTool:(INKTool)sender.tag]; }
- (void)moreToolClicked:(NSMenuItem *)sender { [self chooseTool:(INKTool)sender.tag]; }
- (void)chooseTool:(INKTool)tool {
    if (!self.overlay) return;
    self.overlay.tool = self.overlay.tool == tool ? INKToolNone : tool;
    if (self.overlay.tool != INKToolNone) _selectedTool = tool;
    [self applyStoredValuesForTool:_selectedTool];
    [self layoutControls];
    [self refresh];
}
- (void)swatchChosen:(NSMenuItem *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)self.swatchColors.count) return;
    NSColor *color = self.swatchColors[(NSUInteger)sender.tag];
    [self setColor:color forTool:_selectedTool];
    if ([self.delegate respondsToSelector:@selector(inkPalette:didChooseColor:forTool:)])
        [self.delegate inkPalette:self didChooseColor:color forTool:_selectedTool];
}
#if defined(GNUSTEP)
- (void)otherColourChosen:(id)sender {
    (void)sender;
    [self.colorWell activate:YES];
    [[NSColorPanel sharedColorPanel] orderFront:nil];
}
#endif

- (void)colorWellChanged:(NSColorWell *)sender {
    [self setColor:sender.color forTool:_selectedTool];
    if ([self.delegate respondsToSelector:@selector(inkPalette:didChooseColor:forTool:)])
        [self.delegate inkPalette:self didChooseColor:sender.color forTool:_selectedTool];
}
- (void)sizeChosen:(NSPopUpButton *)sender {
    NSInteger index = sender.indexOfSelectedItem;
    if (index < 0 || index > 3) return;
    [self setSizePreset:(INKPaletteSizePreset)index forTool:_selectedTool];
    if ([self.delegate respondsToSelector:@selector(inkPalette:didChooseSizePreset:forTool:)])
        [self.delegate inkPalette:self didChooseSizePreset:(INKPaletteSizePreset)index forTool:_selectedTool];
}

- (BOOL)enabledForUndoAction:(SEL)action {
    id target = self.undoTarget;
    NSUndoManager *manager = [self effectiveUndoManager];
    if (manager) return action == @selector(undo:) ? manager.canUndo : manager.canRedo;
    if (!target || ![target respondsToSelector:action]) return NO;
    if ([target respondsToSelector:@selector(validateUserInterfaceItem:)]) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:action keyEquivalent:@""];
        return [(id<INKPaletteUndoValidation>)target validateUserInterfaceItem:item];
    }
    return YES;
}
- (void)undoPressed:(id)sender {
    NSUndoManager *manager = [self effectiveUndoManager];
    if (manager) [manager undo];
    else if ([self.undoTarget respondsToSelector:@selector(undo:)]) [(id<INKPaletteUndoActions>)self.undoTarget undo:self];
    [self refresh];
}
- (void)redoPressed:(id)sender {
    NSUndoManager *manager = [self effectiveUndoManager];
    if (manager) [manager redo];
    else if ([self.undoTarget respondsToSelector:@selector(redo:)]) [(id<INKPaletteUndoActions>)self.undoTarget redo:self];
    [self refresh];
}

- (CGFloat)fittedWidth:(NSControl *)control {
    CGFloat width = ceil([[control cell] cellSize].width) + INKPaletteThemePadding;
    if ([control isKindOfClass:[NSButton class]]) {
        NSButton *button = (NSButton *)control;
        if (button.image && button.imagePosition == NSImageOnly) width = MAX(30.0, width);
    }
    return width;
}

- (CGFloat)fittedSizeWidth {
    NSInteger selected = self.sizeButton.indexOfSelectedItem;
    [self.sizeButton selectItemAtIndex:3]; // XL is the widest title, including the pop-up arrow.
    CGFloat width = [self fittedWidth:self.sizeButton];
    if (selected >= 0) [self.sizeButton selectItemAtIndex:selected];
    return width;
}

- (CGFloat)rowWidthForTools:(NSArray<NSNumber *> *)visible includeMore:(BOOL)includeMore
                 showColor:(BOOL)showColor showSize:(BOOL)showSize {
    CGFloat width = 2.0 * INKPaletteInset;
    NSUInteger count = 2; // Undo and Redo always stay in the row.
    width += [self fittedWidth:self.undoButton] + [self fittedWidth:self.redoButton];
    if (showColor) { width += [self fittedWidth:self.colorButton]; count++; }
    if (showSize) { width += [self fittedSizeWidth]; count++; }
    if (includeMore) { width += [self fittedWidth:self.moreButton]; count++; }
    for (NSNumber *tool in visible) {
        NSUInteger index = [self.tools indexOfObject:tool];
        if (index < self.toolButtons.count) {
            width += [self fittedWidth:self.toolButtons[index]];
            count++;
        }
    }
    return width + (count > 0 ? count - 1 : 0) * INKPaletteGap;
}

- (NSSize)preferredSize {
    return NSMakeSize([self rowWidthForTools:self.tools includeMore:NO showColor:YES showSize:YES],
                      INKPaletteNaturalHeight);
}
- (CGFloat)minimumUsefulWidth {
    NSNumber *chosen = @(self.overlay && self.overlay.tool != INKToolNone ? self.overlay.tool : _selectedTool);
    return [self rowWidthForTools:@[chosen] includeMore:YES showColor:NO showSize:NO];
}
- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    [self layoutControls];
}

#if defined(GNUSTEP)
// GNUstep's -setFrame: changes the size without calling -setFrameSize:.
- (void)setFrame:(NSRect)frame {
    [super setFrame:frame];
    [self layoutControls];
}
#endif
- (void)layoutControls {
    if (!self.moreButton) return;
    CGFloat width = NSWidth(self.bounds);
    CGFloat x = INKPaletteInset;
    CGFloat y = floor((NSHeight(self.bounds) - 28.0) * 0.5);
    BOOL overflow = [self preferredSize].width > width;
    BOOL showColor = YES, showSize = YES;
    NSMutableArray<NSNumber *> *visible = [NSMutableArray array];
    if (!overflow) {
        [visible addObjectsFromArray:self.tools];
    } else {
        NSNumber *chosen = @(self.overlay && self.overlay.tool != INKToolNone ? self.overlay.tool : _selectedTool);
        if ([self.tools containsObject:chosen]) [visible addObject:chosen];
        else if (self.tools.count) [visible addObject:self.tools[0]];
        // At very narrow widths the chosen full name and history take priority. Hidden auxiliary
        // controls return as soon as their measured widths fit again.
        if ([self rowWidthForTools:visible includeMore:YES showColor:showColor showSize:showSize] > width)
            showSize = NO;
        if ([self rowWidthForTools:visible includeMore:YES showColor:showColor showSize:showSize] > width)
            showColor = NO;
        for (NSNumber *tool in self.tools) {
            if ([visible containsObject:tool]) continue;
            NSMutableArray *candidate = [visible mutableCopy];
            [candidate addObject:tool];
            if ([self rowWidthForTools:candidate includeMore:YES showColor:showColor showSize:showSize] <= width)
                [visible addObject:tool];
        }
    }
    for (NSUInteger index = 0; index < self.toolButtons.count; index++) {
        NSButton *button = self.toolButtons[index];
        BOOL show = [visible containsObject:self.tools[index]];
        button.hidden = !show;
        if (show) {
            CGFloat controlWidth = [self fittedWidth:button];
            button.frame = NSMakeRect(x, y, controlWidth, 28.0);
            x += controlWidth + INKPaletteGap;
        }
    }
    [self.moreButton removeAllItems];
    [self.moreButton addItemWithTitle:@"More"];
    for (NSNumber *number in self.tools) {
        if ([visible containsObject:number]) continue;
        [self.moreButton addItemWithTitle:[INKPalette titleForTool:(INKTool)number.integerValue]];
        NSMenuItem *item = (NSMenuItem *)self.moreButton.lastItem;
        item.tag = number.integerValue;
        item.target = self;
        item.action = @selector(moreToolClicked:);
    }
    self.moreButton.hidden = !overflow;
    if (overflow) {
        CGFloat controlWidth = [self fittedWidth:self.moreButton];
        self.moreButton.frame = NSMakeRect(x, y, controlWidth, 28.0);
        x += controlWidth + INKPaletteGap;
    }
    self.colorButton.hidden = !showColor;
    if (showColor) {
        CGFloat controlWidth = [self fittedWidth:self.colorButton];
        self.colorButton.frame = NSMakeRect(x, y, controlWidth, 28.0);
        x += controlWidth + INKPaletteGap;
    }
    self.sizeButton.hidden = !showSize;
    if (showSize) {
        CGFloat controlWidth = [self fittedSizeWidth];
        self.sizeButton.frame = NSMakeRect(x, y, controlWidth, 28.0);
        x += controlWidth + INKPaletteGap;
    }
    CGFloat undoWidth = [self fittedWidth:self.undoButton];
    self.undoButton.frame = NSMakeRect(x, y, undoWidth, 28.0);
    x += undoWidth + INKPaletteGap;
    self.redoButton.frame = NSMakeRect(x, y, [self fittedWidth:self.redoButton], 28.0);
}

- (void)refresh {
    if ([self effectiveUndoManager] != self.observedUndoManager) [self observeUndoManager];
    INKTool tool = self.overlay && self.overlay.tool != INKToolNone ? self.overlay.tool : _selectedTool;
    if (self.overlay && self.overlay.tool != INKToolNone && tool != _selectedTool) {
        _selectedTool = tool;
        [self applyStoredValuesForTool:tool];
        [self layoutControls];
    }
    for (NSButton *button in self.toolButtons) {
#if defined(GNUSTEP)
        button.state = self.overlay && self.overlay.tool == button.tag ? NSOnState : NSOffState;
#else
        button.state = self.overlay && self.overlay.tool == button.tag ? NSControlStateValueOn : NSControlStateValueOff;
#endif
    }
    self.colorWell.color = [self colorForTool:tool];
    [self updateColorSwatch];
    [self.sizeButton selectItemAtIndex:(NSInteger)[self sizePresetForTool:tool]];
    self.sizeButton.enabled = tool == INKToolPen || tool == INKToolHighlighter || tool == INKToolArrow || tool == INKToolRectangle || tool == INKToolText;
    self.undoButton.enabled = [self enabledForUndoAction:@selector(undo:)];
    self.redoButton.enabled = [self enabledForUndoAction:@selector(redo:)];
}

#if !defined(GNUSTEP)
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self rebuildToolButtons];
    [self rebuildColorMenu];
    [self refreshHistoryIcons];
    [self refresh];
}
#endif
- (void)themeChanged:(NSNotification *)notification {
    [self rebuildToolButtons];
    [self rebuildColorMenu];
    [self refreshHistoryIcons];
    [self refresh];
}

@end
