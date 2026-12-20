/-
  Kanıtlar (Hafta 6: değişmezler ve formal yöntemler).
  Testler birkaç örneği dener; buradaki teoremler HER girdi için geçerlidir.
  Lean bu dosyayı derlerken her kanıtı kontrol eder; biri yanlışsa derleme durur.
-/
import Fistik.Sistem

namespace Fistik

/-! ## D1. Ödenen tutar hakedişi hiçbir zaman aşamaz.
    Bu kural `Hesap` tipinin içinde bir kanıt alanı olarak duruyor (Kurallar.lean).
    Bu yüzden sistemdeki her hesap için doğrudur: kuralı bozan hesap YAZILAMAZ. -/
theorem odenen_hakedisi_asmaz (d : Durum) : ∀ h ∈ d.hesaplar, h.odenen ≤ h.hakedis :=
  fun h _ => h.odenen_le_hakedis

-- Kurus ve Gram, Nat'ın takma adıdır; omega'ya düz Nat olarak veriyoruz.
theorem ode_yardim2 {o a t k : Nat} (c : o + a + t ≤ k) : o + t + a ≤ k := by omega

/-! ## D2. Ödeme sonrası: ödenen + avans ≤ hakediş (ödeme avansı da hesaba katar). -/
theorem Hesap.ode_sonrasi {h h' : Hesap} {t : Kurus} (e : h.ode t = .ok h') :
    h'.odenen + h'.avans ≤ h'.hakedis := by
  unfold Hesap.ode at e
  by_cases h0 : t = 0
  · simp [h0] at e
  · by_cases c : h.odenen + h.avans + t ≤ h.hakedis
    · rw [if_neg h0, dif_pos c] at e
      cases e
      exact ode_yardim2 c
    · rw [if_neg h0, dif_neg c] at e
      cases e

/-! ## D3. Depo: çıkış kütleyi korur ve stoğu eksiye düşüremez. -/
theorem Stok.miktar_ayarla (s : Stok) (k : Sinif) (g : Gram) : (s.ayarla k g).miktar k = g := by
  cases k <;> rfl

theorem Stok.miktar_ekle (s : Stok) (k : Sinif) (g : Gram) :
    (s.ekle k g).miktar k = s.miktar k + g := by
  unfold Stok.ekle
  rw [Stok.miktar_ayarla]

