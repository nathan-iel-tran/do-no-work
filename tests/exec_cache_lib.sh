#!/bin/bash

fx_cache_dir() { printf '%s' "${FX_CACHE_DIR:-${TMP:?fx_install needs TMP or FX_CACHE_DIR}/.fxcache}"; }

fx_hash() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi
}

fx_install() {
  local src="$1" dest="$2" dir h cached tmp
  [ ! -d "$dest" ] || dest="$dest/$(basename "$src")"
  dir="$(fx_cache_dir)"
  mkdir -p "$dir"
  read -r h _ < <(fx_hash "$src")
  cached="$dir/$h"
  if [ ! -e "$cached" ]; then
    tmp="$(mktemp "$dir/new.XXXXXX")"
    cat "$src" >"$tmp"
    chmod 555 "$tmp"
    ln "$tmp" "$cached" 2>/dev/null || true
    rm -f "$tmp"
  fi
  rm -f "$dest"
  ln "$cached" "$dest" 2>/dev/null || ln -s "$cached" "$dest" 2>/dev/null || { cat "$cached" >"$dest" && chmod 755 "$dest"; }
}

fx_write() {
  local dest="$1" dir tmp
  dir="$(fx_cache_dir)"
  mkdir -p "$dir"
  tmp="$(mktemp "$dir/in.XXXXXX")"
  cat >"$tmp"
  fx_install "$tmp" "$dest"
  rm -f "$tmp"
}

fx_unshare() {
  local f="$1" tmp
  tmp="$(mktemp "$f.XXXXXX")"
  cat "$f" >"$tmp"
  chmod 755 "$tmp"
  mv -f "$tmp" "$f"
}
