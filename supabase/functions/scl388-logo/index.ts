// SCL388 · Βιβλιοθήκη λογοτύπων. Δέχεται αρχεία ΜΟΝΟ με το κλειδί των Κεντρικών: ο έλεγχος γίνεται στη βάση (scl388_hq_logo_file_*).
// Ο χώρος αρχείων «scl388-logos» είναι κλειστός· μόνο αυτό το πρόγραμμα γράφει και δίνει προσωρινό σύνδεσμο προβολής (2 λεπτά) στα Κεντρικά.
const URL_ = Deno.env.get("SUPABASE_URL")!;
const KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const BUCKET = "scl388-logos";
const MAX = 5242880;
const ORIGINS = ["https://vprodro-spec.github.io"];
const MIME: Record<string, string> = { png: "image/png", svg: "image/svg+xml", jpg: "image/jpeg", webp: "image/webp" };
const sh = { apikey: KEY, Authorization: `Bearer ${KEY}` };

function cors(req: Request) {
  const o = req.headers.get("origin") ?? "";
  return {
    "Access-Control-Allow-Origin": ORIGINS.includes(o) ? o : ORIGINS[0],
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}
const out = (req: Request, status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors(req), "Content-Type": "application/json" } });
class Fail extends Error {
  constructor(public status: number, message: string) { super(message); }
}
async function rpc(fn: string, args: Record<string, unknown>) {
  const r = await fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: "POST", headers: { ...sh, "Content-Type": "application/json" }, body: JSON.stringify(args) });
  const j = await r.json().catch(() => null);
  if (!r.ok) throw new Fail(j?.code === "42501" ? 403 : 400, j?.message ?? "Σφάλμα");
  return j;
}
const enc = (path: string) => path.split("/").map(encodeURIComponent).join("/");
const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");

function looksRight(ext: string, b: Uint8Array) {
  if (ext === "png") return b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47;
  if (ext === "jpg") return b[0] === 0xff && b[1] === 0xd8;
  if (ext === "webp") return b[0] === 0x52 && b[1] === 0x49 && b[8] === 0x57 && b[9] === 0x45;
  if (ext === "svg") { const t = new TextDecoder().decode(b.subarray(0, 4000)).toLowerCase(); return t.includes("<svg") && !t.includes("<script"); }
  return false;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return out(req, 405, { message: "Μόνο POST" });
  try {
    const b = await req.json().catch(() => null);
    const key = typeof b?.key === "string" ? b.key : "";
    const lib = typeof b?.lib_id === "string" ? b.lib_id : "";
    const kind = typeof b?.kind === "string" ? b.kind : "";
    if (!key || !lib || !kind) throw new Fail(400, "Λείπουν στοιχεία.");

    if (b.action === "put") {
      const ext = typeof b.ext === "string" ? b.ext : "";
      if (!MIME[ext] || typeof b.data !== "string" || b.data.length > MAX * 1.4) throw new Fail(413, "Το αρχείο δεν γίνεται δεκτό.");
      let bytes: Uint8Array;
      try { bytes = Uint8Array.from(atob(b.data), (c) => c.charCodeAt(0)); } catch { throw new Fail(400, "Μη έγκυρο αρχείο."); }
      if (bytes.length > MAX || bytes.length < 20 || !looksRight(ext, bytes)) throw new Fail(400, "Μη έγκυρο αρχείο.");
      const sha = hex(await crypto.subtle.digest("SHA-256", bytes));
      if (typeof b.sha === "string" && b.sha !== sha) throw new Fail(400, "Το αρχείο αλλοιώθηκε στη μεταφορά. Δοκίμασε ξανά.");
      const { path, old } = await rpc("scl388_hq_logo_file_begin", { p_hq_key: key, p_lib_id: lib, p_kind: kind, p_ext: ext });
      const up = await fetch(`${URL_}/storage/v1/object/${BUCKET}/${enc(path)}`, { method: "POST", headers: { ...sh, "Content-Type": MIME[ext], "x-upsert": "true" }, body: bytes });
      if (!up.ok) throw new Fail(502, "Δεν αποθηκεύτηκε το αρχείο. Δοκίμασε ξανά.");
      await rpc("scl388_hq_logo_file_commit", { p_hq_key: key, p_lib_id: lib, p_kind: kind, p_path: path, p_bytes: bytes.length, p_sha: sha });
      if (old && old !== path) await fetch(`${URL_}/storage/v1/object/${BUCKET}/${enc(old)}`, { method: "DELETE", headers: sh }).catch(() => null);
      return out(req, 200, { ok: true, sha, bytes: bytes.length });
    }
    if (b.action === "get") {
      const { path } = await rpc("scl388_hq_logo_file_path", { p_hq_key: key, p_lib_id: lib, p_kind: kind });
      if (!path) throw new Fail(404, "Δεν υπάρχει αρχείο.");
      const s = await fetch(`${URL_}/storage/v1/object/sign/${BUCKET}/${enc(path)}`, { method: "POST", headers: { ...sh, "Content-Type": "application/json" }, body: JSON.stringify({ expiresIn: 120 }) });
      const j = await s.json().catch(() => null);
      const signed = j?.signedURL ?? j?.signedUrl;
      if (!s.ok || !signed) throw new Fail(502, "Δεν άνοιξε το αρχείο.");
      return out(req, 200, { url: `${URL_}/storage/v1${signed}` });
    }
    throw new Fail(400, "Άγνωστη ενέργεια.");
  } catch (e) {
    if (e instanceof Fail) return out(req, e.status, { message: e.message });
    return out(req, 500, { message: "Κάτι πήγε στραβά. Δοκίμασε ξανά." });
  }
});
