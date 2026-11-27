// Rapacz Market jako SIEĆ (plan docs/redesign/plany/siec-sklepow.md): witryna „Rapacz Market" ze wspólną ofertą +
// 4 lokalizacje (dane od właściciela 2026-11-14, współrzędne z OpenStreetMap) — przez API administratora, bez zmian
// w kodzie serwera. Idempotentne: lokalizacje szukane przez GET /catalog/admin/store-tree (publiczna lista ich nie zwraca).
//
// Użycie (Node ≥ 18):
//   API=http://localhost:5080/api ADMIN_EMAIL=... ADMIN_PASSWORD=... node docs/rapacz/seed-rapacz.mjs [--fee=9.90] [--days=7]
//
// Asortyment PRZYKŁADOWY (Rapacz nie publikuje katalogu) — do zastąpienia eksportem z programu kasowego (panel → Oferta
// witryny → Import). Opłata za dostawę 9,90 zł w każdej strefie (decyzja właściciela 2026-11-27). Na produkcji
// uruchamiać tylko za zgodą właściciela. Wymaga serwera z obsługą sieci (gałąź siec-sklepow).
const args = Object.fromEntries(process.argv.slice(2).map((a) => a.replace(/^--/, '').split('=')));
const API = process.env.API ?? 'http://localhost:5080/api';
const FEE = Number(args.fee ?? 9.9);
const DAYS = Number(args.days ?? 7);

const STOREFRONT = { slug: 'rapacz-market', name: 'Rapacz Market', city: 'Raba Wyżna' };
// Kolejność = kolejność przydziału, gdy nie znamy położenia klienta (strefy się nie nakładają, więc to rzadkie).
const LOCATIONS = [
  { slug: 'rapacz-raba-wyzna', name: 'Raba Wyżna', city: 'Raba Wyżna', address: 'Raba Wyżna 557A, 34-721 Raba Wyżna',
    lat: 49.5661779, lng: 19.8805591, // OSM: „Delikatesy Rapacz", 557a
    zone: 'Gmina Raba Wyżna', postal: ['34-721', '34-723', '34-713'] }, // Raba Wyżna, Podsarnie, Harkabuz, Rokiciny P., Bukowina-Os. / Sieniawa, Bielanka / Skawa
  { slug: 'rapacz-spytkowice', name: 'Spytkowice', city: 'Spytkowice', address: 'Spytkowice 14B, 34-745 Spytkowice',
    lat: 49.577421, lng: 19.8254052, zone: 'Spytkowice', postal: ['34-745'] },
  { slug: 'rapacz-rabka-zdroj', name: 'Rabka-Zdrój', city: 'Rabka-Zdrój', address: 'ul. Zakopiańska 6A, 34-700 Rabka-Zdrój',
    lat: 49.6076216, lng: 19.9520946, // OSM: Zakopiańska 6a
    zone: 'Rabka-Zdrój', postal: ['34-700'] },
  { slug: 'rapacz-klikuszowa', name: 'Klikuszowa', city: 'Klikuszowa', address: 'Klikuszowa 45B, 34-404 Klikuszowa',
    lat: 49.5199754, lng: 19.9861665, zone: 'Klikuszowa', postal: ['34-404'] },
];

const SAMPLE = `nazwa;kategoria;cena;jednostka;dostepny
Chleb wiejski 600 g;Pieczywo;6,49;szt;tak
Bułka kajzerka;Pieczywo;0,79;szt;tak
Mleko 2% 1 l;Nabiał;3,49;szt;tak
Masło 82% 200 g;Nabiał;7,99;szt;tak
Jogurt naturalny 400 g;Nabiał;3,29;szt;tak
Ser żółty gouda;Nabiał;3,19;100g;tak
Jaja z wolnego wybiegu 10 szt.;Nabiał;12,99;szt;tak
Jabłka;Owoce i warzywa;4,99;kg;tak
Ziemniaki;Owoce i warzywa;2,49;kg;tak
Pomidory;Owoce i warzywa;9,99;kg;tak
Kiełbasa podhalańska;Mięso i wędliny;3,99;100g;tak
Szynka wieprzowa;Mięso i wędliny;4,49;100g;tak
Woda mineralna 1,5 l;Napoje;1,99;szt;tak
Sok jabłkowy 1 l;Napoje;4,99;szt;tak
Płyn do naczyń 900 ml;Chemia;7,49;szt;tak`;
const PIN = { 'Pieczywo': 'pieczywo', 'Nabiał': 'nabial', 'Owoce i warzywa': 'owoce', 'Mięso i wędliny': 'mieso', 'Napoje': 'napoje', 'Chemia': 'chemia' };

const j = async (r) => { const t = await r.text(); if (!r.ok) throw new Error(`${r.status} ${r.url}: ${t.slice(0, 300)}`); return t ? JSON.parse(t) : null; };
const login = await j(await fetch(`${API}/identity/login`, { method: 'POST', headers: { 'content-type': 'application/json' },
  body: JSON.stringify({ email: process.env.ADMIN_EMAIL, password: process.env.ADMIN_PASSWORD }) }));
