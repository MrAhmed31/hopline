# Memory

## Decisions

- 2026-12-07 — Type is mobile, stack is Flutter and Dart — the course brief names that stack, so the Node web default does not apply.
- 2026-12-07 — Copyright holder stays Muhammad Afzal Kalwar — the existing `LICENSE` already names the author. The git identity on this machine is the agent, not the student.
- 2026-12-07 — Android radio is Nearby Connections `P2P_CLUSTER` through the `nearby_connections` plugin — it is the offline many-to-many profile. iOS does not implement that API.
- 2026-12-07 — Payload crypto is X25519 plus AES-GCM from `cryptography` — required by the brief, and it runs in pure Dart so tests do not need a device.
- 2026-12-07 — Chats persist in SQLite via `sqflite` — one file on the phone, and `sqflite_common_ffi` runs the same schema in unit tests.
- 2026-12-07 — No `.env` file — the app has no service secrets. The Nearby service id is a constant, `com.hopline.mesh`.
- 2026-12-07 — Work lands on a pull request into `main` — this run does not merge.
- 2026-12-07 — v0.1.0 is the GitHub release on the feature commit. There is no website. The debug APK is the Actions artifact.
- 2026-12-11 — Keys stay static. No ratchet. Broadcast keys can rotate. Safety numbers are a comparison, not a gate. The install page is `site/index.html`. iOS stays off the Android mesh.
- 2026-12-16 — GitHub Pages is live at https://mafzalkalwardev.github.io/hopline/. The site promotes the v0.1.1 preview release built from `offline-location-and-phone-fixes`; `main` remains v0.1.0.
- 2026-12-17 — Fork created as https://github.com/MrAhmed31/hopline with the original kept as `upstream`. Fork Pages is live at https://mrahmed31.github.io/hopline/ and downloads the fork-owned v0.1.1-preview.2 debug APK. Changes are on review branches; do not merge PRs without approval.

## Stack

- Flutter stable and Dart — course requirement for the phone app.
- `nearby_connections` — Android Nearby Connections bytes API.
- `permission_handler` — runtime Bluetooth, location, and nearby Wi-Fi permissions.
- `cryptography` — X25519, HKDF-SHA256, AES-256-GCM.
- `sqflite` and `sqflite_common_ffi` — on-device store and tests.
- In-memory `MeshTransport` — routing tests without radios.
- GitHub Actions — `flutter analyze`, `flutter test`, debug APK artifact.

## Paid later

- Google Play Console — the debug APK is enough for the course demo.
- Apple Developer Program — required before a real iOS radio build, and iOS Nearby is not the Android protocol anyway.
- Hosted Postgres — there is no server.
- Sentry or another paid error tracker — failures stay on the phone.
- A custom domain — no website in this release.
- A VPS — relays are other phones.
- Paid auth — identity is a local keypair.
