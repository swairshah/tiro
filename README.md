# <img src="assets/icon.png" width="34" alt="" align="top"> Tiro

**Notes on whatever you're reading, without leaving it.**

Press two keys over a web page, a paper, a terminal or a note in Obsidian, and Tiro starts a note about it. Highlight a sentence, point at a picture, talk if you'd rather not type. Tiro keeps the page, what you picked out of it and what you said, in the order it happened, and you find it again by day or by searching.

Named after [Tiro](https://en.wikipedia.org/wiki/Marcus_Tullius_Tiro), Cicero's secretary, who took notes fast enough to need his own alphabet.

![A day's notes in Tiro's library, one of them open](assets/library.png)

## Install

```sh
brew install --cask swairshah/tap/tiro
```

(If Homebrew asks you to trust the tap first, run `brew trust swairshah/tap` and try again.)

This also puts the `tiro` command on your path. Or download the latest `.dmg` from [Releases](https://github.com/swairshah/tiro/releases) and drag Tiro to Applications.

Tiro needs **macOS 26** (Tahoe). On first launch it asks for two permissions, and a short guide walks you through them:

- **Accessibility**, to hear its keys and read the page you're on
- **Screen Recording**, to keep a picture of what you pick out

Tiro lives in the menu bar as a little pencil. Click it to open your notes; right-click for the menu.

## Taking a note

Hold **right ⇧ and right ⌥** together and let go. A line unrolls by your cursor, already knowing the page you're on. Type a thought, or don't.

![Taking a note on a Wikipedia page](assets/taking.png)

Click back on the page and the line folds away. Tiro waits at the edge of the screen, following you across screens and Spaces, while you gather more:

| to | do this |
|---|---|
| add a **highlight** | select text, press the keys |
| add a **picture** from the page | point at it, press the keys |
| add a **part of the screen** | hold the keys and drag, or press **⌘⇧4** |
| **talk** instead of typing | hold right **⌥** (with [Hearsay](https://github.com/swairshah/hearsay)) |
| write more | press the keys with nothing selected, or click Tiro |
| **save** it | press the keys **twice**, from anywhere |
| take back the last thing | **esc**, right after adding it |
| let go of all of it | **shake** the cursor (it's in the Trash if you change your mind) |

A note can gather from several pages, apps and windows. Each part remembers where it came from.

### Talking

With [Hearsay](https://github.com/swairshah/hearsay) running, hold right ⌥ while a note is open and say what you think. Your words go into the note at the moment you said them, between the highlights and pictures around them, even while you keep reading in another app. A moment after you stop, what you said shows by the cursor, so you know it landed.

![What you said, shown by the cursor](assets/talking.png)

Screenshots you take with Hearsay while talking (⌥4) land in the note too, where you took them.

## Reading it back

Each note reads like the moment you took it: the page, what you highlighted, the pictures you picked and what you said, in order. Under each page is the article itself, cleaned up the way Firefox's Reader View does it, so you can read the source again without the clutter around it.

<p align="center"><img src="assets/note.png" width="520" alt="A note: a highlight, a picture of a manuscript and what was said about it, with the page's article above"></p>

- **By day:** a calendar and a timeline of the day, newest first.
- **By searching:** `⌘F` finds words in what you wrote and said, what you highlighted, the pages, and the text inside pictures. Try `"exact phrase"`, `-without`, `site:arxiv.org`, `app:Xcode`, `#tag`, `since:7d`, `on:yesterday`, `has:quote`.
- **Back to the source:** *Open page* takes you to the page, scrolled to what you highlighted, or to the folder, file or line you were in.
- **Pictures:** click one to see it large, and select text in it as you would in Preview.
- Make the note panel wider by dragging its edge, and the text bigger in Settings.

Write `#tags` anywhere in a note. Put ```` ``` ```` around code and it's kept as code.

## It knows your apps

Tiro reads a little more from some apps, so there's more to find later and a way back:

| app | it keeps | and goes back to |
|---|---|---|
| Chrome, Safari, Arc, Firefox… | the page, its title, site and author, the article | the page, at what you highlighted |
| Ghostty, Terminal, iTerm, kitty, WezTerm, Warp… | the folder, the command running, the git branch | the folder |
| Obsidian | the note and its vault | the note |
| VS Code, Cursor, Zed, Xcode… | the file and line, the branch | the line |
| Finder, Preview | the folder or file, the page | the file |
| Slack, Discord | the channel or person | the conversation |
| YouTube | how far into the video | that moment |

## Your notes are yours

Everything stays on your Mac. Each note is a folder of ordinary files in `~/Tiro` (or wherever you choose), so it works with Obsidian, git, Spotlight and backups:

```
~/Tiro/2026-11-28/0914-k7h2mx9p/
  note.md        what you wrote and said, and where
  clip-1.png     what you picked out
  page.html      the page's article
```

Password managers are never read or pictured, and anything that looks like a secret in a terminal is masked. Tiro's own windows never show up in screenshots.

## For AI agents

Tiro comes with a `tiro` command (installed by Homebrew, or Settings → Command line → Install), so Claude, Codex and other agents can search what you've read and noted:

```sh
tiro search "layer norm since:30d" --json
tiro day yesterday
tiro show latest --page
```

`tiro skill` prints instructions an agent can follow: `mkdir -p ~/.claude/skills/tiro && tiro skill > ~/.claude/skills/tiro/SKILL.md`

## Building from source

```sh
git clone https://github.com/swairshah/tiro && cd tiro
scripts/bundle.sh --install   # build, copy to /Applications, open
scripts/test.sh
```

Needs Xcode 26 (or its command line tools). The code is in `sources/core` (notes, files, search; tested), `sources/app` (the app) and `sources/cli` (the `tiro` command).

## Credits

MIT licensed. Tiro's look, and parts of its interface, come from [Fairy Cursor](https://github.com/Rrrima/fairy-cursor) by Rima Cao (MIT). Articles are cleaned up with Mozilla's [Readability](https://github.com/mozilla/readability) (Apache 2.0). Set in [Barlow](https://github.com/jpt/barlow) and [Google Sans Code](https://github.com/googlefonts/googlesans-code) (SIL Open Font License). See [LICENSE](LICENSE).
