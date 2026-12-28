<p align="center"><img src="Pictures/icon.png" width="128" alt="dotMD Reader icon: the letters .md on dark blue, with an amber dot"></p>

<h1 align="center">dotMD Reader</h1>

<p align="center">Markdown files open on your Mac as finished pages.<br>
<a href="https://github.com/wilsonmattos/dotmdreader/releases/latest"><b>Download for Mac</b></a></p>

Double-click a markdown file and you usually get its symbols, in a text editor. dotMD Reader shows the page they stand for, set so that a long file is easy to read. When the file changes on disk, the page follows, marks what is new and keeps your place. It is free, open source, and has no account to create.

<picture><source media="(prefers-color-scheme: dark)" srcset="Pictures/page-dark.png"><img src="Pictures/page.png" width="740" alt="A markdown file open as a page, with a large title, a picture and the start of a table"></picture>

- **Formats everything.** GitHub tables, task lists, footnotes, alerts, code in color, Mermaid diagrams, math, pictures and front matter.
- **Follows the file.** A change shows within half a second, in every open window.
- **Shows where you are.** The heading of the section stays beside the text.
- **Edits.** One button shows the plain markdown at the same spot.
- **Prints and exports,** to PDF or to one HTML file that needs nothing else.
- **Works offline.** The app sends nothing about you or your files.

