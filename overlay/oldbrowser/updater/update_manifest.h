// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).

#ifndef OLDBROWSER_UPDATER_UPDATE_MANIFEST_H_
#define OLDBROWSER_UPDATER_UPDATE_MANIFEST_H_

#include <optional>
#include <string>
#include <string_view>

#include "base/version.h"
#include "url/gurl.h"

namespace oldbrowser::updater {

// One published build, as described by the update manifest ("appcast").
struct UpdateManifest {
  base::Version version;   // Chromium version, e.g. 152.0.7977.169
  int build = 0;           // OldBrowser build within that version
  GURL url;                // .dmg download
  std::string sha256_hex;  // of the .dmg
  base::Version min_os;    // oldest macOS the build runs on, e.g. 10.10
  std::string notes;       // one-line release note

  // version plus build as one comparable value: "152.0.7977.169.2".
  base::Version FullVersion() const;
};

// Parses the signed manifest produced by scripts/publish-update.py:
//   {"payload": "<compact JSON string>", "signature": "<hex Ed25519>"}
// The signature must verify over the exact payload bytes with
// |public_key_hex|. Returns nullopt and fills |error| otherwise.
std::optional<UpdateManifest> ParseSignedManifest(std::string_view manifest_json,
                                                  std::string_view public_key_hex,
                                                  std::string* error);

// Builds the comparable value used throughout: |version| + "." + |build|.
base::Version MakeFullVersion(const base::Version& version, int build);

}  // namespace oldbrowser::updater

#endif  // OLDBROWSER_UPDATER_UPDATE_MANIFEST_H_
