// Runs every example of the CommonMark spec through the parser that is inside the app.
const markdownit = (await import("../Vendor/markdown-it.min.js") as any).default;
const md = markdownit("commonmark"), norm = (s: string) => s.replace(/<blockquote>\n<\/blockquote>/g, "<blockquote></blockquote>");
const spec = await Bun.file(import.meta.dir + "/commonmark.json").json(), bad = spec.filter((e: any) => norm(md.render(e.markdown)) !== norm(e.html));
console.log(`${bad.length ? "FAIL" : "PASS"} commonmark: ${spec.length - bad.length} of ${spec.length} examples of the spec${bad.length ? ", not " + bad.map((e: any) => e.example).join(" ") : ""}`); process.exit(bad.length ? 1 : 0);
