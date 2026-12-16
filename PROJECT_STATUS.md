# Project status

type: mobile
repo: https://github.com/MrAhmed31/hopline (fork of https://github.com/mafzalkalwardev/hopline)
live: https://mrahmed31.github.io/hopline/ (landing page); https://github.com/MrAhmed31/hopline/releases/tag/v0.1.1-preview.2 (preview APK)

- [x] 0 intake done
- [x] 1 docs done
- [x] 2 github done
- [x] 3 issues done
- [x] 4 backend done
- [x] 5 frontend done
- [x] 6 review done
- [x] 7 media done
- [x] 8 readme done
- [x] 9 ship done
- [x] 10 closeout done

## Notes

- 2026-12-07 — Name: Hopline. Idea: phones chat with no internet by hopping messages across nearby phones. Type is `mobile`. The PRD names Flutter, so the web/api/cli/library skip table does not drop the interface. GitHub Pages is not a fit; delivery is the Android debug APK.
- Intake used the existing public repository at this workspace root. A second `~/Projects/hopline` tree was not created.
- Copyright holder is Muhammad Afzal Kalwar, matching `LICENSE`. `git config user.name` is the agent identity, not the author.
- Phase 2 — the public repo already existed. Description was already set. `gh repo edit` for topics returned HTTP 403. Topics to add when a write token is available: `flutter`, `dart`, `mesh-network`, `offline-chat`, `bluetooth`, `wifi-direct`, `android`, `nearby-connections`.
- Phase 3 — tracker is GitHub, triage labels are the canonical five, domain docs are single-context. The PRD was the slice approval. Publishing issues was blocked by the same 403, and this run's GitHub CLI cannot create issues. Slices, in order, all `ready-for-agent` except the on-device radio check which is `ready-for-human`:
  1. Onboarding stores a name, device id, and keypair, and settings can show them.
  2. Two simulated phones exchange a 1:1 chat. Blocked by 1.
  3. Broadcast channel. Blocked by 2.
  4. Five-node TTL, dedupe, and ack. Blocked by 2.
  5. Encrypted payloads a relay cannot read. Blocked by 2.
  6. Offline queue retries when a peer returns. Blocked by 2.
  7. Android Nearby transport and permission copy. Blocked by 1. Human confirms on hardware.
  8. Mesh list, light and dark themes, narrow width. Blocked by 2.
- Phase 4 — in-memory transport, router, crypto, SQLite, and session tests are green.
- Phase 5 — Material 3 shell at 320, 768, 1024, and 1440. Motion uses Flutter, not GSAP, because GSAP does not drive Flutter widgets.
- Phase 6 — one pass. Lost peers are asserted. Threat model states that Nearby requests are auto-accepted. `flutter analyze` is clean and `flutter test` passes. No secrets. Radio and permission failures return a sentence. README commands match the Makefile.
- Phase 7 — logo, Open Graph image, workflow PNG, phone and wide screenshots, and a short `docs/media/demo.mp4` from those frames. Widget tests draw the Ahem squares unless the screenshot test loads the real fonts, so the README images were generated with `--dart-define=screenshots=true`. GIF skipped: the media skill limits GIFs to web projects. Favicon skipped: there is no website to serve one. The square logo is `docs/media/logo.png` and `docs/media/logo.svg`.
- Phase 8 — README follows the discovery order and includes routing, the phone demo, limits, and the roadmap.
- Phase 9 — the fork's landing page is published at https://mrahmed31.github.io/hopline/ from its `gh-pages` branch. The page downloads the v0.1.1 preview APK from https://github.com/MrAhmed31/hopline/releases/tag/v0.1.1-preview.2. The preview build is version 0.1.1+2; `main` remains v0.1.0 pending review.
- Phase 10 — no GitHub issues were opened, so none were closed. `graphify` is not on PATH and `gsd-tools.cjs` is not installed, so the graph step is skipped.
- 2026-12-16 — Verified the GitHub Pages landing page, its linked assets, sitemap, anchors, and preview APK return HTTP 200. The live page and v0.1.1 preview come from `offline-location-and-phone-fixes`; the default `main` branch remains v0.1.0.
