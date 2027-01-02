# Changelog

All notable changes to **OmdaShare (Windows Desktop)** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.3.1] - 2027-01-02

### Added
- **Desktop Support screen (`DesktopSupportScreen`)**: added a clean, calm `Support` banner card at the top of `SettingsScreen` opening a 100% offline, privacy-first support screen with automatic region detection (`InstaPay` for Egypt, `Airtm` globally), a 15-country selector with crisp vector flags rendered via `CustomPaint` (works cleanly on Windows, Linux, and macOS without emoji fallback boxes), QR codes, browser launch, copy-link, and 1-click switching between methods across all 6 supported languages.

## [1.3.0] - 2027-01-02

### Added
- **Web Share shortcut on Radar screen**: added a clean `Web Share` button in the bottom bar of `RadarDiscoveryScreen` (desktop & mobile) so you can instantly share the already-selected files over a browser link when the other device doesn't have OmdaShare installed.

### Changed
- **Refreshed Home header**: updated the opening screen header to display `Omda` at the start edge with the OmdaShare vector logo pinned cleanly to the opposite edge (LTR & RTL aware).

### Fixed
- **Windows Firewall detection**: switched `WindowsFirewallService.isFirewallConfigured()` from `Get-NetFirewallRule` (which could return empty results on some Windows systems) to direct `netsh advfirewall firewall show rule` parsing with localized Windows support.
- **Received text dialog & log sanitization**: stripped stray control/`NUL` bytes from `AppLogger.getAllLogsAsString()` (falling back to the clean chronological ring buffer if the log file contains `\x00`) and from incoming clipboard text, and constrained the received text `AlertDialog` width/height for clean scrolling on desktop.

## [1.2.0] - 2026-12-27

### Added
- **Live Web Share streaming & Zip64**: real-time transfer progress card in Web Share, live-streamed PKZIP STORE with Zip64 support (handles >4 GB downloads with sanitized/deduplicated archive paths), 256 KB chunked reads, 4 MB upload flush backpressure, RFC 5987 UTF-8 Arabic filename downloads, RFC `Range`/suffix/`416` support, and full offline Web UI (removed external Google Fonts requests).
- **Standard Wi-Fi QR parsing**: `QrScannerScreen` now parses standard `WIFI:T:WPA;S:...;P:...;;` QR codes alongside OmdaShare JSON payloads and decodes QR images inside a background isolate (`Isolate.run`).
- **Windows Single-Instance Guard**: named Win32 mutex (`Local\OmdaShare_SingleInstance_Mutex`) focuses the existing window on duplicate launch while still letting Explorer right-click CLI args forward over loopback IPC.
- **Regression test suites**: added `standby_control_test.dart`, `web_share_test.dart`, and `wifi_qr_test.dart` (49/49 passing).

### Fixed
- **Transfer reliability & standby sockets**: prevented replacement standby peer sockets from closing an active promoted control channel (fixes PC ↔ Phone mid-transfer disconnects); isolated clipboard beam from active transfer state; fixed cancel-while-paused deadlock; ensured `sendToDevice` queue preserves `(target, files)` pairs with cancellable dispatch timers; cleaned up sparse `.part` files on abort; enforced single-stream resume with oversized `.part` cleanup and SHA-256 verification.
- **Security & protocol hardening**: eliminated ChaCha20-Poly1305 nonce reuse across multi-file parallel sessions via monotonic chunk sequencing; capped packet frame decoding at 16 MB with bounds checks and 255-byte `fileId` checks; hardened destination path normalization and traversal guards; fixed Web Share XSS (`escHtml`), `/auth` 1 KB cap with IP backoff, atomic upload path reservation, incomplete-upload deletion, and masked `/s/****` tokens in logs.
- **Windows services & native runner**: fixed nested PowerShell quoting in `WindowsFirewallService` (UTF-16LE Base64 `-EncodedCommand`), PowerShell injection/IPC caps/ACKs in `SystemShareService`, UTF-8 hex SSID & cleanup/restore in `WindowsHotspotService`, `explorer.exe /select,<path>` single-arg highlighting in `FileOpenerService`, `WM_FONTCHANGE` null guard in `flutter_window.cpp`, `freopen_s`/`stderr` handling in `utils.cpp`, and `CoInitializeEx`/`CoUninitialize` cleanup in `main.cpp`.
- **Network & UI polish**: fixed `NetworkInterfaceHelper` link-rate vs signal regex and `802.11ax` 5 GHz detection; made `HistoryService` resilient to corrupt items; prevented `AppLogger` from wiping logs on detach; fixed single-owner `InboundApprovalDialog`, `TransferScreen`/`SettingsScreen` lifecycle and RTL/overflow issues, `RadarDiscoveryScreen` overflow & empty-selection guards, and silenced debug logging in release builds.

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
