# Signing the device builds

Use a Mac and a signing identity with a valid provisioning profile for your device. For personal installation the simplest path is to open the project, select your team in Signing & Capabilities, choose unique identifiers and run on the connected phone. A free Personal Team may require Core and periodic re-signing. Neither IPA contains an Apple signature.

| Target | Template identifier | Capability template |
| --- | --- | --- |
| Full app | com.brandonfourie.matchday | [Full.entitlements](Config/Full.entitlements) |
| Full widget and Live Activity | com.brandonfourie.matchday.widgets | [Widgets.entitlements](Config/Widgets.entitlements) |
| Core app | com.brandonfourie.matchday | No group or extension |

For an existing IPA use a signer that preserves nested extensions, supports separate profiles and lets you edit entitlements. Keep signing material local.

1. Verify the supplied checksum first. Extract with `ditto -x -k Matchday-Full-unsigned.ipa work` or use the Core filename. Find the app under work/Payload. Full embeds PlugIns/MatchdayWidgets.appex.
2. Register the app ID and, for Full, a child ID ending in .widgets. Register a unique group such as group.YOURDOMAIN.matchday, enable App Groups on both IDs and include that group in **both** profiles. Use the same team and register the phone for development or ad hoc distribution. Generate new profiles after adding capabilities.
3. Change CFBundleIdentifier on both bundles to match their profiles. For Full set **MatchGroup** in both Info.plist files and **com.apple.security.application-groups** in both signing entitlements to the same registered value. MatchGroup is a runtime lookup. Updating only the signature will leave widgets without a snapshot. Keep the background task identifier identical to Delegate.refreshID. No APNs, iCloud or shared Keychain capability is needed.
4. Place each profile at embedded.mobileprovision inside its own bundle. Inspect it with `security cms -D -i path/to/embedded.mobileprovision`. Use its permitted signing entitlements, including the correct application-identifier prefix, team identifier and Keychain access groups. The templates specify only the capability additions. Do not sign with the same application-identifier entitlement for app and extension.
5. Sign nested code first, then the extension with its own entitlements, then the app. For each bundle use `codesign --force --sign "$IDENTITY" --entitlements "$PLIST" "$BUNDLE"`. Verify the app with `codesign --verify --deep --strict --verbose=2 "$APP"` and inspect each bundle with `codesign -d --entitlements :- "$BUNDLE"`. Avoid blanket deep signing.
6. From work, run `zip -qry ../Matchday-signed.ipa Payload`. Install using your device tooling. Enable Developer Mode if required for your development signature. If your signer strips extensions or cannot provision a group, use Core.

Changing the team or app identifier can change access to existing app data and Keychain items. Export preferences first. A re-signed IPA has a different checksum.
