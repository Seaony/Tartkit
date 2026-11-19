<div align="center">

<!-- source-only -->
<img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="112" alt="Tartkit">
<!-- /source-only -->
<!-- public-only <img src="docs/assets/icon-512.png" width="112" alt="Tartkit"> -->

# Tartkit

Manage local macOS and Linux virtual machines from your Mac's menu bar. Tartkit uses the Tart command-line tool and shows the machines you already have in its storage directory.

**Apple silicon · macOS 26 or later**

[Releases](https://github.com/Seaony/Tartkit/releases) · **English** · [简体中文](README.zh-CN.md)

</div>

## Quick start

1. When the first DMG is available, download it, open it and drag Tartkit to Applications. [Releases](https://github.com/Seaony/Tartkit/releases)
2. Install Tart if it isn't already on your Mac. If Tartkit doesn't find an existing installation, set the executable path under **Settings › General**. [Tart installation guide](https://tart.run/quick-start/)
3. Open Tartkit and click its menu bar icon. Choose an existing machine or click **+** to choose a system and set up a new machine.

## Virtual machine sources

| Source | Options |
| --- | --- |
| Preinstalled macOS | Golden Gate, Tahoe, Sequoia and Sonoma |
| Fresh macOS installation | Official restore images, a local IPSW file or an IPSW download URL |
| Linux | Ubuntu 24.04 and 22.04, Debian and Fedora, or a blank VM for an ARM64 installation ISO |
| Custom image | Clone an image from an OCI registry |

The system picker disables macOS versions that require a newer host.

## Managing machines

- See status in the menu bar, start and stop machines, and open SSH or Screen Sharing for guests configured to accept those connections.
- Open a machine’s **Settings** from the management window to change its CPU, memory, display, networking, shared directories and attached disks. Stop the machine before changing its hardware. Use **Start with Temporary Settings…** to apply changes for a single launch.
- Make a snapshot before changing a machine and restore it later. Export and import `.tvm` archives, and pull and push images through an OCI registry.
- Inspect the image cache, choose a storage location and read per-machine launch logs.

Tartkit supports light and dark appearance, English and Simplified Chinese, and launch at login.

Use **Settings › General** to control automatic updates. Open **Settings › About** to check for updates or reveal the diagnostic logs in Finder.

## Local data

Tartkit saves virtual machine settings and diagnostic logs on your Mac. First-boot passwords you choose to save go into the macOS Keychain.

<!-- source-only -->
## Build from source

Use Xcode with Swift 6.2 or later and install XcodeGen. Run these commands from the Tartkit source directory.

```sh
make build
make test
```
<!-- /source-only -->

## Acknowledgements

Tartkit uses Tart to create and run virtual machines. Interface icons use Solar Linear by 480 Design. [Tart](https://tart.run/) · [Third-party notices](docs/THIRD_PARTY_NOTICES.md)
