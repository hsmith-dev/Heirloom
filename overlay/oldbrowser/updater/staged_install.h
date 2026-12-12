// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).
//
// A downloaded, verified update is "staged": the new .app sits in
// ~/Library/Application Support/OldBrowser/Updates/staged/ next to a marker
// file. The relauncher process installs it when the browser relaunches, and
// keeps the version it replaced in .../OldBrowser/Previous/ for rollback.
// Only //base is used, so this can run in the relauncher.

#ifndef OLDBROWSER_UPDATER_STAGED_INSTALL_H_
#define OLDBROWSER_UPDATER_STAGED_INSTALL_H_

#include <optional>

#include "base/files/file_path.h"
#include "base/version.h"

namespace oldbrowser::updater {

struct StagedUpdate {
  base::Version full_version;  // Chromium version + "." + OldBrowser build
  base::FilePath app_path;     // the staged .app bundle
};

base::FilePath UpdatesRootDir();  // .../OldBrowser/Updates
base::FilePath StagedDir();       // .../OldBrowser/Updates/staged
base::FilePath PreviousDir();     // .../OldBrowser/Previous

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

}  // namespace oldbrowser::updater

#endif  // OLDBROWSER_UPDATER_STAGED_INSTALL_H_
