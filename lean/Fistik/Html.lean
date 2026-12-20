/-
  Web sitesi üretimi. Site, Lean çekirdeğinden üretilir: kabul testi sonuçları ve
  örnek gün sayfası her derlemede kodun GERÇEK davranışından yeniden hesaplanır.
  Saat, tarih, rastgele sayı kullanılmaz: aynı kod her seferinde bayt bayt aynı siteyi üretir. (K-10)
-/
import Fistik.Testler

namespace Fistik

def esc (s : String) : String :=
  s.foldl (fun acc c => acc ++ (match c with
    | '<' => "&lt;" | '>' => "&gt;" | '&' => "&amp;" | '"' => "&quot;" | c => c.toString)) ""

def menu : List (String × String) := [
  ("proje.html", "Proje"), ("konular.html", "8 konu"), ("kapsam.html", "Kapsam"),
  ("durum-makinesi.html", "Durum makinesi"), ("belirsizlik.html", "Belirsizlik kaydı"),
  ("sonuclar.html", "Kabul testleri"), ("senaryo.html", "Örnek gün"),
  ("kanitlar.html", "Kanıtlar") ]

def sayfa (dosya baslik govde : String) : String :=
  let nav := menu.foldl (fun acc (f, ad) =>
    let sinif := if f == dosya then " class=\"aktif\"" else ""
    acc ++ s!"<a href=\"{f}\"{sinif}>{ad}</a>") ""
  "<!DOCTYPE html>\n<html lang=\"tr\">\n<head>\n<meta charset=\"utf-8\">\n" ++
  "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n" ++
  s!"<title>{esc baslik} · Siirt Fıstığı Alım Sistemi</title>\n" ++
  "<link rel=\"stylesheet\" href=\"stil.css\">\n</head>\n<body>\n" ++
  "<header><div class=\"logo\">Siirt Fıstığı Alım ve Üretici Ödeme Sistemi</div>" ++
  s!"<nav>{nav}</nav></header>\n<main>\n<h1>{esc baslik}</h1>\n{govde}\n</main>\n" ++
  "<footer>Proje belgesi · Bu sayfa Lean 4 çekirdeğinden üretildi.</footer>\n" ++
  "</body>\n</html>\n"

def satir (hucreler : List String) : String :=
  "<tr>" ++ hucreler.foldl (fun a h => a ++ s!"<td>{h}</td>") "" ++ "</tr>\n"

def tablo (basliklar : List String) (satirlar : List String) : String :=
  "<table>\n<thead><tr>" ++ basliklar.foldl (fun a h => a ++ s!"<th>{h}</th>") "" ++
  "</tr></thead>\n<tbody>\n" ++ String.join satirlar ++ "</tbody>\n</table>\n"


/-! ## Grafikler: Lean'in ürettiği SVG. Veriler kodun gerçek çıktısından gelir (K-10, K-14). -/

def cubukGrafik (baslik : String) (birim : Nat → String) (veriler : List (String × Nat)) (renk : String) : String :=
  let enBuyuk := veriler.foldl (fun m p => max m p.2) 1
  let yuk := 40
  let yukseklik := veriler.length * yuk + 16
  let cubuklar := (veriler.zip (List.range veriler.length)).map fun (p, i) =>
    let y := i * yuk + 8
    let w := p.2 * 500 / enBuyuk
    s!"<text x=\"12\" y=\"{y + 22}\" font-size=\"14\">{esc p.1}</text>" ++
    s!"<rect x=\"180\" y=\"{y + 6}\" width=\"{w}\" height=\"24\" rx=\"6\" fill=\"{renk}\"/>" ++
    s!"<text x=\"{188 + w}\" y=\"{y + 23}\" font-size=\"13\" font-weight=\"700\" fill=\"#333\">{birim p.2}</text>"
  s!"<figure class=\"grafik\"><figcaption>{esc baslik}</figcaption>" ++
  s!"<svg viewBox=\"0 0 820 {yukseklik}\" role=\"img\" aria-label=\"{esc baslik}\">" ++
  String.join cubuklar ++ "</svg></figure>\n"