theorem Stok.cikar_korunum {s s' : Stok} {k : Sinif} {g : Gram}
    (e : s.cikar k g = .ok s') : s'.miktar k + g = s.miktar k := by
  unfold Stok.cikar at e
  by_cases h0 : g = 0
  · simp [h0] at e
  · by_cases c : g ≤ s.miktar k
    · rw [if_neg h0, if_pos c] at e
      cases e
      rw [Stok.miktar_ayarla]
      exact Nat.sub_add_cancel c
    · rw [if_neg h0, if_neg c] at e
      cases e

theorem depoCikis_korunum {d d' : Durum} {s : Sinif} {g : Gram}
    (e : depoCikis d s g = .ok d') : d'.stok.miktar s + g = d.stok.miktar s := by
  unfold depoCikis at e
  revert e
  cases h : d.stok.cikar s g with
  | ok st =>
    intro e
    try dsimp only at e
    cases e
    exact Stok.cikar_korunum h
  | error err =>
    intro e
    try dsimp only at e
    cases e

/-! ## D4. Fiyat kilidi: yeni fiyat ilanı teslimatlara, hesaplara ve stoka dokunmaz.
    "Tartımdan sonra fiyat değişirse?" sorusunun kanıtlı cevabı (B-06). -/
theorem fiyatIlan_kilitli {d d' : Durum} {g : Gun} {s : Sinif} {f : Kurus}
    (e : fiyatIlan d g s f = .ok d') :
    d'.teslimatlar = d.teslimatlar ∧ d'.hesaplar = d.hesaplar ∧ d'.stok = d.stok := by
  unfold fiyatIlan at e
  split at e
  · cases e
  · cases e
    exact ⟨rfl, rfl, rfl⟩

/-! ## D5. Kesintiler sonrası net tutar brüt tutarı aşamaz. -/
theorem net_le_brut (a : Ayarlar) (t : Tartim) (s : Sinif) (yb : Nat) (b : Kurus) :
    (fiyatlamaYap a t s yb b).netTutar ≤ (fiyatlamaYap a t s yb b).brutTutar := by
  simp only [fiyatlamaYap]
  exact Nat.le_trans (Nat.sub_le _ _) (Nat.le_trans (Nat.sub_le _ _) (Nat.sub_le _ _))

/-! ## D6. Satış: hiçbir müşteriden faturalanandan fazla tahsilat yapılmış olamaz.
    D1'deki gibi kural `Cari` tipinin içinde kanıt alanıdır. -/
theorem tahsil_borcu_asmaz (d : Durum) : ∀ c ∈ d.cariler, c.tahsil ≤ c.borc :=
  fun c _ => c.tahsil_le_borc

/-! ## D7. Tahsilat borcu değiştirmez, tahsili tam istenen tutar kadar artırır. -/
theorem Cari.tahsilEt_sonrasi {c c' : Cari} {t : Kurus} (e : c.tahsilEt t = .ok c') :
    c'.tahsil = c.tahsil + t ∧ c'.borc = c.borc := by
  unfold Cari.tahsilEt at e
  by_cases h0 : t = 0
  · simp [h0] at e
  · by_cases c1 : c.tahsil + t ≤ c.borc
    · rw [if_neg h0, dif_pos c1] at e
      cases e
      exact ⟨rfl, rfl⟩
    · rw [if_neg h0, dif_neg c1] at e
      cases e

/-! ## D8. Yeni satış fiyatı ilanı açık ya da sevk edilmiş siparişlere, cariye ve stoka dokunmaz. -/
theorem satisFiyatIlan_kilitli {d d' : Durum} {g : Gun} {s : Sinif} {f : Kurus}
    (e : satisFiyatIlan d g s f = .ok d') :
    d'.siparisler = d.siparisler ∧ d'.cariler = d.cariler ∧ d'.stok = d.stok := by
  unfold satisFiyatIlan at e
  split at e
  · cases e
  · cases e
    exact ⟨rfl, rfl, rfl⟩

/-! ## D9. Faturanın toplamı mal bedelinden az olamaz (KDV eksi olamaz). -/
theorem fatura_toplam_ge_tutar (a : Ayarlar) (gun : Gun) (g : Gram) (b : Kurus) :
    (faturaKes a gun g b).tutar ≤ (faturaKes a gun g b).toplam := by
  simp only [faturaKes]
  exact Nat.le_add_right _ _

theorem dus_yardim3 {o a t k : Nat} (c : o + a + t ≤ k) : k - t + t = k ∧ o + a ≤ k - t := by omega
theorem dus_yardim4 {a t k : Nat} (c : a + t ≤ k) : k - t + t = k := by omega

/-! ## D10. Düzeltme kaydı: hakediş tam net tutar kadar düşer ve sonrasında
    ödenen + avans yine hakedişi aşmaz (ters kayıt üreticiyi borçlu bırakmaz). -/
theorem Hesap.hakedisDus_sonrasi {h h' : Hesap} {t : Kurus} (e : h.hakedisDus t = .ok h') :
    h'.hakedis + t = h.hakedis ∧ h'.odenen + h'.avans ≤ h'.hakedis := by
  unfold Hesap.hakedisDus at e
  by_cases c : h.odenen + h.avans + t ≤ h.hakedis
  · rw [dif_pos c] at e
    cases e
    exact dus_yardim3 c
  · rw [dif_neg c] at e
    cases e

/-! ## D11. İade: borç tam fatura tutarı kadar düşer, tahsilat değişmez. -/
theorem Cari.faturaDus_sonrasi {c c' : Cari} {t : Kurus} (e : c.faturaDus t = .ok c') :
    c'.borc + t = c.borc ∧ c'.tahsil = c.tahsil := by
  unfold Cari.faturaDus at e
  by_cases h : c.tahsil + t ≤ c.borc
  · rw [dif_pos h] at e
    cases e
    exact ⟨dus_yardim4 h, rfl⟩
  · rw [dif_neg h] at e
    cases e

end Fistik
