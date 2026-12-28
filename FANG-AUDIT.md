# Reynard-Fang implementation audit

Baseline source is the fork's `main` at `5c10e7077c0d51a7d9c52acc7da76957d406a655`. This audit records proposed work. The app has yet to be changed.

## Build and attribution

Reynard is Minh Ton's Gecko-based iOS browser. Retain the upstream acknowledgements and GPLv3 license, and retain the MPL 2.0 license for the Gecko patches. The browser and the GeckoView framework are separate Xcode targets in [browser/Reynard.xcodeproj](browser/Reynard.xcodeproj/project.pbxproj). The application UI uses Swift and UIKit, with Objective-C integration code elsewhere. A source scan found no SwiftUI imports in the browser.

The [build workflow](.github/workflows/build.yml) builds standard Gecko and a no-jemalloc variant before calling the [application packaging workflow](.github/workflows/build-app.yml). Both build jobs target a runner labeled `xcode-27`. The [nightly entry point](.github/workflows/build-nightly.yml) requires the repository owner to be `minh-ton`, including for manual dispatch. No push, scheduled, or manual workflow run was found for the baseline SHA on the fork. The local host runs Linux and has no `xcodebuild` or iOS SDK. The Firefox submodule is pinned at `240969af5975604545e2a230c17bcb3868808f45` and was not initialized in this audit.

Establish the baseline on a macOS runner with the iOS SDK by initializing the pinned submodules, following the Gecko preparation and build steps in the README, and building the Xcode project under `browser/`. Record the SDK, build variant, and commit. Verify installation and the browser smoke tests on an iPhone before introducing major changes. For a distributable build, repeat packaging for each install variant the fork intends to support.

## Presentation integration

| Area | Existing ownership | Proposal |
| --- | --- | --- |
| Chrome and tool rail | `BrowserViewController`, `BrowserChrome`, `ToolbarController`, `SidebarCoordinator` | Put the graphite, midnight-blue and steel-blue theme in the client UI. Extend the existing sidebar and toolbar configuration for rail width, placement and visibility. Keep compact portrait content usable with the rail collapsed. |
| Commands and settings | Browser controller routing, `ApplicationMenuBuilder`, `SettingsViewController` | Route a searchable command list and expandable settings through existing actions. Preserve toolbar access to core actions and add VoiceOver labels and keyboard access. |
| Reverse side | `OverlayCoordinator`, `WebContentView`, site settings, bookmark and add-on presentations | Overlay native content while the current Gecko view stays mounted. Route permissions, add-ons and bookmarks into their existing UI. Keep private browsing notes ephemeral and scope regular notes to a page. |
| Navigation motion | `TabManager`, `TabSessionHandler`, `NavigationState`, `GeckoSession` | Use the existing navigation actions and observe commits for the selected tab. Animate a bounded outgoing snapshot when available. Let navigation proceed immediately and cancel stale animations on selection changes or failure. Skip rotation if Reduce Motion is active. |
| Tab deck and persistence | `TabOverview`, `TabThumbnailController`, `TabManagementStore`, `BrowserWindowManager` | Add search and group filters to the existing overview and reuse its thumbnail pipeline. Store group and workspace metadata separately from session snapshots, keyed by stable tab identifiers. Exclude private tabs from persistence. |
| Split and status | `SidebarCoordinator`, `SessionManager`, selected tab state, `JITController` | Validate the existing secondary browser controller on iPhone landscape before enabling split. Bind indicators to actual runtime and selected-tab state. Distinguish connection reachability from site security. |

Use a default motion duration around 220 ms with a speed preference. Test any flip or pinch gesture against Gecko scrolling, page zoom, selection and history gestures. Keep visible buttons for the reverse side and tab deck available regardless of gesture settings. Validate the snapshot path with real composited pages, including video and protected content, and fall back to an immediate transition when a usable snapshot is unavailable.

No existing native UI for a live console, network request log, storage inspector, or page-resource inspector was identified in this audit. Each needs a verified Gecko API or a supported devtools integration before it becomes a visible command. Existing site permissions and storage-clearing actions can be surfaced through their current controllers.

## App identity

Bundle IDs are set independently on the app, Helper and OpenIn Xcode targets. [IPA packaging](tools/release/create-ipa.sh) also rewrites those IDs and the window activity identifier. The private signing entitlements carry hardcoded application identifiers. Audit those together with the OpenIn URL scheme, app plist declarations, release feed and the in-app updater before changing the namespace. Use a Fang-specific app ID with matching extension prefixes and a distinct URL scheme. Release signing, JIT launch, share extension routing, and side-by-side installation with official Reynard require device verification.

## Incremental verification

1. Capture an upstream-equivalent baseline for navigation, session restoration, private browsing, extensions, JIT and sharing.
2. Commit packaging identity separately. Verify the built plists and signing entitlements in every IPA variant.
3. Commit the theme and tool rail, then the command palette and settings. Check portrait, landscape, Dynamic Type, VoiceOver and keyboard navigation.
4. Commit page-side and history motion separately. Check scroll and form state, redirects, same-document navigation, canceled loads, fast history traversal, and Reduce Motion.
5. Commit the deck and workspace metadata, then optional split when session activation is verified. Check restoration after relaunch, private isolation, pinch-to-zoom conflicts, media playback and memory use.
