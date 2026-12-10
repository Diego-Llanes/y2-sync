<h1 align="center">Y2 Sync</h1>

<p align="center">
  <b>Your Innioasis Y2's music, from your Mac.</b><br>
  Add albums, fix messy tags and clear out duplicates, for a Y2 running
  <a href="https://github.com/SchulzCode/Y2Reborn">Reborn</a>.
</p>

<p align="center">
  <img src="docs/images/library.png" alt="Every album on the Y2, shown as a grid of covers" width="100%">
</p>

Plug in the Y2 and everything on its SD card shows up. The first look takes about 20 seconds for 800 songs; after that,
one or two, because only new songs are read.

## What it does

**Adding music**
- Drop in a folder, check the albums and covers, and press **Sync to Y2**.
- Spots albums already on the player, even in a folder with another name, and sends only what's missing.
- Shows the speed and the time left.

**Looking after the player**
- Browse it as albums or one long list of songs, and search it.
- Edit titles, artists, albums, genres and years.
- Find albums you have twice and delete the copy you don't want.
- Drag a cover onto an album, from Finder or a web browser.

**Fixing tags**
- Suggests fixes for tags Reborn shows badly, on your Mac or straight on the player.
- You see the old and new values, and tick the ones you want.

<p align="center">
  <img src="docs/images/fixes.png" alt="Suggested fixes for an album, with old and new values side by side" width="100%">
  <br><em>Suggested fixes: two artists sharing one name, and a name stuck to the album</em>
</p>

<p align="center">
  <img src="docs/images/album.png" alt="An album open beside the grid, with its cover and track list" width="100%">
  <br><em>An album and its songs</em>
</p>

<p align="center">
  <img src="docs/images/edit.png" alt="The Edit info window, with fields for the album and each song" width="100%">
  <br><em>Editing an album on the player</em>
</p>

<p align="center">
  <img src="docs/images/songs.png" alt="All songs on the player in a sortable list" width="100%">
  <br><em>Every song on the player</em>
</p>

## Install

You need a Mac with macOS 14 or later, Xcode's command line tools and [Homebrew](https://brew.sh).

```sh
brew install libmtp taglib pkgconf ffmpeg
git clone https://github.com/Diego-Llanes/y2-sync.git
cd y2-sync
./build-app.sh
open "Y2 Sync.app"
```

## Use

| To… | Do this |
| --- | --- |
| Add music | **Add music from this Mac…** → **Apply** any fixes you want → **Sync to Y2** |
| Fix the player's tags | **Music on the Y2** → **Apply** → **Save applied fixes to Y2** |
| Edit an album | Open it → **Edit info** → **Save** |
| Remove a duplicate | **Music on the Y2** → **Duplicates** → open an album → **Delete…** beside the copy to lose |

When you're done, let Reborn scan its library again so it shows the changes.

## What it fixes

| Problem | Before | After |
| --- | --- | --- |
| Several artists in one name | `SZA & Don Toliver`, `A feat. B & C` | `SZA;Don Toliver`, `A;B;C` (one entry each) |
| Artist stuck to the album | `SZA - SOS Deluxe Lana` | `SOS Deluxe Lana` |
| Messy genres | `Pop, 2016, LP` | `Pop` |
| Curly apostrophes in artists | `Destiny’s Child` | `Destiny's Child` |
| Split-up albums | mixed or missing album artist | one album artist |
| Missing title, track number or album | empty | taken from the file or folder name |

It leaves real band names alone: `Simon & Garfunkel` stays whole.

## Is it safe?

It's young, and tested on one Y2. **Keep a copy of any music you can't replace.**

- **Syncing only adds files.** Names already on the player are skipped.
- **Saving fixes replaces files, carefully.** Each new copy goes over beside the old one and is read back byte for byte.
  Only then is the old one deleted.
- **Deleting is permanent.** The app asks first, but keeps no copy.
- **If the USB link drops,** it reconnects and carries on with the same song.
- **Mac files** change only when you save fixes to them. Backups are optional and off by default.

Two things to know: the check that a fix left the audio alone needs `ffmpeg`, and is skipped without it. And the app
force-quits `ptpcamerad`, the macOS camera helper that grabs the player; macOS starts it again by itself.

## Development

Written in Swift and SwiftUI, with [libmtp](https://github.com/libmtp/libmtp) for USB and
[TagLib](https://taglib.org) for tags. libmtp can crash when the link drops, so it runs in a helper process that the app
restarts.

```sh
swift build -c release   # build
tests/run.sh             # test the USB engine against a pretend player that keeps crashing
```

| Path | What's there |
| --- | --- |
| `Sources/Y2MTP` | Talking to the player: `y2mtp.c` uses libmtp, `y2proxy.c` runs it in the helper |
| `Sources/Y2Sync` | The app: scanning, tag rules, syncing, saving and windows |
| `tests` | The pretend player and its tests |

Not affiliated with Innioasis, Y2Linux or Reborn. Album covers in the pictures belong to their owners.
