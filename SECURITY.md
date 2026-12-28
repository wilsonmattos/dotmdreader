# Security

Markdown files come from anywhere, so opening one must be safe. Please report weaknesses privately.

**Use [Report a vulnerability](https://github.com/wilsonmattos/dotmdreader/security/advisories/new).** Do not open a public issue or pull request first. Say what an attacker could do and which version you used, and attach a small file that shows it.

Fixes go into the latest release only. dotMD Reader has not had an independent audit. This is a small free project with no bug bounty, and you will be credited if you want to be.

## In scope

- A script in a markdown file, a picture or a diagram that runs, in the app or in an exported HTML file
- A link that starts a program other than the browser or the mail app
- A file that makes the app read other files on the Mac and show or send them
- A network request that nobody asked for. Pictures that a file links from the web are loaded, and released copies ask GitHub once a day for a new version, both by design
- A way to make the app install something else than a signed update, or to keep people from hearing of one
- A save that damages a file, or that loses your edits or what another of your programs on this Mac wrote
- An exported file that holds removed text, comments or a path from the Mac

Released copies update themselves from the releases on GitHub, with the open source framework Sparkle. An update is installed only if both the list of updates and the disk image are signed with the project's update key, which is not on GitHub. Copies built from source have no updater.

Saving protects against your own programs on this Mac. macOS does not show an app which files the programs of another user have open, or those on another Mac that shares the drive. If one of them keeps a file open and goes on writing while you save, what it writes after that can be lost. What it wrote before is still noticed, and so is a file that it saves anew.

Software already running as you, such as malware, is outside what the app can protect against. A weakness in Sparkle or in one of the libraries in `Vendor/` is best reported to its own project, and please tell us too.

Official downloads come only from this project's [releases](https://github.com/wilsonmattos/dotmdreader/releases) and are signed by Rapid Crush, Inc. (team J946N9KNJQ).
