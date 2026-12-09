#!/usr/bin/env bash
# Build PyCA cryptography's x86_64 macOS wheel from PyCA's sdist.
#
#   build/build.sh <output-dir>
#
# Run it on an x86_64 macOS host with an x86_64 Python 3.9 or later as
# $PYTHON (default python3) and rustup on PATH. Every input is pinned in
# pins.sh: the sdist (sha256, and it must be the file PyPI serves), OpenSSL
# (sha256), the Rust toolchain, and the build tools (build-requirements.txt,
# installed with --require-hashes). Cargo builds with --locked against the
# sdist's Cargo.lock. Nothing is installed or built without a hash.
#
# The wheel links OpenSSL statically and carries a CycloneDX SBOM for it next
# to maturin's own, as PyCA's official wheels do. The script refuses a wheel
# that is not x86_64, targets a newer macOS than MACOSX_DEPLOYMENT_TARGET, or
# links anything outside the system libraries.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source-path=SCRIPTDIR source=pins.sh
source "$here/pins.sh"

out=${1:?usage: build.sh <output-dir>}
PYTHON=${PYTHON:-python3}
work=${WORK_DIR:-$(mktemp -d)}
mkdir -p "$out" "$work"
out=$(cd "$out" && pwd)

die() { echo "build.sh: $*" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || die "run on macOS, not $(uname -s)"
machine=$("$PYTHON" -c 'import platform; print(platform.machine())')
[ "$machine" = x86_64 ] || die "\$PYTHON must be an x86_64 interpreter, $PYTHON is $machine"

echo "== cryptography ${CRYPTOGRAPHY_VERSION} sdist"
url=$("$PYTHON" - <<'EOF'
import json, os, sys, urllib.request
version, pinned = os.environ["CRYPTOGRAPHY_VERSION"], os.environ["CRYPTOGRAPHY_SDIST_SHA256"]
with urllib.request.urlopen(f"https://pypi.org/pypi/cryptography/{version}/json", timeout=30) as r:
    sdists = [u for u in json.load(r)["urls"] if u["packagetype"] == "sdist"]
if len(sdists) != 1:
    sys.exit(f"PyPI lists {len(sdists)} sdists for cryptography {version}")
if sdists[0]["digests"]["sha256"] != pinned:
    sys.exit(f"PyPI serves the sdist as {sdists[0]['digests']['sha256']}, pins.sh pins {pinned}")
print(sdists[0]["url"])
EOF
)
curl -fsSLo "$work/cryptography.tar.gz" "$url"
shasum -a 256 -c <<< "$CRYPTOGRAPHY_SDIST_SHA256 *$work/cryptography.tar.gz"

echo "== ${OPENSSL_VERSION}, static, x86_64"
curl -fsSLo "$work/openssl.tar.gz" \
  "https://github.com/openssl/openssl/releases/download/${OPENSSL_VERSION}/${OPENSSL_VERSION}.tar.gz"
shasum -a 256 -c <<< "$OPENSSL_SHA256 *$work/openssl.tar.gz"
rm -rf "$work/openssl-src" "$work/openssl"
mkdir "$work/openssl-src"
tar zxf "$work/openssl.tar.gz" -C "$work/openssl-src" --strip-components 1
(
  cd "$work/openssl-src"
  # shellcheck disable=SC2086 # the flag lists are word lists
  perl ./Configure --prefix="$work/openssl" --openssldir="$OPENSSL_OPENSSLDIR" \
    darwin64-x86_64-cc $OPENSSL_BUILD_FLAGS $OPENSSL_MACOS_CFLAGS
  make -j"$(sysctl -n hw.logicalcpu)"
  make install_sw
)

"$PYTHON" - "$work/openssl/sbom.json" <<'EOF'
import json, os, sys
name, version = os.environ["OPENSSL_VERSION"].split("-", 1)
url = f"https://github.com/openssl/openssl/releases/download/{name}-{version}/{name}-{version}.tar.gz"
component = {
    "type": "library",
    "bom-ref": f"pkg:generic/openssl@{version}",
    "name": "openssl",
    "version": version,
    "purl": f"pkg:generic/openssl@{version}?download_url={url}",
    "hashes": [{"alg": "SHA-256", "content": os.environ["OPENSSL_SHA256"]}],
    "licenses": [{"license": {"id": "Apache-2.0"}}],
    "properties": [
        {"name": "build:flags", "value": os.environ["OPENSSL_BUILD_FLAGS"]},
        {"name": "build:cflags", "value": os.environ["OPENSSL_MACOS_CFLAGS"]},
        {"name": "build:linkage", "value": "static"},
    ],
}
bom = {"bomFormat": "CycloneDX", "specVersion": "1.6", "version": 1, "components": [component]}
open(sys.argv[1], "w", encoding="utf-8").write(json.dumps(bom, indent=2) + "\n")
EOF

echo "== Rust ${RUST_TOOLCHAIN} and the hash-locked build tools"
rustup toolchain install "$RUST_TOOLCHAIN" --profile minimal --target x86_64-apple-darwin
export RUSTUP_TOOLCHAIN="$RUST_TOOLCHAIN"
rustc --version
"$PYTHON" -m venv "$work/tools"
"$work/tools/bin/python" -m pip install --require-hashes --only-binary :all: \
  -r "$here/build-requirements.txt"

echo "== the wheel"
rm -rf "$work/wheelhouse"
# No build isolation: the build backend is the hash-locked maturin in the tools
# venv, not whatever PyPI serves at build time.
PATH="$work/tools/bin:$PATH" OPENSSL_DIR="$work/openssl" OPENSSL_STATIC=1 \
  ARCHFLAGS="-arch x86_64" CARGO_BUILD_TARGET=x86_64-apple-darwin \
  "$work/tools/bin/python" -m pip wheel --no-build-isolation --no-deps \
  --config-settings=build-args="--features=pyo3/abi3-py39 --sbom-include=$work/openssl/sbom.json" \
  -w "$work/wheelhouse" "$work/cryptography.tar.gz"

wheel="$work/wheelhouse/$WHEEL_NAME"
[ -f "$wheel" ] || die "expected $WHEEL_NAME, built: $(ls "$work/wheelhouse")"

echo "== check the wheel"
rm -rf "$work/unpacked"
mkdir "$work/unpacked"
(cd "$work/unpacked" && unzip -q "$wheel")
so="$work/unpacked/cryptography/hazmat/bindings/_rust.abi3.so"
[ "$(lipo -archs "$so")" = x86_64 ] || die "_rust.abi3.so is $(lipo -archs "$so"), not x86_64"
# Targets before 10.14 get LC_VERSION_MIN_MACOSX, later ones LC_BUILD_VERSION.
minos=$(otool -l "$so" | awk '/LC_VERSION_MIN_MACOSX|LC_BUILD_VERSION/ {b=1}
  b && ($1 == "version" || $1 == "minos") {print $2; exit}')
[ "$minos" = "$MACOSX_DEPLOYMENT_TARGET" ] || die "_rust.abi3.so targets macOS $minos, not $MACOSX_DEPLOYMENT_TARGET"
linked=$(otool -L "$so" | tail -n +2 | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/Library/|@rpath/cryptography)' || true)
[ -z "$linked" ] || die "_rust.abi3.so links outside the system libraries: $linked"
sboms=("$work/unpacked/cryptography-${CRYPTOGRAPHY_VERSION}.dist-info/sboms/"*)
[ -e "${sboms[0]}" ] || die "the wheel carries no SBOM"

# Loading it is the check that matters: dyld refuses a malformed image that
# every static check above accepts. The tools venv already holds cffi, which
# cryptography imports at run time, installed by hash.
"$work/tools/bin/python" -m pip install --no-deps --no-index "$wheel"
"$work/tools/bin/python" - <<'EOF'
import os, sys
import cryptography
from cryptography.hazmat.backends.openssl.backend import backend
version = backend.openssl_version_text()
want = os.environ["OPENSSL_VERSION"].replace("openssl-", "OpenSSL ") + " "
if cryptography.__version__ != os.environ["CRYPTOGRAPHY_VERSION"] or not version.startswith(want):
    sys.exit(f"loaded cryptography {cryptography.__version__} with {version}")
print(f"OK: cryptography {cryptography.__version__}, {version}")
EOF

cp "$wheel" "$out/"
(cd "$out" && shasum -a 256 "$WHEEL_NAME" | tee "$WHEEL_NAME.sha256")
