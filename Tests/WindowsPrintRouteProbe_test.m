/*
 * WindowsPrintRouteProbe_test.m
 * Copyright (C) 2026 Daniel Boyd
 *
 * The Print command's route on Windows (#355), from the menu to the printer it chose, with the user and
 * Windows stood in for: our Print panel's answer and Windows's print dialog's outcome are given, and
 * what follows is recorded instead of shown. With no printer set up, Print offers the pages as a PDF
 * through Microsoft Print to PDF; a Print Selection is checked in the image's points, as the panel
 * checks it, so a real selection on an image that isn't 72 dpi isn't refused. No panel, dialog, alert,
 * device context or print job is made; the app's main window is made but never ordered front.
 */

#import <XCTest/XCTest.h>
#import <AppKit/AppKit.h>

#if defined(_WIN32)

#import "AppDelegate.h"
#import "ScreenshotCanvasView.h"
#import "STPrintOptions.h"
#import "STPrintPage.h"
#import "STPrintPanelController.h"
#import "STWindowsPrint.h"
#import "TestEnvironmentHelpers.h"

@interface AppDelegate (WindowsPrintRouteProbe)
- (void)setupWindowAndContent;
- (ScreenshotCanvasView *)canvasView;
- (BOOL)printWithSelectionOnly:(BOOL)selectionOnly;
- (void)showStatusMessage:(NSString *)message duration:(NSTimeInterval)duration;
- (BOOL)runPrintPanel:(STPrintPanelController *)panel;
- (STWindowsPrintDialogResult)runWindowsPrintDialogTurnedTo:(STPrintOrientation)orientation defaults:(NSUserDefaults *)defaults;
- (NSAlert *)noPrinterAlertCanSaveAsPDF:(BOOL)canSave;
- (void)printAsPDFAfterNoPrinterWithOptions:(STPrintOptions *)options title:(NSString *)title;
@end

@interface ScreenshotCanvasView (WindowsPrintRouteProbe)
@property (nonatomic, assign) BOOL hasSelectionRect;
@property (nonatomic, assign) NSRect selectionRect;
@end

/// Stands in for the user and for Windows: our panel answers `panelAnswer`, Windows's dialog answers
/// `dialogOutcome`, and the PDF fallback and status messages are recorded, not shown.
@interface STPrintRouteAppDelegate : AppDelegate
@property (nonatomic) BOOL panelAnswer;
@property (nonatomic) STWindowsPrintDialogOutcome dialogOutcome;
@property (nonatomic) NSUInteger panelRuns;
@property (nonatomic) NSUInteger dialogRuns;
@property (nonatomic, strong) NSMutableArray<STPrintOptions *> *pdfFallbacks;
@property (nonatomic, strong) NSMutableArray<NSString *> *messages;
@end

@implementation STPrintRouteAppDelegate
- (BOOL)runPrintPanel:(STPrintPanelController *)panel {
    (void)panel;
    self.panelRuns += 1;
    return self.panelAnswer;
}
- (STWindowsPrintDialogResult)runWindowsPrintDialogTurnedTo:(STPrintOrientation)orientation defaults:(NSUserDefaults *)defaults {
    (void)orientation;
    (void)defaults;
    self.dialogRuns += 1;
    STWindowsPrintDialogResult result;
    memset(&result, 0, sizeof(result));
    result.outcome = self.dialogOutcome;
    return result;
}
- (void)printAsPDFAfterNoPrinterWithOptions:(STPrintOptions *)options title:(NSString *)title {
    (void)title;
    [self.pdfFallbacks addObject:options];
}
- (void)showStatusMessage:(NSString *)message duration:(NSTimeInterval)duration {
    (void)duration;
    [self.messages addObject:message];
}
@end

@interface WindowsPrintRouteProbeTests : XCTestCase {
    STPrintRouteAppDelegate *_app;
}
@end

@implementation WindowsPrintRouteProbeTests

+ (void)load {
    STConfigureTestDefaults();
}

- (void)setUp {
    [super setUp];
    @try {
        [NSApplication sharedApplication];
        _app = [[STPrintRouteAppDelegate alloc] init];
        _app.pdfFallbacks = [NSMutableArray array];
        _app.messages = [NSMutableArray array];
        [_app setupWindowAndContent];
    } @catch (NSException *exception) {
        NSLog(@"Skipping test: failed to connect to window server (%@)", [exception reason]);
        _app = nil;
    }
}

- (void)tearDown {
    _app = nil;
    [super tearDown];
}

/// An image `points` in size with a bitmap of `pixels`, loaded into the canvas.
- (void)loadImageOfPoints:(NSSize)points pixels:(NSSize)pixels {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:(NSInteger)pixels.width
                                                                    pixelsHigh:(NSInteger)pixels.height
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    memset(rep.bitmapData, 200, rep.bytesPerRow * rep.pixelsHigh);
    rep.size = points;
    NSImage *image = [[NSImage alloc] initWithSize:points];
    [image addRepresentation:rep];
    [_app.canvasView loadImage:image];
}

