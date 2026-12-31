# Changelog

All notable changes to NekokoLPA2 will be documented in this file.

## [Unreleased]

## [3.0.3+620] - 2026-12-31

### Added
- NLPA Pro can import SGP.26 test identities in Settings and manage software eUICCs using Dart. Test signing keys and applet data are readable on disk and can be exported together.

### Changed
- TYBLE readers, experimental desktop VoWiFi/SMS and SIM probing now live in public NekokoLPA2, together with their tests. Removed their duplicate private overlay files.

## [2.3.0+589] - 2026-10-21

### Fixed
- Bluetooth readers with six hexadecimal characters after `9eSIM`, including `9eSIMabcdef` and `9eSIMA1B2C3`, are recognized as NineESIM readers.
- Eight-digit `9eSIM` B0 Plus readers continue to use the Tyble protocol.

## [2.2.6+588] - 2026-10-02

### Fixed
- B0 Plus Bluetooth readers named `9eSIM` followed by eight digits now use the Tyble protocol and authenticate with their device UID. Six-digit names continue to use the NineESIM protocol.
- Use the advertised Tyble device name for authentication when the operating system has cached a generic Bluetooth name.

## [2.2.2+584] - 2026-08-12

### Changed
- Improved eSIM message parsing performance and reliability.
- Moved PSK lookups to the first-party 9eSIM API.

### Fixed
- Fixed ICCID normalization during eSIM profile operations.
- Fixed log views updating while they are being built.

## [2.2.1+583] - 2026-08-11

### Fixed
- Fixed eUICC signing when a valid 15-digit IMEI is supplied as unsigned integer bytes.

## [2.1.10+581] - 2026-08-02

### Changed
- VoWiFi now stays hidden until users explicitly accept its experimental external-reader disclaimer.
- VoWiFi is unavailable on Android and remains unavailable in 9eSIM builds.

### Fixed
- Refresh cached reader actions and stop active VoWiFi sessions when the feature is disabled.
- Added the iOS location usage description required when discovering nearby Bluetooth readers.

## [2.1.9+579] - 2026-07-26

### Fixed
- Recognized native 9eSIM Windows branding when enforcing VoWiFi availability.

## [2.1.8+578] - 2026-07-26

### Fixed
- Removed VoWiFi settings, plugin surfaces, and session activation from 9eSIM builds.

## [2.1.7+577] - 2026-07-26

### Added
- Added the Kasutera-private TYBLE adapter with PIN authentication and macOS BLE support.
- Added distinct icons for every supported BLE reader type.

### Fixed
- Route SimLink readers to the correct adapter instead of the Red BLE fallback.
- Release BLE scan-state subscriptions when scanning stops.

## [2.1.5+575] - 2026-07-10

### Added
- Added Russian localization from Crowdin.

### Fixed
- Crowdin sync now manages Russian and commits generated Flutter localization files.

## [2.1.4+574] - 2026-07-10

### Fixed
- Show and edit the device TAC instead of the internal 16-digit stored IMEI encoding.
- Use TAC `35383741` by default while still accepting a full 15-digit IMEI.

## [2.0.8+564] - 2026-04-03

### Added
- Android now detects rooted devices and shows that OTBridge can be used to enable Telephony support and bypass OMAPI ARA-M restrictions.

### Changed
- Android prefers the external OTBridge provider path when present.
- Android CI no longer builds the privileged NekokoLPA2 variant.

## [2.0.4+557] - 2026-02-28

### Added
- Modify BLE Password for 9eSIM BLE Card

## [2.0.4+555] - 2026-02-15

### Added
- Improved eSTK.me Card support
- Added 9eSIM BLE Card support

## [2.0.2+546] - 2026-01-31

### Added
- Add BeeSIM support

## [2.0.2+543] - 2026-01-25

RemoCard v2.0 and minor UI fixes

## [2.0.2+542] - 2026-01-25

Added a browser with signing capabilities.

## [2.0.2+541] - 2026-01-25

Profile Size Predictions, Optimized Reset Flag

## [2.0.2+540] - 2026-01-24

### Added
- **IMEI**: Added IMEI to settings.

### Fixed
- **Wrong IMEI generation**: Fixed wrong IMEI generation. Previously it might contain non-numeric characters.

## [2.0.2+538] - 2026-01-22

### Changed
- **Version**: Bumped version to 2.0.2+538 to make Apple Happy.

### Fixed
- **TMAPI Handling**: Now it should work on Android 13- devices.
- **Remote Card Handling**: Now it should work again.

### Added
- **Download Size Prediction**: Allow predicting download size before downloading.

## [2.0.1+537] - 2026-01-22

### Changed
- **Version**: Bumped version to 2.0.1+537 to allow upgrading

### Added
- **Size Data Migration**: Now it's possible to read from v1 App's size stats and migrate them to v2 App with same package name.
- **G+D card Handling**: Better handling with 9eSIM v1 cards.

## [2.0.1+35] - 2026-01-22

### Added
- **EUICC Signatures**: Added EUICC Signatures support.
- **Connection Stability**: Improved how the app manages smart card connections to prevent "channel busy" errors and ensure smoother profile loading.

## [2.0.1+34] - 2026-01-21

### Added
- **Deep Link Direct Download**: Added Deep Link Direct Download support. Now you can use urls to download profiles directly from the app, including webviews.

## [2.0.1+33] - 2026-01-20

### Added
- **Deep Linking Support**: Added Deep Linking support. Now you can use urls such as https://install.lpa.ee/LPA:1$smdp.example$MATCHING-ID to open the app.


## [2.0.0+32] - 2026-01-20

### Added
- **Linux Support**: Added Linux support.

## [2.0.0+31] - 2026-01-19

### Improved
- **Connection Stability**: Improved how the app manages smart card connections to prevent "channel busy" errors and ensure smoother profile loading.
- **Better User Feedback**: Fixed a bug where the app showed "Not Connected" while still trying to connect to a reader.
- **Connection Recovery**: Added easy "Cancel" and "Retry" buttons if a connection to a card reader takes too long.


## [2.0.0+30] - 2026-01-18

### Added
- **Variant-Specific Branding**: Added dynamic logos for app variants.
- **Improved Variant Detection**: Support for variants via package name and build environment.

### Fixed
- **Rooted Device Support**: Robustified Telephony/TMAPI plugin to prevent crashes on high-privileged builds on some devices.

## [2.0.0+29] - 2026-01-17

### Fixed
- **Multi-Language Support**: Improved translations.
- **Bluetooth Connection**: Improved Bluetooth connection handling.

## [2.0.0+28] - 2026-01-15

### Added
- **Multi-Language Support**: Added support for Spanish, French, Japanese, and Chinese.
- **Bluetooth-on-Windows Support**: Added support for Bluetooth on Windows.

## [2.0.0+27] - 2026-01-14

### Added
- **Phone Number Parsing**: Customizable E.164 / National Number Parsing

### Fixed
- **Card Switch Handling**: Better support for Android on OMAPI

## [2.0.0+26] - 2026-01-14

### Added
- **Custom Profile Icons**: Set custom icons for profiles from gallery, remote Nekoko icons, or eSIM card icons
- **Copy ICCID**: Quick copy profile ICCID to clipboard from context menu
- **Enhanced Tag Notifications**: Tag-based notification scheduling system

### Changed
- **Compact UI**: Improved space efficiency on small screens with scrollable dialogs and menus

### Fixed
- **Permission Handling**: Better support for Linux/macOS with clear unsupported platform messages
