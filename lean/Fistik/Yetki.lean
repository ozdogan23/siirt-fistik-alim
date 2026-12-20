/-
  Yetki: hangi rol hangi işlemi yapabilir?
  Kimlik doğrulama (parola) sunucudadır; YETKİ kararı burada, çekirdektedir.
  Sunucu her işlemden önce `fistik yetki <rol>` ile Lean'e sorar.
-/
import Fistik.Komut

namespace Fistik

/-- İşlem türü: olayın içindeki sayılardan bağımsız, yalnızca ne yapıldığı. -/
inductive OlayTuru where
  | ureticiKaydet | askiyaAl | aktifEt | alisFiyati | tartim | kabul | ret | teslimatIptal
  | avans | odeme | depoCikis
  | musteriKaydet | satisFiyati | siparis | sevk | siparisIptal | tahsilat
  | duzeltme | iade
  deriving Repr, DecidableEq

def OlayTuru.hepsi : List OlayTuru :=
  [.ureticiKaydet, .askiyaAl, .aktifEt, .alisFiyati, .tartim, .kabul, .ret, .teslimatIptal,
   .avans, .odeme, .depoCikis, .musteriKaydet, .satisFiyati, .siparis, .sevk, .siparisIptal, .tahsilat,
   .duzeltme, .iade]

/-- Olay satırındaki ilk kelime (web arayüzü de bunu kullanır). -/
def OlayTuru.kod : OlayTuru → String
  | .ureticiKaydet => "uretici-kaydet" | .askiyaAl => "askiya-al" | .aktifEt => "aktif-et"
  | .alisFiyati => "fiyat" | .tartim => "tartim" | .kabul => "kabul" | .ret => "ret"
  | .teslimatIptal => "iptal" | .avans => "avans" | .odeme => "odeme" | .depoCikis => "depo-cikis"
  | .musteriKaydet => "musteri-kaydet" | .satisFiyati => "satis-fiyat" | .siparis => "siparis"
  | .sevk => "sevk" | .siparisIptal => "siparis-iptal" | .tahsilat => "tahsilat"
  | .duzeltme => "duzeltme" | .iade => "iade"

def Olay.tur : Olay → OlayTuru
  | .ureticiKaydet .. => .ureticiKaydet
  | .ureticiAskiyaAl .. => .askiyaAl
  | .ureticiAktifEt .. => .aktifEt
  | .fiyatIlan .. => .alisFiyati
  | .tartim .. => .tartim
  | .kalite _ (.kabul ..) => .kabul
  | .kalite _ (.ret ..) => .ret
  | .teslimatIptal .. => .teslimatIptal
  | .avansVer .. => .avans
  | .odemeYap .. => .odeme
  | .depoCikis .. => .depoCikis
  | .musteriKaydet .. => .musteriKaydet
  | .satisFiyatIlan .. => .satisFiyati
  | .siparisAl .. => .siparis
  | .sevkEt .. => .sevk
  | .siparisIptal .. => .siparisIptal
  | .tahsilat .. => .tahsilat
  | .duzeltme .. => .duzeltme
  | .iade .. => .iade

/-- Alım merkezindeki görevler. -/
inductive Rol where
  | yonetici
  | kantar
  | kalite
  | muhasebe
  | satis
  deriving Repr, DecidableEq

def Rol.hepsi : List Rol := [.yonetici, .kantar, .kalite, .muhasebe, .satis]

def Rol.kod : Rol → String
  | .yonetici => "yonetici" | .kantar => "kantar" | .kalite => "kalite"
  | .muhasebe => "muhasebe" | .satis => "satis"

def Rol.ad : Rol → String
  | .yonetici => "Yönetici" | .kantar => "Kantar operatörü" | .kalite => "Kalite kontrol"
  | .muhasebe => "Muhasebe" | .satis => "Satış sorumlusu"

def Rol.oku (s : String) : Option Rol := Rol.hepsi.find? (·.kod == s)

/-- Yetki tablosu. Yazılmayan her şey YASAK (varsayılan ret).
    Alış fiyatı, askıya alma, depodan fire çıkışı, düzeltme kaydı ve iade yalnızca yöneticidedir
    (para ve stok geri alınır; B-09, B-27). -/
def Rol.izinliTur : Rol → OlayTuru → Bool
  | .yonetici, _ => true
  | .kantar, .ureticiKaydet | .kantar, .tartim => true
  | .kalite, .kabul | .kalite, .ret | .kalite, .teslimatIptal => true
  | .muhasebe, .avans | .muhasebe, .odeme | .muhasebe, .tahsilat => true
  | .satis, .musteriKaydet | .satis, .satisFiyati | .satis, .siparis
  | .satis, .sevk | .satis, .siparisIptal => true
  | _, _ => false