/// With no printer set up, Windows's dialog has nothing to offer: Print goes on to the PDF fallback with
/// the panel's options, rather than failing or reading as a cancel (which would bring a share sheet back).
- (void)testWithNoPrinterPrintOffersThePDF {
    XCTSkipIf(_app == nil, @"No window server");
    [self loadImageOfPoints:NSMakeSize(120, 80) pixels:NSMakeSize(120, 80)];
    _app.panelAnswer = YES;
    _app.dialogOutcome = STWindowsPrintDialogNoPrinter;
    XCTAssertTrue([_app printWithSelectionOnly:NO]);
    XCTAssertEqual(_app.panelRuns, (NSUInteger)1);
    XCTAssertEqual(_app.dialogRuns, (NSUInteger)1);
    XCTAssertEqual(_app.pdfFallbacks.count, (NSUInteger)1, @"the PDF is offered once");
    XCTAssertFalse(_app.pdfFallbacks.firstObject.selectionOnly);
    XCTAssertEqualObjects(_app.messages, (@[]));
}

/// The same for Print Selection: the fallback carries the selection.
- (void)testWithNoPrinterPrintSelectionOffersThePDFOfTheSelection {
    XCTSkipIf(_app == nil, @"No window server");
    [self loadImageOfPoints:NSMakeSize(120, 80) pixels:NSMakeSize(120, 80)];
    _app.canvasView.selectionRect = NSMakeRect(10, 10, 40, 30);
    _app.canvasView.hasSelectionRect = YES;
    _app.panelAnswer = YES;
    _app.dialogOutcome = STWindowsPrintDialogNoPrinter;
    XCTAssertTrue([_app printWithSelectionOnly:YES]);
    XCTAssertEqual(_app.pdfFallbacks.count, (NSUInteger)1);
    XCTAssertTrue(_app.pdfFallbacks.firstObject.selectionOnly);
}

/// What the fallback says: Save as PDF… only with Microsoft Print to PDF there to make the file;
/// otherwise just that there's no printer, with OK.
- (void)testTheNoPrinterAlertOffersSaveAsPDFOnlyWhenItCan {
    XCTSkipIf(_app == nil, @"No window server");
    NSAlert *canSave = [_app noPrinterAlertCanSaveAsPDF:YES];
    XCTAssertEqualObjects(canSave.messageText, @"Unable to Print");
    XCTAssertEqualObjects(canSave.informativeText, @"No printer is set up on this computer. You can save the pages as a PDF instead.");
    XCTAssertEqualObjects([canSave.buttons valueForKey:@"title"], (@[@"Save as PDF…", @"Cancel"]));

    NSAlert *cannot = [_app noPrinterAlertCanSaveAsPDF:NO];
    XCTAssertEqualObjects(cannot.informativeText, @"No printer is set up on this computer.");
    XCTAssertEqualObjects([cannot.buttons valueForKey:@"title"], (@[@"OK"]));
}

/// A cancel in Windows's dialog is a cancel: NO, so a share sheet comes back, and no PDF.
- (void)testACancelledDialogPrintsNothing {
    XCTSkipIf(_app == nil, @"No window server");
    [self loadImageOfPoints:NSMakeSize(120, 80) pixels:NSMakeSize(120, 80)];
    _app.panelAnswer = YES;
    _app.dialogOutcome = STWindowsPrintDialogCancelled;
    XCTAssertFalse([_app printWithSelectionOnly:NO]);
    XCTAssertEqual(_app.pdfFallbacks.count, (NSUInteger)0);
}

/// A selection in the far half of a 36-dpi image (fewer pixels than points) is real: the panel opens on
/// it. Checked against the pixels, as before, it was refused with "Nothing selected to print".
- (void)testASelectionPastTheImagesPixelsButInsideItsPointsOpensThePanel {
    XCTSkipIf(_app == nil, @"No window server");
    [self loadImageOfPoints:NSMakeSize(200, 100) pixels:NSMakeSize(100, 50)];
    NSImage *flattened = [_app.canvasView flattenedImage];
    XCTAssertNotNil(flattened);
    NSSize pixels = STPrintImagePixelSize(flattened);
    if (pixels.width >= flattened.size.width) {
        XCTSkip(@"The canvas flattens this image at %@ pixels for %@ points: no gap to check",
                NSStringFromSize(pixels), NSStringFromSize(flattened.size));
    }
    _app.canvasView.selectionRect = NSMakeRect(150, 60, 30, 20);
    _app.canvasView.hasSelectionRect = YES;
    XCTAssertFalse(NSIsEmptyRect([_app.canvasView selectionImageRect]));
    _app.panelAnswer = NO;
    XCTAssertFalse([_app printWithSelectionOnly:YES], @"the panel was cancelled");
    XCTAssertEqual(_app.panelRuns, (NSUInteger)1, @"the panel opened on the selection");
    XCTAssertEqualObjects(_app.messages, (@[]), @"no \"Nothing selected to print\"");
}

/// With nothing selected, Print Selection says so, with no panel: the beep's message, and NO.
- (void)testPrintSelectionWithNothingSelectedSaysSo {
    XCTSkipIf(_app == nil, @"No window server");
    [self loadImageOfPoints:NSMakeSize(120, 80) pixels:NSMakeSize(120, 80)];
    _app.canvasView.hasSelectionRect = NO;
    XCTAssertFalse([_app printWithSelectionOnly:YES]);
    XCTAssertEqual(_app.panelRuns, (NSUInteger)0);
    XCTAssertEqualObjects(_app.messages, (@[STWindowsNothingSelectedToPrint]));
}

@end

#endif
