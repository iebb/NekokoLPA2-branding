# AGENTS.md - Flutter Project Contributor Guide

Welcome to this Flutter project repository. This file contains the main points for new contributors and AI assistants working with Flutter/Dart projects.

## Repository overview
The app lives in the open-source [NekokoLPA2](https://github.com/iebb/NekokoLPA2)
repository, checked out here as the `NekokoLPA2/` submodule. This public
repository holds the branding and the release machinery; signing keystores and
credentials are encrypted Actions secrets, never files here:

- **`NekokoLPA2/`**: the Flutter app. All public code is written and committed
  there, and pushed to NekokoLPA2.
- **`private/`**: mirrors the app's tree with the overlay files only: the
  branding and flavors (icons, platform
  projects, `build.gradle.kts`) and release scripts. Each file is
  added to the app, or replaces the public file at the same path.
- **`scripts/`, `ci.sh`, `publish_*.sh`, `.github/`**: assembling, releasing
  and translating.

Private code reaches the app only through plugin hooks (`ProfilePlugin`: reader
actions, settings toggles, SIM probes, Bluetooth reader kinds), never by
editing a public file in place. A private feature that needs a new hook gets
the hook added to NekokoLPA2 first.

All provider plugins (including 3HK, eSIM.cc and eSIM.gg), TYBLE readers,
desktop VoWiFi/SMS and SIM probing are public features maintained in NekokoLPA2.
Community is an Android variant name; desktop builds are NekokoLPA 2. When committing a plugin-registry update from an overlay checkout,
run `dart run scripts/generate_plugin_registry.dart --public` in NekokoLPA2 so
the committed registry includes only public plugins. Re-link the overlay after
committing to restore its private plugin registrations.

## Working on the app
1. Lay the private overlay over the app once, and again after adding or
   removing a private file:
   ```bash
   scripts/assemble.sh --link
   ```
   This symlinks `private/` into `NekokoLPA2/` and hides it from that
   repository's git, so `git status` there shows only public changes.
   `scripts/assemble.sh --unlink` undoes it.
2. Work in `NekokoLPA2/`. Public changes are committed and pushed there.
   Private files are edited through the links and committed here, under
   `private/`.
3. Nothing else is needed here. Public Sync points this repository at public
   master daily, and `ci.sh` and Monthly Release do so before shipping. Each
   runs `scripts/update_public.sh`, which also merges public changes into the
   branded text files under `private/`. A change that conflicts leaves the
   private file as it is and is listed in the commit message and as a warning
   on the workflow run.

The Flutter version is read from NekokoLPA2's `build.yml`
(`scripts/flutter_version.sh`); only Publish Apple pins its own.

Notes:
- Build-time values that are not secrets are passed with `--dart-define`, not
  kept in the source. `GM_PSK_URL`, the GM card PSK service, is set in both
  repositories' workflows and read from the environment by the local build
  scripts; left empty, the app still builds.
- The QRTR reader brings a Rust crate (`rust_builder/`, Android only), so an
  Android build needs Rust 1.89 or later; other platforms do not compile it.
- The Wi-Fi calling engine is Go (`mobilecore/`). Gradle builds it for Android,
  and `scripts/build_ios_vowifi.sh` for iOS, so both need Go 1.26.3 or later.

## Local workflow
All Flutter/Dart commands should be executed from the `NekokoLPA2/` directory, with the overlay linked.

1. Set up Flutter environment and dependencies:
   ```bash
   cd NekokoLPA2
   flutter doctor             # Check Flutter installation
   flutter pub get            # Get dependencies
   flutter pub run build_runner build # Generate code (if using code generation)
   ```

2. Format, analyze and check your changes:
   ```bash
   cd NekokoLPA2
   dart format .              # Format Dart code
   dart analyze               # Static analysis
   flutter test               # Run all tests
   ```

3. Run the application:
   ```bash
   cd NekokoLPA2
   flutter run                # Run on connected device/emulator
   flutter run -d chrome      # Run web version
   flutter run --release      # Run in release mode
   ```

4. Build for production:
   ```bash
   cd NekokoLPA2
   flutter build apk          # Android APK
   flutter build ios          # iOS build
   flutter build web          # Web build
   flutter build windows      # Windows build (if configured)
   ```

## Testing guidelines
Use Flutter's built-in testing framework within the `NekokoLPA2/` directory:
```bash
cd NekokoLPA2
flutter test --coverage      # Generate coverage report
flutter test test/unit/       # Run unit tests only
flutter test test/widget/     # Run widget tests only
flutter test integration_test/ # Run integration tests
```
- Test all public methods and critical user flows
- Use widget tests for UI component verification
- Implement golden tests for visual regression testing
- Test state management (Riverpod providers)
- Include integration tests for complete user scenarios

## Style notes
- Follow Effective Dart guidelines for code style.
- Use `const` constructors wherever possible for performance.
- Prefer Stateless widgets over Stateful when state is not needed.
- Use meaningful names following Dart naming conventions.
- Implement proper error handling with try-catch blocks.
- Use `async`/`await` for asynchronous operations.

## Localization
- Add or change user-facing strings in `NekokoLPA2/l10n/app_en.arb` **only**, then
  run `flutter gen-l10n`. The other nine `app_*.arb` files are written by the
  Crowdin sync, which overwrites them wholesale — hand-editing them looks like
  it works and is silently discarded on the next sync.
- Run `python3 scripts/check_l10n.py` here before committing the strings in
  `NekokoLPA2/`. Crowdin Sync uploads new English strings, and pushes the
  translations to NekokoLPA2, directly from the public repository. Pointer moves
  no longer trigger translation sync.
- An untranslated string falls back to English, so shipping ahead of the
  translators is expected.
- See [TRANSLATIONS.md](TRANSLATIONS.md) for the full flow.

## Commit message format
Use conventional commit format:
```
type(scope): description

Examples:
feat(auth): implement biometric authentication
fix(ui): resolve overflow issue on small screens
perf(list): optimize ListView performance with builder
refactor(state): migrate to Riverpod 2.0 providers
test(models): add comprehensive user model tests
style(widgets): update theme consistency across app
```

## Pull request expectations
PRs should include:
- **Summary**: Clear description of functionality and user experience changes
- **Screenshots**: Visual proof on multiple platforms (iOS/Android/Web)
- **Performance impact**: Frame rate and memory usage considerations
- **Platform compatibility**: Testing across target platforms
- **Accessibility**: Screen reader and navigation accessibility verification

Before submitting, ensure:
- [ ] All tests pass (`flutter test`)
- [ ] No analyzer warnings (`dart analyze`)
- [ ] Code is formatted (`dart format .`)
- [ ] App builds successfully on target platforms
- [ ] UI is responsive across different screen sizes
- [ ] Accessibility features work properly
- [ ] Performance is acceptable (60fps target)

## What reviewers look for
- **Widget architecture**: Proper widget composition and separation of concerns.
- **State management**: Effective use of Riverpod providers and state handling.
- **Performance**: Efficient rendering and memory management.
- **Platform compliance**: Following Material Design and Cupertino guidelines.
- **Accessibility**: Proper Semantics widget usage and navigation support.
- **Code quality**: Null safety compliance and error handling.

## Flutter architecture guidelines
- Follow Clean Architecture principles with clear layer separation.
- Use Feature-First directory structure for scalability.
- Implement Repository pattern for data access abstraction.
- Apply MVVM pattern with proper separation of concerns.
- Use dependency injection for better testability.

## Widget best practices
- Prefer composition over inheritance for widget design.
- Use `const` constructors to improve performance.
- Implement proper `Key` usage for widget identity.
- Create reusable widgets with clear, focused responsibilities.
- Use `Builder` widgets to manage context scope appropriately.
- Implement proper disposal of resources in `dispose()` methods.

## Riverpod state management
- Design providers with appropriate granularity.
- Use `StateProvider` for simple state, `StateNotifierProvider` for complex state.
- Apply `autodispose` modifier to prevent memory leaks.
- Use `family` modifier for parameterized providers.
- Implement proper error handling in providers.
- Test providers in isolation with appropriate mocking.

## Performance optimization
- Use `ListView.builder` for large lists instead of `ListView`.
- Implement `RepaintBoundary` for expensive widgets.
- Apply `AutomaticKeepAliveClientMixin` for preserving state.
- Use `ValueListenableBuilder` for granular rebuilds.
- Implement image caching and optimization strategies.
- Monitor performance with Flutter Inspector and DevTools.

## Platform-specific considerations
- Follow Material Design guidelines for Android.
- Implement Cupertino design patterns for iOS.
- Use `Platform.isIOS` and `Platform.isAndroid` for platform-specific code.
- Implement proper platform channels for native functionality.
- Test on real devices, not just simulators/emulators.
- Handle platform-specific permissions appropriately.

## Data management
- Use `json_annotation` with `json_serializable` for JSON serialization.
- Implement proper local storage with Hive or shared_preferences.
- Use HTTP clients with proper error handling and timeouts.
- Apply caching strategies for improved performance.
- Handle offline scenarios gracefully.
- Implement proper data validation and sanitization.

## UI/UX guidelines
- Follow platform design guidelines (Material/Cupertino).
- Implement responsive design for different screen sizes.
- Support both light and dark themes.
- Use proper spacing and typography from design system.
- Implement smooth animations and transitions.
- Provide proper loading states and error handling.

## Accessibility best practices
- Use `Semantics` widget for screen reader support.
- Implement proper focus management and navigation.
- Ensure sufficient color contrast ratios.
- Provide alternative text for images and icons.
- Test with TalkBack (Android) and VoiceOver (iOS).
- Support dynamic font sizing and high contrast modes.

## Security considerations
- Validate all user inputs and API responses.
- Use secure storage for sensitive data (flutter_secure_storage).
- Implement proper authentication and session management.
- Protect against common vulnerabilities (XSS, injection attacks).
- Use HTTPS for all network communications.
- Implement proper certificate pinning for production apps.

## Testing strategies
- Write unit tests for business logic and utility functions.
- Create widget tests for UI components and user interactions.
- Implement integration tests for complete user flows.
- Use golden tests for visual regression testing.
- Mock external dependencies appropriately.
- Test error scenarios and edge cases thoroughly.