**Contents:** [Install](#install) · [Updates](#updates) · [Reading](#reading) · [Files that change](#files-that-change) · [Editing](#editing) · [Print and export](#print-and-export) · [Shortcuts](#shortcuts) · [Privacy and safety](#privacy-and-safety) · [Build it yourself](#build-it-yourself)

## Install

You need an Apple silicon Mac and macOS 14.2 or newer.

1. Open the [latest release](https://github.com/wilsonmattos/dotmdreader/releases/latest) and download the **dotMD-Reader .dmg** file. You can ignore the source code files beside it.
2. Open the file and drag dotMD Reader onto **Applications**.
3. Open a markdown file with it. To make that the rule for every markdown file, choose **Open All Markdown Files with dotMD Reader…** from the dotMD Reader menu.

The app is signed by Rapid Crush, Inc. and checked by Apple.

### Updates

dotMD Reader looks for a new version when you first open it and then about once a day.

- **When there is one,** a bar at the top of the window says so. Choose **Update…** to see what is new and install it, or **Later**. The app closes, replaces itself and opens the same files again.
- **To look now,** choose **Check for Updates…** from the dotMD Reader menu.
- **To have updates install by themselves,** choose **Install Updates When Quitting** in the same menu.
- **To turn it off,** choose **Look for Updates Once a Day**, so that its check mark goes away.

Updates come from this project's [releases](https://github.com/wilsonmattos/dotmdreader/releases). GitHub sees that a copy of dotMD Reader asked, and the internet address it asked from. The request does not say which version you have, and nothing about you, your Mac or your files. The app installs only what is signed with the project's own update key. A copy that you build yourself has no updater. Your version is in the dotMD Reader menu, under **About dotMD Reader**.

## Reading

<picture><source media="(prefers-color-scheme: dark)" srcset="Pictures/drawn-dark.png"><img src="Pictures/drawn.png" width="740" alt="A section with a diagram, a formula and code in color"></picture>

- **Contents** lists every heading and takes you there.
- **Text** makes the words larger or smaller, and sets them in serif or sans. The View menu switches between light, dark and what your Mac uses.
- A wide table uses the free width of the window, and its headings stay in view while you scroll.
- A file opens again where you stopped reading.
- A diagram or formula that cannot be drawn shows its source and says so.

## Files that change

<picture><source media="(prefers-color-scheme: dark)" srcset="Pictures/live-dark.png"><img src="Pictures/live.png" width="740" alt="A list and a table with a small bar beside the two new lines"></picture>

This is for files that a program or another person is still writing. New text appears with a thin mark beside it, and the sentence you are reading does not move. When a change is out of view, a button names its section and takes you there. Where text was removed, a mark stays, and one click shows the old words, also when you open the file again days later.

## Editing

<picture><source media="(prefers-color-scheme: dark)" srcset="Pictures/edit-dark.png"><img src="Pictures/edit.png" width="740" alt="The plain markdown of the same section in the editor"></picture>

**Edit** opens the plain markdown at the place you were reading, and **Done** goes back to the page. Nothing reaches the file until you save, and a save changes only what you edited. If the file changes on disk while you edit, both versions are kept and you choose. A copy that the app makes, or a deleted file that you save again, can be read by you alone until you change that in the Finder, on a drive that knows permissions. ExFAT and FAT drives, such as most USB sticks, do not. When another program saves at the very moment you do, its version may stay beside the file, with “other version” in its name. While another of your programs has the file open for writing, the app does not save and says so. When the file was deleted, the window says so and asks before it closes, and Save writes it again, but not over a new file with that name.

macOS does not show the app what programs of **another user of this Mac** or on **another Mac that shares the drive** have open. What they wrote before you save is still noticed, and so is what they save later. But if such a program keeps the file open and goes on writing while you save, the words it adds after that can be lost. A file that belongs to another user is not saved in place, because it would become yours. For such a file, and for one that several people write in at once, use **Save As** and keep your edits in a file of your own.

## Print and export

Pages print dark on white, with headings kept beside their text and no row or picture cut in half. **Export** makes the same pages as a PDF, or one HTML file with everything inside. It opens in any browser, reads well on a phone, and holds no script and no path from your Mac.

## Shortcuts

| Command | Keys |
| --- | --- |
| Edit, and Done | Command-E |
| Contents | Command-J |
| Next change | Option-Command-Down |
| Find | Command-F |
| Text larger, smaller, normal | Command-Plus, Command-Minus, Command-0 |
| Text options | Shift-Command-T |
| Export as HTML, as PDF | Shift-Command-E, Shift-Command-P |
| Copy the whole page with its formatting | Shift-Command-C |
| Print | Command-P |

## Privacy and safety

- **What goes over the network.** Pictures that a file links from the web are loaded from there, as in a browser, so that website can see that somebody opened the file. Once a day the app asks GitHub for a [new version](#updates), which you can turn off. Nothing else.
- **A file cannot run anything.** Scripts in it are taken out before the page is shown, and a link opens only your browser, your mail app or another markdown file. Any other file is shown in the Finder.
- **Pictures from other folders.** A file can show pictures from anywhere on your Mac that you can open. When an exported page holds one from outside the file's folder, the app says so, because you may be about to send it.
- **What it keeps.** To mark what changed since you last read a file, the app keeps a private copy of the text of the last 300 files in `~/Library/Application Support/com.rapidcrush.dotmdreader`. **Forget What I Read** in the dotMD Reader menu deletes them.

Found a way around this? Please [report it privately](SECURITY.md).

## Build it yourself

You need Xcode 26 or newer in `/Applications`. Some of the checks also need [Bun](https://bun.sh) and Google Chrome.

```bash
bash build.sh            # build/dotMD Reader.app
bash check.sh list       # the names of the checks
bash check.sh live save  # run the ones that a change touches
bash check.sh ci         # what GitHub runs for every pull request
```

A copy you build has no Developer ID signature, so it is meant for your own Mac.

The app is Swift and AppKit. The page is drawn by the system's web view from `Web/`, with libraries at fixed versions in `Vendor/`. See [CONTRIBUTING.md](CONTRIBUTING.md) for the rules and for how a release is made.

## License

dotMD Reader is under the [MIT license](LICENSE). It is made with markdown-it, highlight.js, KaTeX, Mermaid and DOMPurify, whose licenses are in [Vendor/licenses](Vendor/licenses). Released copies also hold [Sparkle](https://sparkle-project.org), which updates them, with its license. The examples in `Tests/commonmark.json` come from the [CommonMark spec](https://spec.commonmark.org) by John MacFarlane, under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
