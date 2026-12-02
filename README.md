# @trycandid/react-native

React Native wrapper for the [Candid iOS SDK](https://github.com/TryCandid/candid-ios-sdk): in-app user testing and voice feedback flows.

The wrapper is built with the [Expo Modules API](https://docs.expo.dev/modules/overview/), which works in both Expo apps and bare React Native apps.

## Requirements

- iOS 15.1 or later
- A development build — the module contains native code, so it does not run in Expo Go
- Android and web are currently not supported: every call is safe to make, but are no-ops

## Installation

### Expo apps

```sh
npx expo install @trycandid/react-native
```

Add the config plugin to `app.json`, then create a development build:

```json
{
  "expo": {
    "plugins": ["@trycandid/react-native"]
  }
}
```

The plugin adds `NSMicrophoneUsageDescription` to the Info.plist. Pass a custom permission message with:

```json
{
  "expo": {
    "plugins": [
      ["@trycandid/react-native", { "microphonePermissionText": "We record your voice feedback." }]
    ]
  }
}
```

### Bare React Native apps

Install [Expo modules](https://docs.expo.dev/bare/installing-expo-modules/) first, then:

```sh
npm install @trycandid/react-native
npx pod-install
```

Since config plugins do not apply to bare apps, configure the project manually:

- make sure the iOS deployment target is at least 15.1,
- add `NSMicrophoneUsageDescription` to your Info.plist.

## Usage

```tsx
import * as candid from '@trycandid/react-native';

// Once, early in the app lifecycle. Attaches the Candid overlay to the app.
candid.configure({
  apiKey: 'YOUR_API_KEY',
  appearance: {
    primaryColor: '#35C884',
    font: { systemDesign: 'rounded' },
    widgetPosition: 'bottomRight',
  },
});

// Any time, before or after `configure` (e.g. once the user logs in). Pass `null` to clear
// it; without a user id, studies are evaluated anonymously.
candid.setUserId('user-123');

// Optional audience attributes, matched against study audience conditions.
candid.setUserProperties({ country: 'FR', nb_purchases: 3 });

// Register that a trigger fired. The backend decides whether to present a study.
candid.registerTrigger('home');

// Present the resolved study every time (e.g. debug menus, internal builds).
candid.registerTrigger('home', { oncePerUser: false });

// Forward analytics events so Candid can match tasks.
candid.log('add_to_playlist_save');

// When the user logs out.
candid.logout();
```

### User properties

`setUserProperties` merges the given keys into the current user's properties. Values can be strings, numbers, booleans, or `null`.

`logout()` clears the user id and the anonymous user's data. `reset()` clears every user's data.

### Sensitive views in recordings

Wrap sensitive content in `CandidRedactedView` to mask its area in Candid recordings. The content stays visible and interactive in the app. `kind` labels the mask with what it hides (`message`, `photo`, `video`, `payment`, `personal info`, `password`, `location`, or a few words of your own).

```tsx
import { CandidRedactedView } from '@trycandid/react-native';

<CandidRedactedView kind="personal info">
  <Text>{user.email}</Text>
</CandidRedactedView>;
```

Pass `redacted={false}` to toggle the mask off without changing the view hierarchy. On Android and web, `CandidRedactedView` renders a plain `View`.

See `src/CandidReactNative.types.ts` for the full `CandidConfiguration` shape (recording duration, step timings, appearance).

Not yet exposed by the wrapper: rewards (`Reward`) and custom font providers. Custom fonts are supported by name via `appearance.font.customName`.

## Development notes

Start the iOS sample from the repository root on a Mac with Xcode and CocoaPods installed. `npm run example:ios` selects the newest installed iOS runtime at or above the example app deployment target. It reads that target from the example Xcode project, then the Podfile, then `app.json`, then an example podspec. When that runtime already has an iPhone, the script uses it and reuses a booted iPhone only on that runtime. When it has none, the script creates one iPhone simulator from the newest iPhone device type that runtime supports. If that create fails, the script uses the next newest runtime that already has an iPhone.

```sh
npm run example:ios
```

Set `SIMULATOR_ID` to the id of an existing simulator to override that choice. Pass `--device` to choose by name instead:

```sh
SIMULATOR_ID=<udid> npm run example:ios
npm run example:ios -- --device "My iPhone"
```

- `npm run build` type-checks and builds the module to `build/`.
- The example app's iOS project is already configured (microphone permission), so the config plugin is intentionally not listed in `example/app.json`.
- The overlay is attached to the app's root view controller via `Candid.attachUIKitOverlay(to:)` (see `CandidOverlayPresenter` in `ios/CandidReactNativeModule.swift`). The SDK hosts it in the app's main window — so ReplayKit recordings capture the Candid UI — and only intercepts touches landing on visible Candid UI; everything else passes through to the React Native content.