def Rol.izinli (r : Rol) (o : Olay) : Bool := r.izinliTur o.tur

def Rol.izinler (r : Rol) : List OlayTuru := OlayTuru.hepsi.filter r.izinliTur

/-! ## Yetki kanıtları -/

/-- Y-D1. Yönetici her işlemi yapabilir (sistem kilitlenip kalmaz). -/
theorem yonetici_her_seye_izinli (o : Olay) : Rol.izinli .yonetici o = true := rfl

/-- Y-D2. Görev ayrılığı: yönetici dışında hiçbir rol hem alış fiyatını belirleyip
    hem de üreticiye ödeme yapamaz. (Fiyatı yükseltip parayı ödeyen aynı kişi olamaz.) -/
theorem gorev_ayriligi (r : Rol) (h : r ≠ .yonetici) :
    ¬ (r.izinliTur .alisFiyati = true ∧ r.izinliTur .odeme = true) := by
  cases r <;> first | exact absurd rfl h | decide

/-- Y-D3. Kantar operatörü hiçbir para işlemi yapamaz. -/
theorem kantar_para_tutamaz :
    Rol.izinliTur .kantar .avans = false ∧ Rol.izinliTur .kantar .odeme = false ∧
    Rol.izinliTur .kantar .tahsilat = false := ⟨rfl, rfl, rfl⟩

/-! ## Dış dünya için -/

/-- `fistik yetki <rol>`: satırı okur, rol bu işlemi yapabilir mi? -/
def yetkiJson (rolKod satir : String) : String :=
  match Rol.oku rolKod, satirOku satir.trim with
  | none, _ => jobj [("izin", "false"), ("mesaj", jstr "Tanımsız rol.")]
  | _, none => jobj [("izin", "false"), ("mesaj", jstr "Satır anlaşılmadı.")]
  | some r, some o =>
    if r.izinli o then jobj [("izin", "true"), ("mesaj", jstr "")]
    else jobj [("izin", "false"),
               ("mesaj", jstr s!"Bu işlem için yetkiniz yok ({r.ad}: '{o.tur.kod}' yapamaz).")]

/-- `fistik roller`: her rolün adı ve yapabildiği işlemler. -/
def rollerJson : String :=
  jobj (Rol.hepsi.map fun r =>
    (r.kod, jobj [("ad", jstr r.ad), ("izinler", jarr (r.izinler.map (jstr ·.kod)))]))

/-! ## Yetki kabul testleri -/

structure YetkiTesti where
  kod : String
  rol : String
  satir : String
  izinBeklenir : Bool

def yetkiTestleri : List YetkiTesti := [
  { kod := "Y01", rol := "kantar", satir := "tartim 1 1 105000 5000", izinBeklenir := true },
  { kod := "Y02", rol := "kantar", satir := "odeme 1 1 100000", izinBeklenir := false },
  { kod := "Y03", rol := "kalite", satir := "kabul 1 1 20", izinBeklenir := true },
  { kod := "Y04", rol := "kalite", satir := "fiyat 1 1 30000", izinBeklenir := false },
  { kod := "Y05", rol := "muhasebe", satir := "tahsilat 1 1 100000", izinBeklenir := true },
  { kod := "Y06", rol := "muhasebe", satir := "fiyat 1 1 30000", izinBeklenir := false },
  { kod := "Y07", rol := "satis", satir := "sevk 1 2", izinBeklenir := true },
  { kod := "Y08", rol := "satis", satir := "depo-cikis 1 1000", izinBeklenir := false },
  { kod := "Y09", rol := "yonetici", satir := "depo-cikis 1 1000", izinBeklenir := true },
  { kod := "Y10", rol := "misafir", satir := "tartim 1 1 105000 5000", izinBeklenir := false },
  { kod := "Y11", rol := "kalite", satir := "duzeltme 1 tartı hatası", izinBeklenir := false },
  { kod := "Y12", rol := "satis", satir := "iade 1 3", izinBeklenir := false },
  { kod := "Y13", rol := "yonetici", satir := "iade 1 3", izinBeklenir := true } ]

def yetkiTestiGecti (t : YetkiTesti) : Bool :=
  let izin := match Rol.oku t.rol, satirOku t.satir with
    | some r, some o => r.izinli o
    | _, _ => false
  izin == t.izinBeklenir

end Fistik
