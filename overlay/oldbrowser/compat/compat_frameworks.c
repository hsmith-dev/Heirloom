// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).
//
// Framework C functions newer than OS X 10.10 that Chromium calls without an
// availability check. As in compat_mac.c, a definition inside the image wins
// over the weak framework import, so every call binds here on every OS.
//
// Rules for what can go here:
//  * The function is also missing on 10.11 (the other target), or this
//    implementation is exactly equivalent to Apple's. Nothing that 10.11
//    implements for real (such as Metal) may be shadowed.
//  * Where no equivalent exists, the stub reports "unsupported" in the way the
//    API documents for failure, so callers take their normal failure path.

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreMedia/CoreMedia.h>
#include <CoreVideo/CoreVideo.h>
#include <IOKit/hidsystem/IOHIDLib.h>
#include <IOSurface/IOSurfaceRef.h>
#include <Security/Security.h>
#include <VideoToolbox/VideoToolbox.h>

#define OB_EXPORT __attribute__((visibility("default"), used))

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// --- CoreGraphics ----------------------------------------------------------

// 10.12. CGColorSpaceCopyICCProfile (10.5) returns the same ICC data.
OB_EXPORT CFDataRef CGColorSpaceCopyICCData(CGColorSpaceRef space) {
  return space ? CGColorSpaceCopyICCProfile(space) : NULL;
}

// 10.15. There's no screen-recording permission before 10.15, so access is
// always granted.
OB_EXPORT bool CGPreflightScreenCaptureAccess(void) {
  return true;
}
OB_EXPORT bool CGRequestScreenCaptureAccess(void) {
  return true;
}

// --- CoreVideo -------------------------------------------------------------

// 12.0. The copying variant of CVBufferGetAttachment (10.4).
OB_EXPORT CFTypeRef CVBufferCopyAttachment(CVBufferRef buffer,
                                           CFStringRef key,
                                           CVAttachmentMode* mode) {
  CFTypeRef value = CVBufferGetAttachment(buffer, key, mode);
  return value ? CFRetain(value) : NULL;
}

// 12.0.
OB_EXPORT Boolean CVBufferHasAttachment(CVBufferRef buffer, CFStringRef key) {
  return CVBufferGetAttachment(buffer, key, NULL) != NULL;
}

// 12.0. The copying variant of CVBufferGetAttachments (10.4).
OB_EXPORT CFDictionaryRef CVBufferCopyAttachments(CVBufferRef buffer,
                                                  CVAttachmentMode mode) {
  CFDictionaryRef dict = CVBufferGetAttachments(buffer, mode);
  return dict ? CFDictionaryCreateCopy(kCFAllocatorDefault, dict) : NULL;
}

// --- IOSurface -------------------------------------------------------------

// 10.12. Purgeability isn't available; callers treat failure as "keep".
OB_EXPORT kern_return_t IOSurfaceSetPurgeable(IOSurfaceRef buffer,
                                              uint32_t new_state,
                                              uint32_t* old_state) {
  (void)buffer;
  (void)new_state;
  if (old_state) {
    *old_state = 0;  // kIOSurfacePurgeableNonVolatile
  }
  return kIOReturnUnsupported;
}

// --- IOKit HID ---------------------------------------------------------------

// 10.15. There's no input-monitoring permission before 10.15.
OB_EXPORT IOHIDAccessType IOHIDCheckAccess(IOHIDRequestType request) {
  (void)request;
  return kIOHIDAccessTypeGranted;
}

// --- Security ----------------------------------------------------------------

// 10.14. Same result as SecTrustEvaluate (10.3), in the newer calling style.
OB_EXPORT bool SecTrustEvaluateWithError(SecTrustRef trust, CFErrorRef* error) {
  SecTrustResultType result = kSecTrustResultInvalid;
  OSStatus status = SecTrustEvaluate(trust, &result);
  bool ok = status == errSecSuccess && (result == kSecTrustResultProceed ||
                                        result == kSecTrustResultUnspecified);
  if (!ok && error) {
    *error = CFErrorCreate(kCFAllocatorDefault, kCFErrorDomainOSStatus,
                           status != errSecSuccess ? status
                                                   : errSecNotTrusted,
                           NULL);
  }
  return ok;
}

