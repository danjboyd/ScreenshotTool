#import "STScreenshotCapture.h"
#import "STWindowsIntegration.h"
#import "AppDelegate.h"

#if defined(GNUSTEP) && !defined(_WIN32)
#define ST_CAPTURE_PORTAL 1
#include <gio/gio.h>
#include <ctype.h>
#include <string.h>
#include <unistd.h>
#import <GNUstepGUI/GSDisplayServer.h>
#elif defined(_WIN32)
#define ST_CAPTURE_SNIPPING_TOOL 1
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#else
#define ST_CAPTURE_SCREENCAPTURE 1
#import <CoreGraphics/CoreGraphics.h>
#endif

/// The capture under way, if any.
static id STCurrentCapture = nil;

static NSString * const STScreenshotServiceUnavailableMessage =
    @"Your desktop's screenshot service isn't available. It may not have started correctly. "
     "Try signing out and back in, then take the screenshot again.";

/// Holds a block for -performSelector:withObject:afterDelay:inModes:.
@interface STCaptureBlockRunner : NSObject
@property (nonatomic, copy) void (^block)(void);
- (void)run;
@end

@implementation STCaptureBlockRunner
- (void)run {
    void (^block)(void) = self.block;
    self.block = nil;
    if (block) {
        block();
    }
}
@end

/// Runs `block` on the main thread on a later turn of the run loop, in any mode.
static void STCaptureFinishLater(void (^block)(void)) {
    STCaptureBlockRunner *runner = [[STCaptureBlockRunner alloc] init];
    runner.block = block;
    [runner performSelector:@selector(run)
                 withObject:nil
                 afterDelay:0.0
                    inModes:@[NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode]];
}

/// A repeating timer that keeps firing while menus track and panels run.
static NSTimer *STCapturePollTimer(NSTimeInterval interval, id target, SEL selector) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:interval target:target selector:selector userInfo:nil repeats:YES];
    for (NSString *mode in @[NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode]) {
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:mode];
    }
    return timer;
}

#if ST_CAPTURE_PORTAL

/// UnknownMethod alone also describes a missing method on an existing interface. Only the
/// missing Screenshot interface warrants desktop-service recovery advice (#382).
static BOOL STPortalScreenshotInterfaceUnavailable(GQuark domain, int code, const char *message) {
    if (domain != G_DBUS_ERROR || code != G_DBUS_ERROR_UNKNOWN_METHOD || message == NULL) {
        return NO;
    }
    const char *name = strstr(message, "No such interface ");
    if (name == NULL) {
        return NO;
    }
    name += strlen("No such interface ");
    char quote = (*name == '\"' || *name == '\'') ? *name++ : 0;
    const char *interface = "org.freedesktop.portal.Screenshot";
    size_t length = strlen(interface);
    if (strncmp(name, interface, length) != 0) {
        return NO;
    }
    char end = name[length];
    return quote ? end == quote : end == '\0' || isspace((unsigned char)end);
}

/// Pure selection from the GError fields: no portal access, logging or persistent state.
/// The optional diagnostic is logged by the caller only for the newly explained case.
NSString *STPortalScreenshotFailureMessage(GQuark domain, int code, const char *message, NSString **diagnostic) {
    if (diagnostic != NULL) {
        *diagnostic = nil;
    }
    if (STPortalScreenshotInterfaceUnavailable(domain, code, message)) {
        if (diagnostic != NULL) {
            *diagnostic = [NSString stringWithFormat:
                @"Take Screenshot: org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop "
                 "org.freedesktop.portal.Screenshot.Screenshot failed (domain=%u, code=%d): %s",
                domain, code, message];
        }
        return STScreenshotServiceUnavailableMessage;
    }
    return [NSString stringWithFormat:@"The desktop's screenshot tool isn't available (%s).",
            message != NULL ? message : "unknown error"];
}

