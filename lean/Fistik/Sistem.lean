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
  | _ => throw (.gecersizGecis tid "yalnızca 'Tartıldı' durumundaki teslimat iptal edilebilir; fiyatlanmış kayıt düzeltme kaydıyla değişir")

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

/-- Bir olay listesini baştan sona uygular; ilk hatada durur. -/
def calistir (d : Durum) (os : List Olay) : Except Hata Durum :=
  os.foldlM adim d

end Fistik
