/-
  Tipler: sistemin "sözlüğü".
  Hafta 6 (slayt 21-22): "Geçersiz durumları yazılamaz kıl."
  Para kuruş, ağırlık gram olarak doğal sayı (Nat) tutulur:
  ondalıklı sayı (Float) yok, yuvarlama farkı yok, eksi değer yok. (Karar K-04)
-/
namespace Fistik

abbrev Kurus := Nat   -- 1 TL = 100 kuruş
abbrev Gram := Nat    -- 1 kg = 1000 gram
abbrev Gun := Nat     -- sezonun kaçıncı günü (saat yok: zaman bir girdidir, K-03)
abbrev UreticiId := Nat
abbrev TeslimatId := Nat
abbrev MusteriId := Nat
abbrev SiparisId := Nat

/-- Kalite sınıfı. Ret ayrı bir karar olarak modellenir, sınıf değildir. -/
inductive Sinif where
  | birinci
  | ikinci
  | ucuncu
  deriving Repr, DecidableEq

def Sinif.ad : Sinif → String
  | .birinci => "1. sınıf"
  | .ikinci => "2. sınıf"
  | .ucuncu => "3. sınıf"

def Sinif.hepsi : List Sinif := [.birinci, .ikinci, .ucuncu]

/-- Kalite kontrolün kararı: ya bir sınıfla kabul ya da ret. -/
inductive KaliteKarari where
  | kabul (s : Sinif) (yabanciBinde : Nat)  -- yabancı madde/fire oranı, binde
  | ret (sebep : String)
  deriving Repr, DecidableEq

inductive UreticiDurumu where
  | aktif
  | askida
  deriving Repr, DecidableEq

structure Uretici where
  id : UreticiId
  ad : String
  kimlikNo : String
  durum : UreticiDurumu
  deriving Repr

structure Tartim where
  brut : Gram
  dara : Gram
  deriving Repr, DecidableEq

def Tartim.net (t : Tartim) : Gram := t.brut - t.dara

/-- Fiyatlama yalnızca kabul edilen bir teslimatta vardır; sınıfsız fiyat yazılamaz. -/
structure Fiyatlama where
  sinif : Sinif
  yabanciBinde : Nat
  kabulGram : Gram
  birimFiyat : Kurus      -- kuruş / kg, sınıflandırma anında KİLİTLENİR (K-06)
  brutTutar : Kurus
  stopaj : Kurus
  borsa : Kurus
  bagkur : Kurus
  netTutar : Kurus
  deriving Repr, DecidableEq

/-- Teslimatın durum makinesi (Hafta 6, slayt 9). Üç ayrı evet/hayır bayrağı yerine tek alan. -/
inductive TeslimatDurumu where
  | tartildi
  | fiyatlandi (f : Fiyatlama)
  | reddedildi (sebep : String)
  | iptal (sebep : String)
  /-- Fiyatlanmış kaydın ters kaydı (B-09): kayıt silinmez, hakediş ve stok geri alınır. -/
  | duzeltildi (f : Fiyatlama) (sebep : String)
  deriving Repr, DecidableEq

def TeslimatDurumu.ad : TeslimatDurumu → String
  | .tartildi => "Tartıldı"
  | .fiyatlandi _ => "Fiyatlandı"
  | .reddedildi _ => "Reddedildi"
  | .iptal _ => "İptal edildi"
  | .duzeltildi _ _ => "Düzeltildi"

structure Teslimat where
  id : TeslimatId
  uretici : UreticiId
  gun : Gun
  tartim : Tartim
  durum : TeslimatDurumu
  deriving Repr

structure FiyatIlani where
  gun : Gun
  sinif : Sinif
  kurusKg : Kurus
  deriving Repr

inductive OdemeTuru where
  | avans
  | odeme
  deriving Repr, DecidableEq

structure OdemeKaydi where
  uretici : UreticiId
  gun : Gun
  tur : OdemeTuru
  tutar : Kurus
  deriving Repr

/-! ## Satış tarafı: depodan toptancıya ve kuruyemişçiye -/

