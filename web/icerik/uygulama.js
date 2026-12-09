// Alım masası: ekran yalnızca gösterir ve olay gönderir.
// Hiçbir iş kuralı burada değildir: her hesap Lean çekirdeğinden (fistik json) gelir.
"use strict";

let DURUM = null;      // Lean'in son döndürdüğü durum
let GUNLUK = [];       // olay günlüğü
let SONUCLAR = [];     // günlükteki her satırın Lean sonucu

const $ = (s, k = document) => k.querySelector(s);
const $$ = (s, k = document) => Array.from(k.querySelectorAll(s));
const SINIF = { 1: "1. sınıf", 2: "2. sınıf", 3: "3. sınıf" };

function kac(s) {
  return String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}
function binlik(n) { return String(n).replace(/\B(?=(\d{3})+(?!\d))/g, "."); }
function tl(k) { k = Number(k); return binlik(Math.floor(k / 100)) + "," + String(k % 100).padStart(2, "0") + " TL"; }
function kg(g) { g = Number(g); return binlik(Math.floor(g / 1000)) + "," + String(g % 1000).padStart(3, "0") + " kg"; }

// "1.234,56" -> 123456 (kuruş) ; ondalıklı sayı (float) kullanılmaz
function tamSayiyaCevir(metin, basamak) {
  let s = String(metin).trim().replace(/\s/g, "");
  if (s.includes(",")) s = s.replace(/\./g, "").replace(",", ".");
  if (!/^\d+(\.\d+)?$/.test(s)) return null;
  const [tam, kesir = ""] = s.split(".");
  return Number(tam) * Math.pow(10, basamak) + Number((kesir + "000").slice(0, basamak));
}
const kurusOku = m => tamSayiyaCevir(m, 2);
const gramOku = m => tamSayiyaCevir(m, 3);

function gun() { return Math.max(1, parseInt($("#gun").value || "1", 10)); }

function bildir(tamam, mesaj) {
  const b = $("#bildirim");
  b.className = "bildirim goster " + (tamam ? "iyi" : "kotu");
  b.innerHTML = "<b>" + (tamam ? "Kaydedildi" : "Reddedildi") + "</b><span>" + kac(mesaj) + "</span>";
  clearTimeout(bildir.t);
  bildir.t = setTimeout(() => b.classList.remove("goster"), 4200);
}

async function api(yol, govde) {
  const r = await fetch(yol, govde === undefined ? {} : {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(govde)
  });
  if (!r.ok) throw new Error("Sunucu hatası " + r.status);
  return r.json();
}

let ILK = true;
function yukle(cevap) {
  if (ILK && cevap.durum.teslimatlar.length) {   // açılışta en son güne git
    $("#gun").value = Math.max(...cevap.durum.teslimatlar.map(t => t.gun));
  }
  ILK = false;
  DURUM = cevap.durum; GUNLUK = cevap.gunluk || []; SONUCLAR = cevap.sonuclar || [];
  ciz();
}

async function olay(satir) {
  try {
    const c = await api("/api/olay", { satir });
    bildir(c.tamam, c.mesaj);
    yukle(c);
    return c.tamam;
  } catch (e) { bildir(false, e.message); return false; }
}

function tablo(basliklar, satirlar, bos = "Henüz kayıt yok.") {
  if (!satirlar.length) return '<p class="bos">' + bos + "</p>";
  return '<div class="tablo-kap"><table><thead><tr>' + basliklar.map(b => "<th>" + b + "</th>").join("") +
    "</tr></thead><tbody>" + satirlar.map(s => "<tr>" + s.map(h => "<td>" + h + "</td>").join("") + "</tr>").join("") +
    "</tbody></table></div>";
}

function rozet(durum) {
  const r = { "Tartıldı": "r-bekle", "Fiyatlandı": "r-iyi", "Reddedildi": "r-kotu", "İptal edildi": "r-gri" }[durum] || "r-gri";
  return '<span class="rozet ' + r + '">' + kac(durum) + "</span>";
}

function ureticiAd(id) {
  const u = DURUM.ureticiler.find(x => x.id === id);
  return u ? kac(u.ad) : "#" + id;
}

function gecerliFiyat(g, s) {
  const f = DURUM.fiyatlar.find(x => x.gun === g && x.sinif === s); // liste en yeniden eskiye
  return f ? f.kurusKg : null;
}