/// org.freedesktop.portal.Screenshot: the portal shows the desktop's own screenshot tool
/// (interactive), then answers with a Response signal on the request it returned. The signal is
/// dispatched on a GLib context of our own, which a timer drains while the run loop runs.
@interface STPortalCapture : NSObject {
@public
    GMainContext *_context;
    GDBusConnection *_bus;
    guint _subscription;
    BOOL _answered;
    guint32 _response;
    GVariant *_results;
}
@property (nonatomic, copy) STScreenshotCaptureCompletion completion;
@property (nonatomic, strong) NSTimer *timer;
- (BOOL)startForWindow:(NSWindow *)window failure:(NSString **)failure;
@end

static void STPortalCaptureResponse(GDBusConnection *connection, const gchar *sender, const gchar *path,
                                    const gchar *interface, const gchar *signal, GVariant *parameters,
                                    gpointer data) {
    (void)connection; (void)sender; (void)path; (void)interface; (void)signal;
    STPortalCapture *capture = (__bridge STPortalCapture *)data;
    if (!capture->_answered && g_variant_is_of_type(parameters, G_VARIANT_TYPE("(ua{sv})"))) {
        g_variant_get(parameters, "(u@a{sv})", &capture->_response, &capture->_results);
        capture->_answered = YES;
    }
}

/// What the portal's answer means. 0 with a file's URI is the screenshot; 1 is a cancel. 2 is
/// "other": GNOME's portal (48, at least) answers 2 when the user cancels its screenshot UI, with
/// Esc or its close button, and that can't be told from the tool failing, so it's a cancel too and
/// only logged (#314). Not reaching the portal at all is still a failure, from the start.
STScreenshotCaptureResult STPortalScreenshotResult(guint32 response, const char *uri, NSURL **url, NSString **failure) {
    *url = nil;
    *failure = nil;
    if (response == 0 && uri != NULL) {
        NSURL *fileURL = [NSURL URLWithString:[NSString stringWithUTF8String:uri]];
        if (fileURL.isFileURL) {
            *url = fileURL;
            return STScreenshotCaptureResultFile;
        }
        *failure = @"The screenshot wasn't saved to a file.";
    } else if (response == 2) {
        ScreenshotToolAppendLog(@"Take Screenshot: the portal answered 2 (cancelled, or the tool failed); taken as a cancel");
    }
    return STScreenshotCaptureResultNone;
}

@implementation STPortalCapture

- (instancetype)init {
    self = [super init];
    if (self) {
        _context = g_main_context_new();
    }
    return self;
}

- (void)dealloc {
    if (_subscription != 0 && _bus != NULL) {
        g_dbus_connection_signal_unsubscribe(_bus, _subscription);
    }
    if (_bus != NULL) {
        g_object_unref(_bus);
    }
    if (_results != NULL) {
        g_variant_unref(_results);
    }
    if (_context != NULL) {
        g_main_context_unref(_context);
    }
}

- (void)subscribeToPath:(const char *)path {
    if (_subscription != 0) {
        g_dbus_connection_signal_unsubscribe(_bus, _subscription);
    }
    // The signal is dispatched on the context that is the thread's default when subscribing.
    g_main_context_push_thread_default(_context);
    _subscription = g_dbus_connection_signal_subscribe(_bus, "org.freedesktop.portal.Desktop",
                                                       "org.freedesktop.portal.Request", "Response", path,
                                                       NULL, G_DBUS_SIGNAL_FLAGS_NO_MATCH_RULE,
                                                       STPortalCaptureResponse, (__bridge gpointer)self, NULL);
    g_main_context_pop_thread_default(_context);
}

/// "x11:<id>" for a window on X11 (or XWayland), with which the portal attaches its tool to it.
NSString *STPortalParentWindow(NSWindow *_Nullable window) {
    if (window == nil || [window windowNumber] <= 0) {
        return @"";
    }
    void *device = [GSCurrentServer() windowDevice:[window windowNumber]];
    if (device == NULL) {
        return @"";
    }
    return [NSString stringWithFormat:@"x11:%lx", (unsigned long)(uintptr_t)device];
}

