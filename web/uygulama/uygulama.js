// Fıstık Alım Sistemi: ekran yalnızca gösterir ve olay gönderir.
// Hiçbir iş kuralı burada değildir: her hesap Lean çekirdeğinden (fistik json) gelir.
"use strict";

let DURUM = null;      // Lean'in son döndürdüğü durum
let GUNLUK = [];       // olay günlüğü
let SONUCLAR = [];     // günlükteki her satırın Lean sonucu
let BEN = null;        // oturumdaki kullanıcı ve rolünün izinleri (Lean'in yetki tablosundan)

// Hangi ekran hangi işlem türlerinden birine izin varsa görünür. Asıl yetki kontrolü
// sunucuda Lean'dedir; burada yalnızca gereksiz ekranlar gizlenir.
const SEKME_IZIN = {
  uretici: ["uretici-kaydet", "askiya-al"], kantar: ["tartim"], kalite: ["kabul", "ret"],
  fiyat: ["fiyat"], kasa: ["odeme", "avans"], depo: ["depo-cikis", "sevk"],
  musteri: ["musteri-kaydet"], satis: ["siparis", "sevk"], tahsilat: ["tahsilat"],
  rapor: ["fiyat", "odeme"], gunluk: ["fiyat"]
};
const FORM_IZIN = {
  uretici: "uretici-kaydet", tartim: "tartim", fiyat: "fiyat", depo: "depo-cikis", musteri: "musteri-kaydet",
  "satis-fiyat": "satis-fiyat", siparis: "siparis", tahsilat: "tahsilat", kasa: "odeme"
};
const izinli = kod => !!BEN && BEN.izinler.includes(kod);
function sekmeGorunur(ad) {
  if (BEN && BEN.parolaDegismeli) return ad === "hesap";     // önce şifre
  if (ad === "panel" || ad === "hesap") return true;
  if (ad === "kullanicilar") return !!BEN && BEN.rol === "yonetici";
  return (SEKME_IZIN[ad] || []).some(izinli);
}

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
  if (r.status === 401) { location.href = "giris.html"; throw new Error("Oturum açın."); }
  const c = await r.json().catch(() => null);
  if (!c) throw new Error("Sunucu hatası " + r.status);
  return c;
}

function yetkiUygula() {
  $$(".sekme").forEach(b => { b.hidden = !sekmeGorunur(b.dataset.sekme); });
  // Boş kalan menü başlıklarını gizle
  $$(".menu-baslik").forEach(h => {
    let n = h.nextElementSibling, var_ = false;
    while (n && !n.classList.contains("menu-baslik")) { if (n.classList.contains("sekme") && !n.hidden) var_ = true; n = n.nextElementSibling; }
    h.hidden = !var_;
  });
  $$("[data-git]").forEach(b => { b.hidden = !sekmeGorunur(b.dataset.git); });
  $$("form[data-islem]").forEach(f => { if (FORM_IZIN[f.dataset.islem]) f.hidden = !izinli(FORM_IZIN[f.dataset.islem]); });
  $$('form[data-islem="kasa"] button[name="tur"]').forEach(b => { b.hidden = !izinli(b.value); });
  const kasa = $('form[data-islem="kasa"]');
  kasa.hidden = !izinli("odeme") && !izinli("avans");
  $$(".yonetici-ozel").forEach(b => { b.hidden = BEN.rol !== "yonetici"; });
  $("#kullanici-ad").textContent = BEN.ad;
  $("#kullanici-rol").textContent = BEN.rolAd;
  $("#kullanici-harf").textContent = basHarf(BEN.ad);
  $("#degistir-uyari").hidden = !BEN.parolaDegismeli;
  $("#hesap-kullanici").value = BEN.kullanici;
  $("#hesap-bilgi").innerHTML = [["Ad", BEN.ad], ["Kullanıcı adı", BEN.kullanici], ["Rol", BEN.rolAd]]
    .map(([a, b]) => '<div class="fl"><span>' + a + "</span><b>" + kac(b) + "</b></div>").join("");
}

