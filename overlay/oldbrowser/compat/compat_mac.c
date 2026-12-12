// Copyright 2026 The OldBrowser Authors. BSD-style license (same as Chromium).
//
// Implementations of libSystem functions that are missing on OS X 10.10/10.11
// but are called unconditionally by Chromium, its bundled libc++, BoringSSL and
// the Rust standard library.
//
// These definitions are linked into every executable and shared library
// (//build/config:common_deps). A definition inside the image wins over the
// weak libSystem import, so every caller uses these on every OS. OldBrowser
// only ships for 10.10/10.11, where the system versions don't exist, so
// nothing forwards to libSystem.
//
// Constraints: this code runs from inside PartitionAlloc's malloc (the locks)
// and before static initialisers. It must not allocate, must not call
// dlopen/dlsym, and must not use anything from base/.

#include <CommonCrypto/CommonRandom.h>
#include <IOKit/IOKitLib.h>
#include <errno.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/thread_switch.h>
#include <os/lock.h>
#include <pthread.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/random.h>
#include <time.h>

#define OB_EXPORT __attribute__((visibility("default"), used))

// ---------------------------------------------------------------------------
// clock_gettime family (10.12)

static uint64_t ob_mach_to_ns(uint64_t t) {
  static mach_timebase_info_data_t tb;  // zero-initialised; filled on first use
  if (tb.denom == 0) {
    mach_timebase_info(&tb);
  }
  if (tb.numer == tb.denom) {
    return t;
  }
  return (uint64_t)((__uint128_t)t * tb.numer / tb.denom);
}

static int ob_thread_cpu_ns(uint64_t* ns) {
  mach_port_t thread = pthread_mach_thread_np(pthread_self());
  thread_basic_info_data_t info;
  mach_msg_type_number_t count = THREAD_BASIC_INFO_COUNT;
  if (thread_info(thread, THREAD_BASIC_INFO, (thread_info_t)&info, &count) !=
      KERN_SUCCESS) {
    return -1;
  }
  *ns = ((uint64_t)info.user_time.seconds + info.system_time.seconds) *
            1000000000ull +
        ((uint64_t)info.user_time.microseconds +
         info.system_time.microseconds) *
            1000ull;
  return 0;
}

static int ob_clock_ns(clockid_t clk, uint64_t* ns) {
  switch (clk) {
    case CLOCK_REALTIME: {
      struct timeval tv;
      if (gettimeofday(&tv, NULL) != 0) {
        return -1;
      }
      *ns = (uint64_t)tv.tv_sec * 1000000000ull + (uint64_t)tv.tv_usec * 1000ull;
      return 0;
    }
    // mach_absolute_time stops during sleep. The real MONOTONIC clocks keep
    // counting, but there's no in-sleep clock on 10.10 (mach_continuous_time
    // arrived in 10.12). Callers only rely on monotonicity, which still holds.
    case CLOCK_MONOTONIC:
    case CLOCK_MONOTONIC_RAW:
    case CLOCK_MONOTONIC_RAW_APPROX:
    case CLOCK_UPTIME_RAW:
    case CLOCK_UPTIME_RAW_APPROX:
      *ns = ob_mach_to_ns(mach_absolute_time());
      return 0;
    case CLOCK_PROCESS_CPUTIME_ID: {
      struct rusage ru;
      if (getrusage(RUSAGE_SELF, &ru) != 0) {
        return -1;
      }
      *ns = ((uint64_t)ru.ru_utime.tv_sec + ru.ru_stime.tv_sec) * 1000000000ull +
            ((uint64_t)ru.ru_utime.tv_usec + ru.ru_stime.tv_usec) * 1000ull;
      return 0;
    }
    case CLOCK_THREAD_CPUTIME_ID:
      return ob_thread_cpu_ns(ns);
    default:
      errno = EINVAL;
      return -1;
  }
}

OB_EXPORT int clock_gettime(clockid_t clk, struct timespec* ts) {
  uint64_t ns;
  if (ob_clock_ns(clk, &ns) != 0) {
    return -1;
  }
  ts->tv_sec = (time_t)(ns / 1000000000ull);
  ts->tv_nsec = (long)(ns % 1000000000ull);
  return 0;
}

OB_EXPORT int clock_getres(clockid_t clk, struct timespec* res) {
  uint64_t ignored;
  if (ob_clock_ns(clk, &ignored) != 0) {
    return -1;
  }
  if (res) {
    res->tv_sec = 0;
    res->tv_nsec = clk == CLOCK_REALTIME ? 1000 : 1;
  }
  return 0;
}

