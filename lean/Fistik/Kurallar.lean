/-
  Kurallar: hesap, stok ve fiyat hesapları. Hepsi saf fonksiyon:
  dosya, saat, rastgelelik yok. Aynı girdi her zaman aynı çıktıyı verir. (K-03)
-/
import Fistik.Tipler

namespace Fistik

/-- binde oran: tutar * oran / 1000, aşağı yuvarlanır (Belirsizlik B-15). -/
def binde (tutar oran : Nat) : Nat := tutar * oran / 1000

/-- Fiyat ve kesinti hesabı (kalite sınıflandırması anında bir kez yapılır). -/
def fiyatlamaYap (a : Ayarlar) (t : Tartim) (s : Sinif) (yb : Nat) (birim : Kurus) : Fiyatlama :=
  let kabul := t.net * (1000 - yb) / 1000
  let brut := kabul * birim / 1000
  let st := binde brut a.stopajBinde
  let bo := binde brut a.borsaBinde
  let bk := binde brut a.bagkurBinde
  { sinif := s, yabanciBinde := yb, kabulGram := kabul, birimFiyat := birim,
    brutTutar := brut, stopaj := st, borsa := bo, bagkur := bk,
    netTutar := brut - st - bo - bk }

/-- Üreticinin cari hesabı.
    Son alan bir KANITTIR: "ödenen ≤ hakediş" kuralını sağlamayan bir hesap
    yazılamaz; derleyici her hesap üretildiğinde bu kanıtı ister. (Hafta 6, değişmez) -/
structure Hesap where
  uretici : UreticiId
  hakedis : Kurus      -- kesintiler düşülmüş net hakediş toplamı
  avans : Kurus        -- verilen avans toplamı
  odenen : Kurus       -- avans dışında yapılan ödemeler toplamı
  odenen_le_hakedis : odenen ≤ hakedis

namespace Hesap

theorem ode_yardim {o a t k : Nat} (c : o + a + t ≤ k) : o + t ≤ k := by omega

def bos (u : UreticiId) : Hesap := ⟨u, 0, 0, 0, Nat.le_refl 0⟩

/-- Üreticiye şu an ödenebilecek tutar: hakediş - avans - ödenen. -/
def odenebilir (h : Hesap) : Kurus := h.hakedis - h.avans - h.odenen

/-- Avans, hakedişi aşan kısım (açık avans). -/
def acikAvans (h : Hesap) : Kurus := h.avans - (h.hakedis - h.odenen)

def hakedisEkle (h : Hesap) (t : Kurus) : Hesap :=
  { h with hakedis := h.hakedis + t,
           odenen_le_hakedis := Nat.le_trans h.odenen_le_hakedis (Nat.le_add_right _ _) }

/-- Ödeme: ön koşul ödenen + avans + tutar ≤ hakediş. -/
def ode (h : Hesap) (t : Kurus) : Except Hata Hesap :=
  if t = 0 then .error .sifirTutar
  else if c : h.odenen + h.avans + t ≤ h.hakedis then
    .ok { h with odenen := h.odenen + t, odenen_le_hakedis := ode_yardim c }
  else .error (.bakiyeYetersiz h.uretici h.odenebilir t)

theorem dus_yardim {o a t k : Nat} (c : o + a + t ≤ k) : o ≤ k - t := by omega

/-- Düzeltme (ters kayıt, B-09): hakedişten geri alınır. Ön koşul: geri alınan tutar
    henüz ödenmemiş ve avansla karşılanmamış olmalı (ödenen + avans + tutar ≤ hakediş). -/
def hakedisDus (h : Hesap) (t : Kurus) : Except Hata Hesap :=
  if c : h.odenen + h.avans + t ≤ h.hakedis then
    .ok { h with hakedis := h.hakedis - t, odenen_le_hakedis := dus_yardim c }
  else .error (.duzeltmeYapilamaz h.uretici h.odenebilir t)