// 12.0. Build the chain with SecTrustGetCertificateAtIndex (10.3).
OB_EXPORT CFArrayRef SecTrustCopyCertificateChain(SecTrustRef trust) {
  CFIndex count = SecTrustGetCertificateCount(trust);
  CFMutableArrayRef chain =
      CFArrayCreateMutable(kCFAllocatorDefault, count, &kCFTypeArrayCallBacks);
  for (CFIndex i = 0; i < count; ++i) {
    SecCertificateRef cert = SecTrustGetCertificateAtIndex(trust, i);
    if (cert) {
      CFArrayAppendValue(chain, cert);
    }
  }
  return chain;
}

// 10.12 SecKey operations. These are only needed for TLS client certificates
// and platform-held keys (passkeys, device-bound sessions), which are out of
// scope on 10.10/10.11. Report "unsupported" so callers fail cleanly.
OB_EXPORT Boolean SecKeyIsAlgorithmSupported(SecKeyRef key,
                                             SecKeyOperationType op,
                                             SecKeyAlgorithm algorithm) {
  (void)key;
  (void)op;
  (void)algorithm;
  return false;
}

static void ob_unimplemented_error(CFErrorRef* error) {
  if (error) {
    *error = CFErrorCreate(kCFAllocatorDefault, kCFErrorDomainOSStatus,
                           errSecUnimplemented, NULL);
  }
}

OB_EXPORT CFDataRef SecKeyCreateSignature(SecKeyRef key,
                                          SecKeyAlgorithm algorithm,
                                          CFDataRef data,
                                          CFErrorRef* error) {
  (void)key;
  (void)algorithm;
  (void)data;
  ob_unimplemented_error(error);
  return NULL;
}

OB_EXPORT SecKeyRef SecKeyCreateRandomKey(CFDictionaryRef parameters,
                                          CFErrorRef* error) {
  (void)parameters;
  ob_unimplemented_error(error);
  return NULL;
}

OB_EXPORT SecKeyRef SecKeyCopyPublicKey(SecKeyRef key) {
  (void)key;
  return NULL;
}

OB_EXPORT CFDataRef SecKeyCopyExternalRepresentation(SecKeyRef key,
                                                     CFErrorRef* error) {
  (void)key;
  ob_unimplemented_error(error);
  return NULL;
}

OB_EXPORT CFDictionaryRef SecKeyCopyAttributes(SecKeyRef key) {
  (void)key;
  return NULL;
}

// --- VideoToolbox / CoreMedia ----------------------------------------------

// 10.13. On the target Macs (Kepler, Haswell, Broadwell and AMD GCN GPUs)
// VideoToolbox decodes H.264 in hardware; nothing else (VP9, HEVC, AV1).
OB_EXPORT Boolean VTIsHardwareDecodeSupported(CMVideoCodecType codec) {
  return codec == kCMVideoCodecType_H264;
}

// 11.0. There are no supplemental decoders before 11.0.
OB_EXPORT void VTRegisterSupplementalVideoDecoderIfAvailable(
    CMVideoCodecType codec) {
  (void)codec;
}

// 10.13. HEVC isn't decodable on the targets; fail as documented.
OB_EXPORT OSStatus CMVideoFormatDescriptionCreateFromHEVCParameterSets(
    CFAllocatorRef allocator,
    size_t parameter_set_count,
    const uint8_t* const* parameter_set_pointers,
    const size_t* parameter_set_sizes,
    int nal_unit_header_length,
    CFDictionaryRef extensions,
    CMFormatDescriptionRef* format_description_out) {
  (void)allocator;
  (void)parameter_set_count;
  (void)parameter_set_pointers;
  (void)parameter_set_sizes;
  (void)nal_unit_header_length;
  (void)extensions;
  if (format_description_out) {
    *format_description_out = NULL;
  }
  return kCMFormatDescriptionError_InvalidParameter;
}

OB_EXPORT OSStatus CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
    CMFormatDescriptionRef video_desc,
    size_t parameter_set_index,
    const uint8_t** parameter_set_pointer_out,
    size_t* parameter_set_size_out,
    size_t* parameter_set_count_out,
    int* nal_unit_header_length_out) {
  (void)video_desc;
  (void)parameter_set_index;
  (void)parameter_set_pointer_out;
  (void)parameter_set_size_out;
  (void)parameter_set_count_out;
  (void)nal_unit_header_length_out;
  return kCMFormatDescriptionError_InvalidParameter;
}

#pragma clang diagnostic pop
