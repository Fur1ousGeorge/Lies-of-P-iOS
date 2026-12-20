# Lies of P for iOS

Build a development-signed iOS app from **your own Steam copy of Lies of P for Mac**. The game runs locally on the device. The tools adapt the Mac executable for iOS, provide the desktop APIs it expects, and present the game through UIKit and Metal.

**Experimental · Mac Steam 1.13.1 · Source only**

This unofficial project contains no game executable, artwork, shaders, saves, provisioning profiles or ready-to-install IPA. You need the Mac game and your own Apple signing setup. Keep the generated app and game files private.

[Build and install](#build-and-install) · [Controls](#controls) · [Save safety](#save-safety) · [Security](SECURITY.md)

## What works

- **Krat Combat** has action icons, a drag camera, four separate D-pad arrows and independent highlights. Switch back to Default or connect a gamepad to hide the touch controls.
- **Split Portrait** puts gameplay above a dedicated controller panel with FPS, battery, graphics and save status. Full portrait and landscape are also available.
- **Three graphics presets** use MetalFX Balanced. Choose a preset with the sliders button and relaunch.

| Preset | Long edge | FPS target | Best for |
| --- | ---: | ---: | --- |
| Beauty | 1440 px | 30 | Texture detail and filtering |
| Performance | 1152 px | 60 | Motion clarity |
| Battery Saver | 960 px | 30 | Lower rendering load |

The development version reached gameplay on an A20 Pro device. A short, stationary scene approached 60 FPS in Performance. Heat, combat and asset streaming can change the result substantially. The full campaign, other devices and sustained performance remain unverified. The public build scripts have been tested separately from the original device run.

## Build and install

### 1. Check your setup

Use an Apple silicon Mac with full Xcode and the iOS SDK selected, Python 3.9 or newer, and XcodeGen for automatic provisioning. Local builds were checked with Xcode 27.3. Use a trusted, paired iOS device with Developer Mode enabled. The deployment target is iOS 17. Hardware compatibility depends on available memory and GPU features.

Allow **at least 70 GB free on the device** and room for a local copy of the game on the Mac. Use an APFS working directory on the same volume as the game for efficient cloning. A different volume can require a full extra copy.

Start with an unmodified Steam installation. The project checks a specific file inventory. A different game build, language pack or extra files may fail validation. Keep your original installation separate from this checkout.

```sh
git clone https://github.com/Fur1ousGeorge/Lies-of-P-iOS.git
cd Lies-of-P-iOS
export GAME="$HOME/Library/Application Support/Steam/steamapps/common/Lies of P/LiesofP.app"
python3 verify.py --check source
```

Adjust GAME to your actual app path. In Steam, use **Manage → Browse local files**. If the check fails, confirm the edition and version and verify the installation in Steam. Do not disable the inventory check.

### 2. Configure signing

Use a unique, stable bundle ID. Find the hardware identifier in Xcode under **Window → Devices and Simulators**. Replace the examples below in your terminal. Never commit these values.

```sh
export BID="com.example.my-lop-build"
export TEAM="YOUR_TEAM_ID"
export UDID="YOUR_HARDWARE_UDID"
python3 verify.py --check provision
```

Sign in to Xcode with an Apple Developer team that supports **Increased Memory Limit** and **Extended Virtual Addressing**. The next command asks Xcode to register the App ID and device if necessary. Skip it if you already have a matching iOS development profile at `build/profiles/$BID.mobileprovision` with a signing certificate in your keychain.

```sh
bash src/tools/make_profile.sh
```

### 3. Prepare and sign locally

```sh
./prepare.sh
./build.sh
python3 verify.py
```

Preparation creates a separate copy of the content and adjusts the Metal library platform marker. Verification reads the full local content, so it can take several minutes. The build signs the executable and libraries with your identity. Optional `./pack.sh` writes a private IPA under `build/`. It contains proprietary code and your provisioning profile. **Do not upload it.**

### 4. Install, then transfer the content

Keep the device unlocked and connected, preferably by cable. Leave the app closed until the transfer finishes.

```sh
./install.sh
python3 transfer.py --dry-run
python3 transfer.py --apply
python3 transfer.py --verify
```

The app and the roughly 64 GB content directory are installed separately. Run the apply command again if interrupted. It skips files that already have the expected size. The on-device check compares filenames and sizes and cannot detect same-length corruption. The first launch may spend time compiling shaders.

**Updating** — Back up progress before changing builds. Reinstall with the same bundle ID and team. Deleting the app can erase saves and the content directory. A development profile must be renewed when it expires.

## Controls

Tap the right-edge sliders to switch layouts, select a preset, or enable Split Portrait. Full portrait offers separate scene zoom and interface size settings. Start the app in the intended orientation for the correct interface scale.

| Action | Krat Combat |
| --- | --- |
| Move and look | Left stick, drag open space on the right |
| Lock on | Reticle (R3) |
| Attack and charged attack | Sword (RB), hold Heavy (RT) |
| Guard and Fable Arts | Shield (LB), Y or LB + Y |
| Dodge, sprint and jump | Tap B, hold B, or slide up while sprinting |
| Legion Arm | LT |
| Interact or use the selected belt item | A or X |
| Cycle belts, switch arm or weapon | D-pad up/down, left or right |

## Save safety

Local play is the default. The optional iCloud Drive integration works with a **private** folder named **Lies of P Sync**. It is separate from Steam Cloud. Keep independent backups and use one device at a time.

The included Mac helper runs manually. With the game closed, `python3 lop-mac-sync.py --status` previews what would happen. Only run `python3 lop-mac-sync.py --sync` after reviewing the decision and backing up both sides. It can publish or replace progress. The helper expects an existing Mac save with both account files and both character files for slot 1.

After the Mac snapshot has uploaded, choose **sliders → iCloud saves → Select Folder** on iOS and pick that private folder. The picker expects a complete backup. An empty folder cannot establish a new history. Existing, different progress can block first pairing. If sync reports a conflict, preserve both sets. Wait for upload confirmation before switching devices. A folder match alone does not establish a remote upload.

## Development

`bash tests/check.sh` exercises layout, presets, folder grants, and synthetic save histories. `bash tests/check-gptk.sh` tests the MetalFX framing pass on a Mac GPU. The UIKit tests under `tests/` include simulator instructions. The build uses the included Apple metal-cpp headers. No separate GPTK installation is required.

## Credits

Based on [Ross Fisher’s macOS-on-iOS](https://github.com/zorrobyte/macos-on-ios-public/tree/c2562a333d4de4c08da4ceb4a4f1485bddb84e04). [CyPort](https://github.com/Thijs2004/CyPort) inspired the approach to local conversion and separate content transfer. See [third-party notices](NOTICE.md).

This independent project has no affiliation with NEOWIZ, ROUND8 Studio, Valve or Apple. All game content belongs to its respective owners.
