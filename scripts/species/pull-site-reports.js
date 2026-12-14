// Pulls reports by month for one species group at every registry dive site.
// The build containers can't reach these APIs, so paste this into a browser
// console (on any api.obis.org page), set SITES and GROUP, run, then save
// JSON.stringify(RES) as site-reports/<category>.json.
//
// SITES: "lat,lon" strings, coordinates rounded to 3 decimals, as
//   make-species.py keys them (from DiveSites.json).
// GROUP: { inat: iNaturalist taxon id of the group, obis: WoRMS AphiaID of the
//   group, ispecies: {iNat species taxon id: scientific name}, names: [...] }
//   e.g. turtles: inat 372234 (Chelonioidea), obis 987094.
//
// Per site, within 20 km:
//   i[name] = [research-grade by month, other verifiable by month]  (iNaturalist)
//   o[name] = survey records by month (OBIS, iNaturalist's copy left out)
// iNaturalist asks for about one request a second; this waits 1.1 s.

const sleep = ms => new Promise(r => setTimeout(r, ms));
const circle = (lat, lon, km) => {
  const pts = [];
  for (let i = 0; i <= 24; i++) {
    const b = i / 24 * 2 * Math.PI, d = km / 6371, la1 = lat * Math.PI / 180, lo1 = lon * Math.PI / 180;
    const la2 = Math.asin(Math.sin(la1) * Math.cos(d) + Math.cos(la1) * Math.sin(d) * Math.cos(b));
    const lo2 = lo1 + Math.atan2(Math.sin(b) * Math.sin(d) * Math.cos(la1), Math.cos(d) - Math.sin(la1) * Math.sin(la2));
    pts.push((lo2 * 180 / Math.PI).toFixed(3) + ' ' + (la2 * 180 / Math.PI).toFixed(3));
  }
  return 'POLYGON((' + pts.join(',') + '))';
};
const getj = async (u, tries = 4) => {
  for (let t = 0; t < tries; t++) {
    try {
      const r = await fetch(u);
      if (r.status == 429 || r.status >= 500) { await sleep(5000 * (t + 1)); continue; }
      return await r.json();
    } catch (e) { await sleep(3000); }
  }
  throw new Error('fail ' + u.slice(0, 80));
};
async function runSite(c, G) {
  const [lat, lon] = c.split(',');
  const out = { i: {}, o: {}, cap: 0 };
  const sc = await getj(`https://api.inaturalist.org/v1/observations/species_counts?taxon_id=${G.inat}&lat=${lat}&lng=${lon}&radius=20&verifiable=true&per_page=200`);
  await sleep(1100);
  const ids = new Set();
  for (const r of sc.results) {
    const t = r.taxon;
    const hit = [t.id, ...(t.ancestor_ids || [])].find(x => G.ispecies[x]);
    if (hit) ids.add(hit);
  }
  for (const id of ids) {
    const h = [];
    for (const q of ['quality_grade=research', 'verifiable=true']) {
      const r = await getj(`https://api.inaturalist.org/v1/observations/histogram?taxon_id=${id}&lat=${lat}&lng=${lon}&radius=20&${q}&interval=month_of_year&date_field=observed`);
      h.push(Array.from({ length: 12 }, (_, m) => r.results.month_of_year[m + 1] || 0));
      await sleep(1100);
    }
    out.i[G.ispecies[id]] = [h[0], h[1].map((v, m) => Math.max(0, v - h[0][m]))];
  }
  const geo = encodeURIComponent(circle(+lat, +lon, 20));
  const ob = await getj(`https://api.obis.org/v3/occurrence?taxonid=${G.obis}&geometry=${geo}&size=10000&fields=scientificName,month,eventDate,datasetName`);
  if (ob.total > 10000) out.cap = ob.total; // only the first 10,000 records counted
  for (const r of ob.results || []) {
    if (/inaturalist/i.test(r.datasetName || '')) continue;
    const nm = (r.scientificName || '').split(' ').slice(0, 2).join(' ');
    if (!G.names.includes(nm)) continue;
    let m = +r.month;
    if (!m && r.eventDate) { const mm = String(r.eventDate).match(/^\d{4}-(\d{2})/); if (mm) m = +mm[1]; }
    if (!m) continue;
    (out.o[nm] = out.o[nm] || Array(12).fill(0))[m - 1]++;
  }
  return out;
}
// const RES = {}; for (const c of [...new Set(SITES)]) RES[c] = await runSite(c, GROUP);
