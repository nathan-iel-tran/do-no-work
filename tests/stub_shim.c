#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

static int self_path(char *buf, size_t size) {
#ifdef __APPLE__
  uint32_t n = (uint32_t)size;
  return _NSGetExecutablePath(buf, &n) == 0 ? 0 : -1;
#else
  ssize_t n = readlink("/proc/self/exe", buf, size - 1);
  if (n < 0) return -1;
  buf[n] = '\0';
  return 0;
#endif
}

int main(int argc, char **argv) {
  char exe[PATH_MAX];
  char body[PATH_MAX * 2];
  if (self_path(exe, sizeof exe) != 0) {
    fprintf(stderr, "stub shim: cannot resolve own path\n");
    return 127;
  }
  char *slash = strrchr(exe, '/');
  const char *dir = ".";
  const char *base = exe;
  if (slash) {
    *slash = '\0';
    dir = exe;
    base = slash + 1;
  }
  if (snprintf(body, sizeof body, "%s/.stub/%s", dir, base) >= (int)sizeof body) {
    fprintf(stderr, "stub shim: path too long\n");
    return 127;
  }
  char **args = calloc((size_t)argc + 2, sizeof *args);
  if (!args) return 127;
  args[0] = "/bin/bash";
  args[1] = body;
  for (int i = 1; i < argc; i++) args[i + 1] = argv[i];
  execv("/bin/bash", args);
  perror("stub shim: exec /bin/bash");
  return 127;
}