// Tarayıcıdaki ön kontrol yalnızca kolaylık; asıl kural sunucuda.
function parolaSorunu(p, kullanici) {
  if (p.length < 10) return "En az 10 karakter";
  if (!/[A-Za-zÇĞİÖŞÜçğıöşü]/.test(p) || !/[0-9]/.test(p)) return "Harf ve rakam olmalı";
  if (kullanici && p.toLowerCase().includes(kullanici.toLowerCase())) return "Kullanıcı adını içeremez";
  return null;
}

async function kullanicilariCiz() {
  if (!BEN || BEN.rol !== "yonetici") return;
  let c;
  try { c = await api("/api/kullanicilar"); } catch (e) { return; }
  const sec = $("#rol-sec");
  if (!sec.options.length) {
    sec.innerHTML = c.roller.map(r => '<option value="' + r.kod + '">' + kac(r.ad) + "</option>").join("");
    sec.value = "kantar";   // en az yetkiyle başla; yönetici bilerek seçilir
  }
  $("#t-kullanicilar").innerHTML = tablo(["Ad", "Kullanıcı adı", "Rol", "Durum", "Geçici şifre ver"],
    c.kullanicilar.map(u => ['<span class="avatar">' + kac(basHarf(u.ad)) + "</span>" + kac(u.ad), kac(u.kullanici), kac(u.rolAd),
      (u.kilitli ? '<span class="rozet r-kotu">Kilitli</span> ' : "") +
      (u.degistirmeli ? '<span class="rozet r-bekle">Şifre bekliyor</span>' : '<span class="rozet r-iyi">Aktif</span>'),
      '<div class="sifirla-satir"><input type="text" autocomplete="off" placeholder="geçici şifre" data-sifirla-girdi="' + kac(u.kullanici) + '">' +
      '<button class="dugme kucuk ikincil" data-sifirla="' + kac(u.kullanici) + '">Ver</button></div>']));
}

let ILK = true;
function yukle(cevap) {
  const gunler = cevap.durum.teslimatlar.map(t => t.gun).concat((cevap.durum.siparisler || []).map(s => s.gun));
  if (ILK && gunler.length) $("#gun").value = Math.max(...gunler);   // açılışta en son güne git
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
  const r = { "Tartıldı": "r-bekle", "Fiyatlandı": "r-iyi", "Reddedildi": "r-kotu", "İptal edildi": "r-gri", "Açık": "r-bekle", "Sevk edildi": "r-iyi", "Düzeltildi": "r-gri", "İade edildi": "r-gri" }[durum] || "r-gri";
  return '<span class="rozet ' + r + '">' + kac(durum) + "</span>";
}

function basHarf(ad) { return ad.split(" ").filter(Boolean).slice(0, 2).map(x => x[0]).join("").toLocaleUpperCase("tr"); }

