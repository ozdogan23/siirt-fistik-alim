/-
  Sistem: durum + olay -> yeni durum.
  `adim` saf bir fonksiyondur. Sistemin bütün geçmişi bir olay listesidir;
  aynı liste her çalıştırmada aynı sonucu verir. (Hafta 1: belirlenimcilik, K-03)
-/
import Fistik.Kurallar

namespace Fistik

structure Durum where
  ayarlar : Ayarlar := {}
  ureticiler : List Uretici := []
  teslimatlar : List Teslimat := []
  hesaplar : List Hesap := []
  fiyatlar : List FiyatIlani := []      -- en yeni ilan başta
  stok : Stok := {}
  odemeler : List OdemeKaydi := []
  sonrakiUretici : Nat := 1
  sonrakiTeslimat : Nat := 1
  musteriler : List Musteri := []
  siparisler : List Siparis := []
  satisFiyatlari : List SatisFiyati := []   -- en yeni ilan başta
  cariler : List Cari := []
  tahsilatlar : List TahsilatKaydi := []
  sonrakiMusteri : Nat := 1
  sonrakiSiparis : Nat := 1

/-- Sisteme dışarıdan gelebilecek her şey (kapsam diyagramındaki oklar). -/
inductive Olay where
  | ureticiKaydet (ad kimlikNo : String)
  | ureticiAskiyaAl (u : UreticiId)
  | ureticiAktifEt (u : UreticiId)
  | fiyatIlan (gun : Gun) (s : Sinif) (kurusKg : Kurus)
  | tartim (u : UreticiId) (gun : Gun) (brut dara : Gram)
  | kalite (t : TeslimatId) (karar : KaliteKarari)
  | teslimatIptal (t : TeslimatId) (sebep : String)
  | avansVer (u : UreticiId) (gun : Gun) (tutar : Kurus)
  | odemeYap (u : UreticiId) (gun : Gun) (tutar : Kurus)
  | depoCikis (s : Sinif) (g : Gram)
  | musteriKaydet (ad vergiNo : String) (tur : MusteriTuru)
  | satisFiyatIlan (gun : Gun) (s : Sinif) (kurusKg : Kurus)
  | siparisAl (m : MusteriId) (gun : Gun) (s : Sinif) (g : Gram)
  | sevkEt (sid : SiparisId) (gun : Gun)
  | siparisIptal (sid : SiparisId) (sebep : String)
  | tahsilat (m : MusteriId) (gun : Gun) (tutar : Kurus)
  | duzeltme (t : TeslimatId) (sebep : String)
  | iade (sid : SiparisId) (gun : Gun)
  deriving Repr

namespace Durum

def ureticiBul (d : Durum) (u : UreticiId) : Except Hata Uretici :=
  match d.ureticiler.find? (fun x => x.id == u) with
  | none => .error (.ureticiYok u)
  | some ur => .ok ur

def ureticiAktif (d : Durum) (u : UreticiId) : Except Hata Uretici :=
  match d.ureticiler.find? (fun x => x.id == u) with
  | none => .error (.ureticiYok u)
  | some ur => if ur.durum = .aktif then .ok ur else .error (.ureticiAktifDegil u)

def teslimatBul (d : Durum) (t : TeslimatId) : Except Hata Teslimat :=
  match d.teslimatlar.find? (fun x => x.id == t) with
  | none => .error (.teslimatYok t)
  | some x => .ok x

def teslimatGuncelle (d : Durum) (t : Teslimat) : Durum :=
  { d with teslimatlar := d.teslimatlar.map (fun x => if x.id == t.id then t else x) }

def hesapBul (d : Durum) (u : UreticiId) : Hesap :=
  match d.hesaplar.find? (fun x => x.uretici == u) with
  | some h => h
  | none => Hesap.bos u

def hesapYaz (d : Durum) (h : Hesap) : Durum :=
  { d with hesaplar := h :: d.hesaplar.filter (fun x => x.uretici != h.uretici) }

/-- O gün ve sınıf için ilan edilmiş EN SON fiyat. -/
def fiyatBul (d : Durum) (g : Gun) (s : Sinif) : Option Kurus :=
  (d.fiyatlar.find? (fun f => f.gun == g && f.sinif == s)).map (·.kurusKg)

