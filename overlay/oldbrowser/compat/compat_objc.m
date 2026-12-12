// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).
//
// Objective-C API backfill for OS X 10.10/10.11.
//
// Chromium calls some AppKit/Foundation methods that only exist on newer
// macOS. On 10.10 such a call raises "unrecognized selector" and crashes.
// At image load, this adds an implementation for each one to the existing
// class, but **only if the class doesn't already have it**, so newer systems
// keep Apple's implementation. Each implementation uses only APIs present on
// 10.10.
//
// It also defines a few AppKit data constants (10.11+) that Chromium reads
// directly: string constants and NSFontWeight values. Their values are the
// ones Apple's frameworks export (verified on the build host).
//
// Finally it provides the UniformTypeIdentifiers `UTType` class (macOS 11),
// which Chromium's clipboard, drag-and-drop, download and file-dialog code
// uses unconditionally. See the UTType section below.

#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

#define OB_EXPORT __attribute__((visibility("default"), used))

// --- Data constants ----------------------------------------------------------

// NSFontWeight (10.11). Apple defines these as float literals.
OB_EXPORT const NSFontWeight NSFontWeightUltraLight = -0.8f;
OB_EXPORT const NSFontWeight NSFontWeightThin = -0.6f;
OB_EXPORT const NSFontWeight NSFontWeightLight = -0.4f;
OB_EXPORT const NSFontWeight NSFontWeightRegular = 0.0f;
OB_EXPORT const NSFontWeight NSFontWeightMedium = 0.23f;
OB_EXPORT const NSFontWeight NSFontWeightSemibold = 0.3f;
OB_EXPORT const NSFontWeight NSFontWeightBold = 0.4f;
OB_EXPORT const NSFontWeight NSFontWeightHeavy = 0.56f;
OB_EXPORT const NSFontWeight NSFontWeightBlack = 0.62f;

OB_EXPORT NSAccessibilitySubrole const NSAccessibilityTabButtonSubrole =
    @"AXTabButton";  // 10.13
OB_EXPORT NSString* const
    NSAccessibilitySearchDirectionNext = @"AXDirectionNext";  // 10.12
OB_EXPORT NSString* const
    NSAccessibilitySearchDirectionPrevious = @"AXDirectionPrevious";  // 10.12

// UniformTypeIdentifiers tag classes (11.0). The SDK declares them with a
// `UTTagClass const` type, so they're defined under another C name and given
// the framework's symbol name with an asm label.
OB_EXPORT NSString* const OBUTTagClassFilenameExtension
    __asm__("_UTTagClassFilenameExtension") = @"public.filename-extension";
OB_EXPORT NSString* const OBUTTagClassMIMEType __asm__("_UTTagClassMIMEType") =
    @"public.mime-type";

// --- UTType (macOS 11) -------------------------------------------------------
//
// Chromium references the UTType class and its constants (UTTypeImage,
// UTTypeUTF8PlainText, ...) directly from about twenty clipboard, drag-and-drop,
// file dialog and download files. On 10.10/10.11 the framework doesn't exist,
// so the class reference would be nil and the constants NULL.
//
// Defining the class in this image binds every `[UTType ...]` reference in the
// same image here (the linker prefers a local definition over a dylib's), so
// that code runs unchanged. The implementation wraps the LaunchServices UTType
// C functions (10.3+), which is also what Apple's class does. Only the API
// Chromium uses is implemented.
//
// The class is registered with the runtime as OBUTType, so a macOS 11+ build
// host, which has Apple's UTType, doesn't end up with two classes of one name
// (the runtime warns, and isKindOfClass: checks become ambiguous). The asm
// aliases below define the linker symbols that Chromium's `[UTType ...]`
// references bind to, so compiled code reaches this class regardless of its
// runtime name. On 10.10/10.11 there is no other UTType at all.

@interface OBUTType : NSObject <NSCopying, NSSecureCoding>
- (instancetype)initWithUTI:(NSString*)identifier;
@end

// Chromium-facing API is typed UTType*; this is the one place that bridges.
static UTType* OBMakeUTType(NSString* identifier) {
  return (UTType*)[[OBUTType alloc] initWithUTI:identifier];
}

__asm__(".globl \"_OBJC_CLASS_$_UTType\"\n"
        ".set \"_OBJC_CLASS_$_UTType\", \"_OBJC_CLASS_$_OBUTType\"\n"
        ".globl \"_OBJC_METACLASS_$_UTType\"\n"
        ".set \"_OBJC_METACLASS_$_UTType\", \"_OBJC_METACLASS_$_OBUTType\"\n");

@implementation OBUTType {
  NSString* _identifier;
}

+ (BOOL)supportsSecureCoding {
  return YES;
}

- (instancetype)initWithUTI:(NSString*)identifier {
  if ((self = [super init])) {
    _identifier = [identifier copy];
  }
  return self;
}

- (instancetype)initWithCoder:(NSCoder*)coder {
  NSString* identifier = [coder decodeObjectOfClass:[NSString class]
                                             forKey:@"identifier"];
  if (!identifier) {
    return nil;
  }
  return [self initWithUTI:identifier];
}

- (void)encodeWithCoder:(NSCoder*)coder {
  [coder encodeObject:_identifier forKey:@"identifier"];
}

- (id)copyWithZone:(NSZone*)zone {
  return self;  // Immutable.
}

+ (UTType*)typeWithIdentifier:(NSString*)identifier {
  if (!identifier.length) {
    return nil;
  }
  CFStringRef cf = (__bridge CFStringRef)identifier;
  if (!UTTypeIsDeclared(cf) && !UTTypeIsDynamic(cf)) {
    return nil;
  }
  return OBMakeUTType(identifier);
}

+ (UTType*)typeWithTag:(NSString*)tag
              tagClass:(NSString*)tagClass
      conformingToType:(UTType*)supertype {
  if (!tag.length || !tagClass.length) {
    return nil;
  }
  NSString* identifier = CFBridgingRelease(UTTypeCreatePreferredIdentifierForTag(
      (__bridge CFStringRef)tagClass, (__bridge CFStringRef)tag,
      (__bridge CFStringRef)supertype.identifier));
  return identifier ? OBMakeUTType(identifier) : nil;
}

+ (NSArray<UTType*>*)typesWithTag:(NSString*)tag
                         tagClass:(NSString*)tagClass
                 conformingToType:(UTType*)supertype {
  if (!tag.length || !tagClass.length) {
    return @[];
  }
  NSArray* identifiers = CFBridgingRelease(UTTypeCreateAllIdentifiersForTag(
      (__bridge CFStringRef)tagClass, (__bridge CFStringRef)tag,
      (__bridge CFStringRef)supertype.identifier));
  NSMutableArray<UTType*>* result = [NSMutableArray array];
  for (NSString* identifier in identifiers) {
    [result addObject:OBMakeUTType(identifier)];
  }
  return result;
}

+ (UTType*)typeWithFilenameExtension:(NSString*)extension {
  return [self typeWithTag:extension
                  tagClass:OBUTTagClassFilenameExtension
          conformingToType:nil];
}

+ (UTType*)typeWithFilenameExtension:(NSString*)extension
                    conformingToType:(UTType*)supertype {
  return [self typeWithTag:extension
                  tagClass:OBUTTagClassFilenameExtension
          conformingToType:supertype];
}