/-- Üretici başına "hakediş nereye gitti?" yığılmış çubuğu. -/
def hesapGrafigi (d : Durum) : String :=
  let veriler := d.ureticiler.map fun u =>
    let h := d.hesapBul u.id
    let mahsup := min h.avans (h.hakedis - h.odenen)
    (u.ad, h.odenen, mahsup, h.hakedis - h.odenen - mahsup, h.avans - mahsup)
  let enBuyuk := veriler.foldl (fun m (_, a, b, c, e) => max m (a + b + c + e)) 1
  let olcek := fun (x : Nat) => x * 520 / enBuyuk
  let yuk := 46
  let yukseklik := veriler.length * yuk + 60
  let cubuklar := (veriler.zip (List.range veriler.length)).map fun ((ad, od, ma, ob, ac), i) =>
    let y := i * yuk + 10
    let x1 := 180
    let x2 := x1 + olcek od
    let x3 := x2 + olcek ma
    let x4 := x3 + olcek ob
    s!"<text x=\"12\" y=\"{y + 22}\" font-size=\"14\">{esc ad}</text>" ++
    s!"<rect x=\"{x1}\" y=\"{y + 6}\" width=\"{olcek od}\" height=\"26\" fill=\"#35561a\"><title>Ödenen {tl od}</title></rect>" ++
    s!"<rect x=\"{x2}\" y=\"{y + 6}\" width=\"{olcek ma}\" height=\"26\" fill=\"#c9a227\"><title>Avanstan mahsup {tl ma}</title></rect>" ++
    s!"<rect x=\"{x3}\" y=\"{y + 6}\" width=\"{olcek ob}\" height=\"26\" fill=\"#a9cf7b\"><title>Ödenebilir {tl ob}</title></rect>" ++
    s!"<rect x=\"{x4}\" y=\"{y + 6}\" width=\"{olcek ac}\" height=\"26\" fill=\"#8c2f39\"><title>Açık avans {tl ac}</title></rect>" ++
    s!"<text x=\"{x4 + olcek ac + 8}\" y=\"{y + 24}\" font-size=\"12\" fill=\"#333\">hakediş {tl (od + ma + ob)}</text>"
  let ly := veriler.length * yuk + 30
  let lejant :=
    s!"<rect x=\"180\" y=\"{ly}\" width=\"14\" height=\"14\" fill=\"#35561a\"/><text x=\"200\" y=\"{ly + 12}\" font-size=\"12\">Ödenen</text>" ++
    s!"<rect x=\"280\" y=\"{ly}\" width=\"14\" height=\"14\" fill=\"#c9a227\"/><text x=\"300\" y=\"{ly + 12}\" font-size=\"12\">Avanstan mahsup</text>" ++
    s!"<rect x=\"430\" y=\"{ly}\" width=\"14\" height=\"14\" fill=\"#a9cf7b\"/><text x=\"450\" y=\"{ly + 12}\" font-size=\"12\">Ödenebilir</text>" ++
    s!"<rect x=\"550\" y=\"{ly}\" width=\"14\" height=\"14\" fill=\"#8c2f39\"/><text x=\"570\" y=\"{ly + 12}\" font-size=\"12\">Açık avans (hakedişi aşan)</text>"
  "<figure class=\"grafik\"><figcaption>Hakediş nereye gitti? (üretici başına)</figcaption>" ++
  s!"<svg viewBox=\"0 0 820 {yukseklik}\" role=\"img\" aria-label=\"Üretici hesapları\">" ++
  String.join cubuklar ++ lejant ++ "</svg></figure>\n"

/-- Her test bir kare: yeşil geçti, bordo kaldı. -/
def testIzgarasi (rs : List TestSonucu) : String :=
  let kutular := rs.map fun r =>
    let sinif := if r.gecti then "kare gecti-kare" else "kare kaldi-kare"
    s!"<a class=\"{sinif}\" href=\"#{r.test.kod}\" title=\"{esc r.test.konu}\">{r.test.kod}</a>"
  "<div class=\"kareler\">" ++ String.join kutular ++ "</div>\n"

