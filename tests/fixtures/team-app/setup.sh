#!/bin/bash
# shellcheck disable=SC2034 # the suites that source this file read FAKE_APP_CFG

. "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/stub_lib.sh"

fake_app_init() {
  local dir="$1/app-fixture" bin="$1" id=123456 pkcs8
  mkdir -p "$dir"
  openssl genrsa -traditional -out "$dir/key.pem" 2048 2>/dev/null || openssl genrsa -out "$dir/key.pem" 2048 2>/dev/null
  openssl rsa -in "$dir/key.pem" -pubout -out "$dir/pub.pem" 2>/dev/null
  pkcs8="$dir/key8.pem"
  openssl pkcs8 -topk8 -nocrypt -in "$dir/key.pem" -out "$pkcs8"
  FAKE_APP_KEY_FILE="$dir/key.pem"
  FAKE_APP_KEY8_FILE="$pkcs8"
  FAKE_APP_PUB="$dir/pub.pem"
  FAKE_APP_ID="$id"
  export FAKE_APP_PUB FAKE_APP_ID FAKE_APP_KEY_FILE
  printf '#!/bin/bash\nprintf "%%s\\n" %s\n' "$id" | stub_install "$bin" fake-app-id
  printf '#!/bin/bash\nif [ -n "${FAKE_APP_SCAN:-}" ]; then\n  mkdir -p "$FAKE/app"\n  ls -A "$TMPDIR"/team-dispatch.*/ >>"$FAKE/app/scratch.log" 2>/dev/null\nfi\ncat %q\n' "$dir/key.pem" | stub_install "$bin" fake-app-key
  stub_install "$bin" curl <"$(dirname "${BASH_SOURCE[0]}")/fake-curl"
  FAKE_APP_CFG='{"eng_app_id_command":"fake-app-id","eng_app_key_command":"fake-app-key"}'
}

fake_app_requests() { cat "$FAKE/app/requests.log" 2>/dev/null || true; }
fake_app_bodies() { cat "$FAKE/app/bodies.log" 2>/dev/null || true; }
