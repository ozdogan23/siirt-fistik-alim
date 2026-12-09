// Ana sayfa: Lean çekirdeğinin ürettiği durumu (/api/durum) okur ve yalnızca gösterir.
// Hesap yapılmaz; tutarlar kuruş, ağırlıklar gram olarak tam sayıdır.
"use strict";

function binlik(n) { return String(n).replace(/\B(?=(\d{3})+(?!\d))/g, "."); }
function tl(k) { k = Number(k); return binlik(Math.floor(k / 100)) + "," + String(k % 100).padStart(2, "0") + " TL"; }
function tlKisa(k) { return binlik(Math.floor(Number(k) / 100)) + " TL"; }
function kgKisa(g) { return binlik(Math.floor(Number(g) / 1000)) + " kg"; }
function oran(binde) { return binde % 10 === 0 ? "%" + binde / 10 : "binde " + binde; }
function yaz(id, metin) { const e = document.getElementById(id); if (e) e.textContent = metin; }

const SINIF_ACIKLAMA = { 1: "İri, açık ağızlı", 2: "Orta boy, düzgün renk", 3: "Küçük veya kapalı ağızlı" };

function fiyatlariCiz(fiyatlar) {
  const kutu = document.getElementById("fiyat-kartlari");
  if (!fiyatlar.length) {
    kutu.innerHTML = '<div class="fiyat-kart bos">Bugün için henüz fiyat ilan edilmedi.</div>';
    return;
  }
  const bugun = Math.max(...fiyatlar.map(f => f.gun));
  // bir önceki ilan (en yeni gün önce gelir, liste Lean'den bu sırayla gelir)
  const oncekiIlan = (sinif) => fiyatlar.find(x => x.sinif === sinif && x.gun < bugun);
  yaz("fiyat-alt", bugun + ". gün için ilan edilen fiyatlar. Teslimatınız, kalite sınıfı belirlendiği anda o günün fiyatıyla hesaplanır.");
  kutu.innerHTML = "";
  [1, 2, 3].forEach(s => {
    const f = fiyatlar.find(x => x.gun === bugun && x.sinif === s);
    const onceki = oncekiIlan(s);
    let degisim = "";
    if (f && onceki) {
      const fark = f.kurusKg - onceki.kurusKg;
      if (fark > 0) degisim = '<span class="degisim artis">▲ ' + tl(fark) + "</span>";
      else if (fark < 0) degisim = '<span class="degisim azalis">▼ ' + tl(-fark) + "</span>";
      else degisim = '<span class="degisim">değişmedi</span>';
    }
    const div = document.createElement("div");
    div.className = "fiyat-kart s" + s;
    div.innerHTML =
      '<div class="fiyat-ust"><span class="sinif-rozet">' + s + '</span><span>' + s + '. sınıf</span>' + degisim + '</div>' +
      '<b class="fiyat-deger">' + (f ? tl(f.kurusKg) : "İlan edilmedi") + '</b>' +
      '<small>' + (f ? "kg başına · " : "") + SINIF_ACIKLAMA[s] + '</small>';
    kutu.appendChild(div);
  });
}

async function yukle() {
  let d;
  try {
    const r = await fetch("/api/durum");
    d = (await r.json()).durum;
  } catch (e) {
    document.getElementById("fiyat-kartlari").innerHTML = '<div class="fiyat-kart bos">Sunucuya ulaşılamadı.</div>';
    return;
  }
  const gunler = d.gunler.map(g => g.gun).concat(d.fiyatlar.map(f => f.gun));
  yaz("sezon-gun", gunler.length ? Math.max(...gunler) + ". gün" : "ilk gün");

  const kabul = d.gunler.reduce((a, g) => a + g.kabulGram, 0);
  const hakedis = d.ureticiler.reduce((a, u) => a + u.hakedis, 0);
  const cikan = d.odemeler.reduce((a, o) => a + o.tutar, 0);
  const fiyatlanan = d.teslimatlar.filter(t => t.fiyatlama).length;
  yaz("s-kabul", kgKisa(kabul));
  yaz("s-uretici", String(d.ureticiler.length));
  yaz("s-hakedis", tlKisa(hakedis));
  yaz("s-odenen", tlKisa(cikan));
  yaz("yuzen-teslimat", String(fiyatlanan));

  const bugun = d.fiyatlar.length ? Math.max(...d.fiyatlar.map(f => f.gun)) : 0;
  const birinci = d.fiyatlar.find(f => f.gun === bugun && f.sinif === 1);
  yaz("yuzen-fiyat", birinci ? tl(birinci.kurusKg) : "—");
  fiyatlariCiz(d.fiyatlar);

  // Toptan satış
  const sf = d.satisFiyatlari || [];
  const sGun = sf.length ? Math.max(...sf.map(f => f.gun)) : 0;
  yaz("toptan-gun", sGun ? sGun + ". gün" : "");
  document.getElementById("toptan-fiyatlar").innerHTML = sf.length ? [1, 2, 3].map(s => {
    const f = sf.find(x => x.gun === sGun && x.sinif === s);
    return '<div class="toptan-satir s' + s + '"><span class="sinif-rozet">' + s + '</span><span>' + s + '. sınıf<br><small>' +
      SINIF_ACIKLAMA[s] + '</small></span><b>' + (f ? tl(f.kurusKg) : "—") + '</b></div>';
  }).join("") : '<div class="toptan-satir"><span>Satış fiyatı henüz ilan edilmedi.</span></div>';
  yaz("toptan-stok", kgKisa(d.stok["1"] + d.stok["2"] + d.stok["3"]));
  yaz("toptan-musteri", String((d.musteriler || []).length));

  const a = d.ayarlar;
  yaz("k-stopaj", oran(a.stopajBinde));
  yaz("k-borsa", oran(a.borsaBinde));
  yaz("k-bagkur", oran(a.bagkurBinde));
  yaz("k-avans", tlKisa(a.acikAvansLimiti));
}

yukle();