/-! ## Kabul testleri sayfası -/

def sonuclarSayfasi : String :=
  let sonuclar := tumSonuclar
  let gecen := (sonuclar.filter (·.gecti)).length
  let ozet := s!"<p class=\"ozet\"><b>{gecen} / {sonuclar.length}</b> kabul testi geçti. " ++
    "Testler sisteme yalnızca dışarıdan, olaylarla dokunur (kara kutu). " ++
    "Her satır Given-When-Then biçimindedir.</p>\n"
  let satirlar := sonuclar.map fun r =>
    satir [ s!"<span id=\"{r.test.kod}\">{r.test.kod}</span>", esc r.test.konu,
            s!"<b>Verilen</b> {esc r.test.verilen}<br><b>Olduğunda</b> {esc r.test.oldugunda}<br><b>O zaman</b> {esc r.test.ozaman}",
            esc r.aciklama,
            if r.gecti then "<span class=\"gecti\">GEÇTİ</span>" else "<span class=\"kaldi\">KALDI</span>" ]
  sayfa "sonuclar.html" "Kabul testleri" (ozet ++ testIzgarasi sonuclar ++ tablo ["Kod", "Konu", "Kriter", "Sistemin cevabı", "Sonuç"] satirlar)

/-! ## Örnek gün sayfası -/

def Olay.aciklama : Olay → String
  | .ureticiKaydet ad k => s!"Üretici kaydı: {ad} (kimlik {k})"
  | .ureticiAskiyaAl u => s!"Üretici {u} askıya alınır"
  | .ureticiAktifEt u => s!"Üretici {u} yeniden aktif edilir"
  | .fiyatIlan g s f => s!"{g}. gün {s.ad} fiyatı ilan edilir: {tl f}/kg"
  | .tartim u g b dr => s!"{g}. gün kantar: üretici {u}, brüt {kg b}, dara {kg dr}"
  | .kalite t (.kabul s yb) => s!"Teslimat {t}: {s.ad} kabul, yabancı madde binde {yb}"
  | .kalite t (.ret sb) => s!"Teslimat {t}: kalite reddi ({sb})"
  | .teslimatIptal t sb => s!"Teslimat {t} iptal ({sb})"
  | .avansVer u g t => s!"{g}. gün üretici {u}'e {tl t} avans"
  | .odemeYap u g t => s!"{g}. gün üretici {u}'e {tl t} ödeme"
  | .depoCikis s g => s!"Depodan {kg g} {s.ad} çıkış"
  | .musteriKaydet ad v t => s!"Müşteri kaydı: {ad} ({t.ad}, vergi no {v})"
  | .satisFiyatIlan g s f => s!"{g}. gün {s.ad} satış fiyatı ilan edilir: {tl f}/kg"
  | .siparisAl m g s gr => s!"{g}. gün müşteri {m} siparişi: {kg gr} {s.ad}"
  | .sevkEt sp g => s!"{g}. gün sipariş {sp} sevk edilir, fatura kesilir"
  | .siparisIptal sp sb => s!"Sipariş {sp} iptal ({sb})"
  | .tahsilat m g t => s!"{g}. gün müşteri {m}'den {tl t} tahsilat"
  | .duzeltme t sb => s!"Teslimat {t} düzeltme kaydıyla geri alınır ({sb})"
  | .iade sp g => s!"{g}. gün sipariş {sp} iade edilir, fatura borçtan düşülür"

/-- Gerçek bir gündeki gibi: reddedilen işlem durumu değiştirmez, gün devam eder. -/
def izliCalistir (d : Durum) (os : List Olay) : Durum × List (Olay × Option Hata) :=
  os.foldl (fun (d, iz) o =>
    match adim d o with
    | .ok d' => (d', iz ++ [(o, none)])
    | .error e => (d, iz ++ [(o, some e)])) (d, [])

