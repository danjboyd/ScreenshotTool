# Tests/GNUmakefile

# We need to find GNUstep Makefiles
include $(GNUSTEP_MAKEFILES)/common.make

# Add FreeType headers for FontConfig
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
FONTCONFIG_CFLAGS :=
else
ifneq ($(filter CLANG64,$(MSYSTEM)),)
FONTCONFIG_CFLAGS := -I/clang64/include/freetype2
# Share on Windows: libs-sharing, as the app compiles it in.
ST_LIBS_SHARING := yes
# The canvas scales the image with cairo, as the app compiles it (linked with the bundle's
# libraries below), found by its header as the app's is.
ifneq ($(wildcard /clang64/include/cairo/cairo.h),)
CAPTURE_CFLAGS += -I/clang64/include/cairo -DST_HAVE_CAIRO=1
endif
else
FONTCONFIG_CFLAGS := -I/usr/include/freetype2
# Take Screenshot asks the desktop portal over D-Bus (STScreenshotCapture).
CAPTURE_CFLAGS := $(shell pkg-config --cflags gio-2.0 gio-unix-2.0)
CAPTURE_LDFLAGS := $(shell pkg-config --libs gio-2.0)
# Share on Linux: libs-sharing, as the app compiles it in.
ST_LIBS_SHARING := yes
# The canvas scales a zoomed-out image once with cairo, as GNUstep's backend draws, instead of
# on every redraw. Optional: without cairo's headers the canvas draws as before.
ifeq ($(shell pkg-config --exists cairo && echo yes),yes)
CAPTURE_CFLAGS += $(shell pkg-config --cflags cairo) -DST_HAVE_CAIRO=1
CAPTURE_LDFLAGS += $(shell pkg-config --libs cairo)
endif
endif
endif

# Name of our test bundle
BUNDLE_NAME = ScreenshotToolTests

# tools-xctest is a submodule (danjboyd/tools-xctest); the top-level `make tests` builds its
# XCTest library and xctest tool first, and xctest runs this bundle (#61).
XCTEST_ROOT ?= $(abspath ../third_party/tools-xctest)
ifeq ($(wildcard $(XCTEST_ROOT)/XCTest/XCTestCase.m),)
$(error Missing tools-xctest at $(XCTEST_ROOT): run `git submodule update --init`)
endif

