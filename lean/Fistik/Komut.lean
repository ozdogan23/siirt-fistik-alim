/-
  Dış dünyayla konuşma: olay satırlarını okur, sonucu JSON olarak yazar.
  Web uygulaması yalnızca bu kapıdan geçer; kural burada değil, `adim`dadır.
  Durum her istekte olay günlüğünden baştan hesaplanır: aynı günlük, aynı durum.
-/
import Fistik.Html

namespace Fistik

def sinifOku : String → Option Sinif
  | "1" => some .birinci
  | "2" => some .ikinci
  | "3" => some .ucuncu
  | _ => none

def Sinif.no : Sinif → Nat
  | .birinci => 1
  | .ikinci => 2
  | .ucuncu => 3

def turOku : String → Option MusteriTuru
  | "toptanci" => some .toptanci
  | "kuruyemisci" => some .kuruyemisci
  | _ => none

def MusteriTuru.kod : MusteriTuru → String
  | .toptanci => "toptanci"
  | .kuruyemisci => "kuruyemisci"

/-- Satır biçimi README'de. Sayılar kuruş ve gramdır. -/
def satirOku (s : String) : Option Olay :=
  match (s.splitOn " ").filter (· ≠ "") with
  | "uretici-kaydet" :: k :: ad => some (.ureticiKaydet (" ".intercalate ad) k)
  | ["askiya-al", u] => do return .ureticiAskiyaAl (← u.toNat?)
  | ["aktif-et", u] => do return .ureticiAktifEt (← u.toNat?)
  | ["fiyat", g, s, f] => do return .fiyatIlan (← g.toNat?) (← sinifOku s) (← f.toNat?)
  | ["tartim", u, g, b, d] => do return .tartim (← u.toNat?) (← g.toNat?) (← b.toNat?) (← d.toNat?)
  | ["kabul", t, s, y] => do return .kalite (← t.toNat?) (.kabul (← sinifOku s) (← y.toNat?))
  | "ret" :: t :: sebep => do return .kalite (← t.toNat?) (.ret (" ".intercalate sebep))
  | "iptal" :: t :: sebep => do return .teslimatIptal (← t.toNat?) (" ".intercalate sebep)
  | ["avans", u, g, t] => do return .avansVer (← u.toNat?) (← g.toNat?) (← t.toNat?)
  | ["odeme", u, g, t] => do return .odemeYap (← u.toNat?) (← g.toNat?) (← t.toNat?)
  | ["depo-cikis", s, g] => do return .depoCikis (← sinifOku s) (← g.toNat?)
  | "musteri-kaydet" :: v :: tur :: ad => do return .musteriKaydet (" ".intercalate ad) v (← turOku tur)
  | ["satis-fiyat", g, s, f] => do return .satisFiyatIlan (← g.toNat?) (← sinifOku s) (← f.toNat?)
  | ["siparis", m, g, s, gr] => do return .siparisAl (← m.toNat?) (← g.toNat?) (← sinifOku s) (← gr.toNat?)
  | ["sevk", sp, g] => do return .sevkEt (← sp.toNat?) (← g.toNat?)
  | "siparis-iptal" :: sp :: sebep => do return .siparisIptal (← sp.toNat?) (" ".intercalate sebep)
  | ["tahsilat", m, g, t] => do return .tahsilat (← m.toNat?) (← g.toNat?) (← t.toNat?)
  | "duzeltme" :: t :: sebep => do return .duzeltme (← t.toNat?) (" ".intercalate sebep)
  | ["iade", sp, g] => do return .iade (← sp.toNat?) (← g.toNat?)
  | _ => none

/-! ## Küçük bir JSON yazıcısı (dış kütüphane yok) -/

def jstr (s : String) : String :=
  "\"" ++ s.foldl (fun a c => a ++ (match c with
    | '"' => "\\\""
    | '\\' => "\\\\"
    | '\n' => "\\n"
    | '\r' => ""
    | '\t' => " "
    | c => c.toString)) "" ++ "\""

def jobj (alanlar : List (String × String)) : String :=
  "{" ++ ",".intercalate (alanlar.map fun p => jstr p.1 ++ ":" ++ p.2) ++ "}"

def jarr (xs : List String) : String := "[" ++ ",".intercalate xs ++ "]"

def jbool (b : Bool) : String := if b then "true" else "false"

def fiyatlamaJson (f : Fiyatlama) : String :=
  jobj [("sinif", toString f.sinif.no), ("yabanciBinde", toString f.yabanciBinde),
        ("kabulGram", toString f.kabulGram), ("birimFiyat", toString f.birimFiyat),
        ("brutTutar", toString f.brutTutar), ("stopaj", toString f.stopaj),
        ("borsa", toString f.borsa), ("bagkur", toString f.bagkur), ("netTutar", toString f.netTutar)]

