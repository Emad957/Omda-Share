# Changelog

All notable changes to **OmdaShare (Windows Desktop)** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] - 2026-12-22

### Added
- Native **Linux** desktop support (`app/linux/`, `OmdaShare-<version>-linux-x64.tar.gz`).
- Native **macOS** desktop support (`app/macos/`, `OmdaShare-<version>-macos.zip`) with App Sandbox network & file entitlements, `NSLocalNetworkUsageDescription`, and OmdaShare AppIcon assets.
- Cross-platform GitHub Actions CI & automated Release workflow building **Windows**, **Linux**, and **macOS** in parallel with a unified `SHA256SUMS.txt`.

### Changed
- Replaced `open_filex` on desktop with native system openers (`cmd /c start`, `open`, `xdg-open`).
- Removed mobile-only dependencies (`mobile_scanner`, `permission_handler`, `open_filex`) — 8 fewer dependencies and a leaner desktop build.
- Removed unused camera scanner code from `QrScannerScreen` on desktop.

## [1.0.1] - 2026-12-22

### Fixed
- Windows Installer now displays the OmdaShare icon in **Settings → Apps / Control Panel → Programs and Features** (`UninstallDisplayIcon`).
- Cleaned up installed app display name to `OmdaShare 1.0.1` instead of `OmdaShare version 1.0.1` (`UninstallDisplayName`).

### Added
- Automated GitHub Actions release workflow (`.github/workflows/release.yml`) triggered by `v*` tags to build and publish the installer, portable ZIP, and `SHA256SUMS.txt`.

## [1.0.0] - 2026-12-22

### Added
- Initial public **Windows Desktop** release of OmdaShare (v1.0.0+4).
- Zero-config local LAN peer discovery (UDP `53317`) and direct TCP transfer (`53318`).
- Mandatory end-to-end encryption using **X25519** key exchange and **ChaCha20-Poly1305 AEAD**.
- Deterministic 6-digit verification PIN for peer verification.
- Zero-RAM 512 KB chunk streaming via `RandomAccessFile` with multi-stream parallel TCP sockets.
- Resumable transfers via `.part` tracking and real-time SHA-256 integrity verification.
- Long-lived crypto worker isolates (`CryptoPool`) for high desktop throughput.
- Embedded **Web Share** HTTP server (`53319`) for zero-install browser download, streamed ZIP download, and upload.
- Dedicated desktop drag-and-drop file & folder picker preserving root folder structure.
- Automatic Windows Defender Firewall setup (`WindowsFirewallService`) plus `scripts/allow_firewall.bat`.
- Inno Setup Windows installer script (`scripts/windows_installer.iss`) with Desktop shortcut, Right-Click context menu, **Send to** integration, and firewall rules.
- Full bilingual UI (Arabic with RTL & English, plus multi-language localization data) with Dark and Light themes.
- GitHub Actions Windows CI workflow, issue templates, PR template, and open-source documentation.
