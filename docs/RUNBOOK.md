# Run

## Requirements

- Flutter stable 3.50 or newer, with Dart 3.14 or newer.
- Android SDK for an APK. The Nearby radio needs a physical Android phone. Emulators do not speak Bluetooth the way Nearby expects.
- Two or three phones for a live demo. One phone can only show onboarding and an empty mesh.
- No API keys.

## Setup

```bash
flutter pub get
```

There is no `.env` file. The Nearby service id is `com.hopline.mesh` inside `lib/transport/nearby_transport.dart`.

## Develop

```bash
make dev
```

That runs `flutter run`. Pick an Android device. On a desktop target the UI opens and the radio reports that Nearby is Android-only.

## Test

```bash
make test
```

That runs `flutter test`. Routing tests use the in-memory transport. Storage tests use `sqflite_common_ffi`.

## Lint

```bash
make lint
```

That runs `flutter analyze`.

## Build

```bash
make build
```

That builds `build/app/outputs/flutter-apk/app-debug.apk`. Debug builds are signed with `android/debug.keystore` (alias `hoplinedebug`, password `android`) so a new debug APK installs over the previous one. That keystore is only for debug builds.

Install on a phone with USB debugging:

```bash
flutter install
```

or:

```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

## Demo on two or three phones

1. Install the same debug APK on each phone. Turn Bluetooth on. Turn location on. The Nearby plugin drops links when location services are off.
2. Open Hopline, enter a display name, and allow Bluetooth, location, and nearby-device prompts.
3. Keep the phones within a few meters. If Bluetooth or location services are off, use the in-app banner to open the system switch. Each phone should list the others as direct. Settings starts a foreground notification that keeps advertising and discovery going with the screen off. Stop it from that notification or from "Keep relaying in the background".
4. Open a peer and send a 1:1 note. The sender should move from pending to delivered after the ack hops back. A picture uses the same states. The gallery uses the Android photo picker. The camera asks for the camera permission. Caps are in `docs/IMAGES.md`.
5. Open Broadcast and send a line. Phones that have received the wrapped broadcast key should show the text.
6. For a relay, walk the middle phone so the ends are not in direct range, or turn off Bluetooth on a direct pair after a third phone has seen both. The mesh view shows hop counts taken from announce paths. This runbook does not claim a distance. If the ends cannot hear each other, the message still needs a path of phones running the mesh.

## Share a location and walk to it offline

1. In a 1:1 chat on Android, tap the pin in the app bar. With precise location allowed and GPS on, confirm the coordinates and tap **Share location**.
2. On either phone, tap **View location** in the chat. The pin is saved with the message. Hopline can draw pins within the included Air University E-9 map.
3. Tap **Start walking directions** to route from your current GPS fix. Keep the map screen open for turn prompts and rerouting. The phone needs a GPS fix near a mapped path. If a pin is beyond the end of a mapped path, use the pin on the map to see the remaining gap.

Routing uses the bundled pedestrian graph in `assets/maps/air-university-e9.json`.
The map covers latitude 33.705 to 33.721 and longitude 73.013 to 73.035. Outside
that area, Hopline shows the coordinates of a shared pin. Map data ©
[OpenStreetMap contributors](https://www.openstreetmap.org/copyright), under the
[Open Database License](https://opendatacommons.org/licenses/odbl/1-0/).
The graph was derived from the [OpenStreetMap area extract](https://api.openstreetmap.org/api/0.6/map?bbox=73.013,33.705,73.035,33.721), with tagged private or restricted paths excluded.

## Deploy

There is no hosted site. GitHub Actions uploads the debug APK as the `hopline-debug-apk` artifact on the workflow run. A course demo installs that artifact. A Play listing needs a paid Play Console account and is listed under Paid later in `MEMORY.md`.

## Environment

None. Do not add secrets to the repo.
