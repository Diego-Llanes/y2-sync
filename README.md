# Y2 Sync

A small Mac app for loading music onto an Innioasis Y2 running [Reborn](https://github.com/SchulzCode/Y2Reborn), and fixing messy tags on the way.

- **Sync:** drop in a music folder, preview albums and covers, send them to the SD card.
- **Fix tags:** on your Mac or straight on the player. You review every change first.
- **Manage the player:** browse what's on it, edit tags, delete songs, spot duplicate albums.
- **Add covers:** drag an image onto an album, from Finder or a browser.

## Install

Needs macOS 14+, Xcode's command line tools and [Homebrew](https://brew.sh).

```sh
brew install libmtp taglib pkgconf ffmpeg
./build-app.sh
open "Y2 Sync.app"
```

## Use

Plug in the Y2, then:

- **Add music:** drop in a folder → **Apply** the fixes you want → **Sync to Y2**.
- **Clean up the player:** **Music on the Y2** → **Apply** → **Save applied fixes to Y2**.
- **Remove duplicates:** **Music on the Y2** → **Duplicates** → pick an album → **Delete** the copy you don't want.

## What it fixes

| Problem | Before | After |
|---|---|---|
| Joined artists | `Name 1/Name 2`, `A feat. B & C` | `Name 1;Name 2`, `A;B;C` (one entry each) |
| Messy genres | `Pop, 2016, LP` | `Pop` |
| Curly apostrophes in artists | `Destiny’s Child` | `Destiny's Child` |
| Split-up albums | mixed or missing album artist | one album artist |
| Missing title, track number or album | empty | taken from the file or folder name |

## Is it safe?

It's young, and tested on one Y2. Keep a backup of music you can't replace.

- **Syncing only adds files.** It skips names already on the player.
- **Saving fixes does replace files.** Each new copy is checked first. On the Y2, it's also sent over and read back byte for byte before the old file is deleted.
- **Deleting is permanent.** The app asks first, but keeps no copy.
- **If the USB link drops,** it reconnects and picks up where it stopped. `tests/run.sh` checks this on a pretend player.
- **Mac files** change only when you save fixes to them. Backups are optional and off by default.
- The audio check needs `ffmpeg`. Without it, that check is skipped.
- It force-quits `ptpcamerad`, the macOS camera helper that grabs the player. macOS restarts it.

Not affiliated with Innioasis or Reborn.