def teslimatJson (t : Teslimat) : String :=
  let (sebep, fiyat) := match t.durum with
    | .fiyatlandi f => ("", fiyatlamaJson f)
    | .reddedildi s => (s, "null")
    | .iptal s => (s, "null")
    | .duzeltildi _ s => (s, "null")   -- hesaplara girmez; ilk fiyatlama günlükte durur
    | .tartildi => ("", "null")
  jobj [("id", toString t.id), ("uretici", toString t.uretici), ("gun", toString t.gun),
        ("brut", toString t.tartim.brut), ("dara", toString t.tartim.dara), ("net", toString t.tartim.net),
        ("durum", jstr t.durum.ad), ("sebep", jstr sebep), ("fiyatlama", fiyat)]

def ureticiJson (d : Durum) (u : Uretici) : String :=
  let h := d.hesapBul u.id
  jobj [("id", toString u.id), ("ad", jstr u.ad), ("kimlikNo", jstr u.kimlikNo),
        ("aktif", jbool (u.durum == UreticiDurumu.aktif)),
        ("hakedis", toString h.hakedis), ("avans", toString h.avans), ("odenen", toString h.odenen),
        ("odenebilir", toString h.odenebilir), ("acikAvans", toString h.acikAvans)]

def musteriJson (d : Durum) (m : Musteri) : String :=
  let c := d.cariBul m.id
  jobj [("id", toString m.id), ("ad", jstr m.ad), ("vergiNo", jstr m.vergiNo), ("tur", jstr m.tur.kod),
        ("turAd", jstr m.tur.ad), ("borc", toString c.borc), ("tahsil", toString c.tahsil), ("kalan", toString c.kalan)]

def siparisJson (sp : Siparis) : String :=
  let (sebep, fatura) := match sp.durum with
    | .sevkedildi f => ("", jobj [("sevkGunu", toString f.sevkGunu), ("tutar", toString f.tutar),
                                  ("kdv", toString f.kdv), ("toplam", toString f.toplam)])
    | .iptal s => (s, "null")
    | .iadeEdildi f g => (s!"{g}. gün iade, fatura {f.toplam / 100},{pad (f.toplam % 100) 2} TL borçtan düşüldü", "null")
    | .acik => ("", "null")
  jobj [("id", toString sp.id), ("musteri", toString sp.musteri), ("gun", toString sp.gun),
        ("sinif", toString sp.sinif.no), ("gram", toString sp.gram), ("birimFiyat", toString sp.birimFiyat),
        ("durum", jstr sp.durum.ad), ("sebep", jstr sebep), ("fatura", fatura)]

def ozetJson (o : GunlukOzet) : String :=
  jobj [("gun", toString o.gun), ("teslimatSayisi", toString o.teslimatSayisi),
        ("netGram", toString o.netGram), ("kabulGram", toString o.kabulGram),
        ("brutTutar", toString o.brutTutar), ("kesinti", toString o.kesinti), ("netTutar", toString o.netTutar)]

def durumJson (d : Durum) : String :=
  jobj [
    ("ureticiler", jarr (d.ureticiler.map (ureticiJson d))),
    ("teslimatlar", jarr (d.teslimatlar.map teslimatJson)),
    ("fiyatlar", jarr (d.fiyatlar.map fun f =>
      jobj [("gun", toString f.gun), ("sinif", toString f.sinif.no), ("kurusKg", toString f.kurusKg)])),
    ("stok", jobj [("1", toString d.stok.birinci), ("2", toString d.stok.ikinci), ("3", toString d.stok.ucuncu)]),
    ("odemeler", jarr (d.odemeler.map fun o =>
      jobj [("uretici", toString o.uretici), ("gun", toString o.gun),
            ("tur", jstr (if o.tur == OdemeTuru.avans then "avans" else "odeme")), ("tutar", toString o.tutar)])),
    ("gunler", jarr ((gunler d).map fun g => ozetJson (gunlukOzet d g))),
    ("musteriler", jarr (d.musteriler.map (musteriJson d))),
    ("siparisler", jarr (d.siparisler.map siparisJson)),
    ("satisFiyatlari", jarr (d.satisFiyatlari.map fun f =>
      jobj [("gun", toString f.gun), ("sinif", toString f.sinif.no), ("kurusKg", toString f.kurusKg)])),
    ("tahsilatlar", jarr (d.tahsilatlar.map fun t =>
      jobj [("musteri", toString t.musteri), ("gun", toString t.gun), ("tutar", toString t.tutar)])),
    ("ayarlar", jobj [("stopajBinde", toString d.ayarlar.stopajBinde), ("borsaBinde", toString d.ayarlar.borsaBinde),
                      ("bagkurBinde", toString d.ayarlar.bagkurBinde), ("acikAvansLimiti", toString d.ayarlar.acikAvansLimiti),
                      ("kdvBinde", toString d.ayarlar.kdvBinde), ("musteriKrediLimiti", toString d.ayarlar.musteriKrediLimiti)])
  ]

