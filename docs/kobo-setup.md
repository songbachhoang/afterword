# Setting up a Kobo for KOReader

Notes from setting up a Kobo Libra 2 (firmware 4.38). Check your own device's model and
firmware first: Settings → Device information.

The easy way does all of this for you: unzip `Afterword-for-Kobo.zip` from the latest release
and double-click **Install Afterword**. On firmware 4.x it adds KOReader and NickelMenu if
they're missing, the home-screen entries, the library setting below, and Afterword. These
notes are the manual way, and what to know either way.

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

## Opening Afterword straight from the home screen

By default Afterword lives inside KOReader (top menu → the wrench/Tools tab → More tools →
**Afterword**). To skip the menus, a second NickelMenu entry launches KOReader straight into
the hub. `scripts/install.sh` installs it automatically whenever NickelMenu is on the Kobo
(it copies `device/nm/afterword` into `.adds/nm/`). The entry is:

```
menu_item :main :Afterword :cmd_spawn :quiet :exec env AFTERWORD_OPEN=1 /mnt/onboard/.adds/koreader/koreader.sh
```

`AFTERWORD_OPEN=1` is the only difference from the plain KOReader entry: the plugin reads it on
startup and shows the hub once the screen has settled. The normal **KOReader** entry still opens
to the file browser as before. Backing out of the hub leaves you in KOReader, not a dead end.

## Installing Afterword over Wi-Fi

After the first USB install, updates can go over Wi-Fi through KOReader's SSH server.

1. Once, over USB: put your Mac's public key on the Kobo, so no password is needed.
   ```
   mkdir -p /Volumes/KOBOeReader/.adds/koreader/settings/SSH
   cat ~/.ssh/id_ed25519.pub >> /Volumes/KOBOeReader/.adds/koreader/settings/SSH/authorized_keys
   ```
2. On the Kobo, with Wi-Fi on: **KOReader → Settings → Network → SSH server → Start**.
   It shows the Kobo's address.
3. On the Mac: `scripts/install.sh <that address>`.

The script copies Afterword to a side folder on the Kobo, reads it back to check every file,
and only then swaps it in, so a dropped connection never leaves half an install. Files
deleted from the repo disappear from the Kobo too. Restart KOReader afterwards. Leave
**Login without password** off: with it on, anyone on the same Wi-Fi can get in.

Once Afterword is public, the [AppStore plugin](https://github.com/omer-faruq/appstore.koplugin)
installs and updates it from the Kobo itself, using the `afterword.koplugin.zip` that each
GitHub release carries.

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
- **Every icon is a checkerboard square.** That square is KOReader's stand-in for an icon it
  couldn't load, and it means the icon files are gone from `.adds/koreader/resources/icons/`.
  On my Libra 2, Kobo's library had scanned KOReader's folder before the line above was in
  place, listed its 114 icon, picture and licence files as books, and removing those entries
  deleted the files. KOReader's `crash.log` shows `Failed to render SVG image file`. Fix: copy
  `resources/` from the KOReader release zip back onto the Kobo, then restart KOReader.
- **Clock:** if the Kobo's battery ran flat, its clock may reset (mine showed 2012). Connect
  to Wi-Fi once to set it; reading stats and spaced-repetition dates depend on it.

## What stays in Kobo's own reader

Kobo store books and library loans with DRM open only in Kobo's reader, and its Dropbox sync
runs only while it is open. Reading positions are not shared between the two readers, so
pick one per book.
