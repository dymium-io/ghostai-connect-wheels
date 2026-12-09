# shellcheck shell=bash
# What build.sh builds, and from what. Every input is pinned by sha256.
#
# cryptography 49.0.0 and later publish no x86_64 macOS wheel, so a
# hash-locked install has nothing to install on an Intel Mac. build.sh builds
# that one wheel from PyCA's own sdist, with PyCA's own recipe for its other
# macOS wheels: the OpenSSL release PyCA's official wheels of the same version
# link, PyCA's configure flags, and PyCA's hash-locked build constraints
# (build-requirements.txt, copied unchanged from the release tag's commit).
#
# To move to a new cryptography release, change every value below together:
#   CRYPTOGRAPHY_SDIST_SHA256  the sdist PyPI serves for that version
#   PYCA_COMMIT                the commit the release tag points at; copy
#                              .github/requirements/build-requirements.txt
#                              from it over the file next to this one
#   OPENSSL_*                  the release openssl_version_text() reports in
#                              PyCA's official wheel of that version, with its
#                              sha256 from cryptography-linux/openssl-version.sh
#                              in pyca/infra at that release's commit
# Then dispatch build-cryptography-intel-mac.yml on main. It publishes the
# wheel and its attestation as the release cryptography-<version>-macos-x86_64.
# README.md says how a consumer pins and verifies it.
export CRYPTOGRAPHY_VERSION="50.0.2"
export CRYPTOGRAPHY_SDIST_SHA256="7b46165bb56eb4704e2eaaf86f3c940d19154535d9b0ca7d6d590b04060e00d5"
export PYCA_COMMIT="4dda5c7fe4ae71b8925f2551910a0ef959df9c7a"

export OPENSSL_VERSION="openssl-4.0.3"
export OPENSSL_SHA256="325b5c806167c13b40b1ffeadfe0248197c00eccc4cf123ec1e28d2d2fd216d9"
# pyca/infra c1802174fe970ea502862b3a391e2519d8f19b2d, cryptography-linux/openssl-version.sh
# and .github/workflows/build-macos-openssl.yml (the x86_64 matrix entry).
export OPENSSL_BUILD_FLAGS="no-zlib no-shared no-module no-comp no-apps no-docs no-sm2-precomp no-atexit enable-ec_nistp_64_gcc_128"
export OPENSSL_MACOS_CFLAGS="-mmacosx-version-min=10.12 -march=core2"
export OPENSSL_OPENSSLDIR="/usr/local/etc/openssl@3"

export MACOSX_DEPLOYMENT_TARGET="10.12"
export RUST_TOOLCHAIN="1.93.1"
export WHEEL_NAME="cryptography-${CRYPTOGRAPHY_VERSION}-cp39-abi3-macosx_10_12_x86_64.whl"
