# Publishing to iOS with Codemagic

Bundle ID: `com.isgapps.tayseerinsight`. Build config: `codemagic.yaml`.

## One-time setup

### 1. Apple
Needs a paid Apple Developer Program membership.

1. The App ID `com.isgapps.tayseerinsight` (all lowercase) already exists in the developer account.
2. The app already exists in App Store Connect with Apple ID `1500563319` (`APP_APPLE_ID` in `codemagic.yaml`).
3. If a version is already on the store, `version:` in `pubspec.yaml` must be higher than it.
4. The existing App Store Connect API key `lughzalyawm`, already saved in Codemagic, is used.
   It must belong to the same Apple team and have **App Manager** access (or higher).

### 2. Codemagic
1. Sign in at codemagic.io with GitHub and add the `tayseer_insight` repository as a Flutter app.
2. Team settings > Team integrations > Developer Portal: check that the key `lughzalyawm` is listed.
   The name must match `app_store_connect:` in `codemagic.yaml` exactly.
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
