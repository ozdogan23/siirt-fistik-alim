# Siirt Fıstığı Alım ve Üretici Ödeme Sistemi

BMH-405 Yazılım Mühendisliği dönem projesi. Çekirdek Lean 4 ile yazıldı; web uygulaması her istekte aynı Lean programını çalıştırır.

**Hızlı bağlantılar:** [Sunum](sunum-ve-rapor/Siirt-Fistik-Sunum.pdf) · [Proje raporu](sunum-ve-rapor/Siirt-Fistik-Proje-Raporu.pdf) · [Mimari, veri modeli ve durum diyagramları](sunum-ve-rapor/README.md) · [Canlı sürüm](https://siirt-fistik-alim.onrender.com)

## Klasörler

| Yol | İçerik |
| --- | --- |
| `lean/Fistik/Tipler.lean` | Sözlük: üretici, teslimat, durum makinesi, hata türleri, ayarlar |
| `lean/Fistik/Kurallar.lean` | Fiyat ve kesinti hesabı, hesap (kanıt alanıyla), stok |
| `lean/Fistik/Sistem.lean` | `adim : Durum → Olay → Except Hata Durum` ve 18 olay türü |
| `lean/Fistik/Rapor.lean` | Günlük özet, para/ağırlık biçimleri, hata mesajları |
| `lean/Fistik/Testler.lean` | 42 Given-When-Then kabul testi (8 konu + satış + düzeltme ve iade) |
| `lean/Fistik/Kanitlar.lean` | 11 değişmezin Lean kanıtı |
| `lean/Fistik/Html.lean` | Belge üretimi (test sonuçları ve örnek gün sayfası koddan hesaplanır) |
| `lean/Main.lean` | Komut satırı: `test`, `site`, `belgeler`, `calistir`, `json` |
| `web/uygulama/` | Web uygulaması: panel, üretici, kantar, kalite, fiyat, kasa, depo, rapor ekranları |
| `web/belgeler/` | Proje belgeleri (siteden ayrı): kapsam, durum makinesi, belirsizlik kaydı, kanıtlar |
| `sunum-ve-rapor/` | Sunum, proje raporu, diyagramlar ve ekran görüntüleri |
| `ornek/olaylar.txt` | Örnek sezon (4 üretici, 3 gün) |
| `web/sunucu.py` | İnce HTTP kuryesi: istekleri `fistik json`'a iletir, kural içermez |
| `veri/fistik.db` | SQLite veritabanı: kullanıcılar, oturumlar, olaylar (çalışınca oluşur) |

## Çalıştırma

Lean kurulumu: https://lean-lang.org/install (VS Code eklentisi elan'ı kurar).

```
cd lean
lake build                                  # derler, bütün kanıtları kontrol eder
lake exe fistik test                        # kabul testleri; biri kalırsa çıkış kodu 1
lake exe fistik site ../web/uygulama ../site        # uygulamayı ../site klasörüne hazırlar
lake exe fistik belgeler ../web/belgeler ../belgeler # proje belgeleri
lake exe fistik calistir < ../ornek/olaylar.txt
lake exe fistik json < ../ornek/olaylar.txt    # uygulamanın kullandığı JSON çıktısı
```

Ardından uygulamayı başlatın:

```
cd ..
python3 web/sunucu.py     # http://localhost:8080
```

Sol menüdeki "Örnek verileri yükle" düğmesi örnek sezonu yükler.

## Veritabanı (SQLite)

Kalıcı veri `veri/fistik.db` dosyasındadır; tablolar `web/sunucu.py` içindeki `SEMA` ile kurulur.

| Tablo | Birincil anahtar | İçerik |
| --- | --- | --- |
| `kullanicilar` | `kullanici` | Ad, rol, PBKDF2 parola özeti ve tuzu |
| `oturumlar` | `jeton_ozeti` | Açık oturumlar; `kullanici` → `kullanicilar` |
| `olaylar` | `id` | Kabul edilen her işlem, sırasıyla; `kullanici` → `kullanicilar` |

Bakiye ve stok ayrı tabloda tutulmaz: Lean çekirdeği bunları `olaylar` tablosundan hesaplar, böylece kayıtla bakiye
birbirinden kopamaz. Kaydedilmiş olay değiştirilemez (tetikleyici engeller). Okuma, Lean'in kararı ve ekleme tek
veritabanı işlemi (transaction) içindedir.

```
sqlite3 veri/fistik.db "SELECT id, kullanici, tur, satir FROM olaylar ORDER BY id DESC LIMIT 5"
sqlite3 veri/fistik.db "SELECT tur, COUNT(*) FROM olaylar GROUP BY tur"
```

## Personel girişi

Ana sayfa herkese açıktır; panel kullanıcı adı ve parola ister. İlk çalıştırmada
`veri/fistik.db` veritabanı aşağıdaki demo kullanıcılarla oluşturulur (parolalar PBKDF2 özeti olarak saklanır):

| Kullanıcı | Parola | Rol | Yapabildikleri |
| --- | --- | --- | --- |
| `yonetici` | `Fistik.Yonetici26` | Yönetici | Her şey, alış fiyatı, askıya alma, depo fire çıkışı |
| `kantar` | `Fistik.Kantar26` | Kantar operatörü | Üretici kaydı, tartım |
| `kalite` | `Fistik.Kalite26` | Kalite kontrol | Kabul, ret, iptal |
| `muhasebe` | `Fistik.Muhasebe26` | Muhasebe | Avans, ödeme, tahsilat |
| `satis` | `Fistik.Satis26` | Satış sorumlusu | Müşteri, satış fiyatı, sipariş, sevk |

Panelde "Hesabım" ekranından herkes kendi şifresini değiştirir (en az 10 karakter, harf ve rakam,
kullanıcı adını içeremez). Yönetici "Kullanıcılar" ekranından personel ekler ve geçici şifre verir;
geçici şifreyle giren kişi işlem yapmadan önce kendi şifresini belirler. Giriş ekranındaki "Beni hatırla"
oturumu 30 gün açık tutar (sunucu yeniden başlasa da); seçilmezse tarayıcı kapanınca oturum biter.

Yetki tablosu `lean/Fistik/Yetki.lean` dosyasındadır; sunucu her işlemden önce `fistik yetki <rol>` ile Lean'e sorar.

## Belirlenimcilik nasıl gösterilir?

```
lake exe fistik belgeler ../web/belgeler ../belgeler
lake exe fistik belgeler ../web/belgeler ../belgeler2
diff -r ../belgeler ../belgeler2   # fark yok
# aynı olay günlüğü her zaman aynı JSON durumunu verir:
lake exe fistik json < ../ornek/olaylar.txt > a.json
lake exe fistik json < ../ornek/olaylar.txt > b.json
cmp a.json b.json
```

## Olay satırı biçimi (`calistir`)

```
uretici-kaydet <kimlik> <ad soyad>
askiya-al <üretici> | aktif-et <üretici>
fiyat <gün> <sınıf 1-3> <kuruş/kg>
tartim <üretici> <gün> <brüt gram> <dara gram>
kabul <teslimat> <sınıf 1-3> <yabancı madde binde>
ret <teslimat> <sebep>
iptal <teslimat> <sebep>
avans <üretici> <gün> <kuruş>
odeme <üretici> <gün> <kuruş>
depo-cikis <sınıf 1-3> <gram>
musteri-kaydet <vergi no> <toptanci|kuruyemisci> <ad>
satis-fiyat <gün> <sınıf 1-3> <kuruş/kg>
siparis <müşteri> <gün> <sınıf 1-3> <gram>
sevk <sipariş> <gün>
siparis-iptal <sipariş> <sebep>
tahsilat <müşteri> <gün> <kuruş>
duzeltme <teslimat> <sebep>          # fiyatlanmış teslimatın ters kaydı (yalnız yönetici)
iade <sipariş> <gün>                  # sevk edilen malın iadesi (yalnız yönetici)
```

Arayüz sözleşmesi farklı bir biçim isterse yalnızca `Komut.lean` içindeki `satirOku` değişir; çekirdek aynı kalır.

## İnternette yayın (Render, ücretsiz)

`Dockerfile` Lean çekirdeğini derler, bütün testleri çalıştırır ve sunucuyu başlatır. `render.yaml` Render'a ücretsiz
web servisini tarif eder. Yayında:

- İlk şifreler ortam değişkenlerinden gelir (`FISTIK_PAROLA_YONETICI`, `..._KANTAR`, `..._KALITE`, `..._MUHASEBE`, `..._SATIS`).
  Deneme şifreleri yayında geçersizdir; şifresi verilmeyen hesap rastgele, kimsenin bilmediği bir şifre alır.
- Çerez yalnızca HTTPS ile gider (`FISTIK_HTTPS=1`).
- Ücretsiz planda disk kalıcı değildir: sunucu uyuyup uyandığında günlük örnek sezonla yeniden başlar ve
  "Hesabım"dan değiştirilen şifreler ortam değişkenindeki şifreye döner. Kalıcı veri için ücretli disk gerekir.