- (BOOL)startForWindow:(NSWindow *)window failure:(NSString **)failure {
    static unsigned long serial = 0;
    GError *error = NULL;
    _bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (_bus == NULL) {
        *failure = [NSString stringWithFormat:@"No session bus (%s).", error ? error->message : "unknown error"];
        g_clear_error(&error);
        return NO;
    }

    // The request's path follows from the token and the bus name: subscribe before calling, as
    // the answer can come before the reply.
    NSString *token = [NSString stringWithFormat:@"screenshottool%d_%lu", (int)getpid(), ++serial];
    NSMutableString *sender = [NSMutableString stringWithUTF8String:g_dbus_connection_get_unique_name(_bus) + 1];
    [sender replaceOccurrencesOfString:@"." withString:@"_" options:0 range:NSMakeRange(0, sender.length)];
    NSString *expected = [NSString stringWithFormat:@"/org/freedesktop/portal/desktop/request/%@/%@", sender, token];
    [self subscribeToPath:expected.UTF8String];

    GVariantBuilder options;
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(&options, "{sv}", "handle_token", g_variant_new_string(token.UTF8String));
    g_variant_builder_add(&options, "{sv}", "interactive", g_variant_new_boolean(TRUE));
    g_variant_builder_add(&options, "{sv}", "modal", g_variant_new_boolean(TRUE));
    GVariant *reply = g_dbus_connection_call_sync(_bus, "org.freedesktop.portal.Desktop",
                                                  "/org/freedesktop/portal/desktop",
                                                  "org.freedesktop.portal.Screenshot", "Screenshot",
                                                  g_variant_new("(sa{sv})", STPortalParentWindow(window).UTF8String, &options),
                                                  G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, -1, NULL, &error);
    if (reply == NULL) {
        NSString *diagnostic = nil;
        *failure = STPortalScreenshotFailureMessage(error ? error->domain : 0, error ? error->code : 0,
                                                    error ? error->message : NULL, &diagnostic);
        if (diagnostic != nil) {
            ScreenshotToolAppendLog(diagnostic);
        }
        g_clear_error(&error);
        return NO;
    }
    // Portals before 0.9 choose the path themselves.
    const char *handle = NULL;
    g_variant_get(reply, "(&o)", &handle);
    if (handle != NULL && strcmp(handle, expected.UTF8String) != 0) {
        [self subscribeToPath:handle];
    }
    g_variant_unref(reply);

    self.timer = STCapturePollTimer(0.05, self, @selector(poll:));
    return YES;
}

- (void)poll:(NSTimer *)timer {
    (void)timer;
    while (g_main_context_iteration(_context, FALSE)) {
    }
    if (!_answered) {
        return;
    }
    [self.timer invalidate];
    self.timer = nil;

    NSURL *url = nil;
    NSString *failure = nil;
    const char *uri = NULL;
    if (_results == NULL || !g_variant_lookup(_results, "uri", "&s", &uri)) {
        uri = NULL;
    }
    STScreenshotCaptureResult result = STPortalScreenshotResult(_response, uri, &url, &failure);
    STScreenshotCaptureCompletion completion = self.completion;
    self.completion = nil;
    STCurrentCapture = nil;
    completion(result, url, failure);
}

@end

#elif ST_CAPTURE_SNIPPING_TOOL

/// The Snipping Tool's overlay (ms-screenclip:), whose snip goes to the clipboard. Nothing tells
/// the app when it's done or cancelled: the clipboard is watched for a new image, and the
/// foreground window shows when the overlay has gone (#315).
@interface STSnippingToolCapture : NSObject
@property (nonatomic, copy) STScreenshotCaptureCompletion completion;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) DWORD sequence;
@property (nonatomic, strong) NSDate *deadline;
@property (nonatomic, assign) BOOL overlaySeen;
@property (nonatomic, assign) BOOL leftApp;
@property (nonatomic, strong) NSDate *goneSince;
- (BOOL)start:(NSString **)failure;
@end

/// How long a snip is waited for when the overlay is never seen to close.
static const NSTimeInterval STSnippingToolWait = 120.0;

/// How long the overlay must stay gone before the wait ends as a cancel: a snip reaches the
/// clipboard a moment after the overlay closes.
static const NSTimeInterval STSnippingToolGoneGrace = 1.0;

