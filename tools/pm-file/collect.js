// SCL410 · Τρέχει μέσα στη σελίδα των Κεντρικών: ίδια φόρτωση και ίδια λογική με το κουμπί «Αρχείο μήνα για Product Me».
// Επιστρέφει μόνο ό,τι χρειάζεται για το ανέβασμα. Δεν γράφει τίποτα στη βάση.
async function sclCollect(args) {
  const { y, months } = args;
  const R = window, wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const until = async (fn, what, ms = 90000) => { const t = Date.now(); while (Date.now() - t < ms) { try { if (fn()) return; } catch (e) {} await wait(500); } throw Error('Δεν φορτώθηκε: ' + what); };
  await until(() => typeof sclMode === 'function' && sclMode() === 'hq', 'είσοδος Κεντρικών');
  await until(() => Number(scl212Year()) === y, 'έτος ' + y);
  await until(() => R.SCL290 && R.SCL290.hq && (R.SCL290.hq.registry || []).length, 'φαρμακεία');
  await Promise.all([R.SCL304 && R.SCL304.load ? R.SCL304.load(y) : null, R.SCL293 && R.SCL293.load ? R.SCL293.load() : null, R.SCL300 && R.SCL300.load ? R.SCL300.load() : null, R.SCL401 && R.SCL401.load ? R.SCL401.load() : null]);
  await until(() => R.SCL293.data, 'Βιβλιοθήκη');
  await until(() => R.SCL300.data && Number(R.SCL300.data.year) === y, 'πρόγραμμα Pharmaplus ' + y);
  await until(() => R.SCL303 && typeof R.SCL303.rows === 'function', 'Αλλαγές');
  const out = [];
  for (const m of months) {
    const r = R.SCL400.build(y, m - 1);
    out.push({ year: y, month: m, rows: r.screens, lines: r.rows.length, inserts: r.inserts, csv: R.SCL290Core.csv(r.table) });
  }
  return out;
}
