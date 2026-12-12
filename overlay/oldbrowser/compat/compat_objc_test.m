// Exercises every backfilled method through the real classes. Run with
// OLDBROWSER_FORCE_BACKFILL=1 so our implementations replace Apple's
// (scripts/test-compat.sh).
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <assert.h>
#import <objc/message.h>
#import <objc/runtime.h>

#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// The anchors are only added when missing, so test the stand-in directly.
@interface OBLayoutAnchor : NSObject
+ (instancetype)anchorForItem:(id)item attribute:(NSLayoutAttribute)attribute;
- (NSLayoutConstraint*)constraintEqualToAnchor:(id)anchor constant:(CGFloat)c;
- (NSLayoutConstraint*)constraintEqualToConstant:(CGFloat)c;
@end

static void TestUTType(void) {
  // The class and constants bind to this image's definitions.
  assert(UTTypeUTF8PlainText && UTTypeImage && UTTypePNG && UTTypeContent &&
         UTTypeInternetLocation && UTTypeInternetShortcut && UTTypeHTML);
  assert([UTTypeUTF8PlainText.identifier isEqualToString:@"public.utf8-plain-text"]);
  assert([UTTagClassFilenameExtension isEqualToString:@"public.filename-extension"]);
  assert([UTTagClassMIMEType isEqualToString:@"public.mime-type"]);

  UTType* png = [UTType typeWithIdentifier:@"public.png"];
  assert([png isEqual:UTTypePNG] && png.hash == UTTypePNG.hash);
  assert([png conformsToType:UTTypeImage] && ![png conformsToType:UTTypeHTML]);
  assert([png.preferredFilenameExtension isEqualToString:@"png"]);
  assert([png.preferredMIMEType isEqualToString:@"image/png"]);
  assert(png.localizedDescription.length > 0);
  assert(!png.dynamic && png.declared && png.isPublicType);
  assert([png.tags[UTTagClassFilenameExtension] containsObject:@"png"]);
  assert([png.supertypes containsObject:UTTypeImage]);
  assert([UTTypeImage isSupertypeOfType:png] && [png isSubtypeOfType:UTTypeItem]);

  assert([[UTType typeWithFilenameExtension:@"jpg"] isEqual:UTTypeJPEG]);
  assert([[UTType typeWithMIMEType:@"text/html"] isEqual:UTTypeHTML]);
  assert([UTType typeWithIdentifier:@"org.example.no-such-type"] == nil);
  assert([UTType typeWithIdentifier:nil] == nil);
  // Unknown extensions get a dynamic type, like Apple's implementation.
  UTType* dyn = [UTType typeWithFilenameExtension:@"qqqzz"];
  assert(dyn && dyn.dynamic);
  assert([UTType typesWithTag:@"text/plain"
                     tagClass:UTTagClassMIMEType
             conformingToType:nil].count > 0);
  // NSSet membership uses isEqual/hash.
  NSSet* set = [NSSet setWithObject:[UTType typeWithIdentifier:@"public.utf8-plain-text"]];
  assert([set containsObject:UTTypeUTF8PlainText]);
  // Secure coding: encoding works. (Decoding resolves "UTType" by name, which
  // on a macOS 11+ host picks Apple's duplicate class, so it isn't checked.)
  NSData* archived = [NSKeyedArchiver archivedDataWithRootObject:png
                                           requiringSecureCoding:YES
                                                           error:nil];
  assert(archived.length > 0);
}