+ (UTType*)typeWithMIMEType:(NSString*)mimeType {
  return [self typeWithTag:mimeType
                  tagClass:OBUTTagClassMIMEType
          conformingToType:nil];
}

+ (UTType*)typeWithMIMEType:(NSString*)mimeType
           conformingToType:(UTType*)supertype {
  return [self typeWithTag:mimeType
                  tagClass:OBUTTagClassMIMEType
          conformingToType:supertype];
}

+ (UTType*)exportedTypeWithIdentifier:(NSString*)identifier {
  return [self typeWithIdentifier:identifier];
}

+ (UTType*)importedTypeWithIdentifier:(NSString*)identifier {
  return [self typeWithIdentifier:identifier];
}

- (NSString*)identifier {
  return _identifier;
}

- (NSString*)preferredFilenameExtension {
  return CFBridgingRelease(UTTypeCopyPreferredTagWithClass(
      (__bridge CFStringRef)_identifier, kUTTagClassFilenameExtension));
}

- (NSString*)preferredMIMEType {
  return CFBridgingRelease(UTTypeCopyPreferredTagWithClass(
      (__bridge CFStringRef)_identifier, kUTTagClassMIMEType));
}

- (NSString*)localizedDescription {
  return CFBridgingRelease(
      UTTypeCopyDescription((__bridge CFStringRef)_identifier));
}

- (NSNumber*)version {
  return nil;
}

- (NSURL*)referenceURL {
  return nil;
}

- (BOOL)isDynamic {
  return UTTypeIsDynamic((__bridge CFStringRef)_identifier);
}

- (BOOL)isDeclared {
  return UTTypeIsDeclared((__bridge CFStringRef)_identifier);
}

- (BOOL)isPublicType {
  return [_identifier hasPrefix:@"public."];
}

- (NSDictionary<NSString*, NSArray<NSString*>*>*)tags {
  NSMutableDictionary* tags = [NSMutableDictionary dictionary];
  for (NSString* tagClass in
       @[ OBUTTagClassFilenameExtension, OBUTTagClassMIMEType ]) {
    NSArray* values = CFBridgingRelease(UTTypeCopyAllTagsWithClass(
        (__bridge CFStringRef)_identifier, (__bridge CFStringRef)tagClass));
    if (values.count) {
      tags[tagClass] = values;
    }
  }
  return tags;
}

- (NSSet<UTType*>*)supertypes {
  NSMutableSet<UTType*>* result = [NSMutableSet set];
  NSDictionary* declaration = CFBridgingRelease(
      UTTypeCopyDeclaration((__bridge CFStringRef)_identifier));
  id conforms = declaration[(__bridge NSString*)kUTTypeConformsToKey];
  NSArray* parents = [conforms isKindOfClass:[NSArray class]]
                         ? conforms
                         : (conforms ? @[ conforms ] : @[]);
  for (NSString* parent in parents) {
    UTType* type = [UTType typeWithIdentifier:parent];
    if (type) {
      [result addObject:type];
      [result unionSet:type.supertypes];
    }
  }
  return result;
}

- (BOOL)conformsToType:(UTType*)type {
  return type && UTTypeConformsTo((__bridge CFStringRef)_identifier,
                                  (__bridge CFStringRef)type.identifier);
}

- (BOOL)isSupertypeOfType:(UTType*)type {
  return type && ![self isEqual:type] && [type conformsToType:(UTType*)self];
}

- (BOOL)isSubtypeOfType:(UTType*)type {
  return type && ![self isEqual:type] && [self conformsToType:type];
}

- (BOOL)isEqual:(id)object {
  if (object == self) {
    return YES;
  }
  if (![object isKindOfClass:[OBUTType class]]) {
    return NO;
  }
  return UTTypeEqual((__bridge CFStringRef)_identifier,
                     (__bridge CFStringRef)((UTType*)object).identifier);
}

- (NSUInteger)hash {
  return _identifier.lowercaseString.hash;
}

- (NSString*)description {
  return _identifier;
}

@end

// The UTType object constants. Each is a plain global under a private C name
// with the framework's symbol name, filled in by the constructor below.
#define OB_UTTYPE_CONSTANT(name) OB_EXPORT id OB##name __asm__("_" #name);
OB_UTTYPE_CONSTANT(UTTypeItem)
OB_UTTYPE_CONSTANT(UTTypeContent)
OB_UTTYPE_CONSTANT(UTTypeData)
OB_UTTYPE_CONSTANT(UTTypeDirectory)
OB_UTTYPE_CONSTANT(UTTypeFolder)
OB_UTTYPE_CONSTANT(UTTypeText)
OB_UTTYPE_CONSTANT(UTTypePlainText)
OB_UTTYPE_CONSTANT(UTTypeUTF8PlainText)
OB_UTTYPE_CONSTANT(UTTypeUTF16PlainText)
OB_UTTYPE_CONSTANT(UTTypeRTF)
OB_UTTYPE_CONSTANT(UTTypeHTML)
OB_UTTYPE_CONSTANT(UTTypeXML)
OB_UTTYPE_CONSTANT(UTTypeURL)
OB_UTTYPE_CONSTANT(UTTypeFileURL)
OB_UTTYPE_CONSTANT(UTTypeImage)
OB_UTTYPE_CONSTANT(UTTypePNG)
OB_UTTYPE_CONSTANT(UTTypeJPEG)
OB_UTTYPE_CONSTANT(UTTypeGIF)
OB_UTTYPE_CONSTANT(UTTypeTIFF)
OB_UTTYPE_CONSTANT(UTTypeBMP)
OB_UTTYPE_CONSTANT(UTTypeSVG)
OB_UTTYPE_CONSTANT(UTTypePDF)
OB_UTTYPE_CONSTANT(UTTypeMovie)
OB_UTTYPE_CONSTANT(UTTypeAudio)
OB_UTTYPE_CONSTANT(UTTypeInternetLocation)
OB_UTTYPE_CONSTANT(UTTypeInternetShortcut)
OB_UTTYPE_CONSTANT(UTTypeApplicationBundle)
OB_UTTYPE_CONSTANT(UTTypeZIP)
OB_UTTYPE_CONSTANT(UTTypeDiskImage)

static void OBInstallUTTypeConstants(void) {
#define OB_SET(name, uti) OB##name = [UTType typeWithIdentifier:@uti]
  OB_SET(UTTypeItem, "public.item");
  OB_SET(UTTypeContent, "public.content");
  OB_SET(UTTypeData, "public.data");
  OB_SET(UTTypeDirectory, "public.directory");
  OB_SET(UTTypeFolder, "public.folder");
  OB_SET(UTTypeText, "public.text");
  OB_SET(UTTypePlainText, "public.plain-text");
  OB_SET(UTTypeUTF8PlainText, "public.utf8-plain-text");
  OB_SET(UTTypeUTF16PlainText, "public.utf16-plain-text");
  OB_SET(UTTypeRTF, "public.rtf");
  OB_SET(UTTypeHTML, "public.html");
  OB_SET(UTTypeXML, "public.xml");
  OB_SET(UTTypeURL, "public.url");
  OB_SET(UTTypeFileURL, "public.file-url");
  OB_SET(UTTypeImage, "public.image");
  OB_SET(UTTypePNG, "public.png");
  OB_SET(UTTypeJPEG, "public.jpeg");
  OB_SET(UTTypeGIF, "com.compuserve.gif");
  OB_SET(UTTypeTIFF, "public.tiff");
  OB_SET(UTTypeBMP, "com.microsoft.bmp");
  OB_SET(UTTypeSVG, "public.svg-image");
  OB_SET(UTTypePDF, "com.adobe.pdf");
  OB_SET(UTTypeMovie, "public.movie");
  OB_SET(UTTypeAudio, "public.audio");
  OB_SET(UTTypeInternetLocation, "com.apple.internet-location");
  OB_SET(UTTypeInternetShortcut, "com.microsoft.internet-shortcut");
  OB_SET(UTTypeApplicationBundle, "com.apple.application-bundle");
  OB_SET(UTTypeZIP, "public.zip-archive");
  OB_SET(UTTypeDiskImage, "public.disk-image");
#undef OB_SET
}

