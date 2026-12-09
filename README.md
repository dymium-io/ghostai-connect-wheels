# PyCA cryptography wheels for Intel Macs

This repository builds one thing: the x86_64 macOS (Intel Mac) wheel of
[PyCA `cryptography`](https://github.com/pyca/cryptography), for releases
where PyCA publishes none. It holds a build script, its pins and one workflow,
and nothing else.

PyCA stopped publishing x86_64 macOS wheels at `cryptography` 49.0.0. The
releases that fix GHSA-g6cj-pr64-35w5 (fixed in 50.0.0), GHSA-jwv3-5hgf-82ww
and GHSA-m2h6-j472-rp4c (both fixed in 49.0.0) therefore have no wheel for
Intel Macs, and a hash-locked install (`pip install --require-hashes
--only-binary :all:`) has nothing to install there. The last wheels that run
on Intel Macs, 48.0.0 and 48.0.1, are affected by all three.

## What is built, and from what

| Input | Pinned in | How |
|---|---|---|
| `cryptography` sdist | `build/pins.sh` | sha256, and it must be the file PyPI serves for that version |
| PyCA's provenance of that sdist | `verify-sdist` job | its PEP 740 attestation must verify as published by `pyca/cryptography` |
| OpenSSL | `build/pins.sh` | sha256 of the release PyCA's own wheels of that version link, with PyCA's configure flags |
| Rust toolchain | `build/pins.sh` | exact version; cargo builds `--locked` against the sdist's `Cargo.lock` |
| Build tools (maturin and others) | `build/build-requirements.txt` | copied unchanged from PyCA's release commit, installed `--require-hashes` |
| sdist verification tools | `build/verify-requirements.txt` | installed `--require-hashes` |

The wheel links OpenSSL statically and carries a CycloneDX SBOM for it next to
maturin's own SBOM of the Rust crates, as PyCA's official wheels do.
`build/build.sh` refuses a wheel that is not x86_64, that targets a newer macOS
than `MACOSX_DEPLOYMENT_TARGET`, that links anything outside the system
libraries, that carries no SBOM, or that does not load with the pinned versions.

## How a release is made

`.github/workflows/build-cryptography-intel-mac.yml`, dispatched by hand on
`main`:

1. **verify-sdist** (`ubuntu-latest`): refuses any ref but `main`, downloads
   the sdist, checks its sha256 against `build/pins.sh`, and verifies PyCA's
   PEP 740 attestation on those bytes.
2. **build** (GitHub-hosted `macos-15-intel`): builds the wheel with
   `build/build.sh`, runs PyCA's own test suite against it on Python 3.10, and
   imports it on 3.11, 3.12 and 3.13.
3. **publish** (`ubuntu-latest`): refuses to replace a release that already
   exists, mints a GitHub artifact attestation (SLSA build provenance) for the
   wheel, and publishes it with its `.sha256` as the release
   `cryptography-<version>-macos-x86_64`.

Only `publish` can write anything. The workflow takes no inputs: what it
builds is what the reviewed pins say. One run takes about 10 minutes.

## Verifying a wheel

```bash
gh attestation verify cryptography-<version>-cp39-abi3-macosx_10_12_x86_64.whl \
  --repo dymium-io/ghostai-connect-wheels \
  --signer-workflow dymium-io/ghostai-connect-wheels/.github/workflows/build-cryptography-intel-mac.yml \
  --source-ref refs/heads/main --deny-self-hosted-runners
```

The build is not byte-for-byte reproducible, so a consumer pins the published
file's sha256 (from its release, or the `.sha256` asset) and accepts it only
with this attestation. It can also pin the commit of this repository that
built the wheel, which the attestation records as its source digest, and pass
it as `--source-digest <commit>`.

## Moving to a new cryptography release

Change every value in `build/pins.sh` together, as its header describes, and
copy `.github/requirements/build-requirements.txt` from PyCA's release commit
over `build/build-requirements.txt`. Then merge to `main` and dispatch the
workflow:

```bash
gh workflow run build-cryptography-intel-mac.yml --ref main
```

## Licenses

The build scripts, pins and workflow in this repository are under the
[Apache License, Version 2.0](LICENSE). The wheels are PyCA's `cryptography`,
under PyCA's licenses (Apache-2.0 OR BSD-3-Clause), and each wheel carries
PyCA's license files. [NOTICE](NOTICE) lists the third-party software each
wheel contains and its license.
