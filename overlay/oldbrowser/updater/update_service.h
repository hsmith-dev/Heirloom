// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).
//
// OldBrowser's updater. Chromium's own updater (Keystone / chrome/updater) is
// Google-only and is not built. This service, in the browser process:
//   1. fetches the signed manifest (OLDBROWSER_UPDATE_URL) a few minutes after
//      start and every few hours, or on demand from the About page;
//   2. if it describes a newer build, downloads the .dmg, checks its SHA-256,
//      mounts it, copies the .app into the staging directory and records a
//      marker (see staged_install.h);
//   3. tells the caller the staged version, so the "Update" chip and the About
//      page offer "Relaunch to update". The relauncher process then swaps the
//      bundles (InstallStagedUpdate) and starts the new one.

#ifndef OLDBROWSER_UPDATER_UPDATE_SERVICE_H_
#define OLDBROWSER_UPDATER_UPDATE_SERVICE_H_

#include <memory>
#include <optional>
#include <string>

#include "base/callback_list.h"
#include "base/feature_list.h"
#include "base/files/file_path.h"
#include "base/functional/callback.h"
#include "base/memory/scoped_refptr.h"
#include "base/timer/timer.h"
#include "base/version.h"
#include "oldbrowser/updater/staged_install.h"
#include "oldbrowser/updater/update_manifest.h"
#include "url/gurl.h"

namespace network {
class SharedURLLoaderFactory;
class SimpleURLLoader;
}  // namespace network

namespace oldbrowser::updater {

// Background checks and downloads. Off: only manual checks from the About
// page. --disable-features=OldBrowserAutoUpdate
BASE_DECLARE_FEATURE(kOldBrowserAutoUpdate);

// --oldbrowser-update-url=<https url> overrides the built-in manifest URL.
inline constexpr char kUpdateUrlSwitch[] = "oldbrowser-update-url";

class UpdateService {
 public:
  enum class State {
    kIdle,         // nothing happened yet
    kDisabled,     // no manifest URL or public key in this build
    kChecking,
    kNoUpdate,     // this build is current
    kDownloading,  // progress_percent may be -1 (unknown size)
    kStaging,      // verifying and unpacking the .dmg
    kReady,        // a newer build is staged; relaunch installs it
    kError,
  };

  struct Status {
    State state = State::kIdle;
    int progress_percent = -1;
    base::Version available_version;  // full version, when known
    std::string error;                // for kError
  };

  using StagedCallback = base::RepeatingCallback<void(const base::Version&)>;

  static UpdateService* GetInstance();

  UpdateService(const UpdateService&) = delete;
  UpdateService& operator=(const UpdateService&) = delete;

  // Called once from the browser's startup. |on_staged| is run (on the UI
  // thread) whenever a staged build is known, including at startup.
  void Initialize(scoped_refptr<network::SharedURLLoaderFactory> loader_factory,
                  StagedCallback on_staged);

  // Schedules the periodic checks, if the feature is on.
  void StartPeriodicChecks();

  // Starts a check now (no-op while one is already running).
  void CheckNow();

  const Status& status() const { return status_; }
  GURL manifest_url() const { return manifest_url_; }
  bool initialized() const { return !!loader_factory_; }

  base::CallbackListSubscription AddStatusObserver(base::RepeatingClosure cb);

 private:
  UpdateService();
  ~UpdateService();
  friend class base::NoDestructor<UpdateService>;

  void SetStatus(State state, int progress = -1, std::string error = {});
  void AdoptStagedUpdate();  // at startup: report or discard a staged build
  void OnManifestFetched(std::optional<std::string> body);
  void StartDownload(const UpdateManifest& manifest);
  void OnDownloadProgress(uint64_t current);
  void OnDownloadComplete(base::FilePath path);
  void OnStaged(std::optional<StagedUpdate> staged, std::string error);

  scoped_refptr<network::SharedURLLoaderFactory> loader_factory_;
  StagedCallback on_staged_;
  GURL manifest_url_;
  std::string public_key_hex_;
  Status status_;
  std::optional<UpdateManifest> pending_;
  int64_t download_total_bytes_ = -1;
  std::unique_ptr<network::SimpleURLLoader> loader_;
  base::OneShotTimer first_check_timer_;
  base::RepeatingTimer periodic_timer_;
  base::RepeatingClosureList observers_;
};

}  // namespace oldbrowser::updater

#endif  // OLDBROWSER_UPDATER_UPDATE_SERVICE_H_