// --- NSLayoutAnchor stand-in (10.11) -----------------------------------------
//
// NSView's anchor properties (leadingAnchor, widthAnchor, ...) and the
// NSLayoutAnchor classes are 10.11+. Chromium's file-dialog accessory view and
// a few other Cocoa views lay themselves out with them. Each anchor here is a
// (view, attribute) pair and builds the equivalent NSLayoutConstraint (10.7).

@interface OBLayoutAnchor : NSObject
@property(nonatomic, strong) id item;
@property(nonatomic) NSLayoutAttribute attribute;
@end

@implementation OBLayoutAnchor

+ (instancetype)anchorForItem:(id)item attribute:(NSLayoutAttribute)attribute {
  OBLayoutAnchor* anchor = [[OBLayoutAnchor alloc] init];
  anchor.item = item;
  anchor.attribute = attribute;
  return anchor;
}

- (NSLayoutConstraint*)constraintWithRelation:(NSLayoutRelation)relation
                                     toAnchor:(OBLayoutAnchor*)other
                                   multiplier:(CGFloat)multiplier
                                     constant:(CGFloat)constant {
  return [NSLayoutConstraint
      constraintWithItem:_item
               attribute:_attribute
               relatedBy:relation
                  toItem:other.item
               attribute:other ? other.attribute : NSLayoutAttributeNotAnAttribute
              multiplier:multiplier
                constant:constant];
}

- (NSLayoutConstraint*)constraintEqualToAnchor:(OBLayoutAnchor*)anchor {
  return [self constraintWithRelation:NSLayoutRelationEqual toAnchor:anchor
                           multiplier:1 constant:0];
}
- (NSLayoutConstraint*)constraintEqualToAnchor:(OBLayoutAnchor*)anchor
                                      constant:(CGFloat)c {
  return [self constraintWithRelation:NSLayoutRelationEqual toAnchor:anchor
                           multiplier:1 constant:c];
}
- (NSLayoutConstraint*)constraintGreaterThanOrEqualToAnchor:(OBLayoutAnchor*)anchor {
  return [self constraintWithRelation:NSLayoutRelationGreaterThanOrEqual
                             toAnchor:anchor multiplier:1 constant:0];
}
- (NSLayoutConstraint*)constraintGreaterThanOrEqualToAnchor:(OBLayoutAnchor*)anchor
                                                   constant:(CGFloat)c {
  return [self constraintWithRelation:NSLayoutRelationGreaterThanOrEqual
                             toAnchor:anchor multiplier:1 constant:c];
}
- (NSLayoutConstraint*)constraintLessThanOrEqualToAnchor:(OBLayoutAnchor*)anchor {
  return [self constraintWithRelation:NSLayoutRelationLessThanOrEqual
                             toAnchor:anchor multiplier:1 constant:0];
}
- (NSLayoutConstraint*)constraintLessThanOrEqualToAnchor:(OBLayoutAnchor*)anchor
                                                constant:(CGFloat)c {
  return [self constraintWithRelation:NSLayoutRelationLessThanOrEqual
                             toAnchor:anchor multiplier:1 constant:c];
}
// NSLayoutDimension.
- (NSLayoutConstraint*)constraintEqualToConstant:(CGFloat)c {
  return [self constraintWithRelation:NSLayoutRelationEqual toAnchor:nil
                           multiplier:1 constant:c];
}
- (NSLayoutConstraint*)constraintGreaterThanOrEqualToConstant:(CGFloat)c {
  return [self constraintWithRelation:NSLayoutRelationGreaterThanOrEqual
                             toAnchor:nil multiplier:1 constant:c];
}
- (NSLayoutConstraint*)constraintLessThanOrEqualToConstant:(CGFloat)c {
  return [self constraintWithRelation:NSLayoutRelationLessThanOrEqual
                             toAnchor:nil multiplier:1 constant:c];
}
- (NSLayoutConstraint*)constraintEqualToAnchor:(OBLayoutAnchor*)anchor
                                    multiplier:(CGFloat)m {
  return [self constraintWithRelation:NSLayoutRelationEqual toAnchor:anchor
                           multiplier:m constant:0];
}
- (NSLayoutConstraint*)constraintEqualToAnchor:(OBLayoutAnchor*)anchor
                                    multiplier:(CGFloat)m
                                      constant:(CGFloat)c {
  return [self constraintWithRelation:NSLayoutRelationEqual toAnchor:anchor
                           multiplier:m constant:c];
}

@end

// --- NSTextAttachment image support (10.11) ----------------------------------
//
// -[NSTextAttachment image] and -bounds are 10.11+. Chromium uses them for
// badge images in menus. On 10.10 attachments render through an
// NSTextAttachmentCell, so the image is wrapped in one that honours the bounds.

@interface OBTextAttachmentCell : NSTextAttachmentCell
@property(nonatomic) NSRect attachmentBounds;
@end

@implementation OBTextAttachmentCell
- (NSSize)cellSize {
  return NSIsEmptyRect(_attachmentBounds) ? [super cellSize]
                                          : _attachmentBounds.size;
}
- (NSPoint)cellBaselineOffset {
  return NSIsEmptyRect(_attachmentBounds) ? [super cellBaselineOffset]
                                          : _attachmentBounds.origin;
}
@end

// --- Method backfill ---------------------------------------------------------

// OLDBROWSER_FORCE_BACKFILL=1 installs every implementation even where the OS
// already has one, so scripts/test-compat.sh can exercise them on a modern
// host.
static BOOL OBForce(void) {
  static BOOL force;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    force = getenv("OLDBROWSER_FORCE_BACKFILL") != NULL;
  });
  return force;
}

// Installs |block| as |sel| on |cls| (a class, or a metaclass for class
// methods) when the method is missing. In force mode an existing method is
// overridden: in place if |cls| itself implements it, else with a new override.
// (class_replaceMethod alone doesn't reliably take effect on shared-cache
// classes on recent hosts.)
static void OBInstall(Class cls, SEL sel, id block, const char* types) {
  if (!cls) {
    return;
  }
  Method existing = class_getInstanceMethod(cls, sel);
  if (!existing) {
    class_addMethod(cls, sel, imp_implementationWithBlock(block), types);
    return;
  }
  if (!OBForce()) {
    return;
  }
  IMP imp = imp_implementationWithBlock(block);
  if (!class_addMethod(cls, sel, imp, types)) {
    method_setImplementation(existing, imp);
  }
}

static void OBAddInstanceMethod(Class cls, SEL sel, id block, const char* types) {
  OBInstall(cls, sel, block, types);
}

