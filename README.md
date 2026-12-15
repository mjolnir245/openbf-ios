# OpenBF Mobile for iPhone

Build an unofficial iPhone version of [OpenBF](https://github.com/sprucey149/openbf) on an Apple silicon Mac using your own licensed PC copy of **Star Wars Battlefront II (2005)**. Includes touch controls, controller support, Metal rendering and optional local multiplayer. There are no game files or ready-to-install apps here.

**Experimental source preview.** Clean builds succeeded for the simulator and an unsigned iPhone target. Simulator installation and control tests timed out, so live play on this build remains unverified. See the [test results](AUDIT.md#build-verification) before starting.

Download the source with **Code → Download ZIP**, extract it to a writable folder on your Mac and keep it separate from your game installation. If you report a problem, include your Xcode and iOS versions and the first error message. Remove personal paths and identifiers. Never attach game files or built apps.

**Only want to play on Mac?** Follow the [upstream Mac instructions](https://github.com/sprucey149/openbf#readme). The iPhone steps below use a specific older version of OpenBF.

## 1. Prepare your copy

1. Install the classic 2005 PC game normally. If needed, bring your installed folder to your Mac. Look for `GameData/Data/_LVL_PC` inside it. The 2017 edition and Classic Collection are incompatible.
2. Download **openbf-macos-arm64.tar.gz** from [OpenBF v0.1.0](https://github.com/sprucey149/openbf/releases/tag/v0.1.0). See [release verification](https://github.com/sprucey149/openbf/blob/v0.1.0/docs/release-signing.md) and [installation](https://github.com/sprucey149/openbf/blob/v0.1.0/docs/install.md). Keep this version for the import.
3. In **OpenBF → Setup**, select Battlefront II PC only. Choose the folder containing `GameData`, keep default audio restoration enabled, and click **Build game**. Check that you can play on the Mac.
4. Locate **openbf_data/game/openbf.pak** in the launcher's output folder. Keep this desktop archive in place. The setup script reads it through a local link.

## 2. Set up the iPhone project

Use an Apple silicon Mac with Xcode 27 or newer, the iOS SDK, Python 3.9 or newer and an iPhone running iOS 17 or later. Launch Xcode once to finish installation. Select it in **Settings → Locations → Command Line Tools**. Allow plenty of working space for the desktop archive, Rust, Xcode and a separate mobile copy. Aim for 20 GB free after installing Xcode and the game.

Install XcodeGen, CMake, zstd and FFmpeg with the libopus encoder. With [Homebrew](https://brew.sh) you can run

```sh
brew install xcodegen cmake zstd ffmpeg
```

Open Terminal in the folder containing this README and run

```sh
bash Setup.command
```

Choose the **desktop** `openbf.pak` in Finder. Alternatively, type `bash Setup.command ` with a trailing space, drag the file into Terminal and press Return.

The first run downloads pinned OpenBF source, applies the iOS patch, converts the music locally, installs Rust 1.100.0 inside this folder and fetches locked dependencies. It then generates **OpenBF-iOS.xcodeproj**. Leave Terminal open until all four steps finish. The script does not request your Apple ID or upload your game.

## 3. Run

1. Open **OpenBF-iOS.xcodeproj** and select the **Battlefront** scheme.
2. For a simulator, select an installed iPhone simulator and press **⌘R**. For a real phone, connect and unlock it, trust the Mac, and enable Developer Mode if prompted.
3. For a real phone, sign in through Xcode Settings → Accounts. Select the **Battlefront** app target → **Signing & Capabilities**, keep automatic signing enabled, and choose your own team. Select your phone and press **⌘R**. The first Rust build can take several minutes.
4. Launch a local match before trying multiplayer. Game data is embedded in your private build. You can disconnect the phone after installation. Development signing may require periodic reinstallation through Xcode.

Use the same build on every phone for **Nearby**. Only play with trusted people on a trusted network. Nearby sends controls and player views over unauthenticated, unencrypted local TCP. Allow Local Network access only if using it. Never expose the service to the internet.

## If something goes wrong

- **Missing or incompatible archive** — Use v0.1.0 with Battlefront II alone and default restored music. A mobile archive, Windows executable or installer will not work. Rerun setup after moving or rebuilding the desktop file.
- **No libopus encoder** — Run `ffmpeg -hide_banner -encoders | grep libopus`. Install an FFmpeg build with libopus and make sure it is first on your PATH.
- **Interrupted setup** — Rerun the same command. If the engine revision check fails, save any edits and move `.build/OpenBF` aside before retrying.
- **Signing or updates** — Setup makes a random app ID in `.build/device.xcconfig` once. Keep that file and the same team for updates to preserve access to saves. Regenerating the project can reset the Xcode team selection. Choose it again or add `DEVELOPMENT_TEAM = YOUR_TEAM_ID` in that local file. Do not uninstall to fix signing.
- **Controls** — Select the **ControlTests** scheme with an iPhone simulator and press **⌘U** to run the input tests.

## Keep your build private

Never share the working directory, generated apps, converted data, signing settings, or screenshots containing private information. Even a ZIP of this folder can include hidden build products. Use the [source audit](AUDIT.md) before sharing changes.

This is an independent fan project, unaffiliated with and unendorsed by Lucasfilm, Disney, LucasArts, EA, Pandemic Studios or the OpenBF maintainers. Names identify compatibility. Rights to the game and trademarks remain with their owners. Use only content you have permission to use.

OpenBF is distributed under its [MIT license](OpenBF-LICENSE.txt). See the [dependency notices](Scripts/THIRD_PARTY_LICENSES.txt) and [audio notices](Scripts/Opus-Licenses.txt). No separate license has been selected for the original mobile code.