OB_EXPORT uint64_t clock_gettime_nsec_np(clockid_t clk) {
  uint64_t ns;
  return ob_clock_ns(clk, &ns) == 0 ? ns : 0;
}

// ---------------------------------------------------------------------------
// getentropy (10.12). CCRandomGenerateBytes (10.10) reads the kernel CSPRNG.

OB_EXPORT int getentropy(void* buf, size_t len) {
  if (len > 256) {
    errno = EIO;
    return -1;
  }
  if (CCRandomGenerateBytes(buf, len) != kCCSuccess) {
    errno = EIO;
    return -1;
  }
  return 0;
}

// ---------------------------------------------------------------------------
// os_unfair_lock (10.12). The lock word holds the owner's mach thread port,
// the same layout as the real implementation. Contended waiters depress their
// priority for 1 ms with thread_switch, as OSSpinLock does on 10.10.

static uint32_t ob_self(void) {
  return (uint32_t)pthread_mach_thread_np(pthread_self());
}

OB_EXPORT bool os_unfair_lock_trylock(os_unfair_lock_t lock) {
  uint32_t expected = 0;
  return __atomic_compare_exchange_n(&lock->_os_unfair_lock_opaque, &expected,
                                     ob_self(), false, __ATOMIC_ACQUIRE,
                                     __ATOMIC_RELAXED);
}

OB_EXPORT void os_unfair_lock_lock(os_unfair_lock_t lock) {
  const uint32_t self = ob_self();
  for (unsigned spins = 0;; ++spins) {
    uint32_t expected = 0;
    if (__atomic_compare_exchange_n(&lock->_os_unfair_lock_opaque, &expected,
                                    self, true, __ATOMIC_ACQUIRE,
                                    __ATOMIC_RELAXED)) {
      return;
    }
    if (expected == self) {
      __builtin_trap();  // Recursive acquisition is a crash on the real lock.
    }
    if (spins < 100) {
      __builtin_ia32_pause();
    } else {
      thread_switch(MACH_PORT_NULL, SWITCH_OPTION_DEPRESS, 1);
    }
  }
}

OB_EXPORT void os_unfair_lock_lock_with_options(os_unfair_lock_t lock,
                                                uint32_t options) {
  (void)options;
  os_unfair_lock_lock(lock);
}

OB_EXPORT void os_unfair_lock_unlock(os_unfair_lock_t lock) {
  if (__atomic_load_n(&lock->_os_unfair_lock_opaque, __ATOMIC_RELAXED) !=
      ob_self()) {
    __builtin_trap();  // Unlocking a lock you don't own.
  }
  __atomic_store_n(&lock->_os_unfair_lock_opaque, 0, __ATOMIC_RELEASE);
}

OB_EXPORT void os_unfair_lock_assert_owner(const os_unfair_lock* lock) {
  if (__atomic_load_n(&lock->_os_unfair_lock_opaque, __ATOMIC_RELAXED) !=
      ob_self()) {
    __builtin_trap();
  }
}

OB_EXPORT void os_unfair_lock_assert_not_owner(const os_unfair_lock* lock) {
  if (__atomic_load_n(&lock->_os_unfair_lock_opaque, __ATOMIC_RELAXED) ==
      ob_self()) {
    __builtin_trap();
  }
}

// ---------------------------------------------------------------------------
// __ulock_wait / __ulock_wake (10.12). These are the futex-style syscall
// wrappers behind std::atomic::wait/notify in the bundled libc++ (and behind
// os_unfair_lock in the real libSystem). They are strong imports, so without a
// definition dyld refuses to load the app on 10.10/10.11.
//
// Emulated with a fixed table of condition variables keyed by address hash.
// The contract allows spurious wakeups, so sharing a bucket between addresses
// is fine as long as every wake is a broadcast. The value comparison happens
// under the bucket mutex, and so does the wake, so a waker that stores a new
// value and then wakes can't slip between a waiter's compare and its wait.

#define OB_UL_OPCODE_MASK 0x000000FF
#define OB_UL_COMPARE_AND_WAIT 1
#define OB_UL_UNFAIR_LOCK 2
#define OB_UL_COMPARE_AND_WAIT_SHARED 3
#define OB_UL_UNFAIR_LOCK64_SHARED 4
#define OB_UL_COMPARE_AND_WAIT64 5
#define OB_UL_COMPARE_AND_WAIT64_SHARED 6
#define OB_ULF_NO_ERRNO 0x01000000

#define OB_ULOCK_BUCKETS 64

