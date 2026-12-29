/*
 * LargeMarkupExportProbe_test.m
 * Copyright (C) 2026 Daniel Boyd
 *
 * Markup larger than the screen exports and prints whole. On GNUstep, shapes and labels are drawn
 * into a focused image and read back. On Windows only the part that fits on the screen reads back,
 * so a tall arrow or label lost its top, and at a print's scale even an ordinary one did.
 * GNUstep only: macOS prints markup as vectors.
 */

#import <XCTest/XCTest.h>
#import <AppKit/AppKit.h>

#if defined(GNUSTEP)

#include <math.h>
#include <stdlib.h>
#import "MarkupStroke.h"
#import "MarkupText.h"
#import "ScreenshotCanvasView.h"

@interface ScreenshotCanvasView (LargeMarkupExportProbe)
@property (nonatomic, strong) NSMutableArray<MarkupStroke *> *strokes;
@property (nonatomic, strong) NSMutableArray<MarkupText *> *texts;
@end

@interface LargeMarkupExportProbeTests : XCTestCase
@end

@implementation LargeMarkupExportProbeTests {
    BOOL _shouldSkip;
}

- (void)setUp {
    [super setUp];
    @try {
        [NSApplication sharedApplication];
        _shouldSkip = [NSScreen mainScreen] == nil;
    } @catch (NSException *exception) {
        _shouldSkip = YES;
    }
}

- (ScreenshotCanvasView *)canvasOnWhite:(NSInteger)width height:(NSInteger)height {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                      isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0 bitsPerPixel:0];
    memset(rep.bitmapData, 255, (size_t)(rep.bytesPerRow * height));
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(width, height)];
    [image addRepresentation:rep];
    ScreenshotCanvasView *canvas = [[ScreenshotCanvasView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    [canvas loadImage:image];
    return canvas;
}

/// Blue pixels in `rect`, given in canvas points from the top left, of a bitmap `scale` times as large.
- (NSUInteger)blueIn:(NSImage *)image rect:(NSRect)rect scale:(NSInteger)scale {
    NSBitmapImageRep *rep = nil;
    for (NSImageRep *candidate in image.representations) {
        if ([candidate isKindOfClass:[NSBitmapImageRep class]]) rep = (NSBitmapImageRep *)candidate;
    }
    XCTAssertNotNil(rep);
    NSUInteger count = 0;
    for (NSInteger y = (NSInteger)floor(NSMinY(rect)) * scale; y < (NSInteger)ceil(NSMaxY(rect)) * scale; y++) {
        for (NSInteger x = (NSInteger)floor(NSMinX(rect)) * scale; x < (NSInteger)ceil(NSMaxX(rect)) * scale; x++) {
            if (x < 0 || y < 0 || x >= rep.pixelsWide || y >= rep.pixelsHigh) continue;
            NSColor *p = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSDeviceRGBColorSpace];
            if (p.blueComponent > 0.6 && p.redComponent < 0.5 && p.greenComponent < 0.5) count++;
        }
    }
    return count;
}

