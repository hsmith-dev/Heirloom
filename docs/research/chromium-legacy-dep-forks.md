# Chromium Legacy dependency forks vs their last-merged upstream (measured 2026-09-30)

```
vulkan_memory_allocator|head=7d4301b4f9|upstream_base=56300b29fb (2023-08-15)|own_commits=24| 1 file changed, 1 insertion(+)
swiftshader|head=5be5b24517|upstream_base=87d41aad5e (2022-11-11)|own_commits=1| 1 file changed, 1 deletion(-)
boringssl|head=d34dfb3be6|upstream_base=11f334121f (2024-08-10)|own_commits=2| 2 files changed, 40 insertions(+), 1 deletion(-)
libcxx|head=21184a5987|upstream_base=7679949608 (2024-08-13)|own_commits=2| 1 file changed, 56 insertions(+), 3 deletions(-)
angle|head=4a79a903f6|upstream_base=087afc919e (2024-08-14)|own_commits=3| 3 files changed, 14 insertions(+), 9 deletions(-)
webrtc|head=ef113f3085|upstream_base=b16d828895 (2024-08-12)|own_commits=1| 2 files changed, 144 insertions(+), 58 deletions(-)
dawn|head=7527065847|upstream_base=239f9139d0 (2024-08-14)|own_commits=7| 3 files changed, 39 insertions(+), 11 deletions(-)
skia|head=37374e40dd|upstream_base=3a8e3b8fc5 (2024-08-14)|own_commits=29| 12 files changed, 930 insertions(+), 194 deletions(-)
```

## angle
```
   2022-09-13 suppress -Wextra-semi-stmt
   2022-09-10 for master.lion
   2022-09-09 for master.lion
```

## boringssl
```
   2023-07-29 use traditional OPENSSL_RAND_URANDOM for urandom/getentropy choice
   2023-07-13 avoid getentropy() on 10.11-
```

## dawn
```
   2024-05-30 fix merge misses/build errors
   2024-05-13 guard hasUnifiedMemory/supportsFamily
   2023-10-19 fix miss of guard [MTLDevice hasUnifiedMemory]
   2023-10-17 guard [MTLDevice hasUnifiedMemory]
   2023-10-12 fix merge miss
   2022-11-03 add proper frameworks
   2022-09-09 for master.lion
```

## libcxx
```
   2023-09-29 re: avoid clock_gettime on 10.11-
   2023-04-15 avoid clock_gettime on 10.11-
```

## skia
```
   2024-02-08 use CGColorSpaceCopyICCProfile instead of CGColorSpaceCopyICCData
   2023-09-02 fix build errors
   2023-08-16 fix build errors
   2023-03-08 fix merge miss
   2023-02-22 fix merge miss
   2023-01-24 src/utils/ -> src/base/
   2023-01-20 revert 30f568f5ca1ac9325bae66104ab78351e667cc9b "Remove SkAutoTArray"
   2023-01-11 Revert "SkAutoTMalloc -> skia::internal::SkAutoTMalloc"
   2023-01-05 SkAutoTMalloc -> skia::internal::SkAutoTMalloc
   2022-04-03 fix crash on 10.8
   2022-03-27 Revert "const_cast for SkOTTableGlyph::Iterator"
   2022-03-27 Revert "Add SampleSBIX to study sbix glyph translation."
   2022-03-27 const_cast for SkOTTableGlyph::Iterator
   2021-12-01 Revert "avoid calling CTFontCreatePathForGlyph on 10.9"
   2021-08-12 fix wrong merging
   2021-03-30 avoid using CTFontManagerCreateFontDescriptorFromData (ctfont_from_skdata) on 10.9
   2021-03-29 avoid using CTFontManagerCreateFontDescriptorFromData (ctfont_from_skdata) on 10.9
   2021-03-06 remove __bridges
   2021-02-11 avoid calling CTFontCreatePathForGlyph on 10.9
   2021-02-09 avoid calling CTFontCreatePathForGlyph on 10.9
   2021-02-09 initial workaround for 10.9
   2020-12-18 merge master
   2020-08-05 Revert "Remove use of SK_IGNORE_MAC_OPSZ_FORCE"
   2020-06-07 migrated from SkFontHost_mac to SkScalerContext_mac_ct
   2020-06-07 prepare for merge upstream
   2020-02-25 for 10.9
   2019-11-18 remove ref for kCTFontOpticalSizeAttribute
   2019-11-18 remove unnecessary __bridge s
   2019-06-17 re-enable workaround for metrics bug on lion
```

## swiftshader
```
   2022-10-28 initial master.lion
```

## vulkan_memory_allocator
```
   2023-07-13 [ssci] Added Shipped field to README
   2023-03-06 Don't ASSERT on Vulkan 1.3
   2022-10-28 initial master.lion
   2022-01-12 Use STL containers
   2021-11-12 Fix compiliation error on Mac/Android.
   2021-11-11 Suppress semicolon warning in GN.
   2021-11-11 Supress a build warning.
   2021-11-11 Update Chromium-side files for upstream roll
   2021-11-11 BUILD.gn: Make the vulkan-headers directory overridable.
   2021-11-11 change the default gn target to include vma.cpp
   2021-11-11 Move metadata in OWNERS files to DIR_METADATA files
   2021-11-11 Add vma.cpp contains vma's implementation.
   2021-11-11 Add a new target with the VmaUsage.cpp and VmaUsage.h
   2021-11-11 Suppress two override suggestion warnings.
   2021-11-11 mac: Only call system aligned_alloc() with the 11.0+ SDK.
   2021-11-11 Only use system aligned_alloc on mac/ios if the SDK has them.
   2021-11-11 Make vulkan_memory_allocator build with the MacOSX11.0 SDK.
   2021-11-11 Restore BUILD.gn.
   2021-11-11 Suppress a couple more VMA warnings and update README.
   2021-11-11 Update integration for use with Chromium.
   2021-11-11 Modify to not depend directly on volk.
   2021-11-11 Update location modifications.
   2021-11-11 Fix Clang implicit fallthrough warning.
   2021-11-11 Add local modifications for Vulkan Memory Allocator.
```

## webrtc
```
   2022-11-03 add screen_capturer_mac support for 10.7
```