// ---- Çizim ----
function ciz() {
  if (!DURUM) return;
  const g = gun();
  const d = DURUM;

  // Üst sayılar
  const kabul = d.teslimatlar.reduce((a, t) => a + (t.fiyatlama ? t.fiyatlama.kabulGram : 0), 0);
  const hakedis = d.ureticiler.reduce((a, u) => a + u.hakedis, 0);
  const odenen = d.ureticiler.reduce((a, u) => a + u.odenen + u.avans, 0);
  const stok = d.stok["1"] + d.stok["2"] + d.stok["3"];
  const bekleyen = d.teslimatlar.filter(t => t.durum === "Tartıldı").length;
  $("#kpi").innerHTML = [
    ["Kabul edilen fıstık", kg(kabul)], ["Net hakediş", tl(hakedis)],
    ["Ödenen + avans", tl(odenen)], ["Depo stoku", kg(stok)], ["Kalite bekleyen", bekleyen + " teslimat"]
  ].map(([a, b]) => '<div class="kpi"><span>' + a + "</span><b>" + b + "</b></div>").join("");

  // Üretici seçimleri
  $$(".uretici-sec").forEach(sel => {
    const onceki = sel.value;
    const liste = sel.classList.contains("aktifler") ? d.ureticiler.filter(u => u.aktif) : d.ureticiler;
    sel.innerHTML = liste.map(u => '<option value="' + u.id + '">' + u.id + " · " + kac(u.ad) + (u.aktif ? "" : " (askıda)") + "</option>").join("");
    if (liste.some(u => String(u.id) === onceki)) sel.value = onceki;
  });

  // Üreticiler
  $("#t-uretici").innerHTML = tablo(["No", "Ad soyad", "Kimlik no", "Durum", "Hakediş", "Ödenebilir", ""],
    d.ureticiler.map(u => [u.id, kac(u.ad), kac(u.kimlikNo),
      u.aktif ? '<span class="rozet r-iyi">Aktif</span>' : '<span class="rozet r-kotu">Askıda</span>',
      tl(u.hakedis), tl(u.odenebilir),
      '<button class="dugme kucuk ikincil" data-satir="' + (u.aktif ? "askiya-al " : "aktif-et ") + u.id + '">' +
      (u.aktif ? "Askıya al" : "Aktif et") + "</button>"]));

  // Kantar
  const bugun = d.teslimatlar.filter(t => t.gun === g);
  $("#t-kantar").innerHTML = tablo(["No", "Üretici", "Brüt", "Dara", "Net", "Durum"],
    bugun.map(t => [t.id, ureticiAd(t.uretici), kg(t.brut), kg(t.dara), "<b>" + kg(t.net) + "</b>", rozet(t.durum)]),
    g + ". gün için tartım yok.");

  // Kalite
  const bekleyenler = d.teslimatlar.filter(t => t.durum === "Tartıldı");
  $("#t-kalite").innerHTML = bekleyenler.length ? bekleyenler.map(t =>
    '<div class="kalite-satir" data-id="' + t.id + '">' +
    '<div class="kalite-bilgi"><b>Teslimat ' + t.id + "</b> · " + ureticiAd(t.uretici) + " · " + t.gun + ". gün · net " + kg(t.net) + "</div>" +
    '<div class="kalite-form">' +
    '<select class="k-sinif">' + [1, 2, 3].map(s => {
      const f = gecerliFiyat(t.gun, s);
      return '<option value="' + s + '">' + SINIF[s] + (f ? " · " + tl(f) + "/kg" : " · fiyat yok") + "</option>";
    }).join("") + "</select>" +
    '<input class="k-yabanci" inputmode="decimal" value="0" aria-label="Yabancı madde yüzde"><span class="birim">% yabancı madde</span>' +
    '<button class="dugme kucuk" data-kalite="kabul">Kabul</button>' +
    '<input class="k-sebep" placeholder="ret sebebi" aria-label="Ret sebebi">' +
    '<button class="dugme kucuk tehlike" data-kalite="ret">Ret</button>' +
    '<button class="dugme kucuk ikincil" data-kalite="iptal">İptal</button>' +
    "</div></div>").join("") : '<p class="bos">Kalite kontrolü bekleyen teslimat yok.</p>';

  // Fiyat
  $("#fiyat-kartlari").innerHTML = [1, 2, 3].map(s => {
    const f = gecerliFiyat(g, s);
    return '<div class="fiyat-kart"><span>' + SINIF[s] + "</span><b>" + (f ? tl(f) : "—") + "</b><small>/ kg · " + g + ". gün</small></div>";
  }).join("");
  $("#t-fiyat").innerHTML = tablo(["Gün", "Sınıf", "Fiyat / kg"],
    d.fiyatlar.map(f => [f.gun + ". gün", SINIF[f.sinif], tl(f.kurusKg)]), "Henüz fiyat ilan edilmedi.");

  // Kasa
  $("#t-kasa").innerHTML = tablo(["Üretici", "Hakediş", "Avans", "Ödenen", "Ödenebilir", "Açık avans"],
    d.ureticiler.map(u => [kac(u.ad), tl(u.hakedis), tl(u.avans), tl(u.odenen), "<b>" + tl(u.odenebilir) + "</b>",
      u.acikAvans ? '<span class="kirmizi">' + tl(u.acikAvans) + "</span>" : tl(0)]));
  $("#t-hareket").innerHTML = tablo(["Gün", "Üretici", "Tür", "Tutar"],
    d.odemeler.slice().reverse().map(o => [o.gun + ". gün", ureticiAd(o.uretici),
      o.tur === "avans" ? '<span class="rozet r-bekle">Avans</span>' : '<span class="rozet r-iyi">Ödeme</span>', tl(o.tutar)]));
  kasaBilgi();

  // Depo
  const enCok = Math.max(1, d.stok["1"], d.stok["2"], d.stok["3"]);
  $("#depo-gorsel").innerHTML = [1, 2, 3].map(s =>
    '<div class="depo-satir"><span>' + SINIF[s] + '</span><div class="depo-cubuk"><i style="width:' +
    (d.stok[s] * 100 / enCok).toFixed(1) + '%"></i></div><b>' + kg(d.stok[s]) + "</b></div>").join("");

  // Raporlar
  const gunler = d.gunler.slice().sort((a, b) => a.gun - b.gun);
  const enBuyuk = Math.max(1, ...gunler.map(o => o.netTutar));
  $("#rapor-grafik").innerHTML = gunler.length ? '<div class="sutunlar">' + gunler.map(o =>
    '<div class="sutun"><div class="sutun-deger">' + tl(o.netTutar) + '</div><div class="sutun-cubuk" style="height:' +
    Math.max(2, o.netTutar * 160 / enBuyuk).toFixed(0) + 'px"></div><div class="sutun-ad">' + o.gun + ". gün</div></div>").join("") + "</div>" : "";
  $("#t-rapor").innerHTML = tablo(["Gün", "Teslimat", "Kantar net", "Kabul edilen", "Brüt tutar", "Kesinti", "Net tutar"],
    gunler.map(o => [o.gun + ". gün", o.teslimatSayisi, kg(o.netGram), kg(o.kabulGram), tl(o.brutTutar), tl(o.kesinti), "<b>" + tl(o.netTutar) + "</b>"]));
  ekstre();

  // Günlük
  $("#t-gunluk").innerHTML = tablo(["#", "Olay", "Lean'in cevabı"],
    SONUCLAR.map((r, i) => [i + 1, "<code>" + kac(r.satir) + "</code>", kac(r.mesaj)]).reverse(), "Günlük boş.");
}