inductive MusteriTuru where
  | toptanci
  | kuruyemisci
  deriving Repr, DecidableEq

def MusteriTuru.ad : MusteriTuru → String
  | .toptanci => "Toptancı"
  | .kuruyemisci => "Kuruyemişçi"

structure Musteri where
  id : MusteriId
  ad : String
  vergiNo : String
  tur : MusteriTuru
  deriving Repr

/-- Fatura yalnızca sevk edilmiş siparişte vardır; sevk edilmemiş mala fatura yazılamaz. -/
structure Fatura where
  sevkGunu : Gun
  tutar : Kurus     -- KDV hariç mal bedeli
  kdv : Kurus
  toplam : Kurus    -- müşterinin borcuna yazılan
  deriving Repr, DecidableEq

/-- Siparişin durum makinesi: Açık -> Sevk edildi (faturalı) -> İade edildi | Açık -> İptal. -/
inductive SiparisDurumu where
  | acik
  | sevkedildi (f : Fatura)
  | iptal (sebep : String)
  /-- Sevk edilen mal geri geldi (B-27): fatura borçtan düşülür, mal stoka döner. -/
  | iadeEdildi (f : Fatura) (gun : Gun)
  deriving Repr, DecidableEq

def SiparisDurumu.ad : SiparisDurumu → String
  | .acik => "Açık"
  | .sevkedildi _ => "Sevk edildi"
  | .iptal _ => "İptal edildi"
  | .iadeEdildi _ _ => "İade edildi"

structure Siparis where
  id : SiparisId
  musteri : MusteriId
  gun : Gun
  sinif : Sinif
  gram : Gram
  birimFiyat : Kurus   -- kuruş / kg, sipariş anında KİLİTLENİR
  durum : SiparisDurumu
  deriving Repr

structure SatisFiyati where
  gun : Gun
  sinif : Sinif
  kurusKg : Kurus
  deriving Repr

structure TahsilatKaydi where
  musteri : MusteriId
  gun : Gun
  tutar : Kurus
  deriving Repr

/-- Değişiklik talebine (Hafta 11) hazır olmak için bütün oranlar tek yerde. (K-08)
    Oranlar ÖRNEKTİR; gerçek değerler müşteriye sorulmalıdır (Belirsizlik B-14). -/
structure Ayarlar where
  stopajBinde : Nat := 20         -- %2
  borsaBinde : Nat := 2           -- binde 2
  bagkurBinde : Nat := 10         -- %1
  acikAvansLimiti : Kurus := 5000000  -- 50.000 TL
  kdvBinde : Nat := 10            -- %1 (örnek)
  musteriKrediLimiti : Kurus := 20000000  -- 200.000 TL açık hesap
  deriving Repr

inductive Hata where
  | kimlikTekrar (kimlikNo : String)
  | ureticiYok (u : UreticiId)
  | ureticiAktifDegil (u : UreticiId)
  | teslimatYok (t : TeslimatId)
  | gecersizTartim (brut dara : Gram)
  | gecersizGecis (t : TeslimatId) (mesaj : String)
  | gecersizOran (binde : Nat)
  | fiyatYok (gun : Gun) (s : Sinif)
  | sifirTutar
  | sifirMiktar
  | avansLimitiAsildi (u : UreticiId) (limit : Kurus)
  | bakiyeYetersiz (u : UreticiId) (odenebilir istenen : Kurus)
  | stokYetersiz (s : Sinif) (mevcut istenen : Gram)
  | vergiNoTekrar (vergiNo : String)
  | musteriYok (m : MusteriId)
  | siparisYok (s : SiparisId)
  | siparisGecis (s : SiparisId) (mesaj : String)
  | satisFiyatiYok (gun : Gun) (s : Sinif)
  | krediLimiti (m : MusteriId) (limit acik istenen : Kurus)
  | tahsilatFazla (m : MusteriId) (kalan istenen : Kurus)
  | duzeltmeYapilamaz (u : UreticiId) (odenebilir istenen : Kurus)
  | iadeYapilamaz (m : MusteriId) (kalan istenen : Kurus)
  deriving Repr, DecidableEq

end Fistik
