// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).

#include "oldbrowser/updater/update_manifest.h"

#include <stdint.h>

#include <vector>

#include "base/json/json_reader.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/stringprintf.h"
#include "base/values.h"
#include "third_party/boringssl/src/include/openssl/curve25519.h"

namespace oldbrowser::updater {

base::Version MakeFullVersion(const base::Version& version, int build) {
  return base::Version(base::StringPrintf("%s.%d", version.GetString().c_str(),
                                          build));
}

base::Version UpdateManifest::FullVersion() const {
  return MakeFullVersion(version, build);
}

std::optional<UpdateManifest> ParseSignedManifest(std::string_view manifest_json,
                                                  std::string_view public_key_hex,
                                                  std::string* error) {
  std::optional<base::DictValue> outer =
      base::JSONReader::ReadDict(manifest_json, base::JSON_PARSE_RFC);
  if (!outer) {
    *error = "manifest is not a JSON object";
    return std::nullopt;
  }
  const std::string* payload = outer->FindString("payload");
  const std::string* signature_hex = outer->FindString("signature");
  if (!payload || !signature_hex) {
    *error = "manifest lacks payload or signature";
    return std::nullopt;
  }

  std::vector<uint8_t> public_key, signature;
  if (!base::HexStringToBytes(public_key_hex, &public_key) ||
      public_key.size() != ED25519_PUBLIC_KEY_LEN) {
    *error = "build has no valid update public key";
    return std::nullopt;
  }
  if (!base::HexStringToBytes(*signature_hex, &signature) ||
      signature.size() != ED25519_SIGNATURE_LEN) {
    *error = "manifest signature is malformed";
    return std::nullopt;
  }
  if (!ED25519_verify(reinterpret_cast<const uint8_t*>(payload->data()),
                      payload->size(), signature.data(), public_key.data())) {
    *error = "manifest signature does not verify";
    return std::nullopt;
  }

  std::optional<base::DictValue> dict = base::JSONReader::ReadDict(*payload, base::JSON_PARSE_RFC);
  if (!dict) {
    *error = "manifest payload is not a JSON object";
    return std::nullopt;
  }
  UpdateManifest manifest;
  const std::string* version = dict->FindString("version");
  const std::string* url = dict->FindString("url");
  const std::string* sha256 = dict->FindString("sha256");
  const std::string* min_os = dict->FindString("min_os");
  const std::string* notes = dict->FindString("notes");
  manifest.version = base::Version(version ? *version : "");
  manifest.build = dict->FindInt("build").value_or(0);
  manifest.url = GURL(url ? *url : "");
  manifest.sha256_hex = sha256 ? *sha256 : "";
  manifest.min_os = base::Version(min_os ? *min_os : "10.10");
  manifest.notes = notes ? *notes : "";
  if (!manifest.version.IsValid() || manifest.build <= 0 ||
      !manifest.url.is_valid() || !manifest.url.SchemeIs("https") ||
      manifest.sha256_hex.size() != 64 || !manifest.min_os.IsValid()) {
    *error = "manifest payload is incomplete";
    return std::nullopt;
  }
  return manifest;
}

}  // namespace oldbrowser::updater