# All test files will be included here
# For now, we'll start with a placeholder for the converted test
ScreenshotToolTests_OBJC_FILES = \
	CursorAssetProbe_test.m \
	ArrowCalloutProbe_test.m \
	LaunchArgumentsProbe_test.m \
	LaunchWindowSizeProbe_test.m \
	EmptyStateProbe_test.m \
	LaunchCostProbe_test.m \
	TextMoveProbe_test.m \
	TextLabelZoomProbe_test.m \
	TesseractMissingProbe_test.m \
	MultiWindowProbe_test.m \
	PasteAvailabilityProbe_test.m \
	MenuValidationExceptionProbe_test.m \
	PopoverFocusProbe_test.m \
	FitViewportRoundingProbe_test.m \
	TitleBarToolbarProbe_test.m \
	ToolbarHitGeometryProbe_test.m \
	LowBitDepthImageProbe_test.m \
	ProjectFileProbe_test.m \
	ClipboardHighlighterOpacityProbe_test.m \
	ClipboardHighlighterProbe_test.m \
	CropClipsAnnotationsProbe_test.m \
	CropUndoProbe_test.m \
	CropUndoWindowProbe_test.m \
	FitToWindowProbe_test.m \
	RectangleToolProbe_test.m \
	StepToolProbe_test.m \
	RedactToolProbe_test.m \
	CanvasStageProbe_test.m \
	ShareSheetProbe_test.m \
	SharePrintSelectionProbe_test.m \
	DragOutProbe_test.m \
	CanvasContextMenuProbe_test.m \
	ExportColourProbe_test.m \
	SelectionActionBarProbe_test.m \
	CanvasDrawSpeedProbe_test.m \
	CustomActionsProbe_test.m \
	LargeImageDrawingProbe_test.m \
	CursorRectProbe_test.m \
	HudCopyFeedbackProbe_test.m \
	HudAvoidsHighlightProbe_test.m \
	OpenImageToolbarRefreshProbe_test.m \
	ToolbarFitsWindowProbe_test.m \
	ObjectSelectionProbe_test.m \
	OpenRecentProbe_test.m \
	PasteAsNewImageProbe_test.m \
	TextSelectionProbe_test.m \
	RedactDetectedFeedbackProbe_test.m \
	TextSelectionModeProbe_test.m \
	StatusAfterCropProbe_test.m \
	StatusBarToggleProbe_test.m \
	TextFontFacePopupProbe_test.m \
	ThemePreferenceProbe_test.m \
	ThemeSwitchProbe_test.m \
	TextAlignmentToolbarProbe_test.m \
	TextFontFieldProbe_test.m \
	TextStyleControlProbe_test.m \
	TextKeyboardPointerProbe_test.m \
	TextToolProbe_test.m \
	TextStyleExportProbe_test.m \
	TextFontComboProbe_test.m \
	ToolbarIconThemeProbe_test.m \
	PopoverScaleFactorProbe_test.m \
	TooltipsSuppressedProbe_test.m \
	UndoRedoToolbarProbe_test.m \
	ToolSegmentToolTipsProbe_test.m \
	SplitButtonProbe_test.m \
	SymbolicToolbarIconsProbe_test.m \
	TakeScreenshotProbe_test.m \
	PrintLayoutProbe_test.m \
	LargeMarkupExportProbe_test.m \
	WindowsPrintProbe_test.m \
	WindowsPrintRedactionProbe_test.m \
	WindowsPrintSelectionProbe_test.m \
	WindowsPrintRouteProbe_test.m \
	WindowsSharePrintProbe_test.m \
	PrintPageProbe_test.m \
	PrintPDFProbe_test.m \
	PrintOptionsProbe_test.m \
	PrintPanelProbe_test.m \
	PrintPortalProbe_test.m \
	PrintUnavailableProbe_test.m \
	PrintRedactionProbe_test.m \
	PrintViewProbe_test.m \
	PrintAccessoryProbe_test.m \
	PrintFlattenProbe_test.m \
	PrintVectorFeasibilityProbe_test.m \
	PrintVectorIntegrationProbe_test.m \
	TextRecognizerProbe_test.m \
	RedactRecallProbe_test.m \
	ClipboardScreenshotOfferProbe_test.m \
	CanvasCursorShownRectProbe_test.m \
	WaylandClipboardMirrorProbe_test.m \
	WaylandPasteCheckProbe_test.m \
	WindowsIntegrationProbe_test.m \
	ZoomToolbarWidthProbe_test.m \
	ZoomComboBoxProbe_test.m

# We also need to include the application's own source files to test them
# This path is relative to the Tests/ directory
ScreenshotToolTests_OBJC_FILES += \
	../Source/AppDelegate.m \
	../Source/ScreenshotCanvasView.m \
	../Source/MarkupStroke.m \
	../Source/MarkupText.m \
    ../Source/STFloatingPopover.m \
    ../Source/STFloatingPopoverWindow.m \
	../Source/STFloatingPopoverBackgroundView.m \
	../Source/STHyperlinkButton.m \
	../Source/STHudView.m \
	../Source/ScreenshotToolSettings.m \
	../Source/ToolSettingsPopoverController.m \
	../Source/TextToolPopoverController.m \
	../Source/ZoomPopoverController.m \
	../Source/PreferencesWindowController.m \
	../Source/STTextOptionsBar.m \
	../Source/STFontFamilyList.m \
	../Source/STThemeUtilities.m \
	../Source/STSegmentToolTips.m \
	../Source/STSplitButton.m \
	../Source/STEmptyStateView.m \
	../Source/STCustomActions.m \
	../Source/STCanvasContextMenu.m \
	../Source/STSelectionActionBar.m \
	../Source/STScreenshotCapture.m \
	../Source/STPrintLayout.m \
	../Source/STPrintPage.m \
	../Source/STPrintPDF.m \
	../Source/STPrintOptions.m \
	../Source/STPrintPanelController.m \
	../Source/STPrintPortal.m \
	../Source/STWindowsPrint.m \
	../Source/STTextRecognizer.m \
	../Source/STTextSelection.m \
	../Source/STWindowsIntegration.m \
	../Source/STWindowsTextRecognition.m \
	../Source/STFontPicker.m


