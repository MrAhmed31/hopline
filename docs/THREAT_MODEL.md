# Threat model

Hopline assumes the radios are hostile in the way a shared room is hostile: other phones can hear metadata, drop packets, replay packets, and announce whatever name they want. It does not assume a global attacker who breaks AES or X25519.

## What a relay learns

A relay must read the cleartext envelope to route it. That includes message id, origin device id, destination device id (or "broadcast"), TTL, hop count, path, kind, and ack id. The path is a list of device ids, so relays see who has handled the packet.

A relay does not get the unicast plaintext. The payload is AES-GCM ciphertext. Opening it needs the recipient private key. The contract test checks that a third keypair fails decryption.

A relay that previously received the sender's broadcast key can read that sender's broadcasts. Broadcast confidentiality is "members who were sent the key", not "the air gap". Any member can share the key further. Settings can rotate the broadcast key and send a new wrap. Phones that miss the wrap cannot read later broadcasts until the wrap arrives. Messages already stored as text stay on the phone.

An ack names the message id in the clear, so a relay learns that someone claimed a delivery. The ack body is sealed to the original sender. A forged ack that does not open under the recipient's key does not clear the outbox and does not mark the chat row delivered.

## What the radio and the operating system learn

Nearby Connections uses Bluetooth and Wi-Fi Direct. The Android stack, and anyone running a sniffer close by, can see that these phones are using Nearby. Hopline does not hide traffic volume or timing.

## Who can attach

The Android transport accepts Nearby connection requests without a tap. A phone running Hopline in radio range can become a direct neighbor. That keeps the course demo moving. It also means a stranger in the room can join the flood and see metadata.

## Identity

Device ids and X25519 keypairs are generated on the phone. There is no account and no certificate authority. The first announce a node hears for a device id becomes the key it will encrypt to. A phone that shouts a neighbor's display name with its own key gets the traffic. The Mesh screen and a 1:1 chat show a safety number, a hash of the two public keys. Both phones show the same number when each holds the other's real key. Sending does not wait for that comparison.

Display names are labels. They are not authenticated.

## Integrity

AES-GCM associated data covers version, kind, id, origin, and destination. A relay who edits those fields fails decryption. A relay who edits TTL, hop count, or path is not caught by the tag, because those fields change at every hop on purpose. A relay can therefore stretch a path or drop the packet. The TTL cap limits how long a loop can live, and the seen-id set limits replay into the chat UI.

Duplicate unicast ids are not shown twice. The destination does send another ack, so a lost ack can still be repaired. That repeat ack is intentional.

## Forward secrecy

There is none against a later theft of the recipient private key. The ephemeral X25519 key is mixed in, but the recipient's static private key is on both Diffie-Hellman legs, so a future copy of that key plus a recording opens old unicasts. This is not the Signal Double Ratchet. A stolen phone in the present exposes its SQLite private key and every broadcast key it has stored, and therefore its old messages.

## What this does not try to stop

- A malicious app participant reading broadcasts they were keyed for.
- A relay refusing to forward.
- A relay inventing a fake peer.
- Seizure of an unlocked phone.
- Malware on the sender or recipient.
- People looking at the screen.

## Keys at rest

Android reads precise location when the user opens the location-sharing prompt or starts walking directions. A confirmed share sends one coordinate pair as encrypted 1:1 chat text. The shared point is stored with that chat on both devices. GPS fixes used for directions stay on the navigating handset, and the offline map needs no network lookup.

Private keys live in `hopline.db` on app storage. The database is not separately encrypted. Android app storage is the boundary. Root access or a backup that includes the database copies the keys.
