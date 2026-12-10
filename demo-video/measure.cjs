// Measures CSS-px boxes of zoom targets, callouts and redaction areas on each captured screen.
const path = require('path');
const fs = require('fs');
const { chromium } = require(path.join(process.env.HOME, '.video-studio/capture/node_modules/playwright-core'));
const URL = 'http://127.0.0.1:8790/index.html';
const nav = n => `xpath=//button[starts-with(normalize-space(.),'${n}')]`;
const plan = {
  '01-dashboard': { steps: [], q: { kpis: "xpath=//button[contains(.,'Open leads')]/..", overdue: "text=Overdue shipments >> nth=1" } },
  '03-lead-detail': { steps: [nav('Leads'), 'text=AGG Limited >> nth=0'], q: { stages: "text=Meeting done", activity: "text=Quotation sent", contacts: "text=Mr. Ram", contactLine: "text=+91 45689" } },
  '05-po-detail': { steps: [nav('Purchase orders'), 'text=PO-4460 >> nth=0'], q: { header: "text=PO-4460 · ABC Limited", items: "text=Hi-Vis Reflective Vest >> nth=0", deliverTo: "text=Deliver to", sites: "text=Delivery sites", site1: "text=Bengaluru warehouse", site2: "text=Kannur office", envelope: "text=Invoice envelope to" } },
  '06-queue': { steps: [nav('Production queue')], q: { floor: "text=On the floor now", row4: "text=PO-4450 >> nth=1", row3: "text=PO-4436 >> nth=1" } },
  '07-dispatch': { steps: [nav('Dispatch and tracking')], q: { cards: "text=READY TO PACK", late: "text=8 days late", step1: "text=Step 1 · Ready to pack" } },
  '08-payments': { steps: [nav('Payments')], q: { over45: "text=Over 45 days", table: "text=GRAND TOTAL" } },
};
(async () => {
  const b = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' });
  const out = {};
  for (const [name, p] of Object.entries(plan)) {
    const pg = await b.newPage({ viewport: { width: 1920, height: 1080 } });
    await pg.goto(URL); await pg.waitForTimeout(1500);
    for (const s of p.steps) { await pg.click(s); await pg.waitForTimeout(500); }
    out[name] = {};
    for (const [k, sel] of Object.entries(p.q)) {
      try { const bb = await pg.locator(sel).first().boundingBox({ timeout: 3000 }); out[name][k] = bb && Object.fromEntries(Object.entries(bb).map(([a, v]) => [a, Math.round(v)])); }
      catch { out[name][k] = null; }
    }
    // the parent card box for some keys
    out[name]._cards = await pg.evaluate(() => [...document.querySelectorAll('h2')].map(h => { let c = h; for (let i = 0; i < 3 && c.parentElement; i++) c = c.parentElement; const r = c.getBoundingClientRect(); const r2 = h.getBoundingClientRect(); return [h.innerText.trim(), Math.round(r2.x), Math.round(r2.y), Math.round(r.width), Math.round(r.height)]; }));
    await pg.close();
  }
  fs.writeFileSync('boxes.json', JSON.stringify(out, null, 1));
  console.log(JSON.stringify(out));
  await b.close();
})();
