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
#import "INKLayer.h"
#import "INKStroke.h"
#import "INKText.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, INKTool) {
    /// Pass-through: the overlay takes no events, so the canvas underneath works as usual.
    INKToolNone = 0,
    /// Click an item to select it (Shift adds or removes), drag to move, double-click text to edit,
    /// Delete removes. Clicks away from ink pass through to the canvas.
    INKToolSelect,
    INKToolPen,
    INKToolHighlighter,
    INKToolArrow,
    INKToolRectangle,
    /// Click to type a label; click a label to edit it.
    INKToolText,
    /// Drag over items to remove them (one undo step per drag).
    INKToolEraser
};

@class INKOverlayView;

/// Posted after the tool changes (object: the overlay), for palettes and other observers.
INK_EXPORT NSString * const INKOverlayToolDidChangeNotification;

@protocol INKOverlayViewDelegate <NSObject>
@optional
/// After the tool changes, including Esc dropping back to INKToolNone.
- (void)inkOverlay:(INKOverlayView *)overlay didChangeTool:(INKTool)tool;
/// After the selection changes: a click, a drag-select, select-all, delete, paste or Esc.
- (void)inkOverlayDidChangeSelection:(INKOverlayView *)overlay;
/// Typing has started in editor: on text, or on a new label when text is nil. A host's text bar can
/// show here; while typing, setting the overlay's font, color, textStyle or textAlignment restyles
/// the label being typed.
- (void)inkOverlay:(INKOverlayView *)overlay didBeginEditingText:(nullable INKText *)text inEditor:(NSTextView *)editor;
/// Typing has finished (the label is committed, or dropped if it was emptied).
- (void)inkOverlayDidEndEditingText:(INKOverlayView *)overlay;
/// Where a label being committed may sit: return origin, or moved (to keep labels on the canvas).
/// size is the label's box, world units.
- (NSPoint)inkOverlay:(INKOverlayView *)overlay constrainTextOrigin:(NSPoint)origin size:(NSSize)size;
/// The undo menu's name for a change the overlay is about to make: return your own, or nil to keep
/// InkKit's. name is InkKit's ("Pen", "Highlighter", "Arrow", "Rectangle", "Text", "Edit Text",
/// "Delete Text", "Erase", "Move", "Move Pointer", "Delete", "Cut", "Paste"); items are what it
/// changes (for "Text", the new label). ScreenshotTool keeps its own names this way.
- (nullable NSString *)inkOverlay:(INKOverlayView *)overlay actionNameForChange:(NSString *)name items:(NSArray<id<INKItem>> *)items;
/// Supply the stroke for a press with the pen, highlighter, arrow or rectangle tool, or nil to use
/// InkKit's own INKStroke. Return a new, empty stroke (InkKit adds the points) whose type matches the
/// tool and whose color and width are the host's; an INKStroke subclass lets the host keep its own
/// model class.
- (nullable INKStroke *)inkOverlay:(INKOverlayView *)overlay strokeForTool:(INKTool)tool;
/// A finished stroke the overlay is about to add to inkLayer. Return NO when the host commits it
/// itself (to its own model and undo history); YES, or no implementation, lets InkKit add it as
/// usual. Strokes too short to keep never reach this.
- (BOOL)inkOverlay:(INKOverlayView *)overlay shouldCommitStroke:(INKStroke *)stroke;
@end

/// A transparent view that draws an INKLayer over a zoomable, pannable canvas and lets the user
/// draw on it.
///
/// Add it as the canvas's top subview, framed to the canvas's bounds. Keep its camera in step with
/// the canvas's by calling -setWorldOffset:scale: whenever the canvas zooms or pans (it redraws
/// itself). World coordinates are y down: worldOffset is the world point at the overlay's top-left
/// corner, and one world unit is `scale` points on screen.
///
/// With INKToolNone, -hitTest: returns nil and every event reaches the canvas. With a tool active,
/// the overlay takes mouse presses, becomes first responder, and passes the scroll wheel,
/// magnification and other mouse buttons on to its next responder (the canvas). Esc ends text
/// editing, clears the selection and drops back to INKToolNone, returning first responder to
/// `returnResponder` (default: the superview).
@interface INKOverlayView : NSView

/// The ink shown and edited. Set it to switch tables; the selection clears.
@property (nonatomic, strong) INKLayer *inkLayer;
/// The active tool. INKToolNone (the default) passes every event through to the canvas.
@property (nonatomic, assign) INKTool tool;
@property (nonatomic, weak, nullable) id<INKOverlayViewDelegate> delegate;
/// Who gets the keyboard back when Esc drops the tool (default: the superview).
@property (nonatomic, weak, nullable) NSResponder *returnResponder;