function panelCiz(g) {
  const d = DURUM;
  const bugun = d.gunler.find(o => o.gun === g);
  $("#karsilama-baslik").textContent = g + ". gün";
  $("#karsilama-metin").textContent = bugun
    ? "Bugün " + bugun.teslimatSayisi + " teslimat tartıldı, " + kg(bugun.kabulGram) + " fıstık kabul edildi. Üreticilere net " + tl(bugun.netTutar) + " hakediş yazıldı."
    : "Bugün henüz tartım yapılmadı. Fiyatları ilan edip kantardan ilk teslimatı alabilirsiniz.";
  const gunler = d.gunler.slice().sort((a, b) => a.gun - b.gun).slice(-7);
  $("#panel-grafik").innerHTML = sutunGrafik(gunler, g);
  $("#panel-fiyat").innerHTML = [1, 2, 3].map(s => {
    const f = gecerliFiyat(g, s);
    return '<div class="fl"><span>' + SINIF[s] + "</span><b>" + (f ? tl(f) + " / kg" : '<span class="kirmizi">ilan edilmedi</span>') + "</b></div>";
  }).join("");
  $("#panel-depo").innerHTML = depoCubuklari();
  const ilk = d.ureticiler.slice().sort((a, b) => b.hakedis - a.hakedis).slice(0, 5);
  const enCok = Math.max(1, ...ilk.map(u => u.hakedis));
  $("#panel-uretici").innerHTML = ilk.length ? '<div class="cubuk-liste">' + ilk.map(u =>
    '<div class="cl"><span>' + kac(u.ad) + "</span><b>" + tl(u.hakedis) + '</b><i style="width:' + (u.hakedis * 100 / enCok).toFixed(1) + '%"></i></div>').join("") + "</div>"
    : '<p class="bos">Henüz hakediş yok.</p>';
  const alacak = d.musteriler.filter(m => m.borc > 0).sort((a, b) => b.kalan - a.kalan).slice(0, 5);
  $("#panel-musteri").innerHTML = alacak.length ? '<div class="fiyat-liste">' + alacak.map(m =>
    '<div class="fl"><span>' + kac(m.ad) + '</span><b>' + (m.kalan ? tl(m.kalan) : '<span class="yesil">ödendi</span>') + "</b></div>").join("") + "</div>"
    : '<p class="bos">Henüz faturalı satış yok.</p>';
  const son = SONUCLAR.slice(-6).reverse();
  $("#panel-son").innerHTML = son.length ? son.map(r => '<div class="ak"><span class="nokta"></span><span>' + kac(r.mesaj) + "</span></div>").join("")
    : '<p class="bos">Henüz işlem yok.</p>';
}

function sutunGrafik(gunler, secili) {
  if (!gunler.length) return '<p class="bos">Henüz alım yok.</p>';
  const enBuyuk = Math.max(1, ...gunler.map(o => o.netTutar));
  return '<div class="sutunlar">' + gunler.map(o =>
    '<div class="sutun' + (o.gun === secili ? " bugun" : "") + '"><div class="sutun-deger">' + tl(o.netTutar) + '</div><div class="sutun-cubuk" style="height:' +
    Math.max(3, o.netTutar * 150 / enBuyuk).toFixed(0) + 'px"></div><div class="sutun-ad">' + o.gun + ". gün</div></div>").join("") + "</div>";
}

function depoCubuklari() {
  const st = DURUM.stok, enCok = Math.max(1, st["1"], st["2"], st["3"]);
  return [1, 2, 3].map(s => '<div class="depo-satir"><span>' + SINIF[s] + '</span><div class="depo-cubuk"><i class="s' + s + '" style="width:' +
    (st[s] * 100 / enCok).toFixed(1) + '%"></i></div><b>' + kg(st[s]) + "</b></div>").join("");
}

function ureticiAd(id) {
  const u = DURUM.ureticiler.find(x => x.id === id);
  return u ? kac(u.ad) : "#" + id;
}

function musteriAd(id) {
  const m = DURUM.musteriler.find(x => x.id === id);
  return m ? kac(m.ad) : "#" + id;
}

