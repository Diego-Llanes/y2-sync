<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/icon-dark.png">
    <img src="docs/images/icon-light.png" alt="" width="128">
  </picture>
</p>

<h1 align="center">Y2 Sync</h1>

<p align="center">
  <b>Your music library, on your Innioasis Y2.</b><br>
  A Mac app for a Y2 running <a href="https://github.com/SchulzCode/Y2Reborn">Reborn</a>.
</p>

<p align="center">
  <a href="https://diego-llanes.github.io/y2-sync/">Website</a> · <a href="#install">Install</a> · <a href="CHANGELOG.md">What's new</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/albums-dark.png">
    <img src="docs/images/albums-light.png" alt="Every album on the Y2, shown as a grid of covers" width="100%">
  </picture>
</p>

Plug in your Y2 and your music is there: browse it, add to it, and keep it tidy.

## Features

| | |
| --- | --- |
| **Browse** | Albums, artists and songs on your Y2, with covers and search |
| **Add music** | Drop in a folder, tick albums, send them. Skips what's already there |
| **Edit** | Titles, artists, genres, years and covers, for an album or one song |
| **Fix tags** | Finds tags that Reborn shows badly and suggests better ones |
| **Find covers and info** | Spots what's missing and, when you ask, looks it up online |
| **Find duplicates** | Albums and songs you have twice |
| **Delete** | Songs and albums, after asking |
| **Keep going** | A dropped USB connection picks up where it left off |
| **Check everything** | Songs are read back from the Y2 to be sure they arrived whole |
| **Back up** | Can keep a copy on your Mac of every song before it changes |

## A closer look

**Your library**
- Browse by album, artist or song, and search it all.
- Edit titles, artists, genres and years. Drag a picture onto an album to give it a cover.
- Opens in a second or two, once it has read your music the first time.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/album-dark.png">
    <img src="docs/images/album-light.png" alt="An album page with its cover and songs" width="100%">
  </picture>
  <br><em>An album</em>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/artists-dark.png">
    <img src="docs/images/artists-light.png" alt="Artists in a list, with one artist's albums beside it" width="100%">
  </picture>
  <br><em>Artists</em>
</p>

**Adding music**
- Drop in a folder, tick the albums you want, and press **Add to Y2**.
- Knows what's already on the player, even in a folder with another name, and sends only what's missing.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/add-dark.png">
    <img src="docs/images/add-light.png" alt="Albums in a folder on the Mac, ticked and ready to add" width="100%">
  </picture>
  <br><em>Adding music</em>
</p>

**Tidying up**
- Suggests fixes for tags that Reborn shows badly. You pick which ones to use.
- Spots missing covers, years, titles and genres. When you ask, it looks them up online and you choose what to use.
- Finds albums and songs you have twice.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/fixes-dark.png">
    <img src="docs/images/fixes-light.png" alt="Suggested fixes, with old and new values side by side" width="100%">
  </picture>
  <br><em>Suggested fixes</em>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/found-dark.png">
    <img src="docs/images/found-light.png" alt="Covers and a year found online for one album, ready to tick" width="100%">
  </picture>
  <br><em>Found online</em>
</p>

## Install

You need macOS 14 or later and [Homebrew](https://brew.sh).

```sh
brew install diego-llanes/tap/y2-sync
y2-sync
```

Homebrew builds it on your Mac, which takes a minute or two.

<details>
<summary>Build it yourself</summary>

```sh
brew install libmtp taglib pkgconf ffmpeg
git clone https://github.com/Diego-Llanes/y2-sync.git
cd y2-sync
./build-app.sh
open "Y2 Sync.app"
```

</details>

## Use

| To… | Do this |
| --- | --- |
| Add music | Drop a folder on the window, or press **+**. Tick albums, then **Add to Y2** |
| Edit an album | Open it → **Edit Info** → **Save** |
| Add a cover | Drag a picture onto an album, open the album, then **Save…** |
| Fix tags | **Suggested Fixes** → tick what you want → **Apply and Save…** |
| Find covers and missing info | **Missing Info** → tick albums → **Look Up Online…**, then pick what to save |
| Remove a duplicate | **Duplicates** → **Delete…** on the copy you don't want |

Afterward, let Reborn scan its library again so it shows the changes.

### Tags it can fix

| Problem | Before | After |
| --- | --- | --- |
| Several artists in one name | `SZA & Don Toliver`, `A feat. B & C` | `SZA;Don Toliver`, `A;B;C` (one entry each) |
| Artist stuck to the album | `SZA - SOS Deluxe Lana` | `SOS Deluxe Lana` |
| Messy genres | `Pop, 2016, LP` | `Pop` |
| Curly apostrophes in artists | `Destiny’s Child` | `Destiny's Child` |
| Split-up albums | mixed or missing album artist | one album artist |
| Missing title, track number or album | empty | taken from the file or folder name |

It leaves real band names alone: `Simon & Garfunkel` stays whole.

## Looking after your music

- **Adding never overwrites.** Songs already on the player are skipped.
- **Every change is checked.** A new copy goes over first and is read back byte for byte. Only then does the old one go.
- **Nothing is deleted without asking.** Once you say yes, though, it's gone for good.
- **A loose cable is fine.** If the connection drops, it reconnects and carries on with the same song.
- **Files on your Mac** change only when you save edits to them.
- **Nothing goes online unless you ask.** A lookup sends artist and album names to [MusicBrainz](https://musicbrainz.org) and the
  [Cover Art Archive](https://coverartarchive.org), and only suggests changes.

> [!TIP]
> This is a young app, tested on one Y2. As with any music player, keep a copy of songs you can't replace.

## Development

Swift and SwiftUI, with [libmtp](https://github.com/libmtp/libmtp) for USB and [TagLib](https://taglib.org) for tags.
libmtp can crash when the connection drops, so it runs in a helper that the app restarts.

```sh
./build-app.sh           # build the app
tests/run.sh             # test the USB code against a pretend player that keeps crashing
scripts/screenshots.sh   # remake the pictures on this page (no player needed)
.build/release/Y2Sync --demo   # try the app with a made-up library
```

| Path | What's there |
| --- | --- |
| `Sources/Y2Sync` | The app: library, tag rules, adding and saving |
| `Sources/Y2Sync/Views` | The windows |
| `Sources/Y2MTP` | Talking to the player: `y2mtp.c` uses libmtp, `y2proxy.c` runs it in the helper |
| `scripts` | The icon and the pictures, both drawn by code |
| `tests` | The pretend player and its tests |

Good to know: the app force-quits `ptpcamerad`, a macOS camera helper that grabs the player; macOS restarts it by
itself. Checking that a fix left the audio alone needs `ffmpeg`, and is skipped without it.

Not affiliated with Innioasis, Y2Linux or Reborn. The music in the pictures is made up.

## License

[MIT](LICENSE)