/// A rectangle, an arrow and a label, each more than the screen's size at `scale`, are whole.
- (void)checkMarkupLargerThanTheScreenAtScale:(NSInteger)scale {
    NSSize screen = [NSScreen mainScreen].frame.size;
    NSInteger width = (NSInteger)ceil((screen.width + 400.0) / scale);
    NSInteger height = (NSInteger)ceil((screen.height + 400.0) / scale);
    NSImage *(^flatten)(ScreenshotCanvasView *) = ^NSImage *(ScreenshotCanvasView *canvas) {
        return scale == 1 ? [canvas flattenedImage]
                          : [canvas flattenedImageForPrintAtScale:(NSUInteger)scale withinRect:NSZeroRect];
    };
    NSPoint start = NSMakePoint(20, 20), end = NSMakePoint(width - 20, height - 20);
    NSRect (^around)(CGFloat, CGFloat) = ^NSRect(CGFloat x, CGFloat y) { return NSMakeRect(x - 5, y - 5, 10, 10); };

    ScreenshotCanvasView *canvas = [self canvasOnWhite:width height:height];
    MarkupStroke *box = [[MarkupStroke alloc] initWithType:MarkupStrokeTypeRectangle color:[NSColor blueColor] lineWidth:6.0];
    [box addPoint:start];
    [box addPoint:end];
    [canvas.strokes addObject:box];
    NSImage *image = flatten(canvas);
    CGFloat middleX = width / 2.0, middleY = height / 2.0;
    XCTAssertGreaterThan([self blueIn:image rect:around(middleX, start.y) scale:scale], (NSUInteger)10, @"top edge at %ldx", (long)scale);
    XCTAssertGreaterThan([self blueIn:image rect:around(middleX, end.y) scale:scale], (NSUInteger)10, @"bottom edge at %ldx", (long)scale);
    XCTAssertGreaterThan([self blueIn:image rect:around(start.x, middleY) scale:scale], (NSUInteger)10, @"left edge at %ldx", (long)scale);
    XCTAssertGreaterThan([self blueIn:image rect:around(end.x, middleY) scale:scale], (NSUInteger)10, @"right edge at %ldx", (long)scale);

    canvas = [self canvasOnWhite:width height:height];
    MarkupStroke *arrow = [[MarkupStroke alloc] initWithType:MarkupStrokeTypeArrow color:[NSColor blueColor] lineWidth:8.0];
    [arrow addPoint:start];
    [arrow addPoint:end];
    [canvas.strokes addObject:arrow];
    image = flatten(canvas);
    for (NSNumber *fraction in @[@0.1, @0.25, @0.5, @0.75, @0.9]) {
        CGFloat t = fraction.doubleValue;
        NSRect at = around(start.x + (end.x - start.x) * t, start.y + (end.y - start.y) * t);
        XCTAssertGreaterThan([self blueIn:image rect:at scale:scale], (NSUInteger)10, @"arrow at %.0f%% of its length at %ldx",
                             t * 100.0, (long)scale);
    }

    canvas = [self canvasOnWhite:width height:height];
    NSInteger lines = MAX(2, (height - 40) / 20);
    NSMutableArray<NSString *> *rows = [NSMutableArray array];
    for (NSInteger i = 0; i < lines; i++) [rows addObject:@"MMMM"];
    MarkupText *label = [[MarkupText alloc] initWithText:[rows componentsJoinedByString:@"\n"]
                                                    font:[NSFont systemFontOfSize:14.0]
                                                   color:[NSColor blueColor]
                                                  origin:start
                                                 boxSize:NSMakeSize(80, height - 40)];
    label.style = MarkupTextStyleBackground;
    [canvas.texts addObject:label];
    image = flatten(canvas);
    NSRect bounds = NSIntersectionRect([label decoratedBounds], NSMakeRect(0, 0, width, height));
    XCTAssertGreaterThan(NSHeight(bounds) * scale, screen.height, @"the label must be taller than the screen to test this");
    CGFloat band = NSHeight(bounds) / 10.0;
    for (NSInteger i = 0; i < 10; i++) {
        NSRect part = NSMakeRect(NSMinX(bounds), NSMinY(bounds) + i * band, NSWidth(bounds), band);
        XCTAssertGreaterThan([self blueIn:image rect:part scale:scale], (NSUInteger)100, @"label, tenth %ld from the top, at %ldx",
                             (long)i + 1, (long)scale);
    }
}

- (void)testMarkupLargerThanTheScreenExportsWhole {
    XCTSkipIf(_shouldSkip, @"No window server");
    [self checkMarkupLargerThanTheScreenAtScale:1];
}

- (void)testMarkupLargerThanTheScreenPrintsWholeAt300DPI {
    XCTSkipIf(_shouldSkip, @"No window server");
    [self checkMarkupLargerThanTheScreenAtScale:3];
}

- (void)testMarkupLargerThanTheScreenPrintsWholeAt600DPI {
    XCTSkipIf(_shouldSkip, @"No window server");
    [self checkMarkupLargerThanTheScreenAtScale:6];
}

@end

#endif
