/-
  Kabul testleri (Hafta 5: Given-When-Then; Hafta 6: durum makinesinden test türetme).
  Testler sisteme yalnızca dışarıdan, olaylarla dokunur: koda bakmadan doğrulama (Blok IV).
  Spesifikasyon güdümlü döngüde bu dosya koddan ÖNCE yazıldı (Hafta 3, K-07).
-/
import Fistik.Rapor

namespace Fistik

structure KabulTesti where
  kod : String
  konu : String
  verilen : String
  oldugunda : String
  ozaman : String
  hazirlik : List Olay
  olay : Olay
  kontrol : Except Hata Durum → Bool

def hataBekle (p : Hata → Bool) : Except Hata Durum → Bool
  | .error e => p e
  | .ok _ => false

def basariBekle (p : Durum → Bool) : Except Hata Durum → Bool
  | .ok d => p d
  | .error _ => false

def teslimatDurumu (d : Durum) (t : TeslimatId) : Option TeslimatDurumu :=
  (d.teslimatlar.find? (fun x => x.id == t)).map (·.durum)

def fiyatlama? (d : Durum) (t : TeslimatId) : Option Fiyatlama :=
  match teslimatDurumu d t with
  | some (.fiyatlandi f) => some f
  | _ => none

-- Ortak hazırlıklar
def ahmet : Olay := .ureticiKaydet "Ahmet Yılmaz" "11111111110"
def ayse : Olay := .ureticiKaydet "Ayşe Demir" "22222222220"
def fiyat300 : Olay := .fiyatIlan 1 .birinci 30000          -- 1. gün, 1. sınıf, 300 TL/kg
def tartim100 : Olay := .tartim 1 1 105000 5000             -- brüt 105 kg, dara 5 kg -> net 100 kg
def kabulTemiz : Olay := .kalite 1 (.kabul .birinci 0)
/-- 100 kg x 300 TL = 30.000 TL brüt; kesinti %2 + binde 2 + %1 = 960 TL; net 29.040 TL -/
def hakedisli : List Olay := [ahmet, fiyat300, tartim100, kabulTemiz]

-- Satış tarafı hazırlıkları (stokta 100 kg 1. sınıf var)
def toptanci : Olay := .musteriKaydet "Antep Kuruyemiş Toptan" "1234567890" .toptanci
def satis400 : Olay := .satisFiyatIlan 1 .birinci 40000      -- 1. gün, 1. sınıf satış 400 TL/kg
def satisli : List Olay := hakedisli ++ [toptanci, satis400]
/-- 60 kg x 400 TL = 24.000 TL; KDV %1 = 240 TL; fatura 24.240 TL -/
def siparisli : List Olay := satisli ++ ([.siparisAl 1 1 .birinci 60000] : List Olay)

def siparisDurumu (d : Durum) (sid : SiparisId) : Option SiparisDurumu :=
  (d.siparisler.find? (fun x => x.id == sid)).map (·.durum)