def durumAyarla (d : Durum) (u : UreticiId) (yeni : UreticiDurumu) : Durum :=
  { d with ureticiler := d.ureticiler.map (fun x => if x.id == u then { x with durum := yeni } else x) }

def musteriBul (d : Durum) (m : MusteriId) : Except Hata Musteri :=
  match d.musteriler.find? (fun x => x.id == m) with
  | none => .error (.musteriYok m)
  | some x => .ok x

def siparisBul (d : Durum) (sid : SiparisId) : Except Hata Siparis :=
  match d.siparisler.find? (fun x => x.id == sid) with
  | none => .error (.siparisYok sid)
  | some x => .ok x

def siparisGuncelle (d : Durum) (sp : Siparis) : Durum :=
  { d with siparisler := d.siparisler.map (fun x => if x.id == sp.id then sp else x) }

def cariBul (d : Durum) (m : MusteriId) : Cari :=
  match d.cariler.find? (fun x => x.musteri == m) with
  | some c => c
  | none => Cari.bos m

def cariYaz (d : Durum) (c : Cari) : Durum :=
  { d with cariler := c :: d.cariler.filter (fun x => x.musteri != c.musteri) }

def satisFiyatBul (d : Durum) (g : Gun) (s : Sinif) : Option Kurus :=
  (d.satisFiyatlari.find? (fun f => f.gun == g && f.sinif == s)).map (·.kurusKg)

end Durum

open Durum

/-! ## İşlemler. Her biri: ön koşulu kontrol et, sağlanmazsa Hata döndür. -/

def ureticiKaydet (d : Durum) (ad kimlik : String) : Except Hata Durum :=
  if d.ureticiler.any (fun x => x.kimlikNo == kimlik) then .error (.kimlikTekrar kimlik)
  else
    let u : Uretici := { id := d.sonrakiUretici, ad := ad, kimlikNo := kimlik, durum := .aktif }
    .ok { d with ureticiler := d.ureticiler ++ [u], sonrakiUretici := d.sonrakiUretici + 1 }

def ureticiAskiyaAl (d : Durum) (u : UreticiId) : Except Hata Durum := do
  let _ ← d.ureticiBul u
  return d.durumAyarla u .askida

def ureticiAktifEt (d : Durum) (u : UreticiId) : Except Hata Durum := do
  let _ ← d.ureticiBul u
  return d.durumAyarla u .aktif

/-- Yeni fiyat ilanı yalnızca fiyat listesini değiştirir; kilitli teslimatlara dokunmaz. -/
def fiyatIlan (d : Durum) (g : Gun) (s : Sinif) (f : Kurus) : Except Hata Durum :=
  if f = 0 then .error .sifirTutar
  else .ok { d with fiyatlar := { gun := g, sinif := s, kurusKg := f } :: d.fiyatlar }

def tartimKaydet (d : Durum) (u : UreticiId) (g : Gun) (brut dara : Gram) : Except Hata Durum := do
  let _ ← d.ureticiAktif u
  if dara ≥ brut then throw (.gecersizTartim brut dara)
  let t : Teslimat := { id := d.sonrakiTeslimat, uretici := u, gun := g,
                        tartim := { brut := brut, dara := dara }, durum := .tartildi }
  return { d with teslimatlar := d.teslimatlar ++ [t], sonrakiTeslimat := d.sonrakiTeslimat + 1 }

def kaliteBelirle (d : Durum) (tid : TeslimatId) (k : KaliteKarari) : Except Hata Durum := do
  let t ← d.teslimatBul tid
  match t.durum with
  | .tartildi =>
    match k with
    | .ret sebep => return d.teslimatGuncelle { t with durum := .reddedildi sebep }
    | .kabul s yb =>
      if yb > 1000 then throw (.gecersizOran yb)
      match d.fiyatBul t.gun s with
      | none => throw (.fiyatYok t.gun s)
      | some birim =>
        let f := fiyatlamaYap d.ayarlar t.tartim s yb birim
        let d1 := d.teslimatGuncelle { t with durum := .fiyatlandi f }
        let d2 := d1.hesapYaz ((d.hesapBul t.uretici).hakedisEkle f.netTutar)
        return { d2 with stok := d2.stok.ekle s f.kabulGram }
  | _ => throw (.gecersizGecis tid "yalnızca 'Tartıldı' durumundaki teslimat sınıflandırılabilir")

