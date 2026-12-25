# Cortex build repair

This revision changes only build configuration, dependency setup, and documentation. This package additionally bundles the actual pinned Zed source supplied by the user, with the Cortex patch applied. All Cortex application source, branding and icon assets are unchanged from the rebrand source package.

## Windows: automatic build

1. Extract the complete source ZIP into a new folder.
2. Open the inner folder containing Cargo.toml.
3. Double-click **Build-Cortex.cmd**. It starts the PowerShell build helper and pauses at the end so errors stay visible.

Or run this in PowerShell from the source folder:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-Cortex.ps1
```

The bundled vendor/zed directory already contains **the exact GPUI/Zed commit used by Gravecord**, b5cd310b3b54dfc659fcc06453e6358843dfe216, as downloaded from the official Zed GitHub repository. The script verifies its pinned revision marker, required Cargo manifests, and previously applied Cortex patch. If you later remove the vendor directory, it can re-fetch the same pinned commit using a shallow Git fetch or the official source ZIP. It then builds cortex with the existing pinned Cargo.lock. Existing incomplete or mismatched vendor folders are not overwritten.

GPUI is now included; internet access is still required for uncached Cargo crates and Git dependencies. An offline build can only work when all dependencies are already available. Installed prerequisites are Git, Rust through rustup, MSVC C++ Build Tools with Windows SDK, CMake, NASM and LLVM (libclang).

Optional PowerShell parameters:

- **-PrepareOnly**: only fetch, patch and verify GPUI.
- **-ZedArchive "C:\path\to\zed-b5cd310b3b54dfc659fcc06453e6358843dfe216.zip"**: use a local official source archive instead of fetching.
- **-Offline**: do not download; use a verified vendor checkout/local archive and Cargo cache.
- **-Run**: launch the resulting executable only after a successful build.

The script verifies the Git pin with git rev-parse HEAD. For an official source ZIP it checks the pinned top-level directory, required files and patch applicability; it does not claim a cryptographic verification of a manually supplied ZIP.

## Build output

After successful compilation, the executable is target\release\cortex.exe. Keep the extracted source folder's app\assets available alongside the build as described in README.md.

Cortex is now the default workspace member and default-run target, so plain cargo run --release selects Cortex rather than asking which binary to run.

The Rust toolchain configuration uses a platform-neutral 1.100.1 version pin, which was verified installed on this Windows host. The previous pin included an OS/target tuple in the channel field and failed with the installed rustup. Linux packaging/CI version extraction was updated to match the new pin. No dependency versions were unpinned or replaced.

## Verification and current blocker

- Rust and Cargo 1.100.1 ran successfully with the corrected rust-toolchain.toml.
- Cargo metadata --offline --no-deps identified Cortex as both the only default workspace member and default binary.
- The exact Zed SHA and patch were checked against the original Gravecord source; no other Zed revision was substituted.
- Bootstrap script parsing, extraction, patch verification, and repeat execution were tested with an isolated synthetic archive fixture in Windows PowerShell 5.1 and PowerShell 7. This does not validate the real Zed source or compile the real application.
- Real Zed archive integrity test passed; the archive contains GPUI 0.2.2, GPUI platform and Windows manifests. The official pinned archive's top-level directory matched the required revision. The exact Cortex patch applied cleanly and a reverse-check verified every hunk.
- Re-running the real bootstrap with -PrepareOnly -Offline confirmed that the actual patch was already applied.
- Cargo metadata confirmed the main default binary. Full release compilation got past the previous missing-GPUI problem.
- Offline release compilation stopped at the uncached crates.io package icu_segmenter. Online release compilation then reached the Git dependency zed-scap, but the restricted workspace could not create its cache directory under the user's .cargo directory (access denied). These dependencies are not replaced or skipped.
- No compiled Windows EXE has been produced. Use the build script from a normal terminal on an internet-enabled computer to let Cargo retrieve the remaining pinned dependencies.