/-- Avans: ön koşul, açık avans limiti aşılmaz. -/
def avansVer (h : Hesap) (limit t : Kurus) : Except Hata Hesap :=
  if t = 0 then .error .sifirTutar
  else if h.avans + t ≤ (h.hakedis - h.odenen) + limit then
    .ok { h with avans := h.avans + t }
  else .error (.avansLimitiAsildi h.uretici limit)

end Hesap

/-- Satış faturası: mal bedeli = gram * kuruş/kg / 1000 (aşağı yuvarlanır), üstüne KDV. -/
def faturaKes (a : Ayarlar) (gun : Gun) (g : Gram) (birim : Kurus) : Fatura :=
  let tutar := g * birim / 1000
  let kdv := binde tutar a.kdvBinde
  { sevkGunu := gun, tutar := tutar, kdv := kdv, toplam := tutar + kdv }

/-- Müşterinin cari hesabı. Son alan bir KANIT: tahsil edilen, faturalanandan fazla olamaz. -/
structure Cari where
  musteri : MusteriId
  borc : Kurus      -- kesilen faturaların toplamı
  tahsil : Kurus    -- müşteriden alınan ödemeler
  tahsil_le_borc : tahsil ≤ borc

namespace Cari

def bos (m : MusteriId) : Cari := ⟨m, 0, 0, Nat.le_refl 0⟩

/-- Müşterinin henüz ödemediği tutar (açık hesap). -/
def kalan (c : Cari) : Kurus := c.borc - c.tahsil

def faturaEkle (c : Cari) (t : Kurus) : Cari :=
  { c with borc := c.borc + t,
           tahsil_le_borc := Nat.le_trans c.tahsil_le_borc (Nat.le_add_right _ _) }

theorem dus_yardim {a t k : Nat} (c : a + t ≤ k) : a ≤ k - t := by omega

/-- İade (B-27): fatura borçtan düşülür. Ön koşul: faturanın tamamı henüz tahsil edilmemiş
    (tahsil + tutar ≤ borç); tahsil edilmiş parayı geri ödemek sistemin dışındadır. -/
def faturaDus (c : Cari) (t : Kurus) : Except Hata Cari :=
  if h : c.tahsil + t ≤ c.borc then
    .ok { c with borc := c.borc - t, tahsil_le_borc := dus_yardim h }
  else .error (.iadeYapilamaz c.musteri c.kalan t)

/-- Tahsilat: ön koşul, tahsil + tutar ≤ borç (fazla para alınmaz). -/
def tahsilEt (c : Cari) (t : Kurus) : Except Hata Cari :=
  if t = 0 then .error .sifirTutar
  else if h : c.tahsil + t ≤ c.borc then
    .ok { c with tahsil := c.tahsil + t, tahsil_le_borc := h }
  else .error (.tahsilatFazla c.musteri c.kalan t)

end Cari

/-- Depo stoku, sınıf başına gram. Nat olduğu için eksi stok yazılamaz. -/
structure Stok where
  birinci : Gram := 0
  ikinci : Gram := 0
  ucuncu : Gram := 0
  deriving Repr

namespace Stok

def miktar (s : Stok) : Sinif → Gram
  | .birinci => s.birinci
  | .ikinci => s.ikinci
  | .ucuncu => s.ucuncu

def ayarla (s : Stok) : Sinif → Gram → Stok
  | .birinci, g => { s with birinci := g }
  | .ikinci, g => { s with ikinci := g }
  | .ucuncu, g => { s with ucuncu := g }

def ekle (s : Stok) (k : Sinif) (g : Gram) : Stok := s.ayarla k (s.miktar k + g)

/-- Depodan çıkış: ön koşul, çıkan miktar stoktan fazla değil. -/
def cikar (s : Stok) (k : Sinif) (g : Gram) : Except Hata Stok :=
  if g = 0 then .error .sifirMiktar
  else if g ≤ s.miktar k then .ok (s.ayarla k (s.miktar k - g))
  else .error (.stokYetersiz k (s.miktar k) g)

def toplam (s : Stok) : Gram := s.birinci + s.ikinci + s.ucuncu

end Stok

end Fistik
