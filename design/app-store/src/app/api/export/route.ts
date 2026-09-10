import { promises as fs } from "node:fs";
import path from "node:path";
import { NextResponse } from "next/server";

export const dynamic = "force-dynamic";

// Keep a local copy as well as the browser download, so exports are easy to find.
export async function POST(request: Request) {
  const origin = request.headers.get("origin");
  const host = request.headers.get("host");
  if (!origin || !host || origin !== `http://${host}` || !["127.0.0.1:3007", "localhost:3007"].includes(host)) {
    return NextResponse.json({ error: "Invalid origin" }, { status: 403 });
  }
  const data = Buffer.from(await request.arrayBuffer());
  if (data.length > 100 * 1024 * 1024 || data[0] !== 0x50 || data[1] !== 0x4b) {
    return NextResponse.json({ error: "Invalid export" }, { status: 400 });
  }
  const name = `peach-screenshots-${Date.now()}.zip`;
  const folder = path.join(process.cwd(), "exports");
  try {
    await fs.mkdir(folder, { recursive: true });
    await fs.writeFile(path.join(folder, name), data, { flag: "wx" });
    return NextResponse.json({ name });
  } catch {
    return NextResponse.json({ error: "Could not save export" }, { status: 500 });
  }
}
