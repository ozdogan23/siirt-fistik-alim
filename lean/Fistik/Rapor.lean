/-
  Raporlama: durumdan okunan, durumu DEĞİŞTİRMEYEN fonksiyonlar.
-/
import Fistik.Sistem

namespace Fistik

def pad (n : Nat) (w : Nat) : String :=
  let s := toString n
  String.mk (List.replicate (w - s.length) '0') ++ s

/-- 2904000 kuruş -> "29040,00 TL" -/
def tl (k : Kurus) : String := s!"{k / 100},{pad (k % 100) 2} TL"

/-- 98000 gram -> "98,000 kg" -/
def kg (g : Gram) : String := s!"{g / 1000},{pad (g % 1000) 3} kg"

def Hata.mesaj : Hata → String
  | .kimlikTekrar k => s!"Bu kimlik numarasıyla kayıtlı bir üretici zaten var ({k})."
  | .ureticiYok u => s!"Üretici bulunamadı (no {u})."
  | .ureticiAktifDegil u => s!"Üretici aktif değil (no {u})."
  | .teslimatYok t => s!"Teslimat bulunamadı (no {t})."
  | .gecersizTartim b d => s!"Geçersiz tartım: brüt {kg b}, dara {kg d}. Brüt, daradan büyük olmalı."
  | .gecersizGecis t m => s!"Teslimat {t}: {m}."
  | .gecersizOran b => s!"Geçersiz oran: binde {b} (0-1000 arası olmalı)."
  | .fiyatYok g s => s!"{g}. gün için {s.ad} fiyatı ilan edilmemiş."
  | .sifirTutar => "Tutar sıfır olamaz."
  | .sifirMiktar => "Miktar sıfır olamaz."
  | .avansLimitiAsildi u l => s!"Üretici {u}: açık avans limiti ({tl l}) aşılıyor."
  | .bakiyeYetersiz u o i => s!"Üretici {u}: ödenebilir {tl o}, istenen {tl i}."
  | .stokYetersiz s m i => s!"{s.ad} stokta {kg m} var, istenen {kg i}."
  | .vergiNoTekrar v => s!"Bu vergi numarasıyla kayıtlı bir müşteri zaten var ({v})."
  | .musteriYok m => s!"Müşteri bulunamadı (no {m})."
  | .siparisYok sp => s!"Sipariş bulunamadı (no {sp})."
  | .siparisGecis sp m => s!"Sipariş {sp}: {m}."
  | .satisFiyatiYok g s => s!"{g}. gün için {s.ad} satış fiyatı ilan edilmemiş."
  | .krediLimiti m l a i => s!"Müşteri {m}: açık hesap {tl a}, yeni fatura {tl i}; kredi limiti {tl l} aşılıyor."
  | .tahsilatFazla m k i => s!"Müşteri {m}: kalan borç {tl k}, istenen tahsilat {tl i}."
  | .duzeltmeYapilamaz u o i => s!"Üretici {u}: geri alınacak hakediş {tl i}, ödenmemiş kısım {tl o}. Ödenmiş ya da avansla karşılanmış tutar düzeltilemez."
  | .iadeYapilamaz m k i => s!"Müşteri {m}: iade edilecek fatura {tl i}, tahsil edilmemiş borç {tl k}. Tahsil edilmiş tutarın iadesi sistemin dışındadır."

structure GunlukOzet where
  gun : Gun
  teslimatSayisi : Nat      -- iptal edilen ve düzeltilenler hariç
  netGram : Gram            -- kantar neti (iptal hariç)
  kabulGram : Gram          -- yalnızca fiyatlanan teslimatlar
  brutTutar : Kurus
  kesinti : Kurus
  netTutar : Kurus

def gunlukOzet (d : Durum) (g : Gun) : GunlukOzet :=
  let ts := d.teslimatlar.filter (fun t => t.gun == g)
  let sayilan := ts.filter (fun t => match t.durum with | .iptal _ | .duzeltildi _ _ => false | _ => true)
  let fs := ts.filterMap (fun t => match t.durum with | .fiyatlandi f => some f | _ => none)
  { gun := g,
    teslimatSayisi := sayilan.length,
    netGram := (sayilan.map (·.tartim.net)).foldl (· + ·) 0,
    kabulGram := (fs.map (·.kabulGram)).foldl (· + ·) 0,
    brutTutar := (fs.map (·.brutTutar)).foldl (· + ·) 0,
    kesinti := (fs.map (fun f => f.stopaj + f.borsa + f.bagkur)).foldl (· + ·) 0,
    netTutar := (fs.map (·.netTutar)).foldl (· + ·) 0 }

def gunler (d : Durum) : List Gun :=
  (d.teslimatlar.map (·.gun)).eraseDups

end Fistik
