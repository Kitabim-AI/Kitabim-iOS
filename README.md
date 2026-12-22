# KitabimAI for iOS

Native SwiftUI client for Kitabim.AI, including the Uyghur library and book reader, chat, dictionaries, Quran reader, and knowledge graph.

## Build on a Mac

1. Open `KitabimAI.xcodeproj` in Xcode with the iOS 26.5 SDK or newer. Let Swift Package Manager resolve the pinned dependencies.
2. Copy `Configuration/Secrets.example.xcconfig` to `Configuration/Secrets.xcconfig` and fill in your local settings. Keep this file outside the app resource folder.
3. Select the KitabimAI scheme and your physical iPhone. Use Product → Build, then run the app.

## Local settings

Both Debug and Release use `Configuration/Base.xcconfig`. Its optional local override is ignored by Git. The shared defaults use a placeholder bundle identifier and an unreachable API host.

- Set `DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER` to the registered Apple team and app. Configure matching identifiers on the backend. Enable Sign in with Apple, Associated Domains and App Attest for the app and provisioning profile.
- Set `GOOGLE_IOS_CLIENT_ID` and `GOOGLE_REVERSED_CLIENT_ID` from the Google iOS OAuth client for this bundle identifier. The reverse ID is the callback scheme. Use the raw identifiers without URL prefixes.
- Set `KITABIM_API_BASE_URL` to the HTTPS API root, including the final slash. Preserve the `https:/$()/` spelling in the xcconfig file so Xcode expands the URL correctly.
- The app uses device attestation for protected requests. Check the App Attest environment and associated domains in the entitlements against your deployment before distribution.

Keep signing keys, OAuth client secrets, service credentials, and backend tokens out of the app and repository. Build settings bundled into an app are visible to its users. Change local signing values in the ignored override to avoid writing identifiers to the shared project.
