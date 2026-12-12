// Copyright 2026 The Heirloom Authors. BSD-style license (same as Chromium).
//
// A downloaded, verified update is "staged": the new .app sits in
// ~/Library/Application Support/Heirloom Updater/Updates/staged/ next to a marker
// file. The relauncher process installs it when the browser relaunches, and
// keeps the version it replaced in .../Heirloom/Previous/ for rollback.
// Only //base is used, so this can run in the relauncher.

#ifndef HEIRLOOM_UPDATER_STAGED_INSTALL_H_
#define HEIRLOOM_UPDATER_STAGED_INSTALL_H_

#include <optional>

#include "base/files/file_path.h"
#include "base/version.h"

namespace heirloom::updater {

struct StagedUpdate {
  base::Version full_version;  // Chromium version + "." + Heirloom build
  base::FilePath app_path;     // the staged .app bundle
};

base::FilePath UpdatesRootDir();  // .../Heirloom/Updates
base::FilePath StagedDir();       // .../Heirloom/Updates/staged
base::FilePath PreviousDir();     // .../Heirloom/Previous

// Reads the marker. Returns nullopt if there is none or the bundle is gone.
std::optional<StagedUpdate> ReadStagedUpdate();
bool WriteStagedUpdate(const StagedUpdate& update);
void ClearStagedUpdate();  // marker and staged bundle

// The running build as a comparable version (see MakeFullVersion).
base::Version RunningFullVersion();

// Reads CFBundleShortVersionString from |app_bundle|'s Info.plist.
base::Version BundleVersion(const base::FilePath& app_bundle);

// Replaces |app_bundle| with the staged bundle if one is newer than it,
// moving the old bundle to PreviousDir(). Returns true if it did. Meant for
// the relauncher, after the browser has exited.
bool InstallStagedUpdate(const base::FilePath& app_bundle);

}  // namespace heirloom::updater

#endif  // HEIRLOOM_UPDATER_STAGED_INSTALL_H_