def teslimatIptal (d : Durum) (tid : TeslimatId) (sebep : String) : Except Hata Durum := do
  let t ← d.teslimatBul tid
  match t.durum with
  | .tartildi => return d.teslimatGuncelle { t with durum := .iptal sebep }
  | _ => throw (.gecersizGecis tid "yalnızca 'Tartıldı' durumundaki teslimat iptal edilebilir; fiyatlanmış kayıt düzeltme kaydıyla geri alınır")

/-- Düzeltme kaydı (B-09): fiyatlanmış teslimat silinmez, "Düzeltildi" olur.
    Net hakediş üreticinin hesabından, kabul edilen miktar depodan geri alınır.
    Doğru tartım yeni bir teslimat olarak girilir. -/
def duzeltme (d : Durum) (tid : TeslimatId) (sebep : String) : Except Hata Durum := do
  let t ← d.teslimatBul tid
  match t.durum with
  | .fiyatlandi f =>
    let h ← (d.hesapBul t.uretici).hakedisDus f.netTutar
    let st ← if f.kabulGram = 0 then pure d.stok else d.stok.cikar f.sinif f.kabulGram
    let d1 := d.teslimatGuncelle { t with durum := .duzeltildi f sebep }
    let d2 := d1.hesapYaz h
    return { d2 with stok := st }
  | _ => throw (.gecersizGecis tid "yalnızca 'Fiyatlandı' durumundaki teslimat düzeltilebilir")

def avansVer (d : Durum) (u : UreticiId) (g : Gun) (t : Kurus) : Except Hata Durum := do
  let _ ← d.ureticiAktif u
  let h ← (d.hesapBul u).avansVer d.ayarlar.acikAvansLimiti t
  let d1 := d.hesapYaz h
  return { d1 with odemeler := d.odemeler ++ [{ uretici := u, gun := g, tur := .avans, tutar := t }] }

/-- Askıdaki üreticiye de hak ettiği ödeme yapılabilir (B-03). -/
def odemeYap (d : Durum) (u : UreticiId) (g : Gun) (t : Kurus) : Except Hata Durum := do
  let _ ← d.ureticiBul u
  let h ← (d.hesapBul u).ode t
  let d1 := d.hesapYaz h
  return { d1 with odemeler := d.odemeler ++ [{ uretici := u, gun := g, tur := .odeme, tutar := t }] }

def depoCikis (d : Durum) (s : Sinif) (g : Gram) : Except Hata Durum :=
  match d.stok.cikar s g with
  | .ok st => .ok { d with stok := st }
  | .error e => .error e

/-! ## Satış: depodan toptancı ve kuruyemişçiye -/

def musteriKaydet (d : Durum) (ad vergiNo : String) (tur : MusteriTuru) : Except Hata Durum :=
  if d.musteriler.any (fun x => x.vergiNo == vergiNo) then .error (.vergiNoTekrar vergiNo)
  else
    let m : Musteri := { id := d.sonrakiMusteri, ad := ad, vergiNo := vergiNo, tur := tur }
    .ok { d with musteriler := d.musteriler ++ [m], sonrakiMusteri := d.sonrakiMusteri + 1 }

def satisFiyatIlan (d : Durum) (g : Gun) (s : Sinif) (f : Kurus) : Except Hata Durum :=
  if f = 0 then .error .sifirTutar
  else .ok { d with satisFiyatlari := { gun := g, sinif := s, kurusKg := f } :: d.satisFiyatlari }

/-- Sipariş: o günün satış fiyatı sipariş anında kilitlenir. Stok sevkte düşer (rezervasyon yok). -/
def siparisAl (d : Durum) (m : MusteriId) (g : Gun) (s : Sinif) (gr : Gram) : Except Hata Durum := do
  let _ ← d.musteriBul m
  if gr = 0 then throw .sifirMiktar
  match d.satisFiyatBul g s with
  | none => throw (.satisFiyatiYok g s)
  | some birim =>
    let sp : Siparis := { id := d.sonrakiSiparis, musteri := m, gun := g, sinif := s, gram := gr,
                          birimFiyat := birim, durum := .acik }
    return { d with siparisler := d.siparisler ++ [sp], sonrakiSiparis := d.sonrakiSiparis + 1 }

