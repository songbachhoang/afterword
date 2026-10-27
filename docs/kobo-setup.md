# Setting up a Kobo for KOReader

Notes from setting up a Kobo Libra 2 (firmware 4.38). Check your own device's model and
firmware first: Settings → Device information.

## Before you start

- **Firmware must be 4.x.** NickelMenu, the launcher used here, does not support Kobo
  firmware 5.x or the 6.0 beta. Don't join those betas on a device you want KOReader on.
- **Back up `.kobo/`** (at least `KoboReader.sqlite` and `Kobo/Kobo eReader.conf`) before
  changing anything.

## Install

1. Install NickelMenu (or NiLuJe's One-Click Package from MobileRead, which bundles both).
2. Download `koreader-kobo-<version>.zip` from KOReader's releases and copy its `koreader`
   folder into `.adds/` on the Kobo.
3. Add a NickelMenu entry: a file `.adds/nm/koreader` containing
   `menu_item :main :KOReader :cmd_spawn :quiet :exec /mnt/onboard/.adds/koreader/koreader.sh`
4. Eject, then open NickelMenu → KOReader.

**Check the copy.** KOReader is about 1,000 files. In my install, Finder skipped 8 of them
without any error, and KOReader crashed on start with "module not found". Compare file
counts or checksums after copying, or copy with `rsync -rc`.

## Settings worth changing

- **Keep KOReader's files out of the Kobo library.** After the first eject, Kobo's own reader
  scanned `.adds/koreader` and listed 114 icon and licence files as books. Add this line under
  `[FeatureSettings]` in `.kobo/Kobo/Kobo eReader.conf`, then restart the Kobo:
  `ExcludeSyncFolders=(\\.(?!kobo|adobe).+|([^.][^/]*/)+\\..+)`
- **Stop macOS Spotlight indexing the Kobo:** create an empty `.metadata_never_index` file at
  the top of the drive.
- **Your books may be in a hidden folder.** Books synced through Kobo's Dropbox link live in
  `.kobo/books`. In KOReader: File browser → Settings → Show hidden files, open
  `.kobo/books`, long-press it → Set as HOME folder.
- **Book metadata location** (Settings → Document): choose KOReader's own settings folder, so
  KOReader doesn't put a `.sdr` folder next to every book inside Kobo's folders.
- **Clock:** if the Kobo's battery ran flat, its clock may reset (mine showed 2012). Connect
  to Wi-Fi once to set it; reading stats and spaced-repetition dates depend on it.

## What stays in Kobo's own reader

Kobo store books and library loans with DRM open only in Kobo's reader, and its Dropbox sync
runs only while it is open. Reading positions are not shared between the two readers, so
pick one per book.