static pthread_mutex_t ob_ulock_mutex[OB_ULOCK_BUCKETS] = {
    [0 ... OB_ULOCK_BUCKETS - 1] = PTHREAD_MUTEX_INITIALIZER};
static pthread_cond_t ob_ulock_cond[OB_ULOCK_BUCKETS] = {
    [0 ... OB_ULOCK_BUCKETS - 1] = PTHREAD_COND_INITIALIZER};

static unsigned ob_ulock_bucket(const void* addr) {
  uintptr_t a = (uintptr_t)addr >> 2;
  a ^= a >> 7;
  a ^= a >> 13;
  return (unsigned)(a % OB_ULOCK_BUCKETS);
}

static int ob_ulock_error(uint32_t operation, int err) {
  if (operation & OB_ULF_NO_ERRNO) {
    return -err;
  }
  errno = err;
  return -1;
}

OB_EXPORT int __ulock_wait(uint32_t operation,
                           void* addr,
                           uint64_t value,
                           uint32_t timeout_us) {
  const uint32_t op = operation & OB_UL_OPCODE_MASK;
  bool is_64 = false;
  switch (op) {
    case OB_UL_COMPARE_AND_WAIT:
    case OB_UL_COMPARE_AND_WAIT_SHARED:
    case OB_UL_UNFAIR_LOCK:
      break;
    case OB_UL_COMPARE_AND_WAIT64:
    case OB_UL_COMPARE_AND_WAIT64_SHARED:
    case OB_UL_UNFAIR_LOCK64_SHARED:
      is_64 = true;
      break;
    default:
      return ob_ulock_error(operation, EINVAL);
  }
  if (addr == NULL) {
    return ob_ulock_error(operation, EFAULT);
  }
  const unsigned bucket = ob_ulock_bucket(addr);
  pthread_mutex_lock(&ob_ulock_mutex[bucket]);
  const bool still_equal =
      is_64 ? __atomic_load_n((uint64_t*)addr, __ATOMIC_SEQ_CST) == value
            : __atomic_load_n((uint32_t*)addr, __ATOMIC_SEQ_CST) ==
                  (uint32_t)value;
  int rc = 0;
  if (still_equal) {
    if (timeout_us == 0) {
      rc = pthread_cond_wait(&ob_ulock_cond[bucket], &ob_ulock_mutex[bucket]);
    } else {
      struct timespec rel = {(time_t)(timeout_us / 1000000u),
                             (long)(timeout_us % 1000000u) * 1000L};
      rc = pthread_cond_timedwait_relative_np(&ob_ulock_cond[bucket],
                                              &ob_ulock_mutex[bucket], &rel);
    }
  }
  pthread_mutex_unlock(&ob_ulock_mutex[bucket]);
  if (rc == ETIMEDOUT) {
    return ob_ulock_error(operation, ETIMEDOUT);
  }
  return 0;  // The real call returns the number of remaining waiters.
}

OB_EXPORT int __ulock_wake(uint32_t operation, void* addr, uint64_t wake_value) {
  (void)wake_value;
  if (addr == NULL) {
    return ob_ulock_error(operation, EFAULT);
  }
  const unsigned bucket = ob_ulock_bucket(addr);
  pthread_mutex_lock(&ob_ulock_mutex[bucket]);
  // Always broadcast: the bucket may hold waiters on other addresses, and a
  // single signal could go to one of them and lose the intended wakeup.
  pthread_cond_broadcast(&ob_ulock_cond[bucket]);
  pthread_mutex_unlock(&ob_ulock_mutex[bucket]);
  return 0;
}

// ---------------------------------------------------------------------------
// Misc libc (10.12+)

OB_EXPORT void* aligned_alloc(size_t alignment, size_t size) {  // 10.15
  void* p = NULL;
  if (alignment < sizeof(void*)) {
    alignment = sizeof(void*);
  }
  int err = posix_memalign(&p, alignment, size);
  if (err != 0) {
    errno = err;
    return NULL;
  }
  return p;
}

