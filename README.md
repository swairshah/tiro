# <img src="assets/icon.png" width="32" alt="" align="top"> Tiro

A little scribe by your cursor. Press right `⇧` + right `⌥` on whatever you're reading: Tiro takes a note that remembers the page, what you had selected, a picture of it, and when. Find it later on a calendar, by searching, or from the command line.

Named after [Tiro](https://en.wikipedia.org/wiki/Marcus_Tullius_Tiro), Cicero's secretary, who took notes fast enough to need his own alphabet. Needs macOS 26.

![A day's notes as a timeline](assets/day.png)

## Use

- **Start:** press right `⇧` and right `⌥` together and let go. A line to write on unrolls from the drop.
- **Add to it:** click back on the page and Tiro goes to wait at the side of the screen, following you to other screens and Spaces. Select something and press the keys again to add it, on that page or any other. Point at a picture and press the keys to add exactly that picture. Hold the keys and drag to add a part of the screen; while a note is open, `⌘⇧4` does the same, and so does `⌥4` unless Hearsay is taking dictation (Tiro takes it before macOS does, so screenshot apps like Fairy Cursor don't grab it). `⌘V` in the line adds a picture from the clipboard. Press the keys with nothing new selected, or click Tiro, to write more.
- **Say it:** with [Hearsay](https://github.com/swairshah/hearsay) running, hold right `⌥` while a note is open and what you say goes into the note, even while you read in another app. Tiro listens at the side until you let go. `esc` takes it back like anything else.
- **Save it:** press the keys twice, from anywhere, or `return` in the line (`⇧ return` starts another line).
- **Take back the last thing:** `esc` within a few seconds of adding something. In the line, `esc` puts it away and Tiro waits at the side (with nothing in the note yet, there's no note). `⌘Z` undoes.
- **Let go of all of it:** shake the cursor. It goes to the Trash; menu bar → Bring Back.
- **Aim:** while the keys are down, the drop says which window it's about: the one under your cursor.
- **Library:** menu bar → Open Tiro. Day, Month or All; `⌘F` to search; arrows to move; `return` to go back to the page, scrolled to what you selected.

Write `#tags` in the text. Search takes words, `"phrases"`, `-not`, `site:arxiv.org`, `app:Xcode`, `#tag`, `on:yesterday`, `since:7d`, `before:2026-11-01`, `has:quote`.

Hearsay's key is right `⌥` too. Pressing `⇧` first, or both within half a second, is Tiro's; holding `⌥` alone is Hearsay's. Turn off talking into notes in Settings to have Hearsay type at the cursor as usual.

Each web page a note was taken on is kept as an article too, cleaned up the way Firefox's Reader View does it ([Readability](https://github.com/mozilla/readability)), and shown under the note. Tiro reads it as the site serves it; for pages that need you signed in, turn on **Ask the browser for the page** in Settings.

## What a note keeps

What you typed, what was selected, the page's title and address, the site and what on it (`owner/repo PR #13`, `arXiv:1706.03762`), the app and window, a screenshot, any clips, the time, and (for searching) the page's text and the words read off the picture. With *Ask the browser for author and date* on, those too.

A note can gather from several pages; each piece remembers its own.

Some apps are read more closely, so there's more to find and a way back:

| app | what's kept | goes back to |
|---|---|---|
| Ghostty, iTerm, Terminal, Rex, kitty, WezTerm, Warp… | directory, program and command in front, repository, branch, ssh host, tmux window | the folder |
| Obsidian | note, vault, path, the note's text | the note |
| VS Code, Cursor, Windsurf, Zed, Xcode… | file, line, repository, branch | the line |
| Finder | folder, what's selected | the folder |
| Slack, Discord | channel or person, workspace | the conversation's page, if the app says |
| YouTube | how far in | that moment |
| Preview and other document apps | file, page | the file |

Anything that looks like a secret in a command line is masked, and environments are never read. Password managers are never pictured or read. Nothing leaves your Mac.

## Files

One folder per note, in `~/Tiro` unless you choose another. It's plain Markdown with front matter, so it works with Obsidian, git, grep, or anything else:

```
~/Tiro/2026-11-25/1432-k7h2mx9p/
  note.md          what you wrote, and where
  screenshot.jpg   the page
  clip-1.png       what you drew around
  page.txt         the page's text
  screen.txt       the words on the picture
```

The search index (`~/Tiro/.tiro`) is only a cache; delete it any time.

## Command line

Settings → Command line → Install, or link it yourself: `ln -s /Applications/Tiro.app/Contents/Resources/bin/tiro /opt/homebrew/bin/tiro`

```sh
tiro search "layer norm"                # best match first
tiro search 'attention site:arxiv.org since:30d' --json
tiro day yesterday                      # a day as Markdown
tiro page https://arxiv.org/abs/1706.03762
tiro show latest --page                 # with the text of the page
tiro screenshot latest                  # path of the picture
tiro add "a thought" --url https://… --tag idea
tiro open k7h2                          # show it in the app
```

It reads the files directly, so the app needn't be running. `--json` works on everything that lists. `tiro skill` prints instructions for an AI agent: `mkdir -p ~/.claude/skills/tiro && tiro skill > ~/.claude/skills/tiro/SKILL.md`

## Build

Xcode 26, or just its command line tools.

```sh
scripts/bundle.sh --install   # build, copy to /Applications, launch
scripts/bundle.sh --run       # build and launch from build/
scripts/test.sh
```

Then allow **Accessibility** and **Screen Recording** when the guide asks, and reopen Tiro. It's signed with your Apple Development certificate if you have one, so macOS remembers across rebuilds.

```
sources/
  core/   notes, files, search, page parsing, the key gesture (no AppKit, tested)
  app/    mascot, capture, interpreters (one per family of apps), composer, library, windows
  cli/    the tiro command
```

To teach Tiro another app, write an `Interpreter` in `sources/app/interpreters` and list it in `Interpreters.all`; put parsing that can be tested without the app in `sources/core/Interpretation.swift`.

`TIRO_HOME=/some/folder` uses another library. `TIRO_DEBUG=1` logs. `TIRO_DEMO=month` (or `search:words`, `note:<id>`, `settings`, …) shows one view without taking over.

## License

MIT. The look, and parts of the interface code, come from [Fairy Cursor](https://github.com/Rrrima/fairy-cursor) by Rima Cao (MIT); see [LICENSE](LICENSE). Barlow is under the SIL Open Font License.
