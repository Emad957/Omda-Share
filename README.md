<div align="center">

# ⚡ OmdaShare 

**Ultra-Fast, End-to-End Encrypted Local P2P File Transfer for Windows, Linux & macOS**

*No Ads · No Bloat · No Tracking · No Cloud Servers — 100% Direct over Your Local Network*

[![Desktop CI](https://github.com/Emad957/Omda-Share/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/Emad957/Omda-Share/actions/workflows/windows-ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Linux%20%7C%20macOS-0078D4.svg)]()
[![Flutter](https://img.shields.io/badge/Flutter-3.47.7-02569B.svg?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13.5-0175C2.svg?logo=dart&logoColor=white)](https://dart.dev)
[![Releases](https://img.shields.io/github/v/release/Emad957/Omda-Share?include_prereleases&label=Release)](https://github.com/Emad957/Omda-Share/releases)

</div>

---

## Table of Contents

- [Key Highlights](#-key-highlights)
- [Download](#-download)
- [Security & Privacy](#-security--privacy)
- [Repository Structure](#-repository-structure)
- [Build & Run from Source](#-build--run-from-source)
- [Tests & Benchmarks](#-tests--benchmarks)
- [Windows Firewall Setup](#-windows-firewall-setup)
- [Contributing & Community](#-contributing--community)
- [License](#-license)

---

## 🚀 Key Highlights

- **Serverless & 100% Private**: All transfers happen directly device-to-device on your local network. Zero cloud relay, zero central servers, zero analytics telemetry.
- **Cross-Platform Desktop**: Native builds for **Windows**, **Linux**, and **macOS** from one lean Flutter codebase.
- **High-Speed LAN Discovery & Transfer**:
  - Zero-config peer discovery via UDP broadcast beacons (`53317`) and direct TCP sockets (`53318`).
  - **Zero-RAM Chunk Streaming**: Streams files in 512 KB chunks via `RandomAccessFile` without loading entire files into RAM.
  - **Multi-Stream Parallelism**: Multiplexes chunks across concurrent TCP sockets with `tcpNoDelay = true`.
  - **Instant Resume**: Interrupted transfers resume from the exact byte offset (`.part` tracking).
  - **Incremental Integrity**: Real-time SHA-256 verification during chunk streaming.
- **Built-in Web Share (Zero Install)**:
  - Launches an embedded local HTTP server (`53319`).
  - Anyone on the same Wi-Fi or hotspot can scan the QR code or open the local URL in any browser to download individual files, download all as a streamed ZIP, or upload files back to the computer.
- **Native Desktop Experience**:
  - Drag-and-drop file & folder picker preserving root folder structure.
  - Native system notifications, native file openers (`explorer.exe`, `open`, `xdg-open`), and long-lived crypto worker isolates (`CryptoPool`).
  - Windows extras: automatic Windows Defender Firewall setup (`WindowsFirewallService`), auto default gateway probe for hotspot connections, Right-Click context menu & **Send to** integration (via the Inno Setup installer).
- **Bilingual & Themes**: Native Arabic (العربية) with full RTL layout and English (plus additional localization entries), with Dark and Light themes.

---

## 📦 Download

Grab the latest pre-built binaries from [**GitHub Releases**](https://github.com/Emad957/Omda-Share/releases/latest):

| Platform | Asset | Notes |
| :--- | :--- | :--- |
| **Windows (Installer)** | `OmdaShare-Setup-<version>.exe` | Recommended — Desktop shortcut, Right-Click menu, Send to & firewall rules |
| **Windows (Portable)** | `OmdaShare-<version>-windows-x64-portable.zip` | Extract and run `OmdaShare\omdashare.exe` |
| **Linux (x64)** | `OmdaShare-<version>-linux-x64.tar.gz` | Extract and run `./omdashare` |
| **macOS** | `OmdaShare-<version>-macos.zip` | Unsigned build: Right-Click → **Open** on first launch |
| **Checksums** | `SHA256SUMS.txt` | Verify download integrity |

---

## 🔒 Security & Privacy

- **Mandatory End-to-End Encryption (E2EE)**: Ephemeral **X25519 Diffie-Hellman** key exchange derives a 256-bit symmetric key; control packets and file chunks are encrypted with **ChaCha20-Poly1305 AEAD**.
- **Unencrypted Rejection**: The receiver rejects unencrypted transfer chunks by default.
- **6-Digit Verification PIN**: Deterministic human-verifiable PIN derived from the X25519 shared secret to guard against MITM attacks.
- **Zero External Trackers**: No ad SDKs, no analytics SDKs, no external server calls.

See [SECURITY.md](SECURITY.md) for our vulnerability disclosure policy.

---

## 📁 Repository Structure

```text
.
├── .github/
│   ├── ISSUE_TEMPLATE/                # Bug report & feature request forms
│   ├── workflows/
│   │   ├── windows-ci.yml             # Cross-platform CI (Windows, Linux & macOS)
│   │   └── release.yml                # Automated release builds on v* tags
│   └── PULL_REQUEST_TEMPLATE.md
├── app/
│   ├── assets/                        # App SVG icons & image assets
│   ├── lib/
│   │   ├── controllers/               # TransferController (state management)
│   │   ├── core/                      # Theme, i18n, constants, CryptoPool & E2EE
│   │   ├── domain/                    # Device, file, manifest, Wi-Fi band & protocol models
│   │   ├── engine/                    # TransferManager, ChunkStreamer, ChunkReceiver
│   │   ├── services/                  # Firewall/hotspot, storage, history, notifications
│   │   ├── transports/                # LAN (TCP/UDP) & embedded Web Share HTTP server
│   │   └── ui/                        # Screens, dialogs & reusable widgets
│   ├── linux/                         # Linux GTK runner & CMake config
│   ├── macos/                         # macOS runner, entitlements, icons & Xcode project
│   ├── test/                          # Automated unit/integration tests & benchmark tools
│   ├── windows/                       # Windows C++ runner, icon, manifest & CMake config
│   ├── analysis_options.yaml
│   └── pubspec.yaml
├── scripts/
│   ├── allow_firewall.bat             # 1-click Windows Firewall setup (Run as Admin)
│   └── windows_installer.iss          # Inno Setup script for Windows installer
├── CHANGELOG.md
├── CODE_OF_CONDUCT.md
├── CONTRIBUTING.md
├── LICENSE
└── SECURITY.md
```

---

## ▶️ Build & Run from Source

**Common prerequisites:** [Flutter SDK](https://flutter.dev) `3.47.7`+ (stable) and [Dart SDK](https://dart.dev) `3.13.5`+.

### Windows
Requires Visual Studio 2022 with **Desktop development with C++** (optional: [Inno Setup](https://jrsoftware.org/isinfo.php) for the installer).
```powershell
cd app
flutter pub get
flutter run -d windows
flutter build windows --release
```
Output: `app/build/windows/x64/runner/Release/omdashare.exe`

To build the Windows installer, open [`scripts/windows_installer.iss`](scripts/windows_installer.iss) in Inno Setup Compiler and click **Build**.

### Linux
Install build dependencies (Ubuntu/Debian):
```bash
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libnotify-dev libsecret-1-dev libjsoncpp-dev
cd app
flutter config --enable-linux-desktop
flutter pub get
flutter build linux --release
```
Output: `app/build/linux/x64/release/bundle/`

### macOS
Requires Xcode command-line tools.
```bash
cd app
flutter config --enable-macos-desktop
flutter pub get
flutter build macos --release
```
Output: `app/build/macos/Build/Products/Release/OmdaShare.app`

---

## 🧪 Tests & Benchmarks

```bash
cd app

# Static analysis
flutter analyze lib

# Unit & integration tests
flutter test --concurrency=1

# Local loopback throughput benchmark
dart run test/benchmark_tool.dart
```

---

## 🛡️ Windows Firewall Setup

Peer discovery (UDP `53317`), file transfer (TCP `53318`), and Web Share (TCP `53319`) need inbound access through Windows Defender Firewall.

- OmdaShare automatically checks and configures required rules on launch.
- You can also run [`scripts/allow_firewall.bat`](scripts/allow_firewall.bat) as **Administrator**.

---

## 🤝 Contributing & Community

Contributions are welcome! Please read:

- [Contributing Guide](CONTRIBUTING.md)
- [Code of Conduct](CODE_OF_CONDUCT.md)
- [Changelog](CHANGELOG.md)
- [Security Policy](SECURITY.md)

---

## 📄 License

Distributed under the **MIT License**. See [LICENSE](LICENSE) for details.

---

<div align="center">
If you find OmdaShare useful, consider giving it a ⭐ on GitHub!
</div>