def ornekGun : List Olay := [
  .ureticiKaydet "Ahmet Yılmaz" "11111111110",
  .ureticiKaydet "Ayşe Demir" "22222222220",
  .ureticiKaydet "Mehmet Kaya" "33333333330",
  .fiyatIlan 1 .birinci 30000, .fiyatIlan 1 .ikinci 26000, .fiyatIlan 1 .ucuncu 20000,
  .tartim 1 1 105000 5000,
  .tartim 2 1 82500 2500,
  .kalite 1 (.kabul .birinci 20),
  .tartim 1 1 55000 5000,
  .fiyatIlan 1 .birinci 31000,
  .kalite 2 (.kabul .ikinci 35),
  .kalite 3 (.kabul .birinci 0),
  .tartim 3 1 40000 1000,
  .kalite 4 (.ret "nem oranı yüksek"),
  .kalite 4 (.kabul .ucuncu 0),
  .ureticiKaydet "M. Kaya" "33333333330",
  .avansVer 3 1 1000000,
  .odemeYap 1 1 2000000,
  .odemeYap 2 1 5000000,
  .depoCikis .birinci 120000,
  .depoCikis .birinci 300000
]

def senaryoSayfasi : String :=
  let (son, iz) := izliCalistir {} ornekGun
  let adimlar := (iz.zip (List.range iz.length)).map fun ((o, h), i) =>
    satir [ toString (i + 1), esc o.aciklama,
            match h with
            | none => "<span class=\"gecti\">Kabul</span>"
            | some e => s!"<span class=\"kaldi\">Red</span> {esc e.mesaj}" ]
  let teslimatlar := son.teslimatlar.map fun t =>
    let (sinif, kabul, tutar) := match t.durum with
      | .fiyatlandi f => (f.sinif.ad, kg f.kabulGram, tl f.netTutar)
      | _ => ("-", "-", "-")
    satir [ toString t.id, toString t.uretici, kg t.tartim.net, esc t.durum.ad, sinif, kabul, tutar ]
  let hesaplar := son.ureticiler.map fun u =>
    let h := son.hesapBul u.id
    satir [ toString u.id, esc u.ad, tl h.hakedis, tl h.avans, tl h.odenen, tl h.odenebilir, tl h.acikAvans ]
  let stok := Sinif.hepsi.map fun s => satir [ s.ad, kg (son.stok.miktar s) ]
  let o := gunlukOzet son 1
  let govde :=
    "<p>Aşağıdaki olaylar sırayla sisteme verildi. Reddedilen işlemler durumu değiştirmedi. " ++
    "Bu sayfa her üretildiğinde aynı olaylardan aynı sonuç çıkar.</p>\n" ++
    "<h2>Olaylar</h2>\n" ++ tablo ["#", "Olay", "Sistemin cevabı"] adimlar ++
    "<h2>Teslimatlar</h2>\n" ++
    tablo ["No", "Üretici", "Kantar net", "Durum", "Sınıf", "Kabul edilen", "Net hakediş"] teslimatlar ++
    "<h2>Üretici hesapları</h2>\n" ++ hesapGrafigi son ++
    tablo ["No", "Üretici", "Hakediş", "Avans", "Ödenen", "Ödenebilir", "Açık avans"] hesaplar ++
    "<h2>Depo stoku</h2>\n" ++
    cubukGrafik "Depodaki fıstık (sınıf başına, kabul edilen miktar)" kg
      (Sinif.hepsi.map fun s => (s.ad, son.stok.miktar s)) "#4f7a28" ++
    tablo ["Sınıf", "Miktar"] stok ++
    "<h2>1. gün özeti</h2>\n" ++
    tablo ["Teslimat", "Kantar net", "Kabul edilen", "Brüt tutar", "Kesinti", "Net tutar"]
      [satir [toString o.teslimatSayisi, kg o.netGram, kg o.kabulGram, tl o.brutTutar, tl o.kesinti, tl o.netTutar]]
  sayfa "senaryo.html" "Örnek gün" govde

end Fistik