/// Whether the foreground window belongs to this app; *snipping says whether it belongs to the
/// Snipping Tool instead.
static BOOL STForegroundIsApp(BOOL *snipping) {
    *snipping = NO;
    HWND window = GetForegroundWindow();
    DWORD pid = 0;
    if (!window || !GetWindowThreadProcessId(window, &pid) || pid == 0) {
        return NO;
    }
    if (pid == GetCurrentProcessId()) {
        return YES;
    }
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (process) {
        WCHAR path[MAX_PATH];
        DWORD length = MAX_PATH;
        if (QueryFullProcessImageNameW(process, 0, path, &length)) {
            const WCHAR *name = wcsrchr(path, L'\\');
            name = name ? name + 1 : path;
            *snipping = _wcsicmp(name, L"SnippingTool.exe") == 0 || _wcsicmp(name, L"ScreenClippingHost.exe") == 0;
        }
        CloseHandle(process);
    }
    return NO;
}

@implementation STSnippingToolCapture

- (BOOL)start:(NSString **)failure {
    self.sequence = GetClipboardSequenceNumber();
    HINSTANCE launched = ShellExecuteW(NULL, L"open", L"ms-screenclip:", NULL, NULL, SW_SHOWNORMAL);
    if ((INT_PTR)launched <= 32) {
        *failure = @"The Snipping Tool couldn't be started.";
        return NO;
    }
    self.deadline = [NSDate dateWithTimeIntervalSinceNow:STSnippingToolWait];
    self.timer = STCapturePollTimer(0.25, self, @selector(poll:));
    return YES;
}

- (void)poll:(NSTimer *)timer {
    (void)timer;
    STScreenshotCaptureResult result = STScreenshotCaptureResultNone;
    if (GetClipboardSequenceNumber() != self.sequence) {
        // Something new on the clipboard: the snip, unless something else was copied meanwhile.
        if (STWindowsClipboardHasImage()) {
            result = STScreenshotCaptureResultClipboard;
        }
    } else if ([self.deadline timeIntervalSinceNow] > 0 && ![self overlayGone]) {
        return;
    }
    [self.timer invalidate];
    self.timer = nil;
    STScreenshotCaptureCompletion completion = self.completion;
    self.completion = nil;
    STCurrentCapture = nil;
    completion(result, nil, nil);
}

/// Whether the overlay has closed without a snip: it was in front and now isn't, or the app was
/// brought back (a taskbar click, Alt+Tab) after something else had been in front. Esc in the
/// overlay hands the foreground back, so either one covers a cancel.
- (BOOL)overlayGone {
    BOOL snipping = NO;
    BOOL app = STForegroundIsApp(&snipping);
    if (snipping) {
        self.overlaySeen = YES;
    }
    if (!app) {
        self.leftApp = YES;
    }
    BOOL gone = (self.overlaySeen && !snipping) || (self.leftApp && app);
    if (!gone) {
        self.goneSince = nil;
        return NO;
    }
    if (!self.goneSince) {
        self.goneSince = [NSDate date];
    }
    return -[self.goneSince timeIntervalSinceNow] >= STSnippingToolGoneGrace;
}

@end

#elif ST_CAPTURE_SCREENCAPTURE

/// macOS's screencapture in its interactive mode, as Command-Shift-4 starts it: drag an area, or
/// Space then click a window; Esc cancels, leaving no file.
static NSString * const STScreencapturePath = @"/usr/sbin/screencapture";

@interface STScreencaptureCapture : NSObject
@property (nonatomic, copy) STScreenshotCaptureCompletion completion;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSTask *task;
@property (nonatomic, strong) NSURL *url;
- (BOOL)start:(NSString **)failure;
@end

@implementation STScreencaptureCapture

