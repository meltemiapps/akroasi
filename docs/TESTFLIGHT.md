# Getting a build onto TestFlight

## One-time setup

1. **Pick the name and bundle ID.** Edit `Config/Base.xcconfig`: `APP_DISPLAY_NAME`, `PRODUCT_BUNDLE_IDENTIFIER`. Put `DEVELOPMENT_TEAM = <your 10-character team ID>` in `Config/Local.xcconfig`, which is git-ignored.
2. **Register the bundle ID** at developer.apple.com › Certificates, Identifiers & Profiles › Identifiers. Enable iCloud (CloudKit) and Push Notifications. Xcode can also do this on the first archive.
3. **Create the app record** in App Store Connect › Apps › + › New App, with the same bundle ID, platforms iOS and macOS.
4. **Xcode account:** Xcode › Settings › Accounts, signed in to the team.

## Each build

```sh
./scripts/testflight.sh                # iOS + iPadOS
PLATFORM=macOS ./scripts/testflight.sh # Mac
```

The build number is a UTC timestamp, so every upload is accepted. Processing usually takes 5 to 30 minutes, then the build appears under TestFlight. Internal testers can install straight away; external testers need a short Beta App Review.

## If signing fails on iCloud

If the iCloud container can't be created automatically, ship a local-only build first: set
`CODE_SIGN_ENTITLEMENTS[sdk=iphone*] = App/Support/App-LocalOnly.entitlements` in `Config/Base.xcconfig`.
The app falls back to on-device storage when iCloud isn't available.

## Export compliance

`ITSAppUsesNonExemptEncryption` is `false`: the app uses only standard HTTPS and the OS's Keychain.