const H = { 'content-type': 'application/json', authorization: `Bearer ${login.accessToken}` };
const get = async (p) => j(await fetch(`${API}${p}`, { headers: H }));
const send = async (m, p, b) => j(await fetch(`${API}${p}`, { method: m, headers: H, body: b === undefined ? undefined : JSON.stringify(b) }));
const pad = (n) => String(n).padStart(2, '0');
const iso = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
const logoBase = API.replace(/\/api$/, '');

const tree = await get('/catalog/admin/store-tree');
const bySlug = (slug) => tree.find((n) => n.slug === slug);

// Stare samodzielne sklepy rapacz-* (poprzednia wersja skryptu) nie mogą zostać przepięte — rodzic jest niezmienny.
for (const l of LOCATIONS) {
  const n = bySlug(l.slug);
  if (n && !n.parentStoreId) {
    throw new Error(`Sklep „${l.slug}" istnieje jako samodzielny (stara wersja skryptu). Rodzica nie można zmienić — ` +
      'użyj świeżej bazy lokalnej albo usuń ten sklep ręcznie (tylko baza lokalna/testowa).');
  }
}

// 1) Witryna: oferta, logo, kategorie platformy.
let storefront = bySlug(STOREFRONT.slug);
if (!storefront) {
  storefront = await send('POST', '/catalog/stores', { name: STOREFRONT.name, slug: STOREFRONT.slug, city: STOREFRONT.city,
    commissionRate: 0.10, minimumOrderValue: 0, logoUrl: `${logoBase}/mock/stores/rapacz.png` });
}
await send('PATCH', `/catalog/stores/${storefront.id}`, { status: 'Open', deliveryNote: 'Dostawę realizuje Dowózka.pl' });
await send('POST', `/catalog/stores/${storefront.id}/products/import?commit=true`, { content: SAMPLE });
for (const c of await get(`/catalog/stores/${storefront.id}/categories`)) {
  if (PIN[c.name] && c.platformCategoryKey !== PIN[c.name]) await send('PUT', `/catalog/categories/${c.id}/platform-category`, { key: PIN[c.name] });
}

// 2) Lokalizacje: adres, współrzędne, kolejność, strefa z kodami (9,90 zł), terminy po rundach 12:00 i 16:00.
for (const [i, l] of LOCATIONS.entries()) {
  let loc = bySlug(l.slug);
  if (!loc) {
    loc = await send('POST', '/catalog/stores', { name: l.name, slug: l.slug, city: l.city, address: l.address,
      commissionRate: 0.10, minimumOrderValue: 0, latitude: l.lat, longitude: l.lng,
      parentStoreId: storefront.id, fulfillmentPriority: i + 1 });
  }
  await send('PATCH', `/catalog/stores/${loc.id}`, { status: 'Open', latitude: l.lat, longitude: l.lng, fulfillmentPriority: i + 1 });

  const zones = await get(`/ordering/stores/${loc.id}/zones`);
  let zone = zones.find((z) => z.name === l.zone);
  if (!zone) zone = await send('POST', `/ordering/stores/${loc.id}/zones`, { name: l.zone, deliveryFee: FEE, postalCodes: l.postal });
  else if (Number(zone.deliveryFee) !== FEE)
    console.warn(`UWAGA: strefa „${l.zone}" ma opłatę ${zone.deliveryFee} zł zamiast ${FEE} zł — API nie ma edycji strefy; popraw w panelu.`);

  const slots = await get(`/ordering/stores/${loc.id}/slots?zoneId=${zone.id}`);
  const have = new Set(slots.map((t) => `${t.date} ${String(t.startTime).slice(0, 5)}`));
  for (let d = 0; d <= DAYS; d++) {
    const day = new Date(); day.setDate(day.getDate() + d);
    if (day.getDay() === 0) continue; // niedziela
    for (const [start, end] of [['13:00', '15:00'], ['17:00', '19:00']]) {
      if (have.has(`${iso(day)} ${start}`)) continue;
      await send('POST', `/ordering/stores/${loc.id}/slots`, { deliveryZoneId: zone.id, date: iso(day), startTime: `${start}:00`, endTime: `${end}:00`, maxOrders: 10 }).catch(() => {});
    }
  }
  console.log(`lokalizacja ${l.name}: id=${loc.id}, strefa ${l.postal.join(', ')} (${FEE} zł), kolejność ${i + 1}`);
}

const pub = await get('/catalog/stores');
const leaked = pub.filter((s) => LOCATIONS.some((l) => l.slug === s.slug));
console.log(`witryna ${STOREFRONT.name}: id=${storefront.id}, produktów ${(await get(`/catalog/stores/${storefront.id}/products`)).length}; ` +
  `lokalizacje na liście klienta: ${leaked.length} (oczekiwane 0)`);
if (leaked.length) process.exitCode = 1;