function kasaBilgi() {
  const sel = $('form[data-islem="kasa"] select[name="uretici"]');
  const u = DURUM && DURUM.ureticiler.find(x => String(x.id) === sel.value);
  $("#kasa-bilgi").innerHTML = u ? "Ödenebilir: <b>" + tl(u.odenebilir) + "</b> · Avans: " + tl(u.avans) : "";
}

function ekstre() {
  const id = Number($("#ekstre-sec").value);
  const ts = DURUM.teslimatlar.filter(t => t.uretici === id);
  $("#t-ekstre").innerHTML = tablo(["Teslimat", "Gün", "Net", "Durum", "Sınıf", "Kabul", "Fiyat/kg", "Brüt", "Kesinti", "Net hakediş"],
    ts.map(t => {
      const f = t.fiyatlama;
      return [t.id, t.gun + ". gün", kg(t.net), rozet(t.durum) + (t.sebep ? ' <small>' + kac(t.sebep) + "</small>" : ""),
        f ? SINIF[f.sinif] : "—", f ? kg(f.kabulGram) : "—", f ? tl(f.birimFiyat) : "—", f ? tl(f.brutTutar) : "—",
        f ? tl(f.stopaj + f.borsa + f.bagkur) : "—", f ? "<b>" + tl(f.netTutar) + "</b>" : "—"];
    }), "Bu üreticinin teslimatı yok.");
}

