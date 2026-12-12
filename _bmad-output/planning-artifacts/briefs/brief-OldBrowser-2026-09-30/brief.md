---
title: "Product Brief: OldBrowser"
status: draft
created: 2026-09-30
updated: 2026-09-30
---

# Product Brief: OldBrowser

## Executive Summary

OldBrowser is a current, security-patched Chromium build for Intel iMacs stuck on OS X 10.10 Yosemite and 10.11 El Capitan. Its first job is narrow: let one family member use **Gmail and YouTube** comfortably again, on the 2012, 2013 and 2015 iMacs they already own, without changing the operating system they know.

Official Chrome stopped updating on these systems years ago: version 87 on Yosemite and 103 on El Capitan. Frozen browsers slowly stop working as sites adopt new web features, drop old browsers and rotate certificates. They also stop getting security fixes, which is the real danger for someone reading email. Chromium ships its own TLS stack and root store, so a current Chromium sidesteps most of what the old OS lacks.

The hard part has been done once already. The open-source **Chromium Legacy** project kept Chromium running on 10.7+ until it stalled at Chromium 127 in May 2024. Its whole compatibility layer measures **491 changed files (+12.7k/−4.9k lines) plus small patches to 8 dependencies**. That is small enough to carry forward. OldBrowser adopts that work, drops the parts for 10.7–10.9, and restructures it so that keeping up with Chromium becomes a routine, repeatable job rather than a heroic merge.

## The Problem

- **Who:** an elderly relative using 2012–2015 iMacs on 10.10/10.11, with 8–16 GB RAM and i5/i7 CPUs. The OS stays put: there may be old software on these machines, and familiarity matters.
- **Pain:** Gmail and YouTube degrade or refuse to work in the frozen Chrome 87/103 and the old Safari. Every month more sites break, and the installed browser gets no security fixes.
- **Today's workarounds:** none good. Chromium Legacy's last build is Chromium 127 (May 2024) and is itself now unpatched. Firefox-based alternatives on these OS versions are also frozen or niche.
- **Cost of doing nothing:** lost access to email and video calls with family, plus rising phishing and exploit risk in an unpatched browser handling email.

## The Solution

A Chromium-based browser, built on this Mac and installed on the iMacs, that:

1. **Runs current Chromium** (tracking Chrome's Extended Stable channel) on 10.10 and 10.11, x86_64.
2. **Makes Gmail and YouTube work well.** It hardware-decodes H.264 video and steers YouTube away from VP9/AV1, which these GPUs can't decode in hardware. It uses GPU compositing through Metal where available, with a tested fallback on 10.10. Memory settings are tuned for 8 GB machines.
3. **Stays patched without a technician on site.** It gets security point releases between milestones and an update path that works between visits.
4. **Leaves out what can't work here.** No Google sign-in or sync, no Widevine DRM, no passkeys or Touch ID, no Chrome branding. Each removal is a clean feature-off rather than a crash.

Engineering shape: a **topic-grouped patch series applied to pinned upstream Chromium tags**, alongside small patch sets for the forked dependencies (Skia, ANGLE, Dawn, libc++, BoringSSL, WebRTC, SwiftShader, VMA). It is built on the Apple Silicon Mac by cross-compiling to x86_64.

## What Makes This Different

There is no moat, and none is needed. This is a family tool. What sets it apart from Chromium Legacy is **maintainability**:

- It targets only 10.10/10.11 (not 10.7–10.14). The saving is modest: only about 64 added lines in the legacy patches reference 10.7–10.9. Most shims are runtime guards for APIs from 10.12 onwards, and we still need those.
- The patch series is split by topic, so each upstream rebase shows exactly what broke. Chromium Legacy used merge commits instead. Its last "merge" (April 2025) recorded the merge without actually bringing in any of the new code.
- It follows the 8-week Extended Stable cadence rather than chasing Canary.
- It's AI-assisted, BMAD-planned work, with the rebase checklist written down so the process doesn't depend on one maintainer.

## Who This Serves

- **Primary:** the great aunt. Success means she opens the browser and Gmail and YouTube just work, fast enough not to be frustrating, with no new UI to learn.
- **Secondary:** the user (the maintainer). They need builds that can be verified on the host, a visit-day checklist, and a rebase process that fits into evenings.

## Success Criteria

| Signal | Target |
|---|---|
| Gmail | Standard (not basic HTML) Gmail loads, lists the inbox, opens threads, composes, attaches files and searches, with no errors, on every target iMac. Inbox usable within about 10 s of a cold start **[ASSUMPTION]**. |
| YouTube | 720p playback without sustained dropped frames on the 2012 iMac; 1080p on 2013/2015 **[ASSUMPTION]**. Sign-in, search and comments work. |
| Stability | No crashes over a normal day's session. The GPU process doesn't fall back to software silently. |
| Currency | Stays within one Extended Stable milestone of upstream. Critical security fixes ship within about 2 weeks of upstream **[ASSUMPTION]**. |
| Memory | Usable with 10 tabs on an 8 GB machine without heavy swapping. |

## Scope

**In (v1):**
- A build pipeline on the host.
- Chromium Legacy's work ported and pruned to 10.10+.
- Forward-rebase from 127 to current Extended Stable.
- Gmail/YouTube tuning.
- Rebranding.
- Removal of Google sign-in/sync, Widevine and passkeys.
- A signed `.app` in a `.dmg`, plus a simple update mechanism.
- A visit-day test plan.

**Out (v1):**
- 10.7–10.9 and 10.12+ support.
- Public distribution and support.
- Apple Silicon or PowerPC builds.
- DRM streaming (Netflix and similar).
- Chrome Web Store sync.
- Crash reporting to Google.

## Vision

A small, dependable "keep old Macs on the web" build that the family can rely on for years. The patch series might be published later for other stranded 10.10/10.11 users, if the maintenance load proves sustainable.

## Key Risks

1. **Rebase distance.** It's **25 milestones** from 127 to today's Extended Stable **152** (Stable is 154 as of 2026-09-30). Upstream dropped 10.13–10.15 (M116, M128) and then 11 and 12 during that span, so a lot of old-macOS fallback code was deleted upstream and has to be re-added. Mitigation: rebase in steps across the milestones where upstream dropped macOS versions (M128, ~M139, M151), and get a working build at each step.
2. **Graphics on 10.10.** There's no Metal on 10.10. It depends on ANGLE's GL backend, which upstream is removing from macOS. The fallback is SwiftShader or software compositing, which may be too slow for video.
3. **Testing gaps.** The real hardware is only available every few weeks, so bugs found on a visit get fixed weeks later.
4. **Toolchain drift.** The newest Chromium may require SDK features or compiler behaviour that hurts a 10.10 deployment target.
