# VaultCell

**A privacy-first iOS password manager that doesn't just store passwords — it understands how your accounts depend on each other.**

[English](README.md) | [简体中文](README.zh-CN.md)

![Platform](https://img.shields.io/badge/platform-iOS%2018.0%2B%20%7C%20iPadOS-lightgrey)
![Language](https://img.shields.io/badge/language-Swift%205-orange)
![UI](https://img.shields.io/badge/UI-SwiftUI-blue)
![License](https://img.shields.io/badge/license-Apache%202.0-green)
![Status](https://img.shields.io/badge/status-active%20development-brightgreen)

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
  - [Vault Items](#vault-items)
  - [Account Relationship Tools](#account-relationship-tools)
  - [Security Tools](#security-tools)
  - [AutoFill Extension](#autofill-extension)
  - [Data Portability & Sync](#data-portability--sync)
  - [Icons & Localization](#icons--localization)
- [Security Architecture](#security-architecture)
- [Architecture](#architecture)
- [Tech Stack](#tech-stack)
- [Requirements](#requirements)
- [Getting Started](#getting-started)
- [Configuration](#configuration)
- [Running Tests](#running-tests)
- [Localization](#localization)
- [Privacy](#privacy)
- [Known Limitations](#known-limitations)
- [Contributing](#contributing)
- [Security Policy](#security-policy)
- [License](#license)
- [Acknowledgements](#acknowledgements)

---

## Overview

Most password managers solve one problem: store a password and fill it correctly. The headaches usually come from everything *around* the password:

- Was this site signed in with a Google account, or a password I created myself?
- Which accounts are tied to the phone number I'm about to give up?
- Where did I put that recovery code or photo of my ID?

VaultCell brings those questions into the vault itself. It is a native iOS/iPadOS app written in Swift and SwiftUI, local-first and zero-knowledge by design, with an embedded AutoFill extension, encrypted backups, and optional end-to-end encrypted iCloud sync. Beyond standard credential management, it models **login methods**, **reused contact identities**, **non-password sensitive material**, and **migration risk** as structured, queryable data.

---

## Features

### Vault Items

| Type | Fields & Capabilities |
| --- | --- |
| **Password** | Site name, URL, username, password, email, phone number, OAuth login source, multiple TOTP 2FA configs, notes, custom fields, category, tags, favorite, password history, expiry date, soft delete to Trash, per-entry icon |
| **PIN Code** | Title, PIN (numeric-only or alphanumeric), PIN history, notes, category, tags, custom fields, favorite |
| **Bank Card** | Bank name, card number, CVV, cardholder, expiry date, ATM PIN, issuing channel, online banking password, card type, card network, notes, category, tags |
| **Safe Note** | Title, rich text body, multiple images (original + thumbnail, encrypted at rest), sortable assets, cover image, favorite, category, tags, Trash |

All sensitive fields (passwords, card numbers, CVV, PINs, notes, custom fields, 2FA secrets, password/PIN history) are encrypted individually with AES-256-GCM before being written to Core Data.

### Account Relationship Tools

These are the workflows that set VaultCell apart from a plain credential list.

- **OAuth Login Source Tracking**
  Record that an entry signs in through a third-party identity (Google, Apple, GitHub, X, etc.). The source is not free text: it references a real item inside the vault (`providerID`) together with the provider name and bound account value. The picker shows likely login-identity entries first, then switches to a full-vault search when you type. Selecting a source auto-fills the username if it is still empty. During security scoring, OAuth entries inherit the score of their source credential so they are not mistakenly treated as missing a password.

- **Recent Contact Suggestions**
  Email addresses and phone numbers already present in the vault are collected into a most-recently-used list (up to 8 entries, deduplicated). The email and phone fields in create/edit forms offer one-tap selection, reducing typos and casing/`+tag`/`+86` inconsistencies.

- **Phone / Email Impact Audit ("Identity Review")**
  Scans the whole vault and reports what would break if you gave up a phone number or email address. Each usage is classified into one of six roles with a risk level:

  | Role | Meaning | Risk |
  | --- | --- | --- |
  | Mentioned | Appears only in notes or custom fields | Low |
  | Bound contact | Stored as an account's contact phone/email | Medium |
  | Login name | Used directly as the login identifier | Medium |
  | 2FA | Receives SMS / email verification codes | High |
  | OAuth bound | Third-party login is bound to this identity | High |
  | Password reset | Only recovery channel; alternative channels checked | Critical (High if alternatives exist) |

  Identities are normalized before aggregation (email lowercased, `+tag` stripped, Gmail dots ignored; phone reduced to digits with `+86` and 11-digit local formats merged). Phone detection uses stricter rules in inferred contexts (usernames, notes, custom fields) than in explicit phone fields, avoiding false positives such as QQ numbers or order IDs. Results are ranked by severity, filterable to actionable items only, and support ad-hoc evaluation of a number or email that has not been saved yet.

- **Reused Password Audit**
  Groups entries sharing the same password and lists the affected accounts so they can be fixed together.

- **Vault Security Score**
  Combines reusable-password findings, weak passwords, missing 2FA, stale passwords, duplicate entries, and known-compromised indicators into a vault score with per-entry issue breakdowns and drill-down lists.

### Security Tools

- **TOTP Authenticator** — RFC 6238 compliant, supports SHA-1 / SHA-256 / SHA-512, 6 or 8 digits, 30-second periods, with countdown progress; add secrets manually or by scanning a QR code.
- **Password Generator** — configurable length, uppercase, lowercase, digits, and symbols, producing passwords that can be dropped directly into an entry.
- **Password Strength Analyzer** — rule-based scoring across character sets, length, patterns, and repetition, used both in forms and in audits.
- **Master Password Management** — change master password by re-wrapping the data encryption key; the DEK itself never changes, so re-encryption of the database is unnecessary.
- **Auto-Lock & Clipboard Hygiene** — configurable auto-lock intervals (30s to 5 min or never), automatic clipboard clearing after a set timeout.
- **Privacy Overlay** — an opaque system-level snapshot cover is installed when the app resigns active or enters background, preventing sensitive content from appearing in the app switcher or system snapshots.

### AutoFill Extension

`AutoFillProvider` is an embedded App Extension built on `AuthenticationServices`:

- Appears in the system password AutoFill sheet (QuickType bar and manual "Passwords" flow).
- Shares the vault database through an App Group and reads the data encryption key from the shared Keychain access group, protected by Face ID / Touch ID (`userPresence`).
- Supports a non-interactive fast path that falls back to the interactive biometric flow when necessary.
- Supports the system **Save Password** flow on iOS 26+.
- Supports **Credential Exchange** import on iOS 26+ (`ASCredentialExchangeActivity`, version 1.0), ingesting basic username/password credentials.
- **Passkeys are explicitly disabled.** `ProvidesPasskeys` is `false`; passkey requests are rejected cleanly instead of hanging the system sheet — VaultCell is a password manager, not a passkey provider.

### Data Portability & Sync

- **Export** — CSV (per-type blocks, opens in Numbers/Excel) and JSON (full-fidelity, round-trips back into VaultCell).
- **Import** — auto-detects VaultCell JSON, VaultCell CSV, and Chrome password CSV; handles UTF-8 BOM and encoding detection, maps categories by name, deduplicates.
- **Encrypted Backup** — password-protected backup files (separate from the vault master password). Format v4 (`VGVAULT2`) is segmented with a length-prefixed AES-GCM record per segment, enabling lazy decryption of Safe Note attachments; legacy v1–v3 single-block backups (`VGVAULT1`) remain readable.
- **iCloud Sync (optional, off by default)** — uses CloudKit private database with `CKSyncEngine` in a custom record zone (`VaultCellZone`). Only ciphertext leaves the device: item payloads and Safe Note image/thumbnail assets are encrypted locally with AES-256-GCM. Conflicts are resolved deterministically with a logical clock (`revision`, Lamport counter, device ID, mutation ID), and losing versions are preserved as conflict snapshots rather than silently discarded. Deletions use tombstones acknowledged by active devices. A new device can fetch key material (salt, wrapped DEK) from CloudKit to bootstrap, but the original master password is still required to unlock.
- **Cloud Data Management** — inspect iCloud storage usage, force sync, retry failures, and clear only remote cloud data without touching the local vault.

### Icons & Localization

- **Icon Resolution Pipeline** — L1 bundled catalog icons (no network), L2 cached remote icons, L3 letter tile fallback, and optional L4 direct HTTPS fetch from the site itself with strict safety validation (HTTPS only, MIME/size/dimension gates, no third-party favicon aggregator such as Google's icon service). The bundled catalog contains 497 common Chinese and global apps/sites with English name, Chinese name, pinyin, initials, domains, and OAuth flags, used for icon matching and search aliases.
- **Languages** — English, Simplified Chinese, French, Japanese, German, Spanish, and Russian (plus "Follow System"), switchable at runtime without restarting the app.
- **Appearance** — light, dark, and follow-system modes.

---

## Security Architecture

> VaultCell is a local-first, zero-knowledge design: no VaultCell-operated server ever receives your plaintext data. Network traffic is limited to optional direct icon fetching and optional iCloud sync.

### Key Hierarchy

```
Master Password
      │  PBKDF2-HMAC-SHA256, 600,000 iterations, 32-byte random salt
      ▼
  Master Key (256-bit, memory only)
      │  HKDF-SHA512 with fixed salt + purpose-specific info
      ├──────────────────┬──────────────────┐
      ▼                  ▼                  ▼
   DEK (AES-256)     KEK (AES-256)      HMAC key
   data encryption   wraps the DEK      integrity / verification
```

- The random data encryption key (DEK) is wrapped by the KEK and stored in the Keychain.
- Unlocking re-derives the master key and subkeys from the master password and salt, unwraps the DEK, and keeps it in memory.
- A second copy of the DEK is stored in the Keychain with `userPresence` access control, enabling Face ID / Touch ID unlock and AutoFill authentication.
- Changing the master password generates a new salt, re-derives the KEK, and re-wraps the **same DEK** with rollback on partial write failure.

### Cryptography Summary

| Purpose | Algorithm / Parameters |
| --- | --- |
| Key derivation | PBKDF2-HMAC-SHA256, 600,000 iterations, 32-byte salt, 32-byte key |
| Subkey derivation | HKDF-SHA512 (`VaultCell_DEK_v1`, `VaultCell_KEK_v1`, `VaultCell_HMAC_v1`) |
| Field / payload encryption | AES-256-GCM, random 96-bit nonce, 128-bit authentication tag |
| Wire format | `nonce (12 bytes) ‖ tag (16 bytes) ‖ ciphertext` |
| Backup KDF | PBKDF2-HMAC-SHA256 (600,000) with an independent per-backup salt and backup password |
| Comparison | Constant-time comparison for verification values |

### Storage Protection

- **Core Data / SQLite** lives in the shared App Group container (`VaultCell.sqlite`), configured with `NSFileProtectionComplete`, WAL, persistent history tracking, and automatic lightweight migration (current model: `VaultCell_v6`).
- **Field-level encryption**: sensitive attributes such as passwords, card numbers, CVV, PINs, 2FA secrets, notes, custom fields, histories, and OAuth secrets are stored as AES-GCM ciphertext.
- **Safe Note attachments** are stored as encrypted files on disk (original and thumbnail separately); plaintext is never written to disk.
- **Keychain** items use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and a shared access group between the app and extension.
- **Backups** are encrypted segment-by-segment; the backup password is independent of the vault master password.

### Runtime Protections

- Unlock attempt throttling with escalating lockout (`UnlockThrottleService`), persisted across launches.
- App-switcher / snapshot privacy cover installed at the UIKit window level for every active scene.
- Auto-lock after configurable inactivity; sensitive in-memory state cleared on lock/logout.
- Clipboard auto-clear timer after copying secrets.
- Biometric authentication via LocalAuthentication (`Face ID` / `Touch ID`) with master-password fallback.

### Important Caveats

- VaultCell has **not** undergone an independent third-party security audit. Review the code before relying on it for high-value secrets.
- There is **no account recovery**: if you forget the master password, the vault cannot be decrypted. Keep encrypted backups.
- Passkey storage/assertion is intentionally not implemented.
- iCloud sync and AutoFill require valid Apple Developer signing with the appropriate capabilities; they will not work with an unsigned or free-provisioning build on a device.

---

## Architecture

VaultCell follows **MVVM** with a layered separation of concerns. UI state updates run on `@MainActor`; asynchronous work uses Swift Concurrency (`async/await`), and the cloud sync engine is implemented as an `actor`.

### Targets

| Target | Type | Purpose |
| --- | --- | --- |
| `VaultCell` | iOS/iPadOS Application | Main app: vault UI, domain services, encrypted storage, sync |
| `AutoFillProvider` | App Extension | System AutoFill credential provider and save-password UI |
| `VaultCellTests` | Unit Test Bundle | Hostless Swift Testing suite over pure logic (crypto-adjacent services, sync protocol, audits, icon pipeline, throttling) |

Shared pure logic lives in `Shared/` and is compiled into both the app and the extension so registration and matching behavior stay identical.

### Layers

```
VaultCell/
├── App/                  App entry point, AppState (auth, lock lifecycle, sync orchestration)
├── Presentation/
│   ├── Views/            SwiftUI screens grouped by feature
│   └── ViewModels/       ObservableObject view models, form models, list/search state
├── Domain/
│   ├── Models/           PasswordEntry, PincodeEntry, BankcardEntry, SafeNote, Tag, 2FA, OAuth
│   └── Services/         Vault CRUD, generator, strength analyzer, audits, import/export,
│                         encrypted backup, TOTP, unlock throttle, credential exchange
│       └── Sync/         CloudKit CKSyncEngine service, sync protocol, conflict snapshots,
│                         local sync store, key material, cloud restore/clear, usage stats
├── Data/
│   ├── Repositories/     Repository protocols and Core Data-backed implementations
│   └── DataSources/      Core Data stack, entities, mapping, encryption on write/read
├── Core/
│   ├── Security/         EncryptionService, PBKDF2/HKDF, KeychainService, biometrics,
│   │                     SecureBuffer, TOTP, encrypted file storage, unlock throttle store
│   ├── Services/Icons/   Domain normalization, catalog, resolver, fetcher, safety gates, cache
│   ├── Components/       Reusable SwiftUI components
│   └── Utils/            Localization runtime, appearance, colors, constants, reachability
└── Resources/            Assets, app catalog JSON, Core Data model, privacy manifest, strings
```

### Design Notes

- **`project.yml` is the single source of truth.** The Xcode project is generated by XcodeGen. Do not hand-edit `VaultCell.xcodeproj/project.pbxproj`; target, dependency, entitlement, and build-setting changes belong in `project.yml`.
- A post-generation hook (`Scripts/verify-entitlements.sh` + `Scripts/dedupe-pbxproj-groups.py`) validates required AutoFill/App Group/Keychain/iCloud entitlements and fixes a known XcodeGen duplicate-group issue.
- Entitlement properties are declared in `project.yml`, because XcodeGen rewrites the `.entitlements` files on generate.
- Services are protocol-abstracted where practical to keep testable logic independent from UIKit/Core Data and to allow hostless tests.

---

## Tech Stack

| Area | Technology |
| --- | --- |
| Language | Swift 5 (project setting `SWIFT_VERSION = 5.8`) |
| UI | SwiftUI (primary) + UIKit hosting/AppDelegate window management |
| Architecture | MVVM + layered Domain/Data/Core separation |
| Persistence | Core Data over SQLite, shared via App Group |
| Cryptography | CryptoKit + CommonCrypto (PBKDF2), Keychain Services |
| Authentication | LocalAuthentication (Face ID / Touch ID), AuthenticationServices |
| AutoFill | Credential Provider Extension (`ASCredentialProviderViewController`) |
| Cloud Sync | CloudKit private database + `CKSyncEngine` |
| Backend | Apple CloudKit only; no third-party server |
| Project generation | XcodeGen 2.43+ |
| Dependencies (SPM) | [SnapKit](https://github.com/SnapKit/SnapKit) ≥ 5.6.0, [KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess) ≥ 4.2.2 |
| Testing | Swift Testing (`@Suite`, `@Test`, `#expect`) |
| Localization | String Catalogs (`.xcstrings`) + runtime language override |
| Minimum OS | iOS / iPadOS 18.0 |
| Version | 1.0.0 (build 2651) |

---

## Requirements

- macOS with **Xcode 16 or later** and the iOS 18 SDK (developed and tested on recent Xcode releases; iOS 26-only features are availability-gated).
- **XcodeGen 2.43+** (`brew install xcodegen`).
- **Python 3** (used by the post-generation project cleanup script).
- An **Apple Developer account** if you want to run AutoFill, iCloud sync, or test on a physical device with real entitlements. Simulator builds can be compiled without signing.

---

## Getting Started

### 1. Clone

```bash
git clone https://github.com/magpieiot/vaultcell.git
cd vaultcell
```

### 2. Generate the Xcode project

```bash
xcodegen generate
```

This regenerates `VaultCell.xcodeproj` from `project.yml` and runs the entitlement validation/post-processing hooks. Run it again after any change to targets, packages, schemes, or build settings.

### 3. Open and run

```bash
open VaultCell.xcodeproj
```

Select the `VaultCell` scheme and an iOS 18+ simulator or device. On first launch, create a vault with a master password.

### 4. Command-line build (no signing)

```bash
xcodebuild \
  -project VaultCell.xcodeproj \
  -scheme VaultCell \
  -sdk iphonesimulator \
  -configuration Debug \
  -derivedDataPath /tmp/vaultcell-derived \
  CODE_SIGNING_ALLOWED=NO \
  build
```

### 5. Using your own signing identity

Before building for a real device, CloudKit, or the AutoFill extension, update these values in `project.yml` (then run `xcodegen generate` again):

| Setting | Example value | Change to |
| --- | --- | --- |
| `DEVELOPMENT_TEAM` | `YOUR_TEAM_ID` | Your Apple Developer Team ID |
| `PRODUCT_BUNDLE_IDENTIFIER` (app) | `com.magpie.vaultcell` | Your bundle ID |
| `PRODUCT_BUNDLE_IDENTIFIER` (extension) | `com.magpie.vaultcell.autofill` | Your extension bundle ID |
| `PRODUCT_BUNDLE_IDENTIFIER` (tests) | `com.magpie.vaultcell.tests` | Your test bundle ID |
| `APP_GROUP_ID` | `com.magpie.vaultcell.shared` | Your App Group suffix |
| `ICLOUD_CONTAINER_ID` | `iCloud.com.magpie.vaultcell` | Your iCloud container |

If you change identifiers, also update the hard-coded container ID (`iCloud.com.magpie.vaultcell`) and App Group (`group.com.magpie.vaultcell.shared`) references in the sync/Core Data/Keychain code and create matching capabilities in your developer account.

---

## Configuration

- **Project definition:** `project.yml` (targets, SPM packages, entitlements, schemes, build settings, version numbers).
- **Entitlements:** declared inside `project.yml` and mirrored into `VaultCell/VaultCell.entitlements` and `AutoFillProvider/AutoFillProvider.entitlements` on generation.
- **Required capabilities:**
  - AutoFill Credential Provider (`com.apple.developer.authentication-services.autofill-credential-provider`)
  - App Groups (`group.<APP_GROUP_ID>`)
  - Keychain Sharing (`$(AppIdentifierPrefix)<APP_GROUP_ID>`)
  - iCloud / CloudKit (`iCloud.<ICLOUD_CONTAINER_ID>`)
  - Push notifications (`aps-environment`, used for CloudKit subscription wake-ups; Debug = development, Release = production)
- **Build number:** `CURRENT_PROJECT_VERSION` is declared in `project.yml`; increment it for each App Store Connect upload.
- **Data model:** `VaultCell/Resources/VaultCell.xcdatamodeld` — current version `VaultCell_v6`. Changes must preserve automatic lightweight migration for existing stores.
- **Scripts:** `Scripts/verify-entitlements.sh` checks that required entitlement keys exist and that passkey support remains disabled; `Scripts/dedupe-pbxproj-groups.py` repairs duplicate PBXGroup membership produced by XcodeGen when sources and resources overlap.

---

## Running Tests

The `VaultCellTests` target is a hostless unit-test bundle using **Swift Testing**. It compiles selected pure-logic sources directly instead of launching the host app, so tests avoid CloudKit and signing dependencies.

```bash
xcodebuild test \
  -project VaultCell.xcodeproj \
  -scheme VaultCell \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  CODE_SIGNING_ALLOWED=NO
```

(Replace the simulator name with an installed iOS 18+ simulator; list them with `xcrun simctl list devices available`.)

Test suites cover:

| Suite | Focus |
| --- | --- |
| `PasswordStrengthTests` | Strength scoring rules and boundary cases |
| `IdentityUsageAuditServiceTests` | Phone/email normalization, role detection, risk ranking |
| `TOTPServiceTests` | RFC 6238 vectors, algorithms, digits, periods |
| `SyncProtocolTests` | Logical clock ordering, conflict resolution, tombstones |
| `IconPipelineTests` | Domain normalization, cache keys, icon safety validation |
| `CloudStorageUsageTests` | Cloud storage attribution and fallback estimation |
| `UnlockThrottleServiceTests` | Escalating lockout policy |
| `PasswordCategoryTests`, `TagColorTests`, `TwoFactorTypeTests`, `SharedStoreTests` | Model and shared-store behavior |

---

## Localization

VaultCell uses String Catalogs (`Localizable.xcstrings`) plus in-app runtime language switching. Supported languages:

- English (`en`)
- Simplified Chinese (`zh-Hans`)
- French (`fr`)
- Japanese (`ja`)
- German (`de`)
- Spanish (`es`)
- Russian (`ru`)

Language preference is persisted in `UserDefaults` and applied immediately via bundle-level swizzling and locale environment overrides, without restarting the app. The AutoFill extension uses its own localized strings file (`Localizable.xcstrings`) and activates the selected language before resolving any strings.

---

## Privacy

- **No tracking, no analytics SDK, no advertising identifiers.**
- **No VaultCell server.** Data stays on-device unless you explicitly enable iCloud sync, which uses your private CloudKit database.
- **Privacy manifest** (`PrivacyInfo.xcprivacy`) declares no tracking and no collected data types; only the `UserDefaults` required-reason API is declared.
- **Network access** is limited to:
  1. Optional direct HTTPS icon fetching from a site's own domain (can be disabled in settings; respects Low Data Mode), with strict response validation and no third-party favicon aggregator.
  2. Optional CloudKit sync and account status checks.
- **Sensitive UI protection**: privacy cover over the app switcher snapshot; optional clipboard auto-clear.

---

## Known Limitations

- **Passkeys are not supported.** The AutoFill extension intentionally advertises `ProvidesPasskeys = false` and rejects passkey requests.
- **iOS 26+ only flows:** Save Password handling and Credential Exchange import are gated behind availability checks and require iOS 26 or later; they cannot be verified on older runtimes.
- **No password breach API check is bundled.** Entries carry breach status fields, but no Have I Been Pwned or similar network integration is implemented in this repository.
- **Wifi item type is a placeholder** in export selection and has no data model yet.
- **No independent security audit** has been performed on this codebase.
- **No account recovery** — losing the master password means losing the vault.

---

## Contributing

Contributions are welcome. Please follow these guidelines:

1. Open an issue before starting significant work to discuss the approach.
2. Keep changes surgical and focused; follow the existing MVVM and service-layer patterns.
3. After changing targets, packages, or settings, edit `project.yml` and run `xcodegen generate` — never edit `project.pbxproj` by hand.
4. New asynchronous work should use `async/await`; UI state mutations must be on `@MainActor`.
5. Treat `VaultCell/Core/Security` and `Shared/` as security-sensitive: verify lock/unlock, encryption/decryption, and AutoFill behavior, and add tests for pure logic.
6. Add or update Swift Testing cases for new pure logic.
7. Keep comments and documentation in Chinese where consistent with the existing codebase; user-facing strings must be added to the string catalogs with all supported languages.
8. Preserve the Core Data lightweight migration path when changing the model.
9. Ensure builds pass both with and without signing where possible.

---

## Security Policy

If you discover a security vulnerability, **do not open a public issue**. Report it privately via GitHub Security Advisories on this repository (or contact the maintainer directly). Please include reproduction steps and affected versions. This project has no bug bounty program.

---

## License

Licensed under the **Apache License, Version 2.0**. See [LICENSE](LICENSE) for the full text.

Copyright © 2026 Gavan Wang.

---

## Acknowledgements

- [SnapKit](https://github.com/SnapKit/SnapKit) — Auto Layout DSL for iOS.
- [KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess) — simplified Keychain access.
- Apple frameworks: SwiftUI, Core Data, CryptoKit, CommonCrypto, CloudKit, AuthenticationServices, LocalAuthentication.
- The bundled app catalog (`app_catalog.json`) contains names, domains, and metadata for 497 global and Chinese apps/sites, used for offline icon matching and search aliases.