/-- Sevk: stoktan düşer, fatura keser, müşterinin borcuna yazar.
    Ön koşullar: sipariş Açık, sevk günü sipariş gününden önce değil,
    stok yeterli, açık hesap + fatura ≤ kredi limiti. -/
def sevkEt (d : Durum) (sid : SiparisId) (g : Gun) : Except Hata Durum := do
  let sp ← d.siparisBul sid
  match sp.durum with
  | .acik =>
    if g < sp.gun then throw (.siparisGecis sid "sevk günü sipariş gününden önce olamaz")
    let f := faturaKes d.ayarlar g sp.gram sp.birimFiyat
    let c := d.cariBul sp.musteri
    if c.kalan + f.toplam > d.ayarlar.musteriKrediLimiti then
      throw (.krediLimiti sp.musteri d.ayarlar.musteriKrediLimiti c.kalan f.toplam)
    let st ← d.stok.cikar sp.sinif sp.gram
    let d1 := d.siparisGuncelle { sp with durum := .sevkedildi f }
    let d2 := d1.cariYaz (c.faturaEkle f.toplam)
    return { d2 with stok := st }
  | _ => throw (.siparisGecis sid "yalnızca 'Açık' sipariş sevk edilebilir")

def siparisIptal (d : Durum) (sid : SiparisId) (sebep : String) : Except Hata Durum := do
  let sp ← d.siparisBul sid
  match sp.durum with
  | .acik => return d.siparisGuncelle { sp with durum := .iptal sebep }
  | _ => throw (.siparisGecis sid "yalnızca 'Açık' sipariş iptal edilebilir; faturalı sevk iade kaydıyla düzeltilir")

/-- İade (B-27): sevk edilmiş sipariş "İade edildi" olur; fatura müşterinin borcundan düşülür,
    mal aynı sınıfla stoka döner. -/
def iade (d : Durum) (sid : SiparisId) (g : Gun) : Except Hata Durum := do
  let sp ← d.siparisBul sid
  match sp.durum with
  | .sevkedildi f =>
    if g < f.sevkGunu then throw (.siparisGecis sid "iade günü sevk gününden önce olamaz")
    let c ← (d.cariBul sp.musteri).faturaDus f.toplam
    let d1 := d.siparisGuncelle { sp with durum := .iadeEdildi f g }
    let d2 := d1.cariYaz c
    return { d2 with stok := d2.stok.ekle sp.sinif sp.gram }
  | _ => throw (.siparisGecis sid "yalnızca 'Sevk edildi' durumundaki sipariş iade edilebilir")

def tahsilat (d : Durum) (m : MusteriId) (g : Gun) (t : Kurus) : Except Hata Durum := do
  let _ ← d.musteriBul m
  let c ← (d.cariBul m).tahsilEt t
  let d1 := d.cariYaz c
  return { d1 with tahsilatlar := d.tahsilatlar ++ [{ musteri := m, gun := g, tutar := t }] }

/-- Sistemin tek giriş kapısı. -/
def adim (d : Durum) : Olay → Except Hata Durum
  | .ureticiKaydet ad k => ureticiKaydet d ad k
  | .ureticiAskiyaAl u => ureticiAskiyaAl d u
  | .ureticiAktifEt u => ureticiAktifEt d u
  | .fiyatIlan g s f => fiyatIlan d g s f
  | .tartim u g b dr => tartimKaydet d u g b dr
  | .kalite t k => kaliteBelirle d t k
  | .teslimatIptal t s => teslimatIptal d t s
  | .avansVer u g t => avansVer d u g t
  | .odemeYap u g t => odemeYap d u g t
  | .depoCikis s g => depoCikis d s g
  | .musteriKaydet ad v t => musteriKaydet d ad v t
  | .satisFiyatIlan g s f => satisFiyatIlan d g s f
  | .siparisAl m g s gr => siparisAl d m g s gr
  | .sevkEt sid g => sevkEt d sid g
  | .siparisIptal sid sb => siparisIptal d sid sb
  | .tahsilat m g t => tahsilat d m g t
  | .duzeltme t sb => duzeltme d t sb
  | .iade sid g => iade d sid g

/-- Bir olay listesini baştan sona uygular; ilk hatada durur. -/
def calistir (d : Durum) (os : List Olay) : Except Hata Durum :=
  os.foldlM adim d

end Fistik