// ---- Olaylar ----
function sekmeAc(ad) {
  $$(".sekme").forEach(b => b.classList.toggle("aktif", b.dataset.sekme === ad));
  $$(".panel").forEach(p => p.classList.toggle("aktif", p.id === "p-" + ad));
  history.replaceState(null, "", "#" + ad);
}

function hata(mesaj) { bildir(false, mesaj); return false; }

document.addEventListener("click", async e => {
  const b = e.target.closest("button");
  if (!b) return;
  if (b.dataset.sekme) return sekmeAc(b.dataset.sekme);
  if (b.dataset.gun) { $("#gun").value = Math.max(1, gun() + Number(b.dataset.gun)); return ciz(); }
  if (b.dataset.satir) return olay(b.dataset.satir);
  if (b.dataset.kalite) {
    const s = b.closest(".kalite-satir"), id = s.dataset.id;
    if (b.dataset.kalite === "kabul") {
      const yuzde = tamSayiyaCevir($(".k-yabanci", s).value, 1); // %2,5 -> 25 (binde)
      if (yuzde === null) return hata("Yabancı madde oranını sayı olarak girin (ör. 2,5).");
      return olay("kabul " + id + " " + $(".k-sinif", s).value + " " + yuzde);
    }
    const sebep = $(".k-sebep", s).value.trim();
    if (!sebep) return hata("Sebep yazın.");
    return olay((b.dataset.kalite === "ret" ? "ret " : "iptal ") + id + " " + sebep);
  }
  if (b.id === "ornek-yukle") { ILK = true; yukle(await api("/api/ornek", {})); return bildir(true, "Örnek veriler yüklendi."); }
  if (b.id === "sifirla") {
    if (!b.dataset.onay) { b.dataset.onay = "1"; b.textContent = "Emin misiniz?"; setTimeout(() => { delete b.dataset.onay; b.textContent = "Sıfırla"; }, 3000); return; }
    delete b.dataset.onay; b.textContent = "Sıfırla";
    yukle(await api("/api/sifirla", {})); return bildir(true, "Günlük sıfırlandı.");
  }
});

document.addEventListener("submit", async e => {
  e.preventDefault();
  const f = e.target, v = n => (f.elements[n] ? f.elements[n].value.trim() : "");
  let satir = null;
  switch (f.dataset.islem) {
    case "uretici":
      satir = "uretici-kaydet " + v("kimlik") + " " + v("ad"); break;
    case "tartim": {
      const b = gramOku(v("brut")), d = gramOku(v("dara"));
      if (b === null || d === null) return hata("Ağırlıkları sayı olarak girin (ör. 105,5).");
      if (!v("uretici")) return hata("Önce aktif bir üretici kaydedin.");
      satir = "tartim " + v("uretici") + " " + gun() + " " + b + " " + d; break;
    }
    case "fiyat": {
      const k = kurusOku(v("fiyat"));
      if (k === null) return hata("Fiyatı sayı olarak girin (ör. 300,50).");
      satir = "fiyat " + gun() + " " + v("sinif") + " " + k; break;
    }
    case "kasa": {
      const k = kurusOku(v("tutar"));
      if (k === null) return hata("Tutarı sayı olarak girin (ör. 1.000,00).");
      const tur = e.submitter && e.submitter.value === "avans" ? "avans" : "odeme";
      satir = tur + " " + v("uretici") + " " + gun() + " " + k; break;
    }
    case "depo": {
      const g = gramOku(v("kg"));
      if (g === null) return hata("Miktarı sayı olarak girin.");
      satir = "depo-cikis " + v("sinif") + " " + g; break;
    }
  }
  if (satir && await olay(satir)) f.reset();
});

document.addEventListener("change", e => {
  if (e.target.id === "gun") ciz();
  if (e.target.id === "ekstre-sec") ekstre();
  if (e.target.closest('form[data-islem="kasa"]')) kasaBilgi();
});

(async () => {
  const ac = location.hash.slice(1);
  if (ac && $("#p-" + ac)) sekmeAc(ac);
  try { yukle(await api("/api/durum")); }
  catch (e) { bildir(false, "Sunucuya ulaşılamadı. Uygulamayı 'python3 web/sunucu.py' ile başlatın."); }
})();
