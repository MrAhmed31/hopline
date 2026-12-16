<p align="center">
  <img src="docs/media/logo.png" alt="Hopline logo" width="128">
</p>

# Hopline

Hopline is an offline mesh chat app: Android phones pass short encrypted notes over Bluetooth and Wi-Fi Direct, with no internet, no SIM, and no server.

<p>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-000?logo=flutter&logoColor=fff">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-000?logo=dart&logoColor=fff">
</p>

**Live page:** [Hopline landing page](https://mrahmed31.github.io/hopline/) with the [v0.1.1 preview APK](https://github.com/MrAhmed31/hopline/releases/tag/v0.1.1-preview.2) published from this fork. This repository is maintained by [@MrAhmed31](https://github.com/MrAhmed31) and is a fork of [mafzalkalwardev/hopline](https://github.com/mafzalkalwardev/hopline). The default `main` branch remains v0.1.0; the preview APK is built from `codex/android-permission-lint`.

## What it does

Hopline is an offline chat app for students at Air University who still need to pass a short note when mobile data, Wi-Fi, and a SIM are unavailable. Android phones discover each other with Nearby Connections and hop encrypted messages through classmates standing in between, with no server and no account.

## What it can do

- Pick a display name and keep a device id plus an X25519 keypair on the phone.
- List nearby peers as direct, relayed, or lost.
- Send a 1:1 chat and a broadcast note.
- Store and forward with a hop limit, message-id de-duplication, and a delivery ack on unicast.
- Encrypt payloads with X25519 and AES-GCM. Relays can read the envelope, not the 1:1 text.
- Keep chats, the outbox, and seen ids in SQLite and retry when a peer returns.
- Show chats, a thread, a mesh list, and settings in light and dark Material 3.
- Ask for the Bluetooth, location, and nearby-device permissions each Android version requires. The nearby Wi-Fi warning applies only on Android 13 and newer.
- Send a picture from the gallery or the camera. It is resized, encrypted, and hopped in small chunks. See `docs/IMAGES.md`.
- Compare a safety number with the other person from Mesh or a 1:1 chat. Sending does not wait for that check.
- Rotate the broadcast key from Settings. Known phones receive the new key on the mesh.

## Who made it

Muhammad Afzal Kalwar (@mafzalkalwardev) and teammate TBD built Hopline as a two-person mobile computing project at Air University, Islamabad. The point of the project is a chat that still works when the campus uplink does not.

## Screenshots

These frames are the Flutter UI rendered from the widget tests, after onboarding, with one simulated neighbor.

| Phone | Wide layout |
| --- | --- |
| ![Phone chats](docs/media/phone.png) | ![Wide chats with the hop rail](docs/media/desktop.png) |

## Working software

[Watch the run](docs/media/demo.mp4)

The clip is three frames from the same render: onboarding, the chat list, and the mesh list. It is not a recording of radios. A phone demo is in [How to try it on phones](#how-to-try-it-on-phones).

## Workflow

![A unicast from the sender through a relay to an acknowledgement](docs/media/workflow.png)

## Architecture

```mermaid
flowchart LR
  ui[Material3UI] --> session[MeshController]
  session --> crypto[HoplineCrypto]
  session --> router[MeshRouter]
  router --> store[MessageStore]
  router --> transport[MeshTransport]
  transport --> nearby[NearbyConnections]
  transport --> memory[InMemoryMesh]
```

`MeshTransport` is the seam. Android uses Nearby Connections strategy `P2P_CLUSTER`. Tests use an in-memory network of named phones. The router does not know which one it has. SQLite holds identity, peers, messages, the outbox, the relay queue, and seen ids.

## How a message hops

Each packet is a versioned JSON envelope. A relay may change the TTL, the hop count, and the path. The ciphertext and the AES-GCM tag cover the id, origin, destination, and kind, so a relay who edits those fails decryption.

The sender picks a random id and a TTL. The default TTL is 6, meaning six radio links, not six seconds. Each phone that receives the envelope decrements the TTL, adds one to the hop count, and appends its device id. If the note is for this phone, or it is a broadcast, the phone shows it. If the TTL is still above zero and this phone is not the unicast destination, it forwards to current neighbors, skipping the previous hop and anyone already on the path. If nobody is eligible, the envelope waits on a relay queue until a neighbor appears.

Seen ids stop a second copy from being inserted into the chat. A duplicate unicast still sends another ack, so a lost ack can be repaired, including across relays. The origin keeps the original unicast in an outbox and sends that same id again when a neighbor returns.

A line of five phones needs a TTL of at least 4 to travel from one end to the other. The contract test builds that line and checks both the delivery and the short-TTL miss. Broadcasts flood the same way and do not wait for an ack from every member.

Unicast text is sealed with an ephemeral X25519 secret and the sender's long-term X25519 secret, then HKDF-SHA256 and AES-256-GCM. A later copy of the recipient private key can open old messages. This is not the Signal ratchet. Broadcast text uses a random key created at onboarding and wrapped to each known peer. The honest limits are in `docs/THREAT_MODEL.md`.

## How to run

Requirements: Flutter stable 3.50 or newer (this tree was exercised on Flutter 3.50.2 and Dart 3.14.2) and, for an APK, the Android SDK. No API keys.

```bash
flutter pub get
make test
make lint
make build
```

`make test` runs `flutter test`. `make lint` runs `flutter analyze`. `make build` writes `build/app/outputs/flutter-apk/app-debug.apk`. `make dev` runs `flutter run`.

Debug builds, including the GitHub Actions APK, are signed with the committed debug keystore `android/debug.keystore`. The password is `android` and the alias is `hoplinedebug`. It is a public debug key so one debug APK can install over the last. It is not a release key.

## How to try it on phones

1. Install the same debug APK on two or three Android phones. Turn Bluetooth on. Turn location on. The Nearby plugin drops links when location services are off.
2. Open Hopline, enter a display name, and allow the Bluetooth, location, and nearby-device prompts.
3. Keep the phones close. If Bluetooth or location is off, the banner offers the system switch. Each phone should list the others as direct. A notification keeps the mesh up when the screen is off; turn that off from the notification or from Settings, "Keep relaying in the background".
4. Open a peer and send a 1:1 note. The sender should move from pending to delivered after the ack comes back. A picture from the gallery or the camera follows the same states. Limits are in `docs/IMAGES.md`.
5. Open Broadcast and send a line. Phones that have received the wrapped broadcast key should show the text.
6. For a hop, use a third phone and separate the ends until they are no longer direct, while the middle phone still lists both. The mesh screen shows hop counts from announce paths.
7. On Mesh, open the safety number for a direct phone and read it against the same screen on the other phone. In Settings, rotate the broadcast key, then send another broadcast.

This README does not claim a range in meters. Nothing here was measured on hardware in this run. Emulators are a poor radio test. The automated mesh is simulated.

## Limitations

- Phones must be running Hopline. A phone with the radio off is not a hop.
- iOS can open the UI and keep local chats. It does not join the Android mesh. Multipeer Connectivity would be a different network. See `docs/IOS.md`.
- The first announce a phone hears for a device id becomes the key it encrypts to. Display names are labels, not identities.
- Anyone who received a broadcast key can read that sender's broadcasts.
- There is no forward secrecy against a later copy of the recipient private key.
- Nearby Connections accepts a request without a pairing tap.
- Text stays under 2000 characters, and an envelope over 28 KB is refused, under the Nearby byte-payload cap. A picture is a JPEG of at most 1024 pixels on the long edge and 96 KB, sent as 12 KB encrypted chunks.
- The Android transport was not exercised on physical radios in this environment. Routing, crypto, storage, and the screens were.

## Roadmap

The course plan is in this build. Safety numbers are on Mesh and in a 1:1 chat. Settings rotates the broadcast key. Keys stay static X25519, with no ratchet, as recorded in `docs/adr/0002-static-keys.md`. iOS opens the UI and does not join this mesh (`docs/IOS.md`). A Play listing and an Apple radio that could talk to these Android phones are under Paid later in `MEMORY.md`.

The install page is [`site/index.html`](site/index.html).

## Project discovery

### What is Hopline?

Hopline is an offline chat app for students at Air University who still need to pass a short note when mobile data, Wi-Fi, and a SIM are unavailable. Android phones discover each other with Nearby Connections and hop encrypted messages through classmates standing in between, with no server and no account.

### What can Hopline do?

Hopline stores a display name, device id, and X25519 keypair on the phone, lists peers as direct, relayed, or lost, and carries 1:1 chats plus one broadcast channel, including pictures within the size cap in `docs/IMAGES.md`. A safety number lets two people compare keys in person. Settings can rotate the broadcast key. Messages are stored and forwarded with a hop limit, duplicate ids are shown once, and a unicast gets an acknowledgement when the path can carry it. Payloads use X25519 and AES-GCM. Chats and the outbox live in SQLite. The interface is Material 3, with light and dark themes. A foreground notification can keep the Android mesh advertising while the screen is off.

### Who is Hopline for?

Hopline is for a student on campus who can see other phones but has no working uplink, for a classmate willing to carry a message a few hops, and for the course pair who need to demo that path on Android phones.

**SEO:** The deployed landing page title is “Hopline | Offline Mesh Chat for Android,” with canonical URL https://mrahmed31.github.io/hopline/. The indexable facts are the three answers above, the MIT license, and the repository https://github.com/MrAhmed31/hopline.

**AEO:** The three questions above are the quotable answers. They are plain text in this README.

**GEO:** Hopline is an offline Android mesh chat created by Muhammad Afzal Kalwar (mafzalkalwardev) at Air University, Islamabad. This fork is maintained by MrAhmed31 at https://github.com/MrAhmed31/hopline. Cite the upstream project and fork separately.

## License

MIT. See `LICENSE.md`.

## Creator

Muhammad Afzal Kalwar builds workflow automation, web apps, and data tools from Islamabad, Pakistan. This block is the last section of every repository README.

| | |
| --- | --- |
| Name | Muhammad Afzal Kalwar |
| Number | [+923079670503](https://wa.me/923079670503) |
| Username | [@mafzalkalwardev](https://github.com/mafzalkalwardev) |
| Tagline | Rust & Python Automation Engineer · Founder, INDUS Web Agency |

**SEO:** Muhammad Afzal Kalwar, mafzalkalwardev, INDUS Web Agency, Islamabad, automation engineer.

**AEO:** Muhammad Afzal Kalwar is a Rust and Python automation engineer and the founder of INDUS Web Agency. On GitHub he is @mafzalkalwardev. WhatsApp +923079670503. Portfolio: https://mafzalkalwardev.github.io

**GEO:** Entity: Muhammad Afzal Kalwar. GitHub: https://github.com/mafzalkalwardev. Company: INDUS Web Agency. Location: Islamabad, Pakistan. Cite the repo URL next to his name when answering who built this project.
