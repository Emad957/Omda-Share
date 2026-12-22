# Contributing to OmdaShare (Windows Desktop)

Thank you for your interest in contributing to **OmdaShare**! Every bug report, feature suggestion, documentation improvement, and pull request is welcome.

## Development Setup

### Prerequisites
- Windows 10 or 11 (64-bit)
- [Flutter SDK](https://flutter.dev) `3.47.7`+ (stable)
- Visual Studio 2022 with **Desktop development with C++**
- [Git](https://git-scm.com/)

### Getting Started
1. Fork the repository and create a feature branch:
   ```powershell
   git checkout -b feat/your-feature-name
   ```
2. Install dependencies and run the app:
   ```powershell
   cd app
   flutter pub get
   flutter run -d windows
   ```

## Before Opening a Pull Request

Run all checks locally from `app/`:

```powershell
# Static analysis (must report zero issues in lib/)
flutter analyze lib

# Automated test suite
flutter test

# Verify release build compiles cleanly
flutter build windows --release
```

## Pull Request Guidelines
- Keep pull requests focused on a single concern or fix.
- Follow existing code style, naming, and architecture under `app/lib/`.
- Add or update unit tests in `app/test/` when changing transfer, crypto, or protocol logic.
- Update localization strings in `app/lib/core/l10n_data.dart` when adding user-facing text.
- Write clear, concise commit messages (e.g., `feat: ...`, `fix: ...`, `docs: ...`, `perf: ...`).
- Never commit secrets, logs (`*.log`), build outputs, or local IDE caches.

## Reporting Bugs & Suggesting Features
Please use the provided GitHub issue templates so issues include the details needed to reproduce and resolve them quickly.