/// The camera: world point at the top-left corner, and points per world unit.
@property (nonatomic, assign, readonly) NSPoint worldOffset;
@property (nonatomic, assign, readonly) CGFloat scale;
- (void)setWorldOffset:(NSPoint)worldOffset scale:(CGFloat)scale;

/// Pen, arrow, rectangle and text colour.
@property (nonatomic, copy) NSColor *color;
/// Highlighter colour (drawn at 35% opacity).
@property (nonatomic, copy) NSColor *highlighterColor;
/// Pen, arrow and rectangle width, in world units.
@property (nonatomic, assign) CGFloat lineWidth;
/// Highlighter width, in world units.
@property (nonatomic, assign) CGFloat highlighterWidth;
/// New labels' font, at scale 1 (world units). Setting it, color, textStyle or textAlignment while a
/// label is being typed restyles that label too.
@property (nonatomic, strong) NSFont *font;
/// New labels' style: plain, outline, shadow or background.
@property (nonatomic, assign) INKTextStyle textStyle;
/// New labels' alignment. Left by default.
@property (nonatomic, assign) NSTextAlignment textAlignment;
/// Arrows and rectangles get a white edge (INKStroke.outlined). Off by default.
@property (nonatomic, assign) BOOL outlinesShapes;

/// The selected items, in the order they were selected.
@property (nonatomic, copy, readonly) NSArray<id<INKItem>> *selectedItems;
/// Replaces the selection (items not on the layer are ignored).
- (void)selectItems:(NSArray<id<INKItem>> *)items;
/// Removes the selected items as one undo step ("Delete"), as the Delete key does.
- (void)deleteSelection;
/// Selects every item (Cmd/Ctrl+A with the select tool, or an Edit menu's Select All).
- (IBAction)selectAll:(nullable id)sender;

/// Moves the selection by a screen-point delta, as an arrow key does (1 point; 10 with Shift).
/// Nudges within half a second of each other are one undo step; the move shows at once and
/// reaches the layer when the burst ends.
- (void)nudgeSelectionByViewDelta:(NSPoint)delta;
/// Adds or removes a label's callout pointer, as one undo step. A new pointer aims below and left
/// of the label, kept where it can be seen; drag its tip with the select tool to aim it.
- (void)setPointer:(BOOL)on forText:(INKText *)text;
/// The topmost item under a view point (the editor's label excepted), or nil: for context menus.
- (nullable id<INKItem>)itemAtViewPoint:(NSPoint)point;
/// An item's description for assistive tools: its -inkDescription, or "Drawing".
+ (NSString *)descriptionForItem:(id<INKItem>)item;

/// The pasteboard type for copied ink: an array of items' plist forms.
INK_EXPORT NSString * const INKPasteboardType;

/// Copy, cut and paste of the selection (Cmd/Ctrl+C, X, V with the select tool, or an Edit menu).
/// Paste adds copies on top as one undo step, offset 10 screen points per repeated paste, and
/// selects them. Copied ink also stays in the process, so paste works where the pasteboard
/// server isn't running (headless GNUstep). Once something else is on the pasteboard, that ink no
/// longer pastes.
- (IBAction)copy:(nullable id)sender;
- (IBAction)cut:(nullable id)sender;
- (IBAction)paste:(nullable id)sender;
/// The pasteboard copy and paste use; the general pasteboard by default.
@property (nonatomic, strong, null_resettable) NSPasteboard *pasteboard;
/// NO keeps copied ink in the process only, never touching a pasteboard (headless tests). YES by default.
@property (nonatomic, assign) BOOL usesPasteboard;

/// Finishes a burst of nudges now. Any other press, key or tool change does this; call it
/// before saving the layer.
- (void)commitNudge;
/// Restyles the selected labels as one undo step: change gets a copy of each to alter.
- (void)restyleSelectedTexts:(void (^)(INKText *text))change actionName:(nullable NSString *)actionName;
/// The field a label is being typed in, or nil.
@property (nonatomic, readonly, nullable) NSTextView *textEditor;
/// YES while a label is being typed.
@property (nonatomic, readonly, getter=isEditingText) BOOL editingText;
/// Finishes typing a label (as clicking away does).
- (void)endTextEditing;

/// Conversions through the camera: view = (world − worldOffset) × scale.
- (NSPoint)worldPointForViewPoint:(NSPoint)point;
- (NSPoint)viewPointForWorldPoint:(NSPoint)point;
- (NSRect)viewRectForWorldRect:(NSRect)rect;

/// The gestures the mouse methods perform, by view point: for tests and automation.
- (void)pressAtViewPoint:(NSPoint)point clickCount:(NSInteger)clickCount shift:(BOOL)shift;
- (void)dragToViewPoint:(NSPoint)point;
- (void)releaseAtViewPoint:(NSPoint)point;
/// Esc's action.
- (void)cancelInk;

@end

NS_ASSUME_NONNULL_END