function satisFiyati(g, s) {
  const f = DURUM.satisFiyatlari.find(x => x.gun === g && x.sinif === s); // en yeni başta
  return f ? f.kurusKg : null;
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
  const satis = d.siparisler.reduce((a, sp) => a + (sp.fatura ? sp.fatura.toplam : 0), 0);
  const acikSiparis = d.siparisler.filter(sp => sp.durum === "Açık").length;
  const IK = {
    kantar: '<path d="M12 3v17M5 20h14M6 7h12M6 7l-3 7h6zM18 7l-3 7h6z"/>',
    para: '<rect x="2.5" y="6" width="19" height="13" rx="2"/><path d="M2.5 10h19M6.5 15h4"/>',
    odeme: '<circle cx="12" cy="12" r="9"/><path d="M8 12l3 3 5-6"/>',
    depo: '<path d="M3 10l9-6 9 6v10H3z"/><path d="M8 20v-6h8v6"/>',
    kisi: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 4-6 8-6s8 2 8 6"/>',
    satis: '<path d="M3 7h11v10H3zM14 10h4l3 3v4h-7"/><circle cx="7" cy="18" r="1.8"/><circle cx="17.5" cy="18" r="1.8"/>'
  };
  $("#kpi").innerHTML = [
    ["kantar", "Kabul edilen fıstık", kg(kabul)], ["para", "Net hakediş", tl(hakedis)],
    ["odeme", "Ödenen + avans", tl(odenen)], ["depo", "Depo stoku", kg(stok)], ["satis", "Satış (faturalı)", tl(satis)]
  ].map(([i, a, b]) => '<div class="kpi"><div class="kpi-ikon"><svg viewBox="0 0 24 24">' + IK[i] + "</svg></div><div><span>" + a + "</span><b>" + b + "</b></div></div>").join("");
  $("#kalite-sayac").textContent = bekleyen ? String(bekleyen) : "";
  $("#siparis-sayac").textContent = acikSiparis ? String(acikSiparis) : "";
  panelCiz(g);

  // Üretici seçimleri
  $$(".uretici-sec").forEach(sel => {
    const onceki = sel.value;
    const liste = sel.classList.contains("aktifler") ? d.ureticiler.filter(u => u.aktif) : d.ureticiler;
    sel.innerHTML = liste.map(u => '<option value="' + u.id + '">' + u.id + " · " + kac(u.ad) + (u.aktif ? "" : " (askıda)") + "</option>").join("");
    if (liste.some(u => String(u.id) === onceki)) sel.value = onceki;
  });

  // Üreticiler
  const ara = ($("#uretici-ara").value || "").toLocaleLowerCase("tr");
  $("#t-uretici").innerHTML = tablo(["No", "Ad soyad", "Kimlik no", "Durum", "Hakediş", "Ödenebilir", ""],
    d.ureticiler.filter(u => !ara || u.ad.toLocaleLowerCase("tr").includes(ara) || u.kimlikNo.includes(ara)).map(u => [u.id,
      '<span class="avatar">' + kac(basHarf(u.ad)) + "</span>" + kac(u.ad), kac(u.kimlikNo),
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
    '<div class="kalite-bilgi"><span class="rozet r-bekle">#' + t.id + "</span><b>" + ureticiAd(t.uretici) + "</b><span>" + t.gun + '. gün</span><span class="net">net ' + kg(t.net) + "</span></div>" +
    '<div class="kalite-form">' +
    '<select class="k-sinif">' + [1, 2, 3].map(s => {
      const f = gecerliFiyat(t.gun, s);
      return '<option value="' + s + '">' + SINIF[s] + (f ? " · " + tl(f) + "/kg" : " · fiyat yok") + "</option>";
    }).join("") + "</select>" +
    '<input class="k-yabanci" inputmode="decimal" value="0" aria-label="Yabancı madde yüzde"><span class="birim">% yabancı madde</span>' +
    '<button class="dugme kucuk" data-kalite="kabul">Kabul</button><span class="ayrac"></span>' +
    '<input class="k-sebep" placeholder="ret sebebi" aria-label="Ret sebebi">' +
    '<button class="dugme kucuk tehlike" data-kalite="ret">Ret</button>' +
    '<button class="dugme kucuk ikincil" data-kalite="iptal">İptal</button>' +
    "</div></div>").join("") : '<p class="bos">Kalite kontrolü bekleyen teslimat yok.</p>';

  // Fiyat
  $("#fiyat-kartlari").innerHTML = [1, 2, 3].map(s => {
    const f = gecerliFiyat(g, s);
    return '<div class="fiyat-kart s' + s + '"><span>' + SINIF[s] + "</span><b>" + (f ? tl(f) : "—") + "</b><small>/ kg · " + g + ". gün</small></div>";
  }).join("");
  $("#fiyat-gun-bilgi").textContent = g + ". gün için ilan edilir. Gün içinde yeniden ilan edilirse en son fiyat geçerli olur.";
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
  $("#depo-gorsel").innerHTML = depoCubuklari();

  // Müşteri seçimleri
  $$(".musteri-sec").forEach(sel => {
    const onceki = sel.value;
    sel.innerHTML = d.musteriler.map(m => '<option value="' + m.id + '">' + m.id + " · " + kac(m.ad) + "</option>").join("");
    if (d.musteriler.some(m => String(m.id) === onceki)) sel.value = onceki;
  });

  // Müşteriler
  $("#t-musteri").innerHTML = tablo(["No", "Firma", "Tür", "Vergi no", "Faturalanan", "Kalan borç"],
    d.musteriler.map(m => [m.id, '<span class="avatar">' + kac(basHarf(m.ad)) + "</span>" + kac(m.ad),
      '<span class="rozet ' + (m.tur === "toptanci" ? "r-iyi" : "r-bekle") + '">' + kac(m.turAd) + "</span>",
      kac(m.vergiNo), tl(m.borc), "<b>" + tl(m.kalan) + "</b>"]), "Henüz müşteri yok.");

  // Sipariş ve sevk
  $("#satis-fiyat-kartlari").innerHTML = [1, 2, 3].map(s => {
    const f = satisFiyati(g, s);
    return '<div class="fiyat-kart s' + s + '"><span>' + SINIF[s] + " satış</span><b>" + (f ? tl(f) : "—") + "</b><small>/ kg · " + g + ". gün</small></div>";
  }).join("");
  $("#satis-fiyat-bilgi").textContent = g + ". gün için toptan satış fiyatı.";
  siparisBilgi();
  $("#t-siparis").innerHTML = tablo(["No", "Gün", "Müşteri", "Sınıf", "Miktar", "Fiyat/kg", "Durum", ""],
    d.siparisler.slice().reverse().map(sp => [sp.id, sp.gun + ". gün", musteriAd(sp.musteri), SINIF[sp.sinif], kg(sp.gram), tl(sp.birimFiyat),
      rozet(sp.durum) + (sp.sebep ? " <small>" + kac(sp.sebep) + "</small>" : ""),
      sp.durum === "Açık" ? '<div class="dugme-satiri"><button class="dugme kucuk" data-satir="sevk ' + sp.id + " " + g + '">Sevk et</button>' +
        '<button class="dugme kucuk ikincil" data-satir="siparis-iptal ' + sp.id + ' müşteri vazgeçti">İptal</button></div>'
        : sp.fatura ? "<b>" + tl(sp.fatura.toplam) + "</b>" +
          (sp.durum === "Sevk edildi" && izinli("iade") ? ' <button class="dugme kucuk ikincil" data-satir="iade ' + sp.id + " " + Math.max(g, sp.fatura.sevkGunu) + '">İade al</button>' : "")
        : ""]), "Henüz sipariş yok.");

  // Fatura ve tahsilat
  $("#t-cari").innerHTML = tablo(["Müşteri", "Faturalanan", "Tahsil edilen", "Kalan"],
    d.musteriler.map(m => [kac(m.ad), tl(m.borc), tl(m.tahsil), m.kalan ? '<b class="kirmizi">' + tl(m.kalan) + "</b>" : '<span class="yesil">' + tl(0) + "</span>"]),
    "Henüz müşteri yok.");
  $("#t-fatura").innerHTML = tablo(["Fatura", "Sevk günü", "Müşteri", "Mal", "Tutar", "KDV", "Toplam"],
    d.siparisler.filter(sp => sp.fatura).reverse().map(sp => ["F-" + String(sp.id).padStart(4, "0"), sp.fatura.sevkGunu + ". gün", musteriAd(sp.musteri),
      kg(sp.gram) + " " + SINIF[sp.sinif], tl(sp.fatura.tutar), tl(sp.fatura.kdv), "<b>" + tl(sp.fatura.toplam) + "</b>"]), "Henüz fatura yok.");
  $("#t-tahsilat").innerHTML = tablo(["Gün", "Müşteri", "Tutar"],
    d.tahsilatlar.slice().reverse().map(t => [t.gun + ". gün", musteriAd(t.musteri), tl(t.tutar)]), "Henüz tahsilat yok.");
  tahsilatBilgi();

  // Raporlar
  const gunler = d.gunler.slice().sort((a, b) => a.gun - b.gun);
  $("#rapor-grafik").innerHTML = sutunGrafik(gunler, g);
  $("#t-rapor").innerHTML = tablo(["Gün", "Teslimat", "Kantar net", "Kabul edilen", "Brüt tutar", "Kesinti", "Net tutar"],
    gunler.map(o => [o.gun + ". gün", o.teslimatSayisi, kg(o.netGram), kg(o.kabulGram), tl(o.brutTutar), tl(o.kesinti), "<b>" + tl(o.netTutar) + "</b>"]));
  ekstre();

  // Günlük
  $("#t-gunluk").innerHTML = tablo(["#", "Kim", "Olay", "Lean'in cevabı"],
    SONUCLAR.map((r, i) => [i + 1, r.kim ? '<span class="rozet r-gri">' + kac(r.kim) + "</span>" : "—",
      "<code>" + kac(r.satir) + "</code>", kac(r.mesaj)]).reverse(), "Günlük boş.");

  // Rolün yapamayacağı satır düğmelerini gizle (sunucu yine de Lean'e sorar)
  $$("[data-satir]").forEach(b => { b.hidden = !izinli(b.dataset.satir.split(" ")[0]); });
  $$("[data-kalite]").forEach(b => { b.hidden = !izinli(b.dataset.kalite); });
}

function kasaBilgi() {
  const sel = $('form[data-islem="kasa"] select[name="uretici"]');
  const u = DURUM && DURUM.ureticiler.find(x => String(x.id) === sel.value);
  $("#kasa-bilgi").innerHTML = u ? "Ödenebilir: <b>" + tl(u.odenebilir) + "</b> · Avans: " + tl(u.avans) : "";
}

function siparisBilgi() {
  const f = $('form[data-islem="siparis"]');
  const s = Number(f.elements.sinif.value), fiyat = satisFiyati(gun(), s), g = gramOku(f.elements.kg.value);
  $("#siparis-bilgi").innerHTML = (fiyat ? "Fiyat: <b>" + tl(fiyat) + "</b> / kg" : '<span class="kirmizi">Bu gün için satış fiyatı yok</span>') +
    " · Stok: " + kg(DURUM.stok[s]) + (fiyat && g ? " · Tutar ≈ " + tl(Math.floor(g * fiyat / 1000)) + " + KDV" : "");
}

function tahsilatBilgi() {
  const sel = $('form[data-islem="tahsilat"] select[name="musteri"]');
  const m = DURUM && DURUM.musteriler.find(x => String(x.id) === sel.value);
  $("#tahsilat-bilgi").innerHTML = m ? "Kalan borç: <b>" + tl(m.kalan) + "</b> · Faturalanan: " + tl(m.borc) : "";
}

function ekstre() {
  const id = Number($("#ekstre-sec").value);
  const ts = DURUM.teslimatlar.filter(t => t.uretici === id);
  const duzeltebilir = izinli("duzeltme");
  $("#t-ekstre").innerHTML = tablo(["Teslimat", "Gün", "Net", "Durum", "Sınıf", "Kabul", "Fiyat/kg", "Brüt", "Kesinti", "Net hakediş"].concat(duzeltebilir ? [""] : []),
    ts.map(t => {
      const f = t.fiyatlama;
      return [t.id, t.gun + ". gün", kg(t.net), rozet(t.durum) + (t.sebep ? ' <small>' + kac(t.sebep) + "</small>" : ""),
        f ? SINIF[f.sinif] : "—", f ? kg(f.kabulGram) : "—", f ? tl(f.birimFiyat) : "—", f ? tl(f.brutTutar) : "—",
        f ? tl(f.stopaj + f.borsa + f.bagkur) : "—", f ? "<b>" + tl(f.netTutar) + "</b>" : "—"].concat(duzeltebilir ? [
        t.durum === "Fiyatlandı" ? '<button class="dugme kucuk ikincil" data-satir="duzeltme ' + t.id + ' hatalı kayıt düzeltildi">Düzelt</button>' : ""] : []);
    }), "Bu üreticinin teslimatı yok.");
}

// ---- Olaylar ----
const BASLIK = {
  panel: ["Panel", "Sezonun genel durumu"], uretici: ["Üreticiler", "Kayıt, askıya alma ve hesap özeti"],
  kantar: ["Kantar", "Brüt ve dara tartımı"], kalite: ["Kalite kontrol", "Sınıflandırma, ret ve iptal"],
  fiyat: ["Günlük fiyat", "Sınıf başına kilogram fiyatı"], kasa: ["Avans ve ödeme", "Üretici cari hesapları"],
  depo: ["Depo", "Sınıf bazında stok ve çıkış"], rapor: ["Raporlar", "Günlük özet ve üretici ekstresi"],
  gunluk: ["İşlem günlüğü", "Sistemdeki bütün işlemler"],
  musteri: ["Müşteriler", "Toptancı ve kuruyemişçi kayıtları"], satis: ["Sipariş ve sevk", "Satış fiyatı, sipariş, sevkiyat"],
  tahsilat: ["Fatura ve tahsilat", "Müşteri cari hesapları"],
  hesap: ["Hesabım", "Şifre ve hesap bilgileri"], kullanicilar: ["Kullanıcılar", "Personel hesapları ve şifreleri"]
};
function sekmeAc(ad) {
  if (!BASLIK[ad] || (BEN && !sekmeGorunur(ad))) ad = "panel";
  $("#baslik").textContent = BASLIK[ad][0];
  $("#alt-baslik").textContent = BASLIK[ad][1];
  window.scrollTo(0, 0);
  $$(".sekme").forEach(b => b.classList.toggle("aktif", b.dataset.sekme === ad));
  $$(".panel").forEach(p => p.classList.toggle("aktif", p.id === "p-" + ad));
  history.replaceState(null, "", "#" + ad);
  if (ad === "kullanicilar") kullanicilariCiz();
}

function hata(mesaj) { bildir(false, mesaj); return false; }

document.addEventListener("click", async e => {
  const b = e.target.closest("button");
  if (!b) return;
  if (b.dataset.sekme) return sekmeAc(b.dataset.sekme);
  if (b.dataset.git) return sekmeAc(b.dataset.git);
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
  if (b.dataset.sifirla) {
    const u = b.dataset.sifirla, girdi = $('[data-sifirla-girdi="' + CSS.escape(u) + '"]'), yeni = girdi.value;
    const sorun = parolaSorunu(yeni, u);
    if (sorun) return hata("Geçici şifre: " + sorun + ".");
    const c = await api("/api/parola-sifirla", { kullanici: u, yeni });
    bildir(c.tamam, c.mesaj);
    return kullanicilariCiz();
  }
  if (b.id === "cikis") { await fetch("/api/cikis", { method: "POST" }); location.href = "giris.html"; return; }
  if (b.id === "ornek-yukle") { ILK = true; yukle(await api("/api/ornek", {})); return bildir(true, "Örnek veriler yüklendi."); }
  if (b.id === "sifirla") {
    if (!b.dataset.onay) { b.dataset.onay = "1"; b.textContent = "Emin misiniz? Tekrar basın"; setTimeout(() => { delete b.dataset.onay; b.textContent = "Tüm kayıtları sıfırla"; }, 3000); return; }
    delete b.dataset.onay; b.textContent = "Tüm kayıtları sıfırla";
    yukle(await api("/api/sifirla", {})); return bildir(true, "Günlük sıfırlandı.");
  }
});

document.addEventListener("submit", async e => {
  e.preventDefault();
  if (e.target.dataset.hesap) return hesapFormu(e.target);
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
    case "musteri":
      satir = "musteri-kaydet " + v("vergi") + " " + v("tur") + " " + v("ad"); break;
    case "satis-fiyat": {
      const k = kurusOku(v("fiyat"));
      if (k === null) return hata("Fiyatı sayı olarak girin (ör. 400,00).");
      satir = "satis-fiyat " + gun() + " " + v("sinif") + " " + k; break;
    }
    case "siparis": {
      const g = gramOku(v("kg"));
      if (g === null) return hata("Miktarı sayı olarak girin (ör. 100,5).");
      if (!v("musteri")) return hata("Önce bir müşteri kaydedin.");
      satir = "siparis " + v("musteri") + " " + gun() + " " + v("sinif") + " " + g; break;
    }
    case "tahsilat": {
      const k = kurusOku(v("tutar"));
      if (k === null) return hata("Tutarı sayı olarak girin (ör. 10.000,00).");
      satir = "tahsilat " + v("musteri") + " " + gun() + " " + k; break;
    }
    case "depo": {
      const g = gramOku(v("kg"));
      if (g === null) return hata("Miktarı sayı olarak girin.");
      satir = "depo-cikis " + v("sinif") + " " + g; break;
    }
  }
  if (satir && await olay(satir)) { f.reset(); $("#net-goster").textContent = "Net: — kg"; }
});

async function hesapFormu(f) {
  const v = n => f.elements[n].value;
  if (f.dataset.hesap === "parola") {
    if (v("yeni") !== v("tekrar")) return hata("Yeni şifreler birbirini tutmuyor.");
    const sorun = parolaSorunu(v("yeni"), BEN.kullanici);
    if (sorun) return hata("Yeni şifre: " + sorun + ".");
    const c = await api("/api/parola", { eski: v("eski"), yeni: v("yeni") });
    bildir(c.tamam, c.mesaj);
    if (c.tamam) {
      f.reset(); $("#parola-gostergesi").textContent = "";
      if (BEN.parolaDegismeli) { BEN.parolaDegismeli = false; yetkiUygula(); sekmeAc("panel"); yukle(await api("/api/durum")); }
    }
    return;
  }
  const sorun = parolaSorunu(v("parola"), v("kullanici"));
  if (sorun) return hata("Geçici şifre: " + sorun + ".");
  const c = await api("/api/kullanici-ekle", { ad: v("ad"), kullanici: v("kullanici"), rol: v("rol"), parola: v("parola") });
  bildir(c.tamam, c.mesaj);
  if (c.tamam) { f.reset(); kullanicilariCiz(); }
}

document.addEventListener("input", e => {
  if (e.target.closest('form[data-hesap="parola"]') && BEN) {
    const f = e.target.form, y = f.elements.yeni.value, t = f.elements.tekrar.value;
    const sorun = y ? parolaSorunu(y, BEN.kullanici) : null;
    $("#parola-gostergesi").innerHTML = !y ? "" : sorun ? '<span class="kotu">' + sorun + "</span>"
      : t && t !== y ? '<span class="kotu">Tekrar aynı değil</span>' : '<span class="iyi">Şifre uygun</span>';
  }
  if (e.target.id === "uretici-ara") ciz();
  if (e.target.closest('form[data-islem="siparis"]') && DURUM) siparisBilgi();
  const f = e.target.closest('form[data-islem="tartim"]');
  if (f) {
    const b = gramOku(f.elements.brut.value), d = gramOku(f.elements.dara.value);
    $("#net-goster").textContent = "Net: " + (b !== null && d !== null && b > d ? kg(b - d) : "— kg");
  }
});

document.addEventListener("change", e => {
  if (e.target.id === "gun") ciz();
  if (e.target.id === "ekstre-sec") ekstre();
  if (e.target.closest('form[data-islem="kasa"]')) kasaBilgi();
  if (e.target.closest('form[data-islem="tahsilat"]')) tahsilatBilgi();
  if (e.target.closest('form[data-islem="siparis"]')) siparisBilgi();
});

(async () => {
  try {
    BEN = await api("/api/ben");
    yetkiUygula();
    sekmeAc(BEN.parolaDegismeli ? "hesap" : (location.hash.slice(1) || "panel"));
    yukle(await api("/api/durum"));
  } catch (e) { bildir(false, "Sunucuya ulaşılamadı."); }
})();
