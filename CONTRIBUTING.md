# Contributing

Bug fixes and ideas are welcome. For anything larger than a small fix, open an issue first so nobody builds something that does not fit.

1. Fork the project and make one focused change.
2. Run the checks that your change touches, such as `bash check.sh live save`. `bash check.sh list` names them all. Their windows stay off the screen.
3. Add a check for what you changed, in `Tests/Checks.swift`. For a bug, it should fail before your fix.
4. Open a pull request. The checks run by themselves, and the maintainer decides what goes in.

Please keep to these rules, which protect the people using the app:

- No analytics, no new network requests and no new libraries without agreeing on them in an issue first.
- A file that was only opened is never written to. A save changes only what was edited.
- The page in `Web/` talks to the app only through `window.page` and `tell()`. `Web/doc.css` goes into exported files, `Web/app.css` never does.
- Libraries in `Vendor/` have fixed versions. Change one in `Vendor/fetch.sh`, run `bash Vendor/fetch.sh --pin`, and say why.
- Text in the app is short, plain American English. Avoid red, which some people cannot read on a dark background.
- Sample files and pictures hold invented text only.
- `Sources/Updates.swift` uses Sparkle only in released copies. Everything else must work without it. After a change to it or to `updates.sh`, run `bash Tests/updates.sh`, which needs a Developer ID.
- If a change shows on a screen, keep the README and its pictures in step. `bash check.sh look-readme` draws them from `Pictures/demo/` into `.harness/evidence/`.

## Making a release

Only the maintainer can do this. It needs the Developer ID, the key for Apple's notary service and the update key, which are all in the Keychain of one Mac. The first lines of `dmg.sh` and `updates.sh` explain the two files that say where.

```bash
NOTARY_KEY=<file> UPDATE_KEY=<file> bash dmg.sh
```

This leaves `dotMD-Reader-<version>.dmg` and `appcast.xml` in `dist/`, made from the committed files on `main`. **Attach both to the release `v<version>` before publishing it,** with the SHA-256 of the image in the notes. Installed copies read `appcast.xml` from the latest release, so a release without it stops updates for everyone until it is added. Do not edit either file, because both are signed. A second image of the same version is refused, because the first may have been handed out.

The version, such as 1.0.4, is set by hand: `CFBundleShortVersionString` in `Resources/Info.plist`. The build number is the day of the commit in New York and its place in that day, such as 2026122801. After 99 commits in a day it goes on as 2026122899.100. `Info.plist` in the app also names the commit (`SourceCommit`).

By contributing you agree that your work is shared under the project's [MIT license](LICENSE). Security problems go through [SECURITY.md](SECURITY.md), not a pull request.