// For methods AppKit itself relies on internally: replacing Apple's version on
// a modern host would break the host, so these are only ever added when absent.
static void OBAddInstanceMethodIfAbsent(Class cls, SEL sel, id block,
                                        const char* types) {
  if (cls && !class_getInstanceMethod(cls, sel)) {
    class_addMethod(cls, sel, imp_implementationWithBlock(block), types);
  }
}

static void OBAddClassMethod(Class cls, SEL sel, id block, const char* types) {
  OBInstall(cls ? object_getClass(cls) : Nil, sel, block, types);
}

// Type encodings built from @encode so they match the architecture.
#define ENC(...) OBEncoding(@[ __VA_ARGS__ ])
static const char* OBEncoding(NSArray<NSString*>* parts) {
  return strdup([[parts componentsJoinedByString:@""] UTF8String]);
}
#define E(t) @(@encode(t))
#define BLK @"@?"

static NSError* OBError(NSInteger code, NSString* description) {
  return [NSError errorWithDomain:NSCocoaErrorDomain
                             code:code
                         userInfo:@{NSLocalizedDescriptionKey : description}];
}

static NSError* OBErrorFromOSStatus(OSStatus status) {
  return status == noErr ? nil
                         : [NSError errorWithDomain:NSOSStatusErrorDomain
                                               code:status
                                           userInfo:nil];
}

static const void* kOBHiddenKey = &kOBHiddenKey;
static const void* kOBArchiverDataKey = &kOBArchiverDataKey;
static const void* kOBAttachmentImageKey = &kOBAttachmentImageKey;
static const void* kOBAttachmentBoundsKey = &kOBAttachmentBoundsKey;

