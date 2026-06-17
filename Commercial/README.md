# Commercial Code — Archived for Reference

This directory contains the commercial licensing system from upstream VoiceInk, isolated from the SottoVoice app target. These files are **not compiled** — they're kept purely for learning and reference.

## Architecture Overview

VoiceInk was designed as a commercial product from its initial commit. The licensing system:

1. **Validates license keys** against the [Polar.sh](https://polar.sh) API
2. **Activates devices** — each license allows a limited number of device activations
3. **Manages trials** — 7-day trial period tracked in the system Keychain
4. **Surfaces license state** in the dashboard, sidebar, onboarding, and paste delivery

### Licensing Flow

```
User enters license key (onboarding or LicenseManagementView)
    → LicenseViewModel.validateLicense()
    → PolarService.checkLicenseRequiresActivation(key)
        → GET https://api.polar.sh/v1/customer-portal/licenses/validate
    → If requires activation:
        → PolarService.activateLicenseKey(key)
        → POST https://api.polar.sh/v1/customer-portal/licenses/activate
        → Stores activationId in Keychain
    → If unlimited: accept immediately
    → LicenseState = .licensed → confetti celebration
```

### License States

```
LicenseState enum:
  .unlicensed          — No key entered, no trial started
  .trial(daysRemaining) — Active 7-day trial
  .trialExpired        — Trial period ended
  .licensed            — Valid license key + activation
```

### Soft Enforcement Only

The original VoiceInk **does not block features** based on license. The sole enforcement is in `TranscriptionDelivery.paste()`: when unlicensed or trial-expired, an upgrade nag message is prepended to the transcribed text before pasting.

## File Index

### Services

| File | Role |
|------|------|
| `PolarService.swift` | HTTP client for Polar.sh license API. Validates keys, activates devices, handles error responses. |
| `LicenseManager.swift` | Singleton wrapping Keychain (production) or UserDefaults (LOCAL_BUILD). Stores license key, trial start date, activation ID. Device-local only (not synced via iCloud). |
| `Obfuscator.swift` | Generates a device identifier from the Mac serial number (IOKit) or a UUID fallback. Used to bind activations to hardware. |

### Models

| File | Role |
|------|------|
| `LicenseViewModel.swift` | `@MainActor ObservableObject` — central license state machine. Manages `LicenseState` enum, trial period (7 days), validation flow, and posts `licenseStatusChanged` / `licenseCelebrationRequested` notifications. Under `LOCAL_BUILD`, `init()` sets `licenseState = .licensed` unconditionally. |

### Views

| File | Role |
|------|------|
| `LicenseManagementView.swift` | Full license management screen (721 lines). Buy, activate, deactivate license. Formerly accessible from the upstream commercial sidebar. |
| `LicenseView.swift` | Legacy license activation view (56 lines) — superseded by LicenseManagementView. |
| `Components/TrialMessageView.swift` | Reusable license/trial banner shown on dashboard. Four styles: licenseRequired, trialWarning, trialExpired, trialActive. |
| `Components/ProBadge.swift` | Decorative "PRO" label. **Dead code** — never referenced in the app. |
| `Onboarding/OnboardingLicenseScreen.swift` | License activation step in the onboarding flow. |
| `Onboarding/OnboardingLicenseCards.swift` | Card UI components for the license onboarding screen (250 lines). |
| `Common/ConfettiCelebrationOverlay.swift` | Confetti particle animation triggered on license activation or trial start. Attached via `.confettiCelebrationPresenter()` ViewModifier. |

## Integration Points That Were Neutralized

In SottoVoice, the following integration points were removed:

| File | Change |
|------|--------|
| `TranscriptionDelivery.swift` | Removed `LicenseViewModel().usageRestrictionMessage` — no more nag message prepended to pasted text |
| `DashboardView.swift` | Removed `LicenseViewModel` creation and `navigateToLicenseManagement` |
| `DashboardContent.swift` | Removed `licenseState` parameter and `TrialMessageView` banners |
| `DashboardPromotionsSection.swift` | Reduced to `EmptyView` |
| `ContentView.swift` | Removed `.license` case from `ViewType` enum |
| `AppSidebar.swift` | Removed the upstream commercial sidebar item |
| `OnboardingPermissionModels.swift` | Removed `.license` from `OnboardingStage` |
| `OnboardingCoordinator.swift` | Removed `licenseViewModel` and license step counting |
| `OnboardingFlowController.swift` | Removed license navigation methods |
| `OnboardingView.swift` | Removed `.license` case; trust step now completes onboarding |
| `SystemInfoService.swift` | `getLicenseStatus()` returns "Local Build" constant |
| `VoiceInk.swift` | Removed `.confettiCelebrationPresenter()` modifier |

## Key Design Patterns Worth Studying

1. **Polar.sh API integration** — hand-written `URLSession` client (no SDK). Demonstrates license validation, device activation, and error handling patterns.

2. **Keychain-based secure storage** — `LicenseManager` uses Security framework Keychain in production, falls back to UserDefaults for unsigned dev builds. Good reference for macOS secure storage.

3. **ObservableObject state machine** — `LicenseViewModel` manages complex state transitions (unlicensed → trial → trialExpired / licensed) with published properties and notification posting.

4. **Onboarding state machine** — `OnboardingCoordinator` + `OnboardingFlowController` implement a multi-step onboarding flow with backwards navigation, step validation, and experience-mode installation. The license step was the final gate.

5. **Soft enforcement pattern** — Instead of hard feature gating, the nag-message-prepended-to-pasted-text approach is a creative "soft" monetization tactic that doesn't block core functionality.
