// SCL410 · Κάθε ώρα από το GitHub: ανοίγει τα Κεντρικά σε αόρατο browser, φτιάχνει το μηνιαίο αρχείο
// για τον τρέχοντα και τον επόμενο μήνα και το στέλνει στο pm-publish.
// ΠΡΟΣΟΧΗ: τα logs του GitHub είναι δημόσια. Δεν τυπώνουμε ποτέ περιεχόμενο, ονόματα ή κλειδιά — μόνο αριθμούς.
import { chromium } from 'playwright';
import { readFileSync } from 'node:fs';

const SITE = process.env.SITE_URL || 'https://vprodro-spec.github.io/spacecolab/';
const PUBLISH = process.env.PM_PUBLISH_URL || 'https://kdbehgxivkyowlovtbnh.supabase.co/functions/v1/pm-publish';
const HQ = process.env.SCL_HQ_KEY || '', UP = process.env.PM_UPLOAD_KEY || '';
const collect = readFileSync(new URL('./collect.js', import.meta.url), 'utf8');

function athens(d = new Date()) {
  const p = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Athens', year: 'numeric', month: '2-digit' }).formatToParts(d);
  return { y: Number(p.find((x) => x.type === 'year').value), m: Number(p.find((x) => x.type === 'month').value) };
}
async function send(body) {
  const r = await fetch(PUBLISH, { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-pm-key': UP }, body: JSON.stringify(body) });
  const j = await r.json().catch(() => ({}));
  return { status: r.status, j };
}

async function main() {
  if (!HQ || !UP) { console.log('Δεν έχουν οριστεί τα κρυφά στοιχεία SCL_HQ_KEY / PM_UPLOAD_KEY. Τίποτα δεν έγινε.'); return; }
  const c = athens(), n = c.m === 12 ? { y: c.y + 1, m: 1 } : { y: c.y, m: c.m + 1 };
  const byYear = new Map();
  for (const t of [c, n]) byYear.set(t.y, [...(byYear.get(t.y) || []), t.m]);
  const browser = await chromium.launch();
  const files = [];
  try {
    for (const [y, months] of byYear) {
      const ctx = await browser.newContext();
      await ctx.addInitScript(([k, yy]) => { try { sessionStorage.setItem('scl326-hq-key', k); localStorage.setItem('scl292.hqYear', String(yy)); } catch (e) {} }, [HQ, y]);
      const page = await ctx.newPage();
      await page.goto(SITE, { waitUntil: 'load', timeout: 90000 });
      await page.addScriptTag({ content: collect });
      const got = await page.evaluate((a) => window.sclCollect(a), { y, months });
      files.push(...got);
      await ctx.close();
    }
  } finally { await browser.close(); }
  const res = await send({ ok: true, months: files.map(({ year, month, rows, csv }) => ({ year, month, rows, csv })) });
  for (const f of files) console.log(`${f.year}-${String(f.month).padStart(2, '0')}: ${f.rows} οθόνες, ${f.inserts} εμβόλιμα`);
  console.log('Απάντηση:', res.status, JSON.stringify((res.j.months || []).map((x) => ({ m: `${x.year}-${x.month}`, changed: x.changed, skipped: x.skipped }))));
  if (res.status !== 200) throw Error('Το pm-publish απάντησε ' + res.status + '.');
}

main().catch(async (e) => {
  const note = String(e && e.message || e).replace(/[^\p{L}\p{N} .,:()«»\-–\/]/gu, '').slice(0, 200);
  console.log('Αποτυχία:', note);
  try { if (UP) await send({ ok: false, note }); } catch {}
  process.exit(1);
});
