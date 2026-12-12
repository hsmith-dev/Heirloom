// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).

#include "oldbrowser/updater/update_service.h"

#include <stdint.h>

#include <algorithm>
#include <utility>
#include <vector>

#include "base/byte_size.h"
#include "base/command_line.h"
#include "base/files/file.h"
#include "base/files/file_enumerator.h"
#include "base/files/file_util.h"
#include "base/files/scoped_temp_dir.h"
#include "base/functional/bind.h"
#include "base/logging.h"
#include "base/no_destructor.h"
#include "base/process/launch.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/string_util.h"
#include "base/task/task_traits.h"
#include "base/task/thread_pool.h"
#include "base/time/time.h"
#include "crypto/secure_hash.h"
#include "net/base/load_flags.h"
#include "net/http/http_response_headers.h"
#include "net/traffic_annotation/network_traffic_annotation.h"
#include "oldbrowser/updater/staged_install.h"
#include "services/network/public/cpp/resource_request.h"
#include "services/network/public/cpp/shared_url_loader_factory.h"
#include "services/network/public/cpp/simple_url_loader.h"
#include "services/network/public/mojom/url_response_head.mojom.h"

namespace oldbrowser::updater {

BASE_FEATURE(kOldBrowserAutoUpdate, base::FEATURE_ENABLED_BY_DEFAULT);

namespace {

constexpr base::TimeDelta kFirstCheckDelay = base::Minutes(3);
constexpr base::TimeDelta kCheckInterval = base::Hours(6);
constexpr size_t kMaxManifestBytes = 64 * 1024;
constexpr int64_t kMaxImageBytes = int64_t{2} * 1024 * 1024 * 1024;

constexpr net::NetworkTrafficAnnotationTag kTrafficAnnotation =
    net::DefineNetworkTrafficAnnotation("oldbrowser_updater", R"(
        semantics {
          sender: "OldBrowser updater"
          description:
            "Fetches OldBrowser's signed update manifest and, when it lists a "
            "newer build, the disk image of that build."
          trigger: "Periodically, and from the About page."
          data: "None."
          destination: OTHER
          destination_other: "The OldBrowser update host."
        }
        policy {
          cookies_allowed: NO
          setting: "--disable-features=OldBrowserAutoUpdate"
          policy_exception_justification: "Not a Chrome product."
        })");

// Runs a tool and returns true on exit status 0. |output| gets stdout+stderr.
// The argv overload passes the arguments verbatim; base::CommandLine's argv
// constructor would parse the "-options" as switches and move them in front of
// the verb ("hdiutil -nobrowse attach ..." is rejected by hdiutil).
bool Run(const std::vector<std::string>& argv, std::string* output) {
  int exit_code = -1;
  bool ok = base::GetAppOutputWithExitCode(argv, output, &exit_code);
  return ok && exit_code == 0;
}

bool FileSha256Matches(const base::FilePath& path, const std::string& expected) {
  base::File file(path, base::File::FLAG_OPEN | base::File::FLAG_READ);
  if (!file.IsValid()) {
    return false;
  }
  std::unique_ptr<crypto::SecureHash> hash =
      crypto::SecureHash::Create(crypto::SecureHash::SHA256);
  std::vector<uint8_t> buffer(1 << 20);
  for (;;) {
    std::optional<size_t> read = file.ReadAtCurrentPos(buffer);
    if (!read) {
      return false;
    }
    if (*read == 0) {
      break;
    }
    hash->Update(base::span(buffer).first(*read));
  }
  uint8_t digest[32];
  hash->Finish(digest);
  return base::EqualsCaseInsensitiveASCII(base::HexEncode(digest), expected);
}

// Blocking: verifies |dmg|, mounts it, copies the .app into StagedDir() and
// writes the marker. Returns the staged update or an error message.
std::pair<std::optional<StagedUpdate>, std::string> StageImage(
    base::FilePath dmg,
    UpdateManifest manifest) {
  // Whatever happens, the download is consumed.
  struct Cleanup {
    base::FilePath dmg;
    ~Cleanup() { base::DeleteFile(dmg); }
  } cleanup{dmg};

  if (!FileSha256Matches(dmg, manifest.sha256_hex)) {
    return {std::nullopt, "The downloaded update failed its checksum."};
  }

  base::ScopedTempDir mount_dir;
  if (!base::CreateDirectory(UpdatesRootDir()) ||
      !mount_dir.CreateUniqueTempDirUnderPath(UpdatesRootDir())) {
    return {std::nullopt, "Could not create the update staging folder."};
  }
  std::string output;
  if (!Run({"/usr/bin/hdiutil", "attach", "-nobrowse", "-readonly", "-noverify",
            "-noautoopen", "-mountpoint", mount_dir.GetPath().value(),
            dmg.value()},
           &output)) {
    LOG(ERROR) << "hdiutil attach: " << output;
    return {std::nullopt, "Could not open the downloaded disk image."};
  }
  struct Detach {
    base::FilePath mount;
    ~Detach() {
      std::string ignored;
      Run({"/usr/bin/hdiutil", "detach", "-force", mount.value()}, &ignored);
    }
  } detach{mount_dir.GetPath()};

  base::FilePath source_app;
  base::FileEnumerator apps(mount_dir.GetPath(), false,
                            base::FileEnumerator::DIRECTORIES, "*.app");
  source_app = apps.Next();
  if (source_app.empty()) {
    return {std::nullopt, "The disk image contains no application."};
  }
  const base::Version image_version = BundleVersion(source_app);
  if (image_version != manifest.version) {
    return {std::nullopt, "The disk image's version doesn't match the manifest."};
  }

  ClearStagedUpdate();
  if (!base::CreateDirectory(StagedDir())) {
    return {std::nullopt, "Could not create the update staging folder."};
  }
  const base::FilePath staged_app = StagedDir().Append(source_app.BaseName());
  // ditto keeps symlinks, permissions and resource forks, unlike a plain copy.
  if (!Run({"/usr/bin/ditto", source_app.value(), staged_app.value()}, &output)) {
    LOG(ERROR) << "ditto: " << output;
    ClearStagedUpdate();
    return {std::nullopt, "Could not copy the update."};
  }
  // The browser's own download carries a quarantine flag that would make
  // Gatekeeper refuse the relaunch.
  Run({"/usr/bin/xattr", "-dr", "com.apple.quarantine", staged_app.value()},
      &output);

  StagedUpdate staged{manifest.FullVersion(), staged_app};
  if (!WriteStagedUpdate(staged)) {
    ClearStagedUpdate();
    return {std::nullopt, "Could not record the staged update."};
  }
  return {staged, ""};
}

}  // namespace

// static
UpdateService* UpdateService::GetInstance() {
  static base::NoDestructor<UpdateService> instance;
  return instance.get();
}

UpdateService::UpdateService() : public_key_hex_(OLDBROWSER_UPDATE_PUBLIC_KEY) {
  const base::CommandLine* command_line =
      base::CommandLine::ForCurrentProcess();
  manifest_url_ = GURL(command_line->HasSwitch(kUpdateUrlSwitch)
                           ? command_line->GetSwitchValueASCII(kUpdateUrlSwitch)
                           : std::string(OLDBROWSER_UPDATE_URL));
  if (!manifest_url_.is_valid() || !manifest_url_.SchemeIs("https") ||
      public_key_hex_.size() != 64) {
    status_.state = State::kDisabled;
  }
}

UpdateService::~UpdateService() = default;

void UpdateService::Initialize(
    scoped_refptr<network::SharedURLLoaderFactory> loader_factory,
    StagedCallback on_staged) {
  loader_factory_ = std::move(loader_factory);
  on_staged_ = std::move(on_staged);
  base::ThreadPool::PostTaskAndReplyWithResult(
      FROM_HERE, {base::MayBlock(), base::TaskPriority::BEST_EFFORT},
      base::BindOnce(&ReadStagedUpdate),
      base::BindOnce(
          [](UpdateService* self, std::optional<StagedUpdate> staged) {
            if (!staged) {
              return;
            }
            if (staged->full_version <= RunningFullVersion()) {
              // Installed (or superseded) on the last relaunch.
              base::ThreadPool::PostTask(
                  FROM_HERE, {base::MayBlock()}, base::BindOnce(&ClearStagedUpdate));
              return;
            }
            self->status_.available_version = staged->full_version;
            self->SetStatus(State::kReady);
            self->on_staged_.Run(staged->full_version);
          },
          base::Unretained(this)));
}

void UpdateService::StartPeriodicChecks() {
  if (status_.state == State::kDisabled ||
      !base::FeatureList::IsEnabled(kOldBrowserAutoUpdate)) {
    return;
  }
  first_check_timer_.Start(FROM_HERE, kFirstCheckDelay,
                           base::BindOnce(&UpdateService::CheckNow,
                                          base::Unretained(this)));
  periodic_timer_.Start(FROM_HERE, kCheckInterval,
                        base::BindRepeating(&UpdateService::CheckNow,
                                            base::Unretained(this)));
}

base::CallbackListSubscription UpdateService::AddStatusObserver(
    base::RepeatingClosure cb) {
  return observers_.Add(std::move(cb));
}

void UpdateService::SetStatus(State state, int progress, std::string error) {
  status_.state = state;
  status_.progress_percent = progress;
  status_.error = std::move(error);
  observers_.Notify();
}

void UpdateService::CheckNow() {
  if (status_.state == State::kDisabled) {
    SetStatus(State::kDisabled);
    return;
  }
  if (!loader_factory_) {
    SetStatus(State::kError, -1, "The updater isn't ready yet.");
    return;
  }
  if (status_.state == State::kChecking || status_.state == State::kDownloading ||
      status_.state == State::kStaging) {
    observers_.Notify();
    return;
  }
  if (status_.state == State::kReady) {
    observers_.Notify();  // Already staged; relaunch installs it.
    return;
  }
  SetStatus(State::kChecking);
  auto request = std::make_unique<network::ResourceRequest>();
  request->url = manifest_url_;
  request->load_flags = net::LOAD_DISABLE_CACHE | net::LOAD_BYPASS_CACHE;
  request->credentials_mode = network::mojom::CredentialsMode::kOmit;
  loader_ = network::SimpleURLLoader::Create(std::move(request),
                                             kTrafficAnnotation);
  loader_->SetRetryOptions(2, network::SimpleURLLoader::RETRY_ON_NETWORK_CHANGE |
                                  network::SimpleURLLoader::RETRY_ON_5XX);
  loader_->DownloadToString(
      loader_factory_.get(),
      base::BindOnce(&UpdateService::OnManifestFetched, base::Unretained(this)),
      kMaxManifestBytes);
}

void UpdateService::OnManifestFetched(std::optional<std::string> body) {
  std::unique_ptr<network::SimpleURLLoader> loader = std::move(loader_);
  if (!body) {
    SetStatus(State::kError, -1,
              "Could not reach the update server (network error " +
                  base::NumberToString(loader ? loader->NetError() : 0) + ").");
    return;
  }
  std::string error;
  std::optional<UpdateManifest> manifest =
      ParseSignedManifest(*body, public_key_hex_, &error);
  if (!manifest) {
    SetStatus(State::kError, -1, "Update manifest rejected: " + error);
    return;
  }
  const base::Version running = RunningFullVersion();
  if (manifest->FullVersion() <= running) {
    status_.available_version = base::Version();
    SetStatus(State::kNoUpdate);
    return;
  }
  status_.available_version = manifest->FullVersion();
  StartDownload(*manifest);
}

void UpdateService::StartDownload(const UpdateManifest& manifest) {
  pending_ = manifest;
  download_total_bytes_ = -1;
  SetStatus(State::kDownloading, -1);
  auto request = std::make_unique<network::ResourceRequest>();
  request->url = manifest.url;
  request->credentials_mode = network::mojom::CredentialsMode::kOmit;
  loader_ = network::SimpleURLLoader::Create(std::move(request),
                                             kTrafficAnnotation);
  loader_->SetRetryOptions(3, network::SimpleURLLoader::RETRY_ON_NETWORK_CHANGE);
  loader_->SetOnResponseStartedCallback(base::BindOnce(
      [](UpdateService* self, const GURL&,
         const network::mojom::URLResponseHead& head) {
        if (head.headers) {
          std::optional<base::ByteSize> length =
              head.headers->GetContentLength();
          self->download_total_bytes_ =
              length ? static_cast<int64_t>(length->InBytes()) : -1;
        }
      },
      base::Unretained(this)));
  loader_->SetOnDownloadProgressCallback(base::BindRepeating(
      &UpdateService::OnDownloadProgress, base::Unretained(this)));
  loader_->DownloadToTempFile(
      loader_factory_.get(),
      base::BindOnce(&UpdateService::OnDownloadComplete, base::Unretained(this)),
      kMaxImageBytes);
}

void UpdateService::OnDownloadProgress(uint64_t current) {
  int percent = -1;
  if (download_total_bytes_ > 0) {
    percent = static_cast<int>(100 * current / download_total_bytes_);
    percent = std::min(percent, 100);
  }
  if (percent != status_.progress_percent) {
    SetStatus(State::kDownloading, percent);
  }
}

void UpdateService::OnDownloadComplete(base::FilePath path) {
  std::unique_ptr<network::SimpleURLLoader> loader = std::move(loader_);
  if (path.empty() || !pending_) {
    SetStatus(State::kError, -1,
              "The update could not be downloaded (network error " +
                  base::NumberToString(loader ? loader->NetError() : 0) + ").");
    pending_.reset();
    return;
  }
  SetStatus(State::kStaging);
  base::ThreadPool::PostTaskAndReplyWithResult(
      FROM_HERE,
      {base::MayBlock(), base::TaskPriority::USER_VISIBLE,
       base::TaskShutdownBehavior::SKIP_ON_SHUTDOWN},
      base::BindOnce(&StageImage, path, *pending_),
      base::BindOnce(
          [](UpdateService* self,
             std::pair<std::optional<StagedUpdate>, std::string> result) {
            self->OnStaged(std::move(result.first), std::move(result.second));
          },
          base::Unretained(this)));
  pending_.reset();
}

void UpdateService::OnStaged(std::optional<StagedUpdate> staged,
                             std::string error) {
  if (!staged) {
    SetStatus(State::kError, -1, error);
    return;
  }
  status_.available_version = staged->full_version;
  SetStatus(State::kReady, 100);
  if (on_staged_) {
    on_staged_.Run(staged->full_version);
  }
}

}  // namespace oldbrowser::updater
