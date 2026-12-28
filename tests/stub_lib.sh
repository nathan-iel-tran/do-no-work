#!/bin/bash

STUB_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STUB_SHIM_BIN="${STUB_SHIM_BIN:-}"

stub_build_shim() {
  local out="$1" cc
  cc="$(command -v cc || command -v gcc || command -v clang || true)"
  if [ -z "$cc" ]; then
    echo "stub_lib: no C compiler (cc, gcc or clang) on PATH; test stubs need one" >&2
    exit 1
  fi
  if ! "$cc" -O1 -o "$out" "$STUB_LIB_DIR/stub_shim.c"; then
    echo "stub_lib: compiling stub_shim.c failed" >&2
    exit 1
  fi
}

stub_install() {
  local dir="$1" name="$2" shim
  mkdir -p "$dir/.stub"
  cat >"$dir/.stub/$name"
  if [ -z "$STUB_SHIM_BIN" ] || [ ! -x "$STUB_SHIM_BIN" ]; then
    shim="$dir/.stub/.shim.$$"
    stub_build_shim "$shim"
    STUB_SHIM_BIN="$shim"
  fi
  rm -f "$dir/$name"
  # A hard link is not scanned by macOS Gatekeeper on first run; a fresh copy costs about 100 ms (syspolicyd). ln fails across devices, so copy then.
  if ! ln "$STUB_SHIM_BIN" "$dir/$name" 2>/dev/null; then
    cp "$STUB_SHIM_BIN" "$dir/$name"
    chmod 755 "$dir/$name"
  fi
}