int main(void) {
  @autoreleasepool {
    [NSApplication sharedApplication];
    assert([[@"straße" localizedUppercaseString] length] > 0);
    assert([[@"ABC" localizedLowercaseString] isEqualToString:@"abc"]);
    assert([[@"hello world" localizedCapitalizedString] isEqualToString:@"Hello World"]);

    NSURL* url = [NSURL URLWithString:@"https://mail.google.com/mail/u/0/"];
    assert([[[NSString alloc] initWithData:url.dataRepresentation
                                  encoding:NSUTF8StringEncoding]
        isEqualToString:url.absoluteString]);

    NSData* archived = [NSKeyedArchiver archivedDataWithRootObject:@{@"k" : @"v"}];
    NSError* error = (NSError*)@"sentinel";
    NSKeyedUnarchiver* u = [[NSKeyedUnarchiver alloc] initForReadingFromData:archived
                                                                       error:&error];
    assert(u && error == nil);
    [u finishDecoding];

    // Archiver: initRequiringSecureCoding: + encodedData round trip.
    NSKeyedArchiver* archiver = [[NSKeyedArchiver alloc] initRequiringSecureCoding:YES];
    assert(archiver.requiresSecureCoding);
    [archiver encodeObject:@"state" forKey:@"root"];
    [archiver finishEncoding];
    NSData* encoded = archiver.encodedData;
    assert(encoded.length > 0);
    NSKeyedUnarchiver* unarchiver =
        [[NSKeyedUnarchiver alloc] initForReadingFromData:encoded error:nil];
    assert([[unarchiver decodeObjectOfClass:[NSString class] forKey:@"root"]
        isEqualToString:@"state"]);

    // NSDictionary / NSArray plist I/O with error reporting.
    NSURL* plist = [NSURL fileURLWithPath:[NSTemporaryDirectory()
                                              stringByAppendingPathComponent:@"ob_compat.plist"]];
    error = nil;
    assert([@{@"a" : @1} writeToURL:plist error:&error] && error == nil);
    error = nil;
    NSDictionary* read = [NSDictionary dictionaryWithContentsOfURL:plist error:&error];
    assert([read[@"a"] isEqual:@1] && error == nil);
    read = [[NSMutableDictionary alloc] initWithContentsOfURL:plist error:&error];
    assert([read[@"a"] isEqual:@1] && error == nil);
    error = nil;
    NSURL* missing = [NSURL fileURLWithPath:@"/nonexistent/ob_compat.plist"];
    assert([NSDictionary dictionaryWithContentsOfURL:missing error:&error] == nil && error);
    [NSFileManager.defaultManager removeItemAtURL:plist error:nil];

    // NSProgress file properties.
    NSProgress* progress = [NSProgress progressWithTotalUnitCount:10];
    progress.fileOperationKind = NSProgressFileOperationKindDownloading;
    progress.fileURL = plist;
    progress.throughput = @1234;
    progress.estimatedTimeRemaining = @5;
    assert([progress.fileOperationKind isEqual:NSProgressFileOperationKindDownloading]);
    assert([progress.fileURL isEqual:plist] && [progress.throughput isEqual:@1234] &&
           [progress.estimatedTimeRemaining isEqual:@5]);

    // NSURLSession -getAllTasksWithCompletionHandler:.
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    NSURLSession* session = [NSURLSession
        sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [session getAllTasksWithCompletionHandler:^(NSArray* tasks) {
      assert(tasks && tasks.count == 0);
      dispatch_semaphore_signal(done);
    }];
    assert(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
    [session invalidateAndCancel];

    // NSHTTPURLResponse header lookup is case-insensitive.
    NSHTTPURLResponse* response =
        [[NSHTTPURLResponse alloc] initWithURL:url
                                    statusCode:200
                                   HTTPVersion:@"HTTP/1.1"
                                  headerFields:@{@"Content-Type" : @"text/html"}];
    assert([[response valueForHTTPHeaderField:@"content-type"] isEqualToString:@"text/html"]);
    assert([response valueForHTTPHeaderField:@"x-missing"] == nil);

    // NSTask class constructor.
    error = nil;
    NSTask* task = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/true"]
                                               arguments:@[]
                                                   error:&error
                                      terminationHandler:nil];
    assert(task && error == nil);
    [task waitUntilExit];
    assert(task.terminationStatus == 0);
    assert([NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/no/such/binary"]
                                       arguments:@[]
                                           error:&error
                              terminationHandler:nil] == nil && error);

    NSWindow* w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 200, 50, 50)
                                              styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered
                                                  defer:YES];
    NSPoint p = [w convertPointToScreen:NSMakePoint(5, 7)];
    assert(p.x == 105 && p.y == 207);
    NSPoint q = [w convertPointFromScreen:p];
    assert(q.x == 5 && q.y == 7);
    assert(w.windowTitlebarLayoutDirection == NSApp.userInterfaceLayoutDirection);
    w.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
    w.toolbarStyle = NSWindowToolbarStyleUnified;
    w.tabbingMode = NSWindowTabbingModeDisallowed;
    [w performWindowDragWithEvent:nil];
    NSWindow.allowsAutomaticWindowTabbing = NO;
    assert(!NSWindow.allowsAutomaticWindowTabbing);
    assert(w.touchBar == nil);
    w.touchBar = nil;

    // Titlebar accessory hidden flag.
    NSTitlebarAccessoryViewController* accessory =
        [[NSTitlebarAccessoryViewController alloc] init];
    accessory.view = [[NSView alloc] initWithFrame:NSZeroRect];
    accessory.hidden = YES;
    assert(accessory.hidden && accessory.view.hidden);
    accessory.hidden = NO;
    assert(!accessory.hidden && !accessory.view.hidden);

    NSScreen* screen = NSScreen.mainScreen;
    if (screen) {
      assert(screen.minimumRefreshInterval > 0.016 && screen.minimumRefreshInterval < 0.017);
      assert(screen.maximumFramesPerSecond == 60);
      assert(screen.maximumExtendedDynamicRangeColorComponentValue == 1.0);
      assert([screen.localizedName isEqualToString:@"Display"]);
      NSEdgeInsets insets = screen.safeAreaInsets;
      assert(insets.top == 0 && insets.left == 0 && insets.bottom == 0 && insets.right == 0);
    }

    NSFont* bold = [NSFont systemFontOfSize:13 weight:NSFontWeightBold];
    NSFont* regular = [NSFont systemFontOfSize:13 weight:NSFontWeightRegular];
    assert(bold && regular && bold.pointSize == 13);

    NSAppearance* aqua = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    NSArray* names = @[ NSAppearanceNameDarkAqua, NSAppearanceNameAqua ];
    assert([[aqua bestMatchFromAppearancesWithNames:names]
        isEqualToString:NSAppearanceNameAqua]);
    __block BOOL ran = NO;
    [aqua performAsCurrentDrawingAppearance:^{
      ran = YES;
    }];
    assert(ran);

    assert(NSColor.alternatingContentBackgroundColors.count >= 2);
    assert(NSColor.controlAccentColor && NSColor.unemphasizedSelectedContentBackgroundColor &&
           NSColor.selectedContentBackgroundColor && NSColor.separatorColor &&
           NSColor.unemphasizedSelectedTextBackgroundColor &&
           NSColor.unemphasizedSelectedTextColor);
    assert(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldInvertColors);
    assert(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion);

    // NSWorkspace: default handlers and icons through LaunchServices.
    NSArray<NSURL*>* browsers = [NSWorkspace.sharedWorkspace
        URLsForApplicationsToOpenURL:[NSURL URLWithString:@"https://example.com/"]];
    assert(browsers.count > 0);
    assert([NSWorkspace.sharedWorkspace URLForApplicationToOpenContentType:UTTypeHTML]);
    assert([NSWorkspace.sharedWorkspace iconForContentType:UTTypePNG]);
    __block NSError* handler_error = (NSError*)@"sentinel";
    [NSWorkspace.sharedWorkspace
        setDefaultApplicationAtURL:[NSURL fileURLWithPath:@"/nonexistent.app"]
              toOpenURLsWithScheme:@"ob-test"
                 completionHandler:^(NSError* e) {
                   handler_error = e;
                 }];
    assert(handler_error != (NSError*)@"sentinel" && handler_error != nil);

    // Pasteboard.
    NSPasteboard* pb = [NSPasteboard pasteboardWithUniqueName];
    NSInteger change = [pb prepareForNewContentsWithOptions:0];
    assert(change > 0);
    [pb releaseGlobally];

    // Label factory and text attachment image.
    NSTextField* label = [NSTextField labelWithString:@"Format:"];
    assert(label && !label.editable && !label.bezeled &&
           [label.stringValue isEqualToString:@"Format:"] && label.frame.size.width > 0);
    NSTextAttachment* attachment = [[NSTextAttachment alloc] initWithData:nil ofType:nil];
    NSImage* image = [[NSImage alloc] initWithSize:NSMakeSize(20, 10)];
    attachment.image = image;
    attachment.bounds = NSMakeRect(0, -3, 20, 10);
    assert(attachment.image == image && attachment.bounds.origin.y == -3);
    NSAttributedString* with_badge =
        [NSAttributedString attributedStringWithAttachment:attachment];
    assert(with_badge.length == 1);

    // Layout anchor stand-in builds the equivalent constraint.
    NSView* a = [[NSView alloc] initWithFrame:NSZeroRect];
    NSView* b = [[NSView alloc] initWithFrame:NSZeroRect];
    OBLayoutAnchor* a_top = [OBLayoutAnchor anchorForItem:a attribute:NSLayoutAttributeTop];
    OBLayoutAnchor* b_top = [OBLayoutAnchor anchorForItem:b attribute:NSLayoutAttributeTop];
    NSLayoutConstraint* c = [a_top constraintEqualToAnchor:b_top constant:10];
    assert(c.firstItem == a && c.secondItem == b && c.constant == 10 &&
           c.firstAttribute == NSLayoutAttributeTop && c.relation == NSLayoutRelationEqual);
    OBLayoutAnchor* a_width = [OBLayoutAnchor anchorForItem:a attribute:NSLayoutAttributeWidth];
    NSLayoutConstraint* cw = [a_width constraintEqualToConstant:44];
    assert(cw.secondItem == nil && cw.constant == 44 &&
           cw.firstAttribute == NSLayoutAttributeWidth);
    // Real views still answer the anchor selectors (Apple's or ours).
    assert([a.leadingAnchor constraintEqualToAnchor:b.leadingAnchor]);

    // The class_addMethod path (the one 10.10/10.11 take for every backfill):
    // selectors no macOS implements, added to NSObject by the backfill.
    assert(((NSInteger(*)(id, SEL, NSInteger))objc_msgSend)(
               w, NSSelectorFromString(@"ob_compatBackfillProbe:"), 5) == 5 + 0x0B);
    assert(((NSInteger(*)(id, SEL))objc_msgSend)(
               [NSWindow class], NSSelectorFromString(@"ob_compatBackfillClassProbe")) == 0xC1A55);
    // AVCaptureDevice authorization: forced over Apple's implementation here;
    // replacing shared-cache class methods is best effort on new hosts, so only
    // check that the call answers.
    Class av_device = NSClassFromString(@"AVCaptureDevice");
    if (av_device) {
      NSInteger status = ((NSInteger(*)(id, SEL, id))objc_msgSend)(
          av_device, @selector(authorizationStatusForMediaType:), @"vide");
      assert(status >= 0 && status <= 3);
    }

    // Private selector (Chromium declares it); call through the runtime.
    ((void (*)(id, SEL, BOOL))objc_msgSend)([CALayer layer],
                                            NSSelectorFromString(@"setPreventsCapture:"), YES);

    TestUTType();

    printf("compat_objc_test: all passed\n");
  }
  return 0;
}
