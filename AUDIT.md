# Source and distribution review

## What goes into Git

This repository starts with the iPhone app source, input and UI tests, build configuration, a two-panel SVG icon, local conversion scripts, a text patch and notices. The original project folder, handoff archive and their histories are excluded. Do not import the original working directory.

The baseline is [OpenBF v0.1.0](https://github.com/sprucey149/openbf/tree/144d32fb7f2d7eeb9bb1f7d3577ab4a80421574f). The patch touches 43 files, limited to Rust, WGSL, Cargo manifests and the lockfile. It reproduces the modified engine from the developer kit. The desktop gameplay JSON tables, branding, asset directories and launcher binaries are absent from this repository. The engine script checks both the upstream commit and patched Git tree. Review and update both values if changing the engine patch. The patch contains OpenBF context covered by the included MIT notice.

Setup fetches OpenBF from GitHub and rustup 1.29.3 from the Rust distribution server. It checks the installer SHA-256, installs the pinned compiler and uses Cargo's lockfile. Builds use frozen dependencies. FFmpeg and zstd run locally. The Python converter reads an archive made by the user and writes a separate mobile pack. No game downloader, executable patcher, account credentials or signing profile is included. Only use trusted local input.

The private build has a different risk profile. It includes game content, including audio, and can include provisioning information. The source link, Rust cache, generated archive, app ID and local signing overrides live under `.build/`. Xcode can also write products and signing choices to DerivedData and the generated project. Keep all of them off Git, issue attachments, release assets and public build systems.

## Checks before sharing

In a trusted Git checkout, review the hook before enabling it. Git does not enable this hook in new clones automatically.

```sh
chmod +x hooks/pre-commit
git config --local core.hooksPath hooks
git status --short
git diff --cached --stat
git diff --cached --check
python3 Scripts/audit.py --history
git log --all --format='%h %an <%ae> %s'
git remote -v
```

The hook reads the Git index, including forced additions. The history option also checks trees reachable from all refs. It checks an explicit path list, file types, size, UTF-8 text, binary markers, common credential formats, signing settings, local paths and patch destinations. Review the full diff yourself, especially text, identifiers, license notices, assets and embedded payloads. The scanner cannot establish authorship, detect every secret or validate copyright. It does not check commit messages or authors, ignored files, external links, release uploads or unreachable objects. Avoid uploading a folder ZIP or a copy of the Git directory.

## Review record

- Compared the mobile engine against the pinned Git checkout. Reapplying the patch reproduced the kit engine directory with no file differences. Checked the mobile Swift sources against the working copy before changing the launch label.
- Checked the resolved iOS dependency graph against the supplied notices. Added 37 supplemental dependency entries, including iOS framework bindings and build tools. Preserved the separate Ogg and Opus notices. The broader desktop notices cover additional packages. A future binary release would need its own review.
- Tested the hook in an isolated repository. A forced archive path, binary content in a Swift file and a sample signing team setting all blocked the commit. Tested rejection of a missing archive and a truncated file.
- Inspected local networking. Nearby uses unencrypted TCP and Bonjour, has no peer authentication and exchanges player inputs and JPEG views. Keep sessions on trusted local networks.

## Build verification

- Built the unsigned arm64 iPhone target and the arm64 simulator target with Xcode 27.2. Ran setup with an empty cache using an existing, privately generated OpenBF v0.1.0 desktop archive.
- Compared the rebuilt pack with a local iPhone reference. All 29,738 entries matched after accounting for randomized Ogg stream serial numbers and their checksums.
- Ran the Mac engine with both archives for 600 steps per scenario. The traces matched for Conquest on Mos Eisley, Hoth and Endor, Hero Assault on Mos Eisley and Space Assault on Space Hoth. An offscreen Mos Eisley frame also matched byte for byte.
- Simulator installation timed out twice, including after a restart. The control test runner also timed out. These checks leave live iPhone gameplay, signing, touch controls and multiplayer unverified for this checkout.

Review the terms of your game edition. This audit covers the source package only. It cannot establish rights to distribute any game content.