- (BOOL)start:(NSString **)failure {
    // Without the Screen Recording permission screencapture still runs, but shows only the
    // desktop: ask for it (macOS shows its prompt once) and say where it's given.
    if (!CGPreflightScreenCaptureAccess()) {
        CGRequestScreenCaptureAccess();
        *failure = @"Allow ScreenshotTool under Privacy & Security > Screen Recording in System Settings, then try again.";
        return NO;
    }
    NSString *name = [NSString stringWithFormat:@"ScreenshotTool-capture-%@.png", [NSUUID UUID].UUIDString];
    self.url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    self.task = [[NSTask alloc] init];
    self.task.executableURL = [NSURL fileURLWithPath:STScreencapturePath];
    self.task.arguments = @[@"-i", @"-t", @"png", self.url.path];
    NSError *error = nil;
    if (![self.task launchAndReturnError:&error]) {
        *failure = [NSString stringWithFormat:@"screencapture couldn't be started (%@).",
                    error.localizedDescription ?: @"unknown error"];
        return NO;
    }
    self.timer = STCapturePollTimer(0.1, self, @selector(poll:));
    return YES;
}

- (void)poll:(NSTimer *)timer {
    (void)timer;
    if (self.task.isRunning) {
        return;
    }
    [self.timer invalidate];
    self.timer = nil;

    STScreenshotCaptureResult result = STScreenshotCaptureResultNone;
    NSURL *url = nil;
    NSString *failure = nil;
    NSNumber *size = nil;
    [self.url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
    if (size.unsignedLongLongValue > 0) {
        result = STScreenshotCaptureResultFile;
        url = self.url;
    } else if (self.task.terminationReason != NSTaskTerminationReasonExit) {
        failure = @"screencapture stopped before it took the screenshot.";
    }
    // Otherwise cancelled: Esc leaves no file.
    STScreenshotCaptureCompletion completion = self.completion;
    self.completion = nil;
    STCurrentCapture = nil;
    completion(result, url, failure);
}

@end

#endif

@implementation STScreenshotCapture

+ (BOOL)isAvailable {
#if ST_CAPTURE_PORTAL
    // A session bus to reach the portal on; whether the portal answers is known when it's asked.
    NSDictionary<NSString *, NSString *> *environment = [[NSProcessInfo processInfo] environment];
    if ([environment[@"DBUS_SESSION_BUS_ADDRESS"] length] > 0) {
        return YES;
    }
    NSString *runtime = environment[@"XDG_RUNTIME_DIR"];
    return runtime.length > 0
        && [[NSFileManager defaultManager] fileExistsAtPath:[runtime stringByAppendingPathComponent:@"bus"]];
#elif ST_CAPTURE_SNIPPING_TOOL
    return YES;
#elif ST_CAPTURE_SCREENCAPTURE
    return [[NSFileManager defaultManager] isExecutableFileAtPath:STScreencapturePath];
#else
    return NO;
#endif
}

+ (BOOL)isCapturing {
    return STCurrentCapture != nil;
}

+ (NSString *)failureTitleForMessage:(NSString *)failure {
    return [failure isEqualToString:STScreenshotServiceUnavailableMessage]
        ? @"Screenshot service unavailable" : @"Unable to Take Screenshot";
}

+ (void)captureForWindow:(NSWindow *)window completion:(STScreenshotCaptureCompletion)completion {
    if (STCurrentCapture != nil) {
        return;
    }
    NSString *failure = nil;
#if ST_CAPTURE_PORTAL
    STPortalCapture *capture = [[STPortalCapture alloc] init];
    capture.completion = completion;
    STCurrentCapture = capture;
    if ([capture startForWindow:window failure:&failure]) {
        return;
    }
#elif ST_CAPTURE_SNIPPING_TOOL
    (void)window;
    STSnippingToolCapture *capture = [[STSnippingToolCapture alloc] init];
    capture.completion = completion;
    STCurrentCapture = capture;
    if ([capture start:&failure]) {
        return;
    }
#elif ST_CAPTURE_SCREENCAPTURE
    (void)window;
    STScreencaptureCapture *capture = [[STScreencaptureCapture alloc] init];
    capture.completion = completion;
    STCurrentCapture = capture;
    if ([capture start:&failure]) {
        return;
    }
#else
    (void)window;
    failure = @"Screenshots are taken with the system's tools on this platform.";
#endif
    STCurrentCapture = nil;
    STScreenshotCaptureCompletion done = [completion copy];
    STCaptureFinishLater(^{
        done(STScreenshotCaptureResultNone, nil, failure);
    });
}

@end
