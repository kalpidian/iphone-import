# iPhone Import

A free, open-source Mac app that copies photos and videos from an iPhone to a folder on your Mac. It does one job that Apple's Image Capture does, and fixes what people complain about in it.

![iPhone Import in dark mode, demo data, 12 items selected](docs/screenshots/demo-dark-selected.png)

*Screenshots use the built-in demo mode, not real photos.*

## Why

Image Capture users report the same problems again and again: it freezes on large libraries, the iPhone disconnects mid-import, "delete after import" sometimes leaves files on the phone, there is no way to show only photos or only videos, Shift+Click selection is clumsy, and the app has not changed in years.

## What it does

- **Photos / Videos filter.** One click. Live Photo clips and edit records (`.AAE`) travel with their photo and never clutter the Videos list.
- **Grid grouped by day**, with **Select day** and **Select all shown**. No Shift+Click needed.
- **Delete from iPhone after import**, off by default, next to the Import button where you can see it.
- **Honest deletion.** A file is deleted from the phone only after its copy on the Mac is checked: a new copy by its size, a file that is already on the Mac byte for byte. Nothing is deleted if a different iPhone is connected. Afterwards the app lists the phone again and names any file that is still there, with the reason.
- **Survives interruptions.** Every step is written to a ledger. After a drop, a crash or a failed file, "Resume last import" continues where it stopped and never saves a file twice. It keeps the original import's choices: the same files, the same delete setting, and it deletes only on the same iPhone.
- **Light and dark**, following your Mac's setting, with an override in Settings.

![iPhone Import in light mode, demo data](docs/screenshots/demo-light.png)

## Install

Needs macOS 14 or later, on an Apple Silicon or Intel Mac.

1. Download **iPhone-Import-1.0.0.dmg** from the [latest release](https://github.com/kalpidian/iphone-import/releases/latest).
2. Open the downloaded file and drag **iPhone Import** onto the **Applications** folder.
3. Open iPhone Import from Applications. macOS warns that it cannot verify the app. Close the warning: click **Done** (macOS 15 and later) or **Cancel** (macOS 14). Do not click **Move to Trash**.
4. Open **System Settings**, then **Privacy & Security**. Scroll down to **Security** and click **Open Anyway** next to iPhone Import.
5. macOS asks once more. Click **Open Anyway** (or **Open**), then enter your password or use Touch ID.
6. iPhone Import opens. From now on it opens normally.

Why step 4: the app is free and its source is public, but it is not notarized by Apple, which costs USD 99 a year. macOS asks you to confirm it once.

## How it stays reliable

Apple's ImageCaptureCore framework, which Image Capture also uses, sends signals that cannot be trusted. On the test iPhone it reported "Please unlock" (error -9943) on every connect while the phone was unlocked, then delivered all 2,358 files on the "failed" connection, and sent its "list complete" signal only once, during the failure (runs 1 to 3 and R1 in [docs/evidence](docs/evidence/2026-12-spike.md)).

So iPhone Import decides from evidence instead:

| Apple says | iPhone Import checks |
|---|---|
| Locked / connection failed | Did files arrive? If yes, it is connected. If not, retry every 5 s for 1 minute. |
| List complete | Has the file count stopped growing for 2 s? |
| Delete succeeded | Is the file really gone when the phone is listed again? |

## Measured on a real iPhone

| What | Result | Run |
|---|---|---|
| Phone listed and ready | 2,358 files in 2.7 s | C1 |
| Copy speed | 20 files, 46.6 MB, in 1.7 s (27.1 MB/s) | R2 |
| Copied size matches the phone | 20 of 20 | R2 |
| Large import | 300 items in 61.5 s, 0 failed | C6 |
| Delete with verification | 12 of 12 files confirmed gone, 0 deleted without a verified copy | manual test #6 |

Runs are described in [docs/evidence/2026-12-spike.md](docs/evidence/2026-12-spike.md) and [docs/manual-test.md](docs/manual-test.md). One iPhone, one Mac: these are not benchmarks.

## Build and run

Needs macOS 14 or later and Xcode.

```sh
./scripts/bundle-app.sh
open "build/iPhone Import.app"
```

To make the installer (`build/iPhone-Import-<version>.dmg`), run `./scripts/make-dmg.sh`.

Try it without an iPhone:

```sh
open "build/iPhone Import.app" --args --demo
```

Demo mode shows made-up items, copies dummy files to a temporary folder by default, and never deletes.

Run the tests:

```sh
swift test
```

## The ledger

Each import writes one plain-text file to `~/Library/Application Support/iPhone Import/ledgers/`, one line per step:

```json
{"file":"IMG_0100.MOV","step":"copied","bytes":500000000,"t":"2026-01-01T10:00:00Z"}
{"file":"IMG_0100.MOV","step":"checked_on_mac","savedAs":"IMG_0100.MOV","t":"2026-01-01T10:00:00Z"}
{"file":"IMG_0100.MOV","step":"gone_from_phone","t":"2026-01-01T10:00:00Z"}
```

Open it in any text editor to see exactly what happened to each file. Ledgers older than 30 days are deleted.

## Known limits

- ImageCaptureCore error -9934 sometimes stops a copy of a large video, without a cable pull. Cause not known. The import stops safely, deletes nothing, and can be resumed.
- An original whose edited version (`IMG_E1234`) stays on the phone is not deleted: the iPhone may remove both together. Import both to delete them.
- File names repeat on real iPhones (14 repeated names on the test phone, run R1). Each file is tracked by its own id, and a second file with the same name but different bytes is saved as `name (2).ext`.
- Not in version 1: sorting into date folders, merging Live Photos into one file, converting to JPEG.

## Security

The app was reviewed for security before publishing: threat model, two independent audits, a test that reproduces each finding, and a fix for each real one. See [docs/security/2026-12-14-review.md](docs/security/2026-12-14-review.md). The app is ad-hoc signed and not notarized, so build it from source as shown above.

## Design

- [Design document](docs/superpowers/specs/2026-12-13-iphone-import-design.md)
- [Build plan](docs/superpowers/plans/2026-12-13-iphone-import-v1.md)
- [Visual mockup](docs/design/ocean-light-dark-v4.html)

## Licence

MIT. See [LICENSE](LICENSE).
