// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).

#include "oldbrowser/updater/staged_install.h"

#import <Foundation/Foundation.h>

#include <string>

#include "base/apple/foundation_util.h"
#include "base/base_paths.h"
#include "base/files/file_enumerator.h"
#include "base/files/file_util.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/logging.h"
#include "base/path_service.h"
#include "base/strings/stringprintf.h"
#include "base/strings/sys_string_conversions.h"
#include "base/values.h"
#include "base/version_info/version_info.h"

namespace oldbrowser::updater {

namespace {

constexpr char kMarkerName[] = "ready.json";

base::FilePath AppSupportDir() {
  base::FilePath path;
  if (!base::PathService::Get(base::DIR_APP_DATA, &path)) {
    return base::FilePath();
  }
  return path.Append("OldBrowser");
}

base::FilePath MarkerPath() {
  return UpdatesRootDir().Append(kMarkerName);
}

}  // namespace

base::FilePath UpdatesRootDir() {
  return AppSupportDir().Append("Updates");
}

base::FilePath StagedDir() {
  return UpdatesRootDir().Append("staged");
}

base::FilePath PreviousDir() {
  return AppSupportDir().Append("Previous");
}

base::Version RunningFullVersion() {
  return base::Version(base::StringPrintf(
      "%s.%d", std::string(version_info::GetVersionNumber()).c_str(),
      OLDBROWSER_BUILD));
}

base::Version BundleVersion(const base::FilePath& app_bundle) {
  NSBundle* bundle =
      [NSBundle bundleWithPath:base::apple::FilePathToNSString(app_bundle)];
  NSString* version = base::apple::ObjCCast<NSString>(
      bundle.infoDictionary[@"CFBundleShortVersionString"]);
  return base::Version(version ? base::SysNSStringToUTF8(version) : "");
}

std::optional<StagedUpdate> ReadStagedUpdate() {
  std::string json;
  if (!base::ReadFileToStringWithMaxSize(MarkerPath(), &json, 4096)) {
    return std::nullopt;
  }
  std::optional<base::DictValue> dict = base::JSONReader::ReadDict(json, base::JSON_PARSE_RFC);
  if (!dict) {
    return std::nullopt;
  }
  const std::string* version = dict->FindString("full_version");
  const std::string* app = dict->FindString("app_path");
  if (!version || !app) {
    return std::nullopt;
  }
  StagedUpdate update{base::Version(*version), base::FilePath(*app)};
  if (!update.full_version.IsValid() ||
      !base::PathExists(update.app_path.Append("Contents/MacOS"))) {
    return std::nullopt;
  }
  return update;
}

bool WriteStagedUpdate(const StagedUpdate& update) {
  base::DictValue dict;
  dict.Set("full_version", update.full_version.GetString());
  dict.Set("app_path", update.app_path.value());
  std::string json;
  return base::JSONWriter::Write(dict, &json) &&
         base::CreateDirectory(UpdatesRootDir()) &&
         base::WriteFile(MarkerPath(), json);
}

void ClearStagedUpdate() {
  base::DeleteFile(MarkerPath());
  base::DeletePathRecursively(StagedDir());
}

bool InstallStagedUpdate(const base::FilePath& app_bundle) {
  std::optional<StagedUpdate> staged = ReadStagedUpdate();
  if (!staged) {
    return false;
  }
  // Never install something older than what is there. Same Chromium version
  // with a higher build number compares greater (an extra component).
  const base::Version installed = BundleVersion(app_bundle);
  if (installed.IsValid() && staged->full_version < installed) {
    LOG(WARNING) << "Staged update " << staged->full_version
                 << " is older than installed " << installed << "; discarding.";
    ClearStagedUpdate();
    return false;
  }
  if (app_bundle.Extension() != ".app" ||
      !base::PathExists(app_bundle.Append("Contents/MacOS"))) {
    LOG(ERROR) << "Not an app bundle: " << app_bundle;
    return false;
  }

  // Keep exactly one previous version for rollback.
  const base::FilePath previous = PreviousDir().Append(app_bundle.BaseName());
  base::DeletePathRecursively(PreviousDir());
  if (!base::CreateDirectory(PreviousDir())) {
    LOG(ERROR) << "Can't create " << PreviousDir();
    return false;
  }
  if (!base::Move(app_bundle, previous)) {
    PLOG(ERROR) << "Can't move " << app_bundle << " aside; update not installed";
    return false;
  }
  if (!base::Move(staged->app_path, app_bundle)) {
    PLOG(ERROR) << "Can't move staged update into place; restoring";
    if (!base::Move(previous, app_bundle)) {
      PLOG(ERROR) << "Restoring the previous version failed too";
    }
    return false;
  }
  base::WriteFile(PreviousDir().Append("README.txt"),
                  base::StringPrintf(
                      "OldBrowser %s, replaced by %s. To roll back, quit "
                      "OldBrowser and move %s back over the installed app.\n",
                      installed.GetString().c_str(),
                      staged->full_version.GetString().c_str(),
                      previous.value().c_str()));
  ClearStagedUpdate();
  LOG(INFO) << "Installed OldBrowser " << staged->full_version << " over "
            << installed << " at " << app_bundle;
  return true;
}

}  // namespace oldbrowser::updater
