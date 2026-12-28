const f = import.meta.dir + "/samples/other.md";
const r = Bun.spawnSync(["osascript", "-l", "JavaScript", "-e", `ObjC.import("AppKit"); const u = $.NSWorkspace.sharedWorkspace.URLForApplicationToOpenURL($.NSURL.fileURLWithPath("${f}")); u.isNil() ? "" : $.NSBundle.bundleWithURL(u).bundleIdentifier.js`]);
console.log(r.stdout.toString().trim() || r.stderr.toString().trim());