static void OBInstallFoundationBackfill(void) {
  // NSString localized case mapping (10.11).
  Class ns_string = [NSString class];
  OBAddInstanceMethod(ns_string, @selector(localizedUppercaseString),
                      ^NSString*(NSString* self) {
                        return [self uppercaseStringWithLocale:NSLocale.currentLocale];
                      },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethod(ns_string, @selector(localizedLowercaseString),
                      ^NSString*(NSString* self) {
                        return [self lowercaseStringWithLocale:NSLocale.currentLocale];
                      },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethod(ns_string, @selector(localizedCapitalizedString),
                      ^NSString*(NSString* self) {
                        return [self capitalizedStringWithLocale:NSLocale.currentLocale];
                      },
                      ENC(E(id), E(id), E(SEL)));

  // NSURL -dataRepresentation (10.11).
  OBAddInstanceMethod([NSURL class], @selector(dataRepresentation),
                      ^NSData*(NSURL* self) {
                        return CFBridgingRelease(CFURLCreateData(
                            kCFAllocatorDefault, (__bridge CFURLRef)self,
                            kCFStringEncodingUTF8, true));
                      },
                      ENC(E(id), E(id), E(SEL)));

  // NSKeyedUnarchiver -initForReadingFromData:error: (10.13).
  OBAddInstanceMethod([NSKeyedUnarchiver class],
                      @selector(initForReadingFromData:error:),
                      ^id(NSKeyedUnarchiver* self, NSData* data, NSError** error) {
                        if (error) {
                          *error = nil;
                        }
                        return [self initForReadingWithData:data];
                      },
                      ENC(E(id), E(id), E(SEL), E(id), E(void*)));

  // NSKeyedArchiver -initRequiringSecureCoding: and -encodedData (10.13 /
  // 10.12). Chromium archives window restoration state with them. Added only
  // when missing: Foundation's own archiving goes through them on newer
  // systems.
  OBAddInstanceMethodIfAbsent([NSKeyedArchiver class],
                      @selector(initRequiringSecureCoding:),
                      ^id(NSKeyedArchiver* self, BOOL secure) {
                        NSMutableData* data = [NSMutableData data];
                        self = [self initForWritingWithMutableData:data];
                        if (self) {
                          objc_setAssociatedObject(self, kOBArchiverDataKey, data,
                                                   OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                          self.requiresSecureCoding = secure;
                        }
                        return self;
                      },
                      ENC(E(id), E(id), E(SEL), E(BOOL)));
  OBAddInstanceMethodIfAbsent([NSKeyedArchiver class], @selector(encodedData),
                      ^NSData*(NSKeyedArchiver* self) {
                        NSMutableData* data =
                            objc_getAssociatedObject(self, kOBArchiverDataKey);
                        return [data copy];
                      },
                      ENC(E(id), E(id), E(SEL)));

  // NSDictionary / NSArray error-reporting plist I/O (10.13).
  for (Class cls in @[ [NSDictionary class], [NSArray class] ]) {
    const BOOL is_dict = cls == [NSDictionary class];
    OBAddClassMethod(cls,
                     is_dict ? @selector(dictionaryWithContentsOfURL:error:)
                             : @selector(arrayWithContentsOfURL:error:),
                     ^id(Class self, NSURL* url, NSError** error) {
                       id result = is_dict
                                       ? [NSDictionary dictionaryWithContentsOfURL:url]
                                       : [NSArray arrayWithContentsOfURL:url];
                       if (error) {
                         *error = result ? nil
                                         : OBError(NSFileReadUnknownError,
                                                   @"The file could not be read.");
                       }
                       return result;
                     },
                     ENC(E(id), E(id), E(SEL), E(id), E(void*)));
    OBAddInstanceMethod(cls, @selector(initWithContentsOfURL:error:),
                        ^id(id self, NSURL* url, NSError** error) {
                          id result = [self initWithContentsOfURL:url];
                          if (error) {
                            *error = result ? nil
                                            : OBError(NSFileReadUnknownError,
                                                      @"The file could not be read.");
                          }
                          return result;
                        },
                        ENC(E(id), E(id), E(SEL), E(id), E(void*)));
    OBAddInstanceMethod(cls, @selector(writeToURL:error:),
                        ^BOOL(id self, NSURL* url, NSError** error) {
                          BOOL ok = [self writeToURL:url atomically:YES];
                          if (error) {
                            *error = ok ? nil
                                        : OBError(NSFileWriteUnknownError,
                                                  @"The file could not be written.");
                          }
                          return ok;
                        },
                        ENC(E(BOOL), E(id), E(SEL), E(id), E(void*)));
  }

  // NSProgress file-progress properties (10.13). Apple's implementation also
  // stores them in userInfo under these keys (10.9).
  Class ns_progress = [NSProgress class];
  OBAddInstanceMethod(ns_progress, @selector(setFileOperationKind:),
                      ^void(NSProgress* self, NSString* kind) {
                        [self setUserInfoObject:kind
                                         forKey:NSProgressFileOperationKindKey];
                      },
                      ENC(E(void), E(id), E(SEL), E(id)));
  OBAddInstanceMethod(ns_progress, @selector(fileOperationKind),
                      ^NSString*(NSProgress* self) {
                        return self.userInfo[NSProgressFileOperationKindKey];
                      },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethod(ns_progress, @selector(setFileURL:),
                      ^void(NSProgress* self, NSURL* url) {
                        [self setUserInfoObject:url forKey:NSProgressFileURLKey];
                      },
                      ENC(E(void), E(id), E(SEL), E(id)));
  OBAddInstanceMethod(ns_progress, @selector(fileURL),
                      ^NSURL*(NSProgress* self) {
                        return self.userInfo[NSProgressFileURLKey];
                      },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethod(ns_progress, @selector(setEstimatedTimeRemaining:),
                      ^void(NSProgress* self, NSNumber* seconds) {
                        [self setUserInfoObject:seconds
                                         forKey:NSProgressEstimatedTimeRemainingKey];
                      },
                      ENC(E(void), E(id), E(SEL), E(id)));
  OBAddInstanceMethod(ns_progress, @selector(estimatedTimeRemaining),
                      ^NSNumber*(NSProgress* self) {
                        return self.userInfo[NSProgressEstimatedTimeRemainingKey];
                      },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethod(ns_progress, @selector(setThroughput:),
                      ^void(NSProgress* self, NSNumber* bytes_per_second) {
                        [self setUserInfoObject:bytes_per_second
                                         forKey:NSProgressThroughputKey];
                      },
                      ENC(E(void), E(id), E(SEL), E(id)));
  OBAddInstanceMethod(ns_progress, @selector(throughput),
                      ^NSNumber*(NSProgress* self) {
                        return self.userInfo[NSProgressThroughputKey];
                      },
                      ENC(E(id), E(id), E(SEL)));

  // NSURLSession -getAllTasksWithCompletionHandler: (10.11).
  OBAddInstanceMethod([NSURLSession class],
                      @selector(getAllTasksWithCompletionHandler:),
                      ^void(NSURLSession* self, void (^handler)(NSArray*)) {
                        [self getTasksWithCompletionHandler:^(
                                  NSArray* data, NSArray* upload, NSArray* download) {
                          if (handler) {
                            handler([[data arrayByAddingObjectsFromArray:upload]
                                arrayByAddingObjectsFromArray:download]);
                          }
                        }];
                      },
                      ENC(E(void), E(id), E(SEL), BLK));

  // NSHTTPURLResponse -valueForHTTPHeaderField: (10.15). Header names are
  // case-insensitive.
  OBAddInstanceMethod([NSHTTPURLResponse class],
                      @selector(valueForHTTPHeaderField:),
                      ^NSString*(NSHTTPURLResponse* self, NSString* field) {
                        for (NSString* key in self.allHeaderFields) {
                          if ([key caseInsensitiveCompare:field] == NSOrderedSame) {
                            return self.allHeaderFields[key];
                          }
                        }
                        return nil;
                      },
                      ENC(E(id), E(id), E(SEL), E(id)));

  // NSTask +launchedTaskWithExecutableURL:arguments:error:terminationHandler:
  // (10.13). Used when installing from the .dmg.
  OBAddClassMethod(
      [NSTask class],
      @selector(launchedTaskWithExecutableURL:arguments:error:terminationHandler:),
      ^NSTask*(Class self, NSURL* url, NSArray<NSString*>* arguments,
               NSError** error, void (^handler)(NSTask*)) {
        NSTask* task = [[NSTask alloc] init];
        task.launchPath = url.path;
        task.arguments = arguments;
        task.terminationHandler = handler;
        @try {
          [task launch];
        } @catch (NSException* exception) {
          if (error) {
            *error = OBError(NSFileNoSuchFileError,
                             exception.reason ?: @"The task could not be launched.");
          }
          return nil;
        }
        if (error) {
          *error = nil;
        }
        return task;
      },
      ENC(E(id), E(id), E(SEL), E(id), E(id), E(void*), BLK));

  // CLLocationManager -requestWhenInUseAuthorization (10.15): before 10.15
  // the system prompts on first use instead. CLLocation -ellipsoidalAltitude
  // (12.0): report the geoid altitude.
  OBAddInstanceMethod(NSClassFromString(@"CLLocationManager"),
                      @selector(requestWhenInUseAuthorization),
                      ^void(id self) {}, ENC(E(void), E(id), E(SEL)));
  OBAddInstanceMethod(NSClassFromString(@"CLLocation"),
                      @selector(ellipsoidalAltitude),
                      ^double(id self) {
                        return [[self valueForKey:@"altitude"] doubleValue];
                      },
                      ENC(E(double), E(id), E(SEL)));

  // AVCaptureDevice authorization (10.14): there is no camera/microphone
  // permission before 10.14, so access is always granted. Portrait effect
  // (12.0) doesn't exist.
  Class av_capture_device = NSClassFromString(@"AVCaptureDevice");
  OBAddClassMethod(av_capture_device, @selector(authorizationStatusForMediaType:),
                   ^NSInteger(Class self, NSString* media_type) {
                     return 3;  // AVAuthorizationStatusAuthorized
                   },
                   ENC(E(NSInteger), E(id), E(SEL), E(id)));
  OBAddClassMethod(av_capture_device,
                   @selector(requestAccessForMediaType:completionHandler:),
                   ^void(Class self, NSString* media_type, void (^handler)(BOOL)) {
                     if (handler) {
                       dispatch_async(dispatch_get_main_queue(), ^{
                         handler(YES);
                       });
                     }
                   },
                   ENC(E(void), E(id), E(SEL), E(id), BLK));
  OBAddInstanceMethod(av_capture_device, @selector(isPortraitEffectSupported),
                      ^BOOL(id self) { return NO; }, ENC(E(BOOL), E(id), E(SEL)));
  OBAddInstanceMethod(av_capture_device, @selector(isPortraitEffectActive),
                      ^BOOL(id self) { return NO; }, ENC(E(BOOL), E(id), E(SEL)));
}

static void OBInstallAppKitBackfill(void) {
  // NSWindow -convertPointToScreen: (10.12).
  OBAddInstanceMethod([NSWindow class], @selector(convertPointToScreen:),
                      ^NSPoint(NSWindow* self, NSPoint p) {
                        return [self convertRectToScreen:NSMakeRect(p.x, p.y, 0, 0)]
                            .origin;
                      },
                      ENC(E(NSPoint), E(id), E(SEL), E(NSPoint)));
  OBAddInstanceMethod([NSWindow class], @selector(convertPointFromScreen:),
                      ^NSPoint(NSWindow* self, NSPoint p) {
                        return [self convertRectFromScreen:NSMakeRect(p.x, p.y, 0, 0)]
                            .origin;
                      },
                      ENC(E(NSPoint), E(id), E(SEL), E(NSPoint)));

  // NSWindow titlebar/toolbar styling (10.12 / 11.0). None of it exists before
  // 11; the window keeps its default look.
  OBAddInstanceMethod([NSWindow class], @selector(windowTitlebarLayoutDirection),
                      ^NSInteger(NSWindow* self) {
                        return NSApp.userInterfaceLayoutDirection;
                      },
                      ENC(E(NSInteger), E(id), E(SEL)));
  OBAddInstanceMethod([NSWindow class], @selector(performWindowDragWithEvent:),
                      ^void(NSWindow* self, NSEvent* event) {},
                      ENC(E(void), E(id), E(SEL), E(id)));
  OBAddInstanceMethod([NSWindow class], @selector(setTitlebarSeparatorStyle:),
                      ^void(NSWindow* self, NSInteger style) {},
                      ENC(E(void), E(id), E(SEL), E(NSInteger)));
  OBAddInstanceMethod([NSWindow class], @selector(titlebarSeparatorStyle),
                      ^NSInteger(NSWindow* self) { return 0; },
                      ENC(E(NSInteger), E(id), E(SEL)));
  OBAddInstanceMethod([NSWindow class], @selector(setToolbarStyle:),
                      ^void(NSWindow* self, NSInteger style) {},
                      ENC(E(void), E(id), E(SEL), E(NSInteger)));
  OBAddInstanceMethod([NSWindow class], @selector(toolbarStyle),
                      ^NSInteger(NSWindow* self) { return 0; },
                      ENC(E(NSInteger), E(id), E(SEL)));
  OBAddInstanceMethod([NSWindow class], @selector(setTabbingMode:),
                      ^void(NSWindow* self, NSInteger mode) {},
                      ENC(E(void), E(id), E(SEL), E(NSInteger)));
  OBAddInstanceMethod([NSWindow class], @selector(tabbingMode),
                      ^NSInteger(NSWindow* self) { return 2; },  // Disallowed
                      ENC(E(NSInteger), E(id), E(SEL)));
  OBAddClassMethod([NSWindow class], @selector(setAllowsAutomaticWindowTabbing:),
                   ^void(Class self, BOOL allows) {},
                   ENC(E(void), E(id), E(SEL), E(BOOL)));
  OBAddClassMethod([NSWindow class], @selector(allowsAutomaticWindowTabbing),
                   ^BOOL(Class self) { return NO; }, ENC(E(BOOL), E(id), E(SEL)));

  // NSResponder touch bar (10.12.2): there is none.
  OBAddInstanceMethod([NSResponder class], @selector(touchBar),
                      ^id(NSResponder* self) { return nil; },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethod([NSResponder class], @selector(setTouchBar:),
                      ^void(NSResponder* self, id bar) {},
                      ENC(E(void), E(id), E(SEL), E(id)));

  // NSTitlebarAccessoryViewController.hidden (10.12). Chromium creates one for
  // every browser window. Hiding the view is the closest 10.10 can do.
  Class accessory = [NSTitlebarAccessoryViewController class];
  OBAddInstanceMethod(accessory, @selector(setHidden:),
                      ^void(NSTitlebarAccessoryViewController* self, BOOL hidden) {
                        objc_setAssociatedObject(self, kOBHiddenKey, @(hidden),
                                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        self.view.hidden = hidden;
                      },
                      ENC(E(void), E(id), E(SEL), E(BOOL)));
  OBAddInstanceMethod(accessory, @selector(isHidden),
                      ^BOOL(NSTitlebarAccessoryViewController* self) {
                        return [objc_getAssociatedObject(self, kOBHiddenKey) boolValue];
                      },
                      ENC(E(BOOL), E(id), E(SEL)));

  // NSScreen display timing and EDR (10.11-12.0). These are fixed 60 Hz SDR
  // panels without a camera housing.
  Class ns_screen = [NSScreen class];
  OBAddInstanceMethod(ns_screen, @selector(minimumRefreshInterval),
                      ^NSTimeInterval(NSScreen* self) { return 1.0 / 60.0; },
                      ENC(E(NSTimeInterval), E(id), E(SEL)));
  OBAddInstanceMethod(ns_screen, @selector(maximumRefreshInterval),
                      ^NSTimeInterval(NSScreen* self) { return 1.0 / 60.0; },
                      ENC(E(NSTimeInterval), E(id), E(SEL)));
  OBAddInstanceMethod(ns_screen, @selector(displayUpdateGranularity),
                      ^NSTimeInterval(NSScreen* self) { return 0.0; },
                      ENC(E(NSTimeInterval), E(id), E(SEL)));
  OBAddInstanceMethod(ns_screen, @selector(maximumFramesPerSecond),
                      ^NSInteger(NSScreen* self) { return 60; },
                      ENC(E(NSInteger), E(id), E(SEL)));
  OBAddInstanceMethod(ns_screen,
                      @selector(maximumExtendedDynamicRangeColorComponentValue),
                      ^CGFloat(NSScreen* self) { return 1.0; },
                      ENC(E(CGFloat), E(id), E(SEL)));
  OBAddInstanceMethod(
      ns_screen, @selector(maximumPotentialExtendedDynamicRangeColorComponentValue),
      ^CGFloat(NSScreen* self) { return 1.0; }, ENC(E(CGFloat), E(id), E(SEL)));
  OBAddInstanceMethod(
      ns_screen, @selector(maximumReferenceExtendedDynamicRangeColorComponentValue),
      ^CGFloat(NSScreen* self) { return 0.0; }, ENC(E(CGFloat), E(id), E(SEL)));
  OBAddInstanceMethod(ns_screen, @selector(localizedName),
                      ^NSString*(NSScreen* self) { return @"Display"; },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethod(ns_screen, @selector(safeAreaInsets),
                      ^NSEdgeInsets(NSScreen* self) { return NSEdgeInsetsZero; },
                      ENC(E(NSEdgeInsets), E(id), E(SEL)));

  // NSFont +systemFontOfSize:weight: (10.11).
  OBAddClassMethod([NSFont class], @selector(systemFontOfSize:weight:),
                   ^NSFont*(Class self, CGFloat size, CGFloat weight) {
                     return weight >= 0.3 ? [NSFont boldSystemFontOfSize:size]
                                          : [NSFont systemFontOfSize:size];
                   },
                   ENC(E(id), E(id), E(SEL), E(CGFloat), E(CGFloat)));
  OBAddClassMethod([NSFont class], @selector(monospacedDigitSystemFontOfSize:weight:),
                   ^NSFont*(Class self, CGFloat size, CGFloat weight) {
                     return weight >= 0.3 ? [NSFont boldSystemFontOfSize:size]
                                          : [NSFont systemFontOfSize:size];
                   },
                   ENC(E(id), E(id), E(SEL), E(CGFloat), E(CGFloat)));

  // NSAppearance (10.14 / 11.0). 10.10/10.11 only have Aqua (and Vibrant).
  Class ns_appearance = [NSAppearance class];
  OBAddInstanceMethod(ns_appearance, @selector(bestMatchFromAppearancesWithNames:),
                      ^NSString*(NSAppearance* self, NSArray<NSString*>* names) {
                        if ([names containsObject:self.name]) {
                          return self.name;
                        }
                        return [names containsObject:NSAppearanceNameAqua]
                                   ? NSAppearanceNameAqua
                                   : nil;
                      },
                      ENC(E(id), E(id), E(SEL), E(id)));
  OBAddInstanceMethod(ns_appearance, @selector(performAsCurrentDrawingAppearance:),
                      ^void(NSAppearance* self, void (^block)(void)) {
                        NSAppearance* previous = [NSAppearance currentAppearance];
                        [NSAppearance setCurrentAppearance:self];
                        block();
                        [NSAppearance setCurrentAppearance:previous];
                      },
                      ENC(E(void), E(id), E(SEL), BLK));

  // NSColor semantic colors added in 10.14, mapped to their 10.10 equivalents.
  Class ns_color = [NSColor class];
  OBAddClassMethod(ns_color, @selector(alternatingContentBackgroundColors),
                   ^NSArray<NSColor*>*(Class self) {
                     return [NSColor controlAlternatingRowBackgroundColors];
                   },
                   ENC(E(id), E(id), E(SEL)));
  OBAddClassMethod(ns_color, @selector(controlAccentColor), ^NSColor*(Class self) {
                     return [NSColor colorForControlTint:[NSColor currentControlTint]];
                   },
                   ENC(E(id), E(id), E(SEL)));
  OBAddClassMethod(ns_color, @selector(selectedContentBackgroundColor),
                   ^NSColor*(Class self) {
                     return [NSColor alternateSelectedControlColor];
                   },
                   ENC(E(id), E(id), E(SEL)));
  OBAddClassMethod(ns_color, @selector(unemphasizedSelectedContentBackgroundColor),
                   ^NSColor*(Class self) {
                     return [NSColor secondarySelectedControlColor];
                   },
                   ENC(E(id), E(id), E(SEL)));
  OBAddClassMethod(ns_color, @selector(unemphasizedSelectedTextBackgroundColor),
                   ^NSColor*(Class self) {
                     return [NSColor secondarySelectedControlColor];
                   },
                   ENC(E(id), E(id), E(SEL)));
  OBAddClassMethod(ns_color, @selector(unemphasizedSelectedTextColor),
                   ^NSColor*(Class self) { return [NSColor controlTextColor]; },
                   ENC(E(id), E(id), E(SEL)));
  OBAddClassMethod(ns_color, @selector(separatorColor),
                   ^NSColor*(Class self) { return [NSColor gridColor]; },
                   ENC(E(id), E(id), E(SEL)));

  // NSWorkspace accessibility settings (10.12): neither exists before 10.12.
  Class ns_workspace = [NSWorkspace class];
  OBAddInstanceMethod(ns_workspace, @selector(accessibilityDisplayShouldInvertColors),
                      ^BOOL(NSWorkspace* self) { return NO; },
                      ENC(E(BOOL), E(id), E(SEL)));
  OBAddInstanceMethod(ns_workspace, @selector(accessibilityDisplayShouldReduceMotion),
                      ^BOOL(NSWorkspace* self) { return NO; },
                      ENC(E(BOOL), E(id), E(SEL)));

  // NSWorkspace asynchronous open (10.15), on top of the synchronous 10.6/10.10
  // calls. The configuration object doesn't exist before 10.15 and is ignored.
  OBAddInstanceMethod(ns_workspace, @selector(openURL:configuration:completionHandler:),
                      ^void(NSWorkspace* self, NSURL* url, id configuration,
                            void (^handler)(NSRunningApplication*, NSError*)) {
                        BOOL ok = [self openURL:url];
                        if (handler) {
                          handler(nil, ok ? nil
                                          : OBError(NSFileNoSuchFileError,
                                                    @"The URL could not be opened."));
                        }
                      },
                      ENC(E(void), E(id), E(SEL), E(id), E(id), BLK));
  OBAddInstanceMethod(
      ns_workspace,
      @selector(openURLs:withApplicationAtURL:configuration:completionHandler:),
      ^void(NSWorkspace* self, NSArray<NSURL*>* urls, NSURL* app_url,
            id configuration, void (^handler)(NSRunningApplication*, NSError*)) {
        NSError* error = nil;
        NSRunningApplication* app = [self openURLs:urls
                              withApplicationAtURL:app_url
                                           options:NSWorkspaceLaunchDefault
                                     configuration:@{}
                                             error:&error];
        if (handler) {
          handler(app, app ? nil : error);
        }
      },
      ENC(E(void), E(id), E(SEL), E(id), E(id), E(id), BLK));
  OBAddInstanceMethod(
      ns_workspace, @selector(openApplicationAtURL:configuration:completionHandler:),
      ^void(NSWorkspace* self, NSURL* app_url, id configuration,
            void (^handler)(NSRunningApplication*, NSError*)) {
        NSError* error = nil;
        NSRunningApplication* app = [self launchApplicationAtURL:app_url
                                                         options:NSWorkspaceLaunchDefault
                                                   configuration:@{}
                                                           error:&error];
        if (handler) {
          handler(app, app ? nil : error);
        }
      },
      ENC(E(void), E(id), E(SEL), E(id), E(id), BLK));

  // NSWorkspace default-handler management (12.0), on top of LaunchServices.
  // Used by "make OldBrowser the default browser".
  NSString* (^bundle_id_for)(NSURL*) = ^NSString*(NSURL* app_url) {
    return [NSBundle bundleWithURL:app_url].bundleIdentifier;
  };
  OBAddInstanceMethod(
      ns_workspace,
      @selector(setDefaultApplicationAtURL:toOpenURLsWithScheme:completionHandler:),
      ^void(NSWorkspace* self, NSURL* app_url, NSString* scheme,
            void (^handler)(NSError*)) {
        NSString* bundle_id = bundle_id_for(app_url);
        OSStatus status = bundle_id ? LSSetDefaultHandlerForURLScheme(
                                          (__bridge CFStringRef)scheme,
                                          (__bridge CFStringRef)bundle_id)
                                    : kLSApplicationNotFoundErr;
        if (handler) {
          handler(OBErrorFromOSStatus(status));
        }
      },
      ENC(E(void), E(id), E(SEL), E(id), E(id), BLK));
  OBAddInstanceMethod(
      ns_workspace,
      @selector(setDefaultApplicationAtURL:toOpenContentType:completionHandler:),
      ^void(NSWorkspace* self, NSURL* app_url, UTType* type,
            void (^handler)(NSError*)) {
        NSString* bundle_id = bundle_id_for(app_url);
        OSStatus status = bundle_id && type
                              ? LSSetDefaultRoleHandlerForContentType(
                                    (__bridge CFStringRef)type.identifier,
                                    kLSRolesAll, (__bridge CFStringRef)bundle_id)
                              : kLSApplicationNotFoundErr;
        if (handler) {
          handler(OBErrorFromOSStatus(status));
        }
      },
      ENC(E(void), E(id), E(SEL), E(id), E(id), BLK));
  OBAddInstanceMethod(
      ns_workspace,
      @selector(setDefaultApplicationAtURL:toOpenFileAtURL:completionHandler:),
      ^void(NSWorkspace* self, NSURL* app_url, NSURL* file_url,
            void (^handler)(NSError*)) {
        NSString* bundle_id = bundle_id_for(app_url);
        NSString* uti = [self typeOfFile:file_url.path error:nil];
        OSStatus status = bundle_id && uti
                              ? LSSetDefaultRoleHandlerForContentType(
                                    (__bridge CFStringRef)uti, kLSRolesAll,
                                    (__bridge CFStringRef)bundle_id)
                              : kLSApplicationNotFoundErr;
        if (handler) {
          handler(OBErrorFromOSStatus(status));
        }
      },
      ENC(E(void), E(id), E(SEL), E(id), E(id), BLK));
  OBAddInstanceMethod(ns_workspace, @selector(URLForApplicationToOpenContentType:),
                      ^NSURL*(NSWorkspace* self, UTType* type) {
                        if (!type) {
                          return nil;
                        }
                        NSString* bundle_id =
                            CFBridgingRelease(LSCopyDefaultRoleHandlerForContentType(
                                (__bridge CFStringRef)type.identifier, kLSRolesAll));
                        return bundle_id
                                   ? [self URLForApplicationWithBundleIdentifier:bundle_id]
                                   : nil;
                      },
                      ENC(E(id), E(id), E(SEL), E(id)));
  OBAddInstanceMethod(ns_workspace, @selector(URLsForApplicationsToOpenURL:),
                      ^NSArray<NSURL*>*(NSWorkspace* self, NSURL* url) {
                        NSArray* urls = CFBridgingRelease(
                            LSCopyApplicationURLsForURL((__bridge CFURLRef)url,
                                                        kLSRolesAll));
                        return urls ?: @[];
                      },
                      ENC(E(id), E(id), E(SEL), E(id)));
  OBAddInstanceMethod(ns_workspace, @selector(iconForContentType:),
                      ^NSImage*(NSWorkspace* self, UTType* type) {
                        return [self iconForFileType:type.identifier
                                                         ?: @"public.data"];
                      },
                      ENC(E(id), E(id), E(SEL), E(id)));

  // NSPasteboard -prepareForNewContentsWithOptions: (10.12). The options
  // (current-host-only) have no 10.10 equivalent.
  OBAddInstanceMethod([NSPasteboard class],
                      @selector(prepareForNewContentsWithOptions:),
                      ^NSInteger(NSPasteboard* self, NSUInteger options) {
                        return [self clearContents];
                      },
                      ENC(E(NSInteger), E(id), E(SEL), E(NSUInteger)));

  // NSTextField +labelWithString: (10.12).
  OBAddClassMethod([NSTextField class], @selector(labelWithString:),
                   ^NSTextField*(Class self, NSString* string) {
                     NSTextField* field = [[NSTextField alloc] initWithFrame:NSZeroRect];
                     field.stringValue = string ?: @"";
                     field.editable = NO;
                     field.selectable = NO;
                     field.bezeled = NO;
                     field.bordered = NO;
                     field.drawsBackground = NO;
                     field.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
                     field.textColor = NSColor.labelColor;
                     field.lineBreakMode = NSLineBreakByClipping;
                     [field sizeToFit];
                     return field;
                   },
                   ENC(E(id), E(id), E(SEL), E(id)));

  // NSTextAttachment image API (10.11). Added only when missing: on newer
  // systems -initWithFileWrapper: is implemented on top of -initWithData:ofType:,
  // so replacing these would recurse.
  Class attachment = [NSTextAttachment class];
  OBAddInstanceMethodIfAbsent(attachment, @selector(initWithData:ofType:),
                      ^id(NSTextAttachment* self, NSData* data, NSString* type) {
                        NSFileWrapper* wrapper = nil;
                        if (data) {
                          wrapper = [[NSFileWrapper alloc] initRegularFileWithContents:data];
                          wrapper.preferredFilename = @"attachment";
                        }
                        return [self initWithFileWrapper:wrapper];
                      },
                      ENC(E(id), E(id), E(SEL), E(id), E(id)));
  OBAddInstanceMethodIfAbsent(attachment, @selector(setImage:),
                      ^void(NSTextAttachment* self, NSImage* image) {
                        objc_setAssociatedObject(self, kOBAttachmentImageKey, image,
                                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        OBTextAttachmentCell* cell =
                            [[OBTextAttachmentCell alloc] initImageCell:image];
                        NSValue* bounds =
                            objc_getAssociatedObject(self, kOBAttachmentBoundsKey);
                        cell.attachmentBounds = bounds ? bounds.rectValue : NSZeroRect;
                        self.attachmentCell = cell;
                      },
                      ENC(E(void), E(id), E(SEL), E(id)));
  OBAddInstanceMethodIfAbsent(attachment, @selector(image),
                      ^NSImage*(NSTextAttachment* self) {
                        return objc_getAssociatedObject(self, kOBAttachmentImageKey);
                      },
                      ENC(E(id), E(id), E(SEL)));
  OBAddInstanceMethodIfAbsent(attachment, @selector(setBounds:),
                      ^void(NSTextAttachment* self, NSRect bounds) {
                        objc_setAssociatedObject(self, kOBAttachmentBoundsKey,
                                                 [NSValue valueWithRect:bounds],
                                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        id cell = self.attachmentCell;
                        if ([cell isKindOfClass:[OBTextAttachmentCell class]]) {
                          ((OBTextAttachmentCell*)cell).attachmentBounds = bounds;
                        }
                      },
                      ENC(E(void), E(id), E(SEL), E(NSRect)));
  OBAddInstanceMethodIfAbsent(attachment, @selector(bounds),
                      ^NSRect(NSTextAttachment* self) {
                        NSValue* bounds =
                            objc_getAssociatedObject(self, kOBAttachmentBoundsKey);
                        return bounds ? bounds.rectValue : NSZeroRect;
                      },
                      ENC(E(NSRect), E(id), E(SEL)));

  // NSView layout anchors (10.11). AppKit's own layout code uses these on
  // 10.11+, so they are only ever added when missing, never replaced.
  Class ns_view = [NSView class];
  struct {
    SEL selector;
    NSLayoutAttribute attribute;
  } anchors[] = {
      {@selector(leadingAnchor), NSLayoutAttributeLeading},
      {@selector(trailingAnchor), NSLayoutAttributeTrailing},
      {@selector(leftAnchor), NSLayoutAttributeLeft},
      {@selector(rightAnchor), NSLayoutAttributeRight},
      {@selector(topAnchor), NSLayoutAttributeTop},
      {@selector(bottomAnchor), NSLayoutAttributeBottom},
      {@selector(widthAnchor), NSLayoutAttributeWidth},
      {@selector(heightAnchor), NSLayoutAttributeHeight},
      {@selector(centerXAnchor), NSLayoutAttributeCenterX},
      {@selector(centerYAnchor), NSLayoutAttributeCenterY},
      // 10.10 has a single baseline attribute.
      {@selector(firstBaselineAnchor), NSLayoutAttributeBaseline},
      {@selector(lastBaselineAnchor), NSLayoutAttributeBaseline},
  };
  for (size_t i = 0; i < sizeof(anchors) / sizeof(anchors[0]); ++i) {
    const NSLayoutAttribute attribute = anchors[i].attribute;
    OBAddInstanceMethodIfAbsent(ns_view, anchors[i].selector,
                                ^id(NSView* self) {
                                  return [OBLayoutAnchor anchorForItem:self
                                                             attribute:attribute];
                                },
                                ENC(E(id), E(id), E(SEL)));
  }

  // Self-check for scripts/test-compat.sh: a selector no macOS implements, so
  // this always takes the class_addMethod path that 10.10/10.11 rely on.
  OBAddInstanceMethod([NSObject class], NSSelectorFromString(@"ob_compatBackfillProbe:"),
                      ^NSInteger(NSObject* self, NSInteger value) { return value + 0x0B; },
                      ENC(E(NSInteger), E(id), E(SEL), E(NSInteger)));
  OBAddClassMethod([NSObject class], NSSelectorFromString(@"ob_compatBackfillClassProbe"),
                   ^NSInteger(Class self) { return 0xC1A55; },
                   ENC(E(NSInteger), E(id), E(SEL)));

  // CALayer -setPreventsCapture: (10.15). Capture prevention doesn't exist.
  OBAddInstanceMethod([CALayer class], @selector(setPreventsCapture:),
                      ^void(CALayer* self, BOOL value) {},
                      ENC(E(void), E(id), E(SEL), E(BOOL)));
}

// Priority 101 so this runs before any other constructor in the image that
// might read the UTType constants.
__attribute__((constructor(101))) static void OBInstallBackfill(void) {
  @autoreleasepool {
    OBInstallUTTypeConstants();
    OBInstallFoundationBackfill();
    OBInstallAppKitBackfill();
  }
}

#pragma clang diagnostic pop
