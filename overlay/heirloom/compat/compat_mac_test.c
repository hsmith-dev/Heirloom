// Standalone test for compat_mac.c. Built and run by scripts/test-compat.sh
// (x86_64, deployment target 10.10, runs under Rosetta on Apple Silicon hosts).
#include <assert.h>
#include <errno.h>
#include <os/lock.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <time.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <mach/mach.h>
#include <CoreFoundation/CoreFoundation.h>

static os_unfair_lock g_lock = OS_UNFAIR_LOCK_INIT;
static long g_counter;

// __ulock_wait/__ulock_wake: a 32-bit and a 64-bit handoff through the shim.
extern int __ulock_wait(uint32_t op, void* addr, uint64_t value, uint32_t timeout_us);
extern int __ulock_wake(uint32_t op, void* addr, uint64_t wake_value);
extern kern_return_t task_create_identity_token(task_t, mach_port_t*);
static uint32_t g_flag32;
static uint64_t g_flag64;

static void* ulock_setter(void* arg) {
  (void)arg;
  usleep(20000);
  __atomic_store_n(&g_flag32, 1, __ATOMIC_SEQ_CST);
  __ulock_wake(1 /* UL_COMPARE_AND_WAIT */, (void*)&g_flag32, 0);
  usleep(20000);
  __atomic_store_n(&g_flag64, 7, __ATOMIC_SEQ_CST);
  __ulock_wake(5 | 0x100 /* UL_COMPARE_AND_WAIT64 | ULF_WAKE_ALL */, (void*)&g_flag64, 0);
  return NULL;
}

static void* worker(void* arg) {
  (void)arg;
  for (int i = 0; i < 200000; ++i) {
    os_unfair_lock_lock(&g_lock);
    os_unfair_lock_assert_owner(&g_lock);
    ++g_counter;
    os_unfair_lock_unlock(&g_lock);
  }
  return NULL;
}

int main(void) {
  struct timespec a, b, rt;
  assert(clock_gettime(CLOCK_MONOTONIC_RAW, &a) == 0);
  assert(clock_gettime(CLOCK_UPTIME_RAW, &b) == 0);
  assert(clock_gettime(CLOCK_REALTIME, &rt) == 0);
  assert(rt.tv_sec > 1700000000);  // after 2023
  uint64_t n1 = clock_gettime_nsec_np(CLOCK_MONOTONIC);
  uint64_t n2 = clock_gettime_nsec_np(CLOCK_MONOTONIC);
  assert(n2 >= n1 && n1 > 0);
  struct timespec cpu;
  assert(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &cpu) == 0);
  assert(clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &cpu) == 0);
  assert(clock_gettime((clockid_t)999, &cpu) == -1);

  unsigned char buf1[256] = {0}, buf2[256] = {0};
  assert(getentropy(buf1, sizeof buf1) == 0);
  assert(getentropy(buf2, sizeof buf2) == 0);
  assert(memcmp(buf1, buf2, sizeof buf1) != 0);
  assert(getentropy(buf1, 257) == -1);

  assert(timingsafe_bcmp("abc", "abc", 3) == 0);
  assert(timingsafe_bcmp("abc", "abd", 3) != 0);

  void* p = aligned_alloc(64, 128);
  assert(p && ((uintptr_t)p % 64) == 0);
  free(p);

  assert(os_unfair_lock_trylock(&g_lock));
  assert(!os_unfair_lock_trylock(&g_lock));
  os_unfair_lock_unlock(&g_lock);

  pthread_t t[4];
  for (int i = 0; i < 4; ++i) pthread_create(&t[i], NULL, worker, NULL);
  for (int i = 0; i < 4; ++i) pthread_join(t[i], NULL);
  assert(g_counter == 800000);

  // ulock: wait until another thread changes the value, then a timeout.
  pthread_t setter;
  pthread_create(&setter, NULL, ulock_setter, NULL);
  while (__atomic_load_n(&g_flag32, __ATOMIC_SEQ_CST) == 0) {
    __ulock_wait(1, (void*)&g_flag32, 0, 0);
  }
  assert(g_flag32 == 1);
  while (__atomic_load_n(&g_flag64, __ATOMIC_SEQ_CST) == 0) {
    __ulock_wait(5, (void*)&g_flag64, 0, 0);
  }
  assert(g_flag64 == 7);
  pthread_join(setter, NULL);
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  assert(__ulock_wait(1, (void*)&g_flag32, 1, 30000) == -1 && errno == ETIMEDOUT);
  clock_gettime(CLOCK_MONOTONIC, &t1);
  assert((t1.tv_sec - t0.tv_sec) * 1000000000L + (t1.tv_nsec - t0.tv_nsec) >= 25000000L);
  assert(__ulock_wait(1, (void*)&g_flag32, 0, 0) == 0);  // value differs: no wait
  assert(__ulock_wait(99, (void*)&g_flag32, 0, 0) == -1 && errno == EINVAL);
  mach_port_t token = 1;
  assert(task_create_identity_token(mach_task_self(), &token) == KERN_NOT_SUPPORTED &&
         token == MACH_PORT_NULL);

  // utimensat / futimens
  char path[] = "/tmp/ob_compat_XXXXXX";
  int fd = mkstemp(path);
  assert(fd >= 0);
  struct timespec set[2] = {{1000000000, 500000000}, {1100000000, 0}};
  assert(utimensat(AT_FDCWD, path, set, 0) == 0);
  struct stat st;
  assert(stat(path, &st) == 0);
  assert(st.st_atimespec.tv_sec == 1000000000 && st.st_mtimespec.tv_sec == 1100000000);
  struct timespec omit_mtime[2] = {{1200000000, 0}, {0, UTIME_OMIT}};
  assert(futimens(fd, omit_mtime) == 0);
  assert(stat(path, &st) == 0);
  assert(st.st_atimespec.tv_sec == 1200000000 && st.st_mtimespec.tv_sec == 1100000000);
  assert(utimensat(AT_FDCWD, path, NULL, 0) == 0);  // both = now
  assert(stat(path, &st) == 0 && st.st_mtimespec.tv_sec > 1700000000);
  close(fd);
  unlink(path);

  // kIOMainPortDefault must bind to the shim, not a weak libSystem import.
  extern const mach_port_t kIOMainPortDefault;
  assert(kIOMainPortDefault == MACH_PORT_NULL);

  // A generated string constant binds locally and has the framework's value.
  extern const CFStringRef kCVImageBufferTransferFunction_sRGB;
  assert(kCVImageBufferTransferFunction_sRGB != NULL);
  assert(CFStringCompare(kCVImageBufferTransferFunction_sRGB, CFSTR("IEC_sRGB"),
                         0) == kCFCompareEqualTo);

  printf("compat_mac_test: all passed\n");
  return 0;
}
