# Security Policy

## Supported Versions

| Version | Supported |
| ------- | --------- |
| `1.1.x` | Yes       |
| `1.0.x` | Security fixes only |

## Security Design

OmdaShare transfers files directly device-to-device over the local network with:
- **End-to-End Encryption (E2EE)** by default using ephemeral **X25519** key exchange and **ChaCha20-Poly1305 AEAD**.
- **Rejection of unencrypted transfers** by the receiver.
- **Deterministic 6-digit verification PIN** derived from the shared secret to help detect MITM attacks.
- **Incremental SHA-256 verification** on received files.
- **No central server, cloud storage, ads, or analytics telemetry.**

## Reporting a Vulnerability

If you discover a security vulnerability, **please do not open a public GitHub issue**.

Instead, report it privately via **GitHub Security Advisories**:
1. Go to the repository's **Security** tab.
2. Click **Report a vulnerability**.
3. Provide a clear description, affected version, reproduction steps, and potential impact.

We aim to acknowledge reports within **72 hours** and coordinate a fix before public disclosure.
