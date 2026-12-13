# Publishing to iOS with Codemagic

Bundle ID: `com.isgapps.tayseerInsight`. Build config: `codemagic.yaml`.

## One-time setup

### 1. Apple
Needs a paid Apple Developer Program membership.

1. developer.apple.com > Certificates, Identifiers & Profiles > Identifiers > **+** > App IDs > App.
   Explicit bundle ID: `com.isgapps.tayseerInsight`. No extra capabilities are needed.
2. App Store Connect > Apps > **+** > New App: iOS, language Arabic, the bundle ID above, any unique SKU.
3. In the app's **App Information**, copy the numeric **Apple ID** into `APP_APPLE_ID` in `codemagic.yaml`.
4. App Store Connect > Users and Access > Integrations > App Store Connect API > **+**.
   Access: **App Manager**. Download the `.p8` file (possible only once) and note the Key ID and Issuer ID.
   Never commit the `.p8` file.

### 2. Codemagic
1. Sign in at codemagic.io with GitHub and add the `tayseer_insight` repository as a Flutter app.
2. Team settings > Team integrations > Developer Portal > add key. Name it exactly `tayseer_asc_key`,
   enter the Issuer ID and Key ID, and upload the `.p8`.
3. Team settings > codemagic.yaml settings > Code signing identities > iOS certificates >
   **Generate certificate**: type Apple Distribution, using that key. Download and keep a copy.
4. developer.apple.com > Profiles > **+** > App Store Connect distribution: choose the App ID and
   the certificate from step 3.
5. Codemagic > Code signing identities > iOS provisioning profiles > **Fetch profiles**: select it
   and download it into Codemagic.

## Every release

1. Raise `version:` in `pubspec.yaml`, then commit and push.
2. Codemagic > the app > **Start new build** > branch `master` > workflow **iOS - TestFlight**.
3. After Apple finishes processing, test the build in TestFlight on a real iPhone: start-up, VoiceOver,
   audio with the screen locked, voice search, sharing.
4. App Store Connect > the app > the version > select the build > **Add for Review**.

The build number comes from `pubspec.yaml`, or is the latest TestFlight number + 1 if that is higher.

## First store submission also needs
- iPhone and iPad screenshots (the app is built for both)
- Description, keywords, support URL, privacy policy URL
- App Privacy answers (the app uses the microphone and speech recognition) and age rating
