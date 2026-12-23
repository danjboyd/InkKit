/*
 * InkKit - freehand ink and markup for AppKit and GNUstep canvases.
 * Copyright (C) 2025-2026 Daniel Boyd
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#import "INKPalette.h"
#include <math.h>

static const CGFloat INKPaletteNaturalHeight = 44.0;
static const CGFloat INKPaletteInset = 6.0;
#if defined(GNUSTEP)
// Text fallbacks for Undo/Redo need room; keep the whole row useful at 280 points.
static const CGFloat INKPaletteGap = 3.0;
static const CGFloat INKToolButtonWidth = 28.0;
static const CGFloat INKMoreWidth = 46.0;
static const CGFloat INKColorWidth = 30.0;
static const CGFloat INKSizeWidth = 46.0;
static const CGFloat INKHistoryWidth = 40.0;
#else
static const CGFloat INKPaletteGap = 4.0;
static const CGFloat INKToolButtonWidth = 30.0;
static const CGFloat INKMoreWidth = 54.0;
static const CGFloat INKColorWidth = 34.0;
static const CGFloat INKSizeWidth = 54.0;
static const CGFloat INKHistoryWidth = 28.0;
#endif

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
@property (nonatomic, strong) NSPopUpButton *colorButton;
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
    _moreButton.toolTip = @"More tools";
    [self addSubview:_moreButton];
    _colorButton = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    _colorButton.toolTip = @"Colour";
    [self addSubview:_colorButton];
    _colorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect(0, 0, 92, 26)];
    _colorWell.target = self;
    _colorWell.action = @selector(colorWellChanged:);
    _sizeButton = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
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
    [self rebuildToolButtons];
    [self rebuildColorMenu];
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
        NSButton *button = [self actionButtonWithTitle:[[INKPalette titleForTool:tool] substringToIndex:1]
                                            toolTip:[INKPalette titleForTool:tool] action:@selector(toolClicked:)];
#if defined(GNUSTEP)
        [button setButtonType:NSPushOnPushOffButton];
#else
        [button setButtonType:NSButtonTypeToggle];
#endif
        button.tag = tool;
        NSImage *icon = self.iconForTool ? self.iconForTool(tool) : nil;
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

- (void)rebuildColorMenu {
    [self.colorButton removeAllItems];
    [self.colorButton addItemWithTitle:@"Colour"];
    NSArray *names = @[@"Red", @"Yellow", @"Blue", @"Green", @"Black", @"White"];
    for (NSUInteger index = 0; index < self.swatchColors.count; index++) {
        NSString *name = index < names.count ? names[index] : [NSString stringWithFormat:@"Colour %lu", (unsigned long)(index + 1)];
        [self.colorButton addItemWithTitle:name];
        NSMenuItem *item = (NSMenuItem *)self.colorButton.lastItem;
        item.tag = (NSInteger)index;
        item.target = self;
        item.action = @selector(swatchChosen:);
    }
#if defined(GNUSTEP)
    // GNUstep menus cannot host views: the item opens the colour panel through the well instead.
    NSMenuItem *wellItem = [[NSMenuItem alloc] initWithTitle:@"Other colour\u2026" action:@selector(otherColourChosen:) keyEquivalent:@""];
    wellItem.target = self;
#else
    NSMenuItem *wellItem = [[NSMenuItem alloc] initWithTitle:@"Other colour" action:nil keyEquivalent:@""];
    wellItem.view = self.colorWell;
#endif
    [self.colorButton.menu addItem:wellItem];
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

- (NSSize)preferredSize {
    CGFloat withoutMore = [self fixedControlsWidth] - INKMoreWidth - INKPaletteGap;
    return NSMakeSize(withoutMore + self.tools.count * (INKToolButtonWidth + INKPaletteGap), INKPaletteNaturalHeight);
}
- (CGFloat)minimumUsefulWidth { return [self fixedControlsWidth] + INKToolButtonWidth + INKPaletteGap; }
- (CGFloat)fixedControlsWidth {
    // Padding, colour, size, undo, redo and More, plus the gaps between them.
    return 2 * INKPaletteInset + INKColorWidth + INKSizeWidth + 2 * INKHistoryWidth + INKMoreWidth + 5 * INKPaletteGap;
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
    CGFloat other = [self fixedControlsWidth] - INKMoreWidth - INKPaletteGap;
    NSInteger visibleCount = (NSInteger)floor((width - other) / (INKToolButtonWidth + INKPaletteGap));
    BOOL overflow = visibleCount < (NSInteger)self.tools.count;
    if (overflow) visibleCount = (NSInteger)floor((width - [self fixedControlsWidth]) / (INKToolButtonWidth + INKPaletteGap));
    visibleCount = MAX(0, MIN(visibleCount, (NSInteger)self.tools.count));
    NSMutableArray<NSNumber *> *visible = [[self.tools subarrayWithRange:NSMakeRange(0, (NSUInteger)visibleCount)] mutableCopy];
    NSNumber *chosen = @(self.overlay ? self.overlay.tool : _selectedTool);
    if (visibleCount > 0 && [self.tools containsObject:chosen] && ![visible containsObject:chosen]) {
        [visible removeLastObject];
        [visible addObject:chosen];
    }
    for (NSUInteger index = 0; index < self.toolButtons.count; index++) {
        NSButton *button = self.toolButtons[index];
        BOOL show = [visible containsObject:self.tools[index]];
        button.hidden = !show;
        if (show) {
            button.frame = NSMakeRect(x, y, INKToolButtonWidth, 28.0);
            x += INKToolButtonWidth + INKPaletteGap;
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
    if (overflow) { self.moreButton.frame = NSMakeRect(x, y, INKMoreWidth, 28.0); x += INKMoreWidth + INKPaletteGap; }
    self.colorButton.frame = NSMakeRect(x, y, INKColorWidth, 28.0); x += INKColorWidth + INKPaletteGap;
    self.sizeButton.frame = NSMakeRect(x, y, INKSizeWidth, 28.0); x += INKSizeWidth + INKPaletteGap;
    self.undoButton.frame = NSMakeRect(x, y, INKHistoryWidth, 28.0); x += INKHistoryWidth + INKPaletteGap;
    self.redoButton.frame = NSMakeRect(x, y, INKHistoryWidth, 28.0);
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
    [self refresh];
}
#endif
- (void)themeChanged:(NSNotification *)notification {
    [self rebuildToolButtons];
    [self rebuildColorMenu];
    [self refresh];
}

@end