def testler : List KabulTesti := [
  -- 1. ÜRETİCİ KAYDI
  { kod := "T01", konu := "Üretici kaydı",
    verilen := "sistemde hiç üretici yok",
    oldugunda := "Ahmet Yılmaz 11111111110 kimlik numarasıyla kaydedilir",
    ozaman := "kayıt kabul edilir ve üretici no 1, durumu Aktif olur",
    hazirlik := [], olay := ahmet,
    kontrol := basariBekle fun d =>
      match d.ureticiler with
      | [u] => u.id == 1 && u.durum == UreticiDurumu.aktif
      | _ => false },
  { kod := "T02", konu := "Üretici kaydı",
    verilen := "11111111110 kimlik numaralı üretici kayıtlı",
    oldugunda := "aynı kimlik numarasıyla ikinci kayıt denenir",
    ozaman := "kayıt reddedilir: 'Bu kimlik numarasıyla kayıtlı bir üretici zaten var'",
    hazirlik := [ahmet], olay := .ureticiKaydet "A. Yılmaz" "11111111110",
    kontrol := hataBekle (· matches .kimlikTekrar _) },
  { kod := "T03", konu := "Üretici kaydı",
    verilen := "üretici 1 askıya alınmış",
    oldugunda := "üretici 1 için tartım yapılır",
    ozaman := "tartım reddedilir: 'Üretici aktif değil'",
    hazirlik := [ahmet, .ureticiAskiyaAl 1], olay := tartim100,
    kontrol := hataBekle (· matches .ureticiAktifDegil 1) },
  -- 2. KANTAR TARTIMI
  { kod := "T04", konu := "Kantar tartımı",
    verilen := "aktif üretici 1",
    oldugunda := "1. gün brüt 105 kg, dara 5 kg tartılır",
    ozaman := "teslimat 1 'Tartıldı' durumunda ve net 100,000 kg olur",
    hazirlik := [ahmet], olay := tartim100,
    kontrol := basariBekle fun d =>
      (teslimatDurumu d 1 == some TeslimatDurumu.tartildi) &&
      ((d.teslimatlar.find? (·.id == 1)).map (·.tartim.net) == some 100000) },
  { kod := "T05", konu := "Kantar tartımı",
    verilen := "aktif üretici 1",
    oldugunda := "brüt 5 kg, dara 5 kg tartılır (sınır: brüt = dara)",
    ozaman := "tartım reddedilir; teslimat oluşmaz",
    hazirlik := [ahmet], olay := .tartim 1 1 5000 5000,
    kontrol := hataBekle (· matches .gecersizTartim _ _) },
  { kod := "T06", konu := "Kantar tartımı",
    verilen := "üretici 1'in 1. gün bir teslimatı var",
    oldugunda := "aynı üretici aynı gün ikinci kez teslimat yapar",
    ozaman := "ikinci teslimat ayrı kayıt olur (no 2); ikisi de 1. günün fiyatını alır (B-05)",
    hazirlik := [ahmet, tartim100], olay := .tartim 1 1 55000 5000,
    kontrol := basariBekle fun d =>
      d.teslimatlar.length == 2 && teslimatDurumu d 2 == some TeslimatDurumu.tartildi },
  -- 3. KALİTE SINIFLANDIRMASI
  { kod := "T07", konu := "Kalite sınıflandırması",
    verilen := "100 kg net teslimat ve 1. sınıf fiyatı 300 TL/kg",
    oldugunda := "binde 20 yabancı maddeyle 1. sınıf kabul edilir",
    ozaman := "kabul edilen miktar 98,000 kg ve brüt tutar 29.400,00 TL olur",
    hazirlik := [ahmet, fiyat300, tartim100], olay := .kalite 1 (.kabul .birinci 20),
    kontrol := basariBekle fun d =>
      match fiyatlama? d 1 with
      | some f => f.kabulGram == 98000 && f.brutTutar == 2940000
      | none => false },
  { kod := "T08", konu := "Kalite sınıflandırması",
    verilen := "tartılmış 100 kg teslimat",
    oldugunda := "kalite kontrol 'aflatoksin şüphesi' ile reddeder",
    ozaman := "teslimat 'Reddedildi' olur; hakediş 0 TL, stok 0 kg kalır",
    hazirlik := [ahmet, fiyat300, tartim100], olay := .kalite 1 (.ret "aflatoksin şüphesi"),
    kontrol := basariBekle fun d =>
      (teslimatDurumu d 1 == some (TeslimatDurumu.reddedildi "aflatoksin şüphesi")) &&
      (d.hesapBul 1).hakedis == 0 && d.stok.toplam == 0 },
  { kod := "T09", konu := "Kalite sınıflandırması",
    verilen := "teslimat 1 zaten 'Fiyatlandı'",
    oldugunda := "teslimat 1 yeniden sınıflandırılmak istenir",
    ozaman := "işlem reddedilir; hakediş iki kez yazılmaz",
    hazirlik := hakedisli, olay := .kalite 1 (.kabul .ikinci 0),
    kontrol := hataBekle (· matches .gecersizGecis 1 _) },
  { kod := "T10", konu := "Kalite sınıflandırması",
    verilen := "tartılmış teslimat",
    oldugunda := "yabancı madde oranı binde 1001 girilir (sınırın bir üstü)",
    ozaman := "işlem reddedilir: 'Geçersiz oran'",
    hazirlik := [ahmet, fiyat300, tartim100], olay := .kalite 1 (.kabul .birinci 1001),
    kontrol := hataBekle (· matches .gecersizOran 1001) },
  -- 4. GÜNLÜK FİYAT
  { kod := "T11", konu := "Günlük fiyat",
    verilen := "1. gün için 2. sınıf fiyatı ilan edilmemiş",
    oldugunda := "teslimat 2. sınıf olarak sınıflandırılır",
    ozaman := "işlem reddedilir: '1. gün için 2. sınıf fiyatı ilan edilmemiş'",
    hazirlik := [ahmet, fiyat300, tartim100], olay := .kalite 1 (.kabul .ikinci 0),
    kontrol := hataBekle (· matches .fiyatYok 1 .ikinci) },
  { kod := "T12", konu := "Günlük fiyat",
    verilen := "tartım yapılmış, sonra 1. günün fiyatı 300'den 320 TL/kg'a güncellenmiş",
    oldugunda := "teslimat sınıflandırılır",
    ozaman := "sınıflandırma anındaki son fiyat (320 TL/kg) kilitlenir (B-06)",
    hazirlik := [ahmet, fiyat300, tartim100, .fiyatIlan 1 .birinci 32000],
    olay := kabulTemiz,
    kontrol := basariBekle fun d =>
      match fiyatlama? d 1 with
      | some f => f.birimFiyat == 32000
      | none => false },
  { kod := "T13", konu := "Günlük fiyat",
    verilen := "teslimat 300 TL/kg ile fiyatlanmış",
    oldugunda := "aynı gün fiyat 320 TL/kg olarak yeniden ilan edilir",
    ozaman := "kilitli teslimatın fiyatı ve hakediş DEĞİŞMEZ (Kanıt: fiyatIlan_kilitli)",
    hazirlik := hakedisli, olay := .fiyatIlan 1 .birinci 32000,
    kontrol := basariBekle fun d =>
      (match fiyatlama? d 1 with | some f => f.birimFiyat == 30000 | none => false) &&
      (d.hesapBul 1).hakedis == 2904000 },
  -- 5. AVANS VE KESİNTİLER
  { kod := "T14", konu := "Avans ve kesintiler",
    verilen := "100 kg, 300 TL/kg teslimat",
    oldugunda := "temiz 1. sınıf kabul edilir",
    ozaman := "brüt 30.000 TL; stopaj 600, borsa 60, Bağ-Kur 300 TL; net hakediş 29.040,00 TL",
    hazirlik := [ahmet, fiyat300, tartim100], olay := kabulTemiz,
    kontrol := basariBekle fun d =>
      match fiyatlama? d 1 with
      | some f => f.brutTutar == 3000000 && f.stopaj == 60000 && f.borsa == 6000 &&
                  f.bagkur == 30000 && f.netTutar == 2904000
      | none => false },
  { kod := "T15", konu := "Avans ve kesintiler",
    verilen := "hakedişi olmayan üretici, açık avans limiti 50.000 TL",
    oldugunda := "tam 50.000,00 TL avans verilir (sınır)",
    ozaman := "avans kabul edilir",
    hazirlik := [ahmet], olay := .avansVer 1 1 5000000,
    kontrol := basariBekle fun d => (d.hesapBul 1).avans == 5000000 },
  { kod := "T16", konu := "Avans ve kesintiler",
    verilen := "hakedişi olmayan üretici, açık avans limiti 50.000 TL",
    oldugunda := "50.000,01 TL avans istenir (sınırın bir kuruş üstü)",
    ozaman := "avans reddedilir: 'açık avans limiti aşılıyor'",
    hazirlik := [ahmet], olay := .avansVer 1 1 5000001,
    kontrol := hataBekle (· matches .avansLimitiAsildi 1 _) },
  -- 6. ÖDEME
  { kod := "T17", konu := "Ödeme",
    verilen := "net hakediş 29.040 TL ve 10.000 TL avans",
    oldugunda := "tam 19.040,00 TL ödeme yapılır (ödenebilirin tamamı)",
    ozaman := "ödeme kabul edilir; ödenebilir 0,00 TL olur",
    hazirlik := hakedisli ++ ([.avansVer 1 1 1000000] : List Olay), olay := .odemeYap 1 2 1904000,
    kontrol := basariBekle fun d => (d.hesapBul 1).odenebilir == 0 },
  { kod := "T18", konu := "Ödeme",
    verilen := "net hakediş 29.040 TL ve 10.000 TL avans",
    oldugunda := "19.040,01 TL ödeme istenir (bir kuruş fazla)",
    ozaman := "ödeme reddedilir; hesap değişmez",
    hazirlik := hakedisli ++ ([.avansVer 1 1 1000000] : List Olay), olay := .odemeYap 1 2 1904001,
    kontrol := hataBekle (· matches .bakiyeYetersiz 1 1904000 1904001) },
  { kod := "T19", konu := "Ödeme",
    verilen := "hakedişi olan üretici askıya alınmış",
    oldugunda := "hakedişinin bir kısmı ödenir",
    ozaman := "ödeme kabul edilir: askı yeni teslimatı durdurur, eski borcu değil (B-03)",
    hazirlik := hakedisli ++ ([.ureticiAskiyaAl 1] : List Olay), olay := .odemeYap 1 2 100000,
    kontrol := basariBekle fun d => (d.hesapBul 1).odenen == 100000 },
  -- 7. DEPO STOKU
  { kod := "T20", konu := "Depo stoku",
    verilen := "100 kg net teslimat",
    oldugunda := "binde 20 yabancı maddeyle 1. sınıf kabul edilir",
    ozaman := "1. sınıf stok 98,000 kg olur (yabancı madde stoka girmez)",
    hazirlik := [ahmet, fiyat300, tartim100], olay := .kalite 1 (.kabul .birinci 20),
    kontrol := basariBekle fun d => d.stok.birinci == 98000 },
  { kod := "T21", konu := "Depo stoku",
    verilen := "1. sınıf stok 100,000 kg",
    oldugunda := "tam 100,000 kg çıkış yapılır (sınır)",
    ozaman := "çıkış kabul edilir; stok 0,000 kg olur",
    hazirlik := hakedisli, olay := .depoCikis .birinci 100000,
    kontrol := basariBekle fun d => d.stok.birinci == 0 },
  { kod := "T22", konu := "Depo stoku",
    verilen := "1. sınıf stok 100,000 kg",
    oldugunda := "100,001 kg çıkış istenir",
    ozaman := "çıkış reddedilir; stok eksiye düşmez",
    hazirlik := hakedisli, olay := .depoCikis .birinci 100001,
    kontrol := hataBekle (· matches .stokYetersiz .birinci 100000 100001) },
  -- 8. RAPORLAMA
  { kod := "T23", konu := "Raporlama",
    verilen := "1. gün iki üreticiden üç teslimat: biri fiyatlandı, biri reddedildi, biri iptal",
    oldugunda := "1. günün özeti alınır (son olay: iptal)",
    ozaman := "teslimat sayısı 2, net 150,000 kg, net tutar yalnızca fiyatlanandan: 29.040,00 TL",
    hazirlik := hakedisli ++ ([ayse, .tartim 2 1 55000 5000, .kalite 2 (.ret "nem yüksek"),
                              .tartim 2 1 30000 0] : List Olay),
    olay := .teslimatIptal 3 "yanlış tartım",
    kontrol := basariBekle fun d =>
      let o := gunlukOzet d 1
      o.teslimatSayisi == 2 && o.netGram == 150000 && o.netTutar == 2904000 },
  { kod := "T24", konu := "Raporlama",
    verilen := "teslimat 'Fiyatlandı'",
    oldugunda := "teslimat iptal edilmek istenir",
    ozaman := "iptal reddedilir; fiyatlanmış kayıt ancak düzeltme kaydıyla değişir (B-09 AÇIK)",
    hazirlik := hakedisli, olay := .teslimatIptal 1 "hata",
    kontrol := hataBekle (· matches .gecersizGecis 1 _) },
  -- 9. SATIŞ (toptancı ve kuruyemişçi)
  { kod := "T25", konu := "Satış",
    verilen := "hiç müşteri yok",
    oldugunda := "Antep Kuruyemiş Toptan, vergi no 1234567890, toptancı olarak kaydedilir",
    ozaman := "kayıt kabul edilir, müşteri no 1, borcu 0",
    hazirlik := [], olay := toptanci,
    kontrol := basariBekle fun d =>
      match d.musteriler with
      | [m] => m.id == 1 && m.tur == MusteriTuru.toptanci && (d.cariBul 1).borc == 0
      | _ => false },
  { kod := "T26", konu := "Satış",
    verilen := "1234567890 vergi numaralı müşteri kayıtlı",
    oldugunda := "aynı vergi numarasıyla kuruyemişçi kaydı denenir",
    ozaman := "kayıt reddedilir",
    hazirlik := [toptanci], olay := .musteriKaydet "Başka Ad" "1234567890" .kuruyemisci,
    kontrol := hataBekle (· matches .vergiNoTekrar "1234567890") },
  { kod := "T27", konu := "Satış",
    verilen := "1. gün için 1. sınıf satış fiyatı ilan edilmemiş",
    oldugunda := "müşteri 60 kg 1. sınıf sipariş verir",
    ozaman := "sipariş reddedilir: fiyatsız satış yazılamaz",
    hazirlik := hakedisli ++ [toptanci], olay := .siparisAl 1 1 .birinci 60000,
    kontrol := hataBekle (· matches .satisFiyatiYok 1 .birinci) },
  { kod := "T28", konu := "Satış",
    verilen := "400 TL/kg fiyatla alınmış açık sipariş",
    oldugunda := "aynı gün satış fiyatı 450 TL/kg olarak yeniden ilan edilir",
    ozaman := "siparişin fiyatı 400 TL/kg kalır (sipariş anında kilitli)",
    hazirlik := siparisli, olay := .satisFiyatIlan 1 .birinci 45000,
    kontrol := basariBekle fun d =>
      match d.siparisler.find? (fun x => x.id == 1) with
      | some sp => sp.birimFiyat == 40000
      | none => false },
  { kod := "T29", konu := "Satış",
    verilen := "stokta 100 kg 1. sınıf, 60 kg x 400 TL açık sipariş",
    oldugunda := "sipariş 2. gün sevk edilir",
    ozaman := "stok 40 kg olur; fatura 24.000 TL + 240 TL KDV = 24.240 TL müşterinin borcuna yazılır",
    hazirlik := siparisli, olay := .sevkEt 1 2,
    kontrol := basariBekle fun d =>
      d.stok.birinci == 40000 && (d.cariBul 1).borc == 2424000 &&
      (match siparisDurumu d 1 with
       | some (.sevkedildi f) => f.tutar == 2400000 && f.kdv == 24000 && f.toplam == 2424000
       | _ => false) },
  { kod := "T30", konu := "Satış",
    verilen := "stokta 100 kg 1. sınıf",
    oldugunda := "100,001 kg'lık sipariş sevk edilmek istenir",
    ozaman := "sevk reddedilir; stok eksiye düşmez, fatura kesilmez",
    hazirlik := satisli ++ ([.siparisAl 1 1 .birinci 100001] : List Olay), olay := .sevkEt 1 1,
    kontrol := hataBekle (· matches .stokYetersiz .birinci 100000 100001) },
  { kod := "T31", konu := "Satış",
    verilen := "müşterinin kredi limiti 200.000 TL, borcu yok",
    oldugunda := "70 kg x 3.000 TL = 212.100 TL'lik (KDV dahil) sipariş sevk edilmek istenir",
    ozaman := "sevk reddedilir: açık hesap kredi limitini aşar",
    hazirlik := hakedisli ++ ([toptanci, .satisFiyatIlan 1 .birinci 300000, .siparisAl 1 1 .birinci 70000] : List Olay),
    olay := .sevkEt 1 1,
    kontrol := hataBekle (· matches .krediLimiti 1 20000000 0 21210000) },
  { kod := "T32", konu := "Satış",
    verilen := "müşterinin 24.240 TL borcu var",
    oldugunda := "tam 24.240 TL tahsil edilir (sınır)",
    ozaman := "tahsilat kabul edilir; kalan borç 0",
    hazirlik := siparisli ++ ([.sevkEt 1 2] : List Olay), olay := .tahsilat 1 3 2424000,
    kontrol := basariBekle fun d => (d.cariBul 1).kalan == 0 },
  { kod := "T33", konu := "Satış",
    verilen := "müşterinin 24.240 TL borcu var",
    oldugunda := "24.240,01 TL tahsil edilmek istenir",
    ozaman := "tahsilat reddedilir: borçtan fazla para alınmaz",
    hazirlik := siparisli ++ ([.sevkEt 1 2] : List Olay), olay := .tahsilat 1 3 2424001,
    kontrol := hataBekle (· matches .tahsilatFazla 1 2424000 2424001) },
  { kod := "T34", konu := "Satış",
    verilen := "sipariş sevk edilmiş ve faturası kesilmiş",
    oldugunda := "sipariş iptal edilmek istenir",
    ozaman := "iptal reddedilir; faturalı sevk ancak iade kaydıyla düzeltilir",
    hazirlik := siparisli ++ ([.sevkEt 1 2] : List Olay), olay := .siparisIptal 1 "vazgeçti",
    kontrol := hataBekle (· matches .siparisGecis 1 _) },

  -- DÜZELTME KAYDI (B-09) VE İADE (B-27)
  { kod := "T35", konu := "Düzeltme",
    verilen := "teslimat 1 fiyatlanmış; üreticinin 29.040 TL hakedişi ve depoda 100 kg 1. sınıf var, ödeme yapılmamış",
    oldugunda := "kantar hatası fark edilir ve teslimat 1 için düzeltme kaydı girilir",
    ozaman := "kayıt silinmez, 'Düzeltildi' olur; hakediş 0'a, 1. sınıf stok 0'a döner",
    hazirlik := hakedisli, olay := .duzeltme 1 "kantar 5 kg hatalı",
    kontrol := basariBekle fun d =>
      (match teslimatDurumu d 1 with | some (.duzeltildi _ _) => true | _ => false) &&
      (d.hesapBul 1).hakedis == 0 && d.stok.birinci == 0 && d.teslimatlar.length == 1 },
  { kod := "T36", konu := "Düzeltme",
    verilen := "teslimat 1 için üreticiye 10.000 TL ödenmiş",
    oldugunda := "teslimat 1 için düzeltme kaydı girilmek istenir",
    ozaman := "düzeltme reddedilir: ödenmiş para hakedişten geri alınamaz",
    hazirlik := hakedisli ++ ([.odemeYap 1 1 1000000] : List Olay), olay := .duzeltme 1 "kantar hatası",
    kontrol := hataBekle (· matches .duzeltmeYapilamaz 1 1904000 2904000) },
  { kod := "T37", konu := "Düzeltme",
    verilen := "teslimat 1'in 100 kg'ının 60 kg'ı depodan çıkmış",
    oldugunda := "teslimat 1 için düzeltme kaydı girilmek istenir",
    ozaman := "düzeltme reddedilir: depoda geri alınacak 100 kg yok",
    hazirlik := hakedisli ++ ([.depoCikis .birinci 60000] : List Olay), olay := .duzeltme 1 "kantar hatası",
    kontrol := hataBekle (· matches .stokYetersiz .birinci 40000 100000) },
  { kod := "T38", konu := "Düzeltme",
    verilen := "teslimat 1 düzeltilmiş",
    oldugunda := "aynı teslimat yeniden sınıflandırılmak ya da yeniden düzeltilmek istenir",
    ozaman := "işlem reddedilir; doğru tartım yeni bir teslimat olarak girilir",
    hazirlik := hakedisli ++ ([.duzeltme 1 "kantar hatası"] : List Olay), olay := .duzeltme 1 "yine",
    kontrol := hataBekle (· matches .gecersizGecis 1 _) },
  { kod := "T39", konu := "İade",
    verilen := "60 kg'lık sipariş 2. gün sevk edilmiş; müşterinin 24.240 TL borcu var, depoda 40 kg kalmış",
    oldugunda := "mal 3. gün geri gelir ve iade kaydı girilir",
    ozaman := "sipariş 'İade edildi' olur; borç 0'a düşer, 1. sınıf stok yeniden 100 kg olur",
    hazirlik := siparisli ++ ([.sevkEt 1 2] : List Olay), olay := .iade 1 3,
    kontrol := basariBekle fun d =>
      (match siparisDurumu d 1 with | some (.iadeEdildi _ 3) => true | _ => false) &&
      (d.cariBul 1).kalan == 0 && (d.cariBul 1).borc == 0 && d.stok.birinci == 100000 },
  { kod := "T40", konu := "İade",
    verilen := "müşteri 24.240 TL'lik faturanın 10.000 TL'sini ödemiş",
    oldugunda := "iade kaydı girilmek istenir",
    ozaman := "iade reddedilir: tahsil edilmiş paranın geri ödenmesi sistemin dışında",
    hazirlik := siparisli ++ ([.sevkEt 1 2, .tahsilat 1 2 1000000] : List Olay), olay := .iade 1 3,
    kontrol := hataBekle (· matches .iadeYapilamaz 1 1424000 2424000) },
  { kod := "T41", konu := "İade",
    verilen := "sipariş henüz sevk edilmemiş (Açık)",
    oldugunda := "iade kaydı girilmek istenir",
    ozaman := "iade reddedilir; sevk edilmemiş sipariş iptal edilir",
    hazirlik := siparisli, olay := .iade 1 3,
    kontrol := hataBekle (· matches .siparisGecis 1 _) },
  { kod := "T42", konu := "İade",
    verilen := "sipariş 2. gün sevk edilmiş",
    oldugunda := "1. gün tarihli iade girilmek istenir",
    ozaman := "iade reddedilir: iade günü sevk gününden önce olamaz",
    hazirlik := siparisli ++ ([.sevkEt 1 2] : List Olay), olay := .iade 1 1,
    kontrol := hataBekle (· matches .siparisGecis 1 _) }
]

structure TestSonucu where
  test : KabulTesti
  gecti : Bool
  aciklama : String

def testCalistir (t : KabulTesti) : TestSonucu :=
  match calistir {} t.hazirlik with
  | .error e => { test := t, gecti := false, aciklama := s!"Hazırlık başarısız: {e.mesaj}" }
  | .ok d =>
    let r := adim d t.olay
    let ac := match r with
      | .ok _ => "İşlem kabul edildi."
      | .error e => s!"İşlem reddedildi: {e.mesaj}"
    { test := t, gecti := t.kontrol r, aciklama := ac }

def tumSonuclar : List TestSonucu := testler.map testCalistir

end Fistik