/-- Günlük satırı "@kullanici olay..." biçiminde olabilir: kimin yaptığı kaydedilir,
    kural tarafı yalnızca olaya bakar. -/
def kimAyir (s : String) : String × String :=
  if s.startsWith "@" then
    match s.splitOn " " with
    | k :: kalan => ((k.drop 1), " ".intercalate kalan)
    | [] => ("", s)
  else ("", s)

/-- Ana sayfa için yalnızca kamuya açık bilgiler: isim, kimlik, hesap yok. -/
def vitrinJson (d : Durum) : String :=
  let kabul := d.teslimatlar.foldl (fun a t => match t.durum with
    | .fiyatlandi f => a + f.kabulGram | _ => a) 0
  let fiyatlanan := (d.teslimatlar.filter (fun t => match t.durum with
    | .fiyatlandi _ => true | _ => false)).length
  let hakedis := d.hesaplar.foldl (fun a h => a + h.hakedis) 0
  let cikan := d.odemeler.foldl (fun a o => a + o.tutar) 0
  let fiyatJ := fun (g : Gun) (s : Sinif) (k : Kurus) =>
    jobj [("gun", toString g), ("sinif", toString s.no), ("kurusKg", toString k)]
  jobj [
    ("fiyatlar", jarr (d.fiyatlar.map fun f => fiyatJ f.gun f.sinif f.kurusKg)),
    ("satisFiyatlari", jarr (d.satisFiyatlari.map fun f => fiyatJ f.gun f.sinif f.kurusKg)),
    ("stok", jobj [("1", toString d.stok.birinci), ("2", toString d.stok.ikinci), ("3", toString d.stok.ucuncu)]),
    ("ureticiSayisi", toString d.ureticiler.length), ("musteriSayisi", toString d.musteriler.length),
    ("kabulGram", toString kabul), ("teslimatSayisi", toString fiyatlanan),
    ("hakedis", toString hakedis), ("cikan", toString cikan),
    ("gunler", jarr ((gunler d).map toString)),
    ("ayarlar", jobj [("stopajBinde", toString d.ayarlar.stopajBinde), ("borsaBinde", toString d.ayarlar.borsaBinde),
                      ("bagkurBinde", toString d.ayarlar.bagkurBinde), ("acikAvansLimiti", toString d.ayarlar.acikAvansLimiti)])
  ]

/-- Olay günlüğünü baştan oynatır. Reddedilen satır durumu değiştirmez. -/
def jsonCalistir (satirlar : List String) : String :=
  let sonuc := satirlar.foldl (fun (acc : Durum × List String) ham =>
    let (d, liste) := acc
    let (kim, s) := kimAyir ham.trim
    if s.isEmpty || s.startsWith "#" then acc
    else match satirOku s with
      | none => (d, liste ++ [jobj [("satir", jstr s), ("kim", jstr kim), ("tamam", "false"), ("mesaj", jstr "Satır anlaşılmadı.")]])
      | some o =>
        match adim d o with
        | .ok d' => (d', liste ++ [jobj [("satir", jstr s), ("kim", jstr kim), ("tamam", "true"), ("mesaj", jstr o.aciklama)]])
        | .error e => (d, liste ++ [jobj [("satir", jstr s), ("kim", jstr kim), ("tamam", "false"), ("mesaj", jstr e.mesaj)]]))
    (({} : Durum), ([] : List String))
  jobj [("sonuclar", jarr sonuc.2), ("durum", durumJson sonuc.1)]

/-- Günlüğü oynatır, yalnızca kamuya açık vitrin bilgisini yazar. -/
def vitrinCalistir (satirlar : List String) : String :=
  let d := satirlar.foldl (fun (d : Durum) ham =>
    let (_, s) := kimAyir ham.trim
    match satirOku s with
    | some o => match adim d o with
      | .ok d' => d'
      | .error _ => d
    | none => d) {}
  vitrinJson d

end Fistik