// utimensat/futimens (10.13) via utimes/lutimes/futimes (microsecond precision).
// Resolves UTIME_NOW and UTIME_OMIT against the current time and the file's
// existing times.
static int ob_to_timevals(const struct timespec ts[2], const struct stat* st,
                          struct timeval tv[2]) {
  struct timeval now;
  gettimeofday(&now, NULL);
  for (int i = 0; i < 2; ++i) {
    if (ts == NULL || ts[i].tv_nsec == UTIME_NOW) {
      tv[i] = now;
    } else if (ts[i].tv_nsec == UTIME_OMIT) {
      const struct timespec* cur = i == 0 ? &st->st_atimespec : &st->st_mtimespec;
      tv[i].tv_sec = cur->tv_sec;
      tv[i].tv_usec = (suseconds_t)(cur->tv_nsec / 1000);
    } else {
      if (ts[i].tv_nsec < 0 || ts[i].tv_nsec >= 1000000000L) {
        errno = EINVAL;
        return -1;
      }
      tv[i].tv_sec = ts[i].tv_sec;
      tv[i].tv_usec = (suseconds_t)(ts[i].tv_nsec / 1000);
    }
  }
  return 0;
}

OB_EXPORT int futimens(int fd, const struct timespec ts[2]) {
  struct stat st;
  if (fstat(fd, &st) != 0) {
    return -1;
  }
  struct timeval tv[2];
  if (ob_to_timevals(ts, &st, tv) != 0) {
    return -1;
  }
  return futimes(fd, tv);
}

OB_EXPORT int utimensat(int dirfd, const char* path, const struct timespec ts[2],
                        int flags) {
  // Relative paths against a directory fd: open the target with openat() and
  // use futimens, which covers everything except AT_SYMLINK_NOFOLLOW there.
  const bool nofollow = (flags & AT_SYMLINK_NOFOLLOW) != 0;
  if (dirfd != AT_FDCWD && path[0] != '/') {
    int fd = openat(dirfd, path, O_RDONLY | O_CLOEXEC | (nofollow ? O_SYMLINK : 0));
    if (fd < 0) {
      return -1;
    }
    int r = futimens(fd, ts);
    int saved = errno;
    close(fd);
    errno = saved;
    return r;
  }
  struct stat st;
  if ((nofollow ? lstat(path, &st) : stat(path, &st)) != 0) {
    return -1;
  }
  struct timeval tv[2];
  if (ob_to_timevals(ts, &st, tv) != 0) {
    return -1;
  }
  return nofollow ? lutimes(path, tv) : utimes(path, tv);
}

// ---------------------------------------------------------------------------
// Private libSystem functions that Chromium declares itself, without
// availability attributes. They'd be strong imports, and dyld refuses to load
// the app if one is missing, so define them here.

// abort_report_np (private libc, used by PartitionAlloc, content and the app
// entry point): print the formatted reason to stderr (it ends up in the crash
// log) and abort.
OB_EXPORT void abort_report_np(const char* fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  vfprintf(stderr, fmt, ap);
  va_end(ap);
  fputc('\n', stderr);
  abort();
}

// posix_spawnattr_set_csm_np (macOS 11). Callers only use it on 11+, but the
// symbol still has to resolve at load time.
OB_EXPORT int posix_spawnattr_set_csm_np(const posix_spawnattr_t* attr,
                                         uint32_t flags) {
  (void)attr;
  (void)flags;
  return ENOTSUP;
}

// Task identity tokens (macOS 11). Crashpad's exception-port client and
// server call these, inside __builtin_available(macOS 11.3) checks or when a
// message carries a token (which pre-11 kernels never send). The declarations
// in <mach/task.h> have no availability attribute, so they'd be strong imports.
OB_EXPORT kern_return_t task_create_identity_token(task_t task,
                                                   task_id_token_t* token) {
  (void)task;
  if (token) {
    *token = MACH_PORT_NULL;
  }
  return KERN_NOT_SUPPORTED;
}

OB_EXPORT kern_return_t
task_identity_token_get_task_port(task_id_token_t token,
                                  task_flavor_t flavor,
                                  mach_port_t* port) {
  (void)token;
  (void)flavor;
  if (port) {
    *port = MACH_PORT_NULL;
  }
  return KERN_NOT_SUPPORTED;
}

// ---------------------------------------------------------------------------
// Data symbols. A weak-imported constant missing on 10.10 resolves to address
// 0, so reading it crashes. Defining it here binds every reference locally.

// IOKit's default main port (macOS 12 renamed kIOMasterPortDefault). Both are
// MACH_PORT_NULL, which IOKit treats as "use the default main port".
OB_EXPORT const mach_port_t kIOMainPortDefault = MACH_PORT_NULL;

OB_EXPORT int timingsafe_bcmp(const void* b1, const void* b2, size_t n) {  // 10.12.1
  const unsigned char* p1 = b1;
  const unsigned char* p2 = b2;
  unsigned char diff = 0;
  for (size_t i = 0; i < n; ++i) {
    diff |= p1[i] ^ p2[i];
  }
  return diff != 0;
}
