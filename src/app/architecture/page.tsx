import { readFileSync } from "fs";
import path from "path";
import Link from "next/link";

export const dynamic = "force-static";

const files: { title: string; file: string }[] = [
  { title: "1 · System architecture", file: "docs/ARCHITECTURE.md" },
  { title: "2 · Firestore security rules (firestore.rules)", file: "firestore.rules" },
  { title: "3 · GitHub Actions workflow (.github/workflows/build_apk.yml)", file: ".github/workflows/build_apk.yml" },
  { title: "4 · Flutter pubspec.yaml (flutter_app/)", file: "flutter_app/pubspec.yaml" },
  { title: "4b · Flutter folder structure (flutter_app/README.md)", file: "flutter_app/README.md" },
];

function read(f: string) {
  try {
    return readFileSync(path.join(/* turbopackIgnore: true */ process.cwd(), f), "utf8");
  } catch {
    return "(file not found)";
  }
}

export default function ArchitecturePage() {
  return (
    <main className="max-w-5xl mx-auto px-4 py-8 space-y-6">
      <Link href="/" className="btn-ghost inline-block">
        ← Chat Pro
      </Link>
      <h1 className="text-3xl font-extrabold">Architecture & deliverables</h1>
      {files.map((f) => (
        <details key={f.file} className="glass rounded-3xl p-5" open={f.file === "docs/ARCHITECTURE.md"}>
          <summary className="font-bold cursor-pointer">{f.title}</summary>
          <pre dir="ltr" className="mt-3 text-xs overflow-x-auto scroll-thin leading-relaxed whitespace-pre">
            {read(f.file)}
          </pre>
        </details>
      ))}
    </main>
  );
}