# We need to tell the compiler where to find the source headers
ADDITIONAL_OBJCFLAGS += -I../Source
ADDITIONAL_OBJCFLAGS += -I$(XCTEST_ROOT)
ADDITIONAL_OBJCFLAGS += $(FONTCONFIG_CFLAGS)
ADDITIONAL_OBJCFLAGS += $(CAPTURE_CFLAGS)
ADDITIONAL_OBJCFLAGS += -fobjc-arc
ADDITIONAL_OBJCFLAGS += -DHAVE_MODE_T
# AppDelegate links the vendored updater; the top-level build compiles these static libs first.
UPDATER_ROOT := $(abspath ../third_party/gnustep-packager-updater/objc)
ADDITIONAL_OBJCFLAGS += -I$(UPDATER_ROOT)/GPUpdaterCore/Headers
ADDITIONAL_OBJCFLAGS += -I$(UPDATER_ROOT)/GPUpdaterUI/Headers
ADDITIONAL_LIB_DIRS += -L$(UPDATER_ROOT)/GPUpdaterUI -L$(UPDATER_ROOT)/GPUpdaterCore
ScreenshotToolTests_BUNDLE_LIBS += -lGPUpdaterUI -lGPUpdaterCore
ADDITIONAL_LIB_DIRS += -L$(XCTEST_ROOT)/XCTest/obj
ScreenshotToolTests_BUNDLE_LIBS += -lXCTest
ifneq ($(filter CLANG64,$(MSYSTEM)),)
# gnustep-make links a Windows bundle's LDFLAGS inside -Wl,--whole-archive, which pulls in every
# member of these import libraries (and their duplicate __NULL_IMPORT_DESCRIPTORs); as bundle
# libraries they come after -Wl,--no-whole-archive.
ScreenshotToolTests_BUNDLE_LIBS += -lstdc++ -lobjc -lfontconfig -lfreetype -ldispatch -lshell32 -luser32 -lgdi32 -lwinhttp -lruntimeobject -lwinspool
ifneq ($(wildcard /clang64/include/cairo/cairo.h),)
ScreenshotToolTests_BUNDLE_LIBS += -lcairo
endif
ADDITIONAL_LDFLAGS += -nostartfiles /clang64/lib/dllcrt2.o -Wl,--entry,DllMainCRTStartup
else
ADDITIONAL_LDFLAGS += -lstdc++
ADDITIONAL_LDFLAGS += -lobjc
ADDITIONAL_LDFLAGS += -lfontconfig -lfreetype -ldispatch
ADDITIONAL_LDFLAGS += $(CAPTURE_LDFLAGS)
endif

# libs-sharing, compiled in as the app does (see ../GNUmakefile), without ARC.
ifeq ($(ST_LIBS_SHARING),yes)
GSSHARING_DIR = ../third_party/libs-sharing
include $(GSSHARING_DIR)/GSSharing.make
ScreenshotToolTests_OBJC_FILES += $(GSSHARING_OBJC_FILES)
ADDITIONAL_INCLUDE_DIRS += $(GSSHARING_INCLUDE_DIRS)
ADDITIONAL_OBJCFLAGS += $(GSSHARING_OBJCFLAGS) -DST_HAVE_LIBS_SHARING=1
ifneq ($(filter CLANG64,$(MSYSTEM)),)
# Import libraries, so after -Wl,--no-whole-archive (see above).
ScreenshotToolTests_BUNDLE_LIBS += $(GSSHARING_LDFLAGS)
else
ADDITIONAL_LDFLAGS += $(GSSHARING_LDFLAGS)
endif
$(foreach f,$(GSSHARING_OBJC_FILES),$(eval $(f)_FILE_FILTER_OUT_FLAGS = -fobjc-arc)$(eval $(f)_FILE_FLAGS = -fno-objc-arc))
endif

# Include the bundle makefile
include $(GNUSTEP_MAKEFILES)/bundle.make
