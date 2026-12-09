/-
  Komut satırı:
    fistik test              -> kabul testlerini çalıştırır (biri kalırsa çıkış kodu 1)
    fistik site <uygulama> <cikti> -> web uygulamasını hazırlar
    fistik belgeler <kaynak> <cikti> -> proje belgelerini üretir
    fistik calistir < olaylar.txt -> olayları satır satır işler
    fistik json < olaylar.txt     -> olay günlüğünü oynatır, durumu JSON yazar (web uygulaması)
-/
import Fistik
open Fistik

partial def satirlariOku (stdin : IO.FS.Stream) (acc : Array String) : IO (Array String) := do
  let line ← stdin.getLine
  if line.isEmpty then return acc
  satirlariOku stdin (acc.push line)

partial def dongu (stdin : IO.FS.Stream) (d : Durum) (no : Nat) : IO Durum := do
  let line ← stdin.getLine
  if line.isEmpty then return d
  let s := line.trim
  if s.isEmpty || s.startsWith "#" then
    dongu stdin d (no + 1)
  else
    match satirOku s with
    | none =>
      IO.println s!"{no}: ANLAŞILMADI: {s}"
      dongu stdin d (no + 1)
    | some o =>
      match adim d o with
      | .ok d' =>
        IO.println s!"{no}: TAMAM: {o.aciklama}"
        dongu stdin d' (no + 1)
      | .error e =>
        IO.println s!"{no}: RED: {e.mesaj}"
        dongu stdin d (no + 1)

def hesapOzeti (d : Durum) : IO Unit := do
  IO.println "--- Hesaplar ---"
  for u in d.ureticiler do
    let h := d.hesapBul u.id
    IO.println s!"{u.id} {u.ad}: hakediş {tl h.hakedis}, avans {tl h.avans}, ödenen {tl h.odenen}, ödenebilir {tl h.odenebilir}"
  IO.println "--- Stok ---"
  for s in Sinif.hepsi do
    IO.println s!"{s.ad}: {kg (d.stok.miktar s)}"

/-- İçerik dosyasının ilk satırı: <!-- baslik: ... --> -/
def baslikAyir (metin : String) : String × String :=
  match metin.splitOn "\n" with
  | ilk :: kalan =>
    if ilk.startsWith "<!-- baslik:" then
      (((ilk.drop 12).dropRight 3).trim, "\n".intercalate kalan)
    else ("", metin)
  | [] => ("", metin)

/-- Ürün (web uygulaması): arayüz dosyalarını olduğu gibi kopyalar. -/
def siteUret (uygulama cikti : System.FilePath) : IO Unit := do
  IO.FS.createDirAll cikti
  for f in ["index.html", "anasayfa.css", "anasayfa.js", "panel.html", "stil.css", "uygulama.js",
            "giris.html", "giris.js", "fistik.svg"] do
    IO.FS.writeFile (cikti / f) (← IO.FS.readFile (uygulama / f))
  IO.println s!"Uygulama dosyaları hazır: {cikti}"

/-- Proje belgeleri (siteden ayrı): sayfaları sarar, test ve örnek gün sayfalarını Lean'den üretir. -/
def belgelerUret (kaynak cikti : System.FilePath) : IO Unit := do
  IO.FS.createDirAll cikti
  let dosyalar := ["proje.html", "konular.html", "kapsam.html", "durum-makinesi.html",
                   "belirsizlik.html", "kanitlar.html"]
  for f in dosyalar do
    let (baslik, govde) := baslikAyir (← IO.FS.readFile (kaynak / f))
    IO.FS.writeFile (cikti / f) (sayfa f baslik govde)
  IO.FS.writeFile (cikti / "stil.css") (← IO.FS.readFile (kaynak / "stil.css"))
  IO.FS.writeFile (cikti / "sonuclar.html") sonuclarSayfasi
  IO.FS.writeFile (cikti / "senaryo.html") senaryoSayfasi
  IO.println s!"Belgeler üretildi: {cikti}"

def main (args : List String) : IO UInt32 := do
  match args with
  | ["test"] =>
    let rs := tumSonuclar
    for r in rs do
      let etiket := if r.gecti then "GEÇTİ" else "KALDI"
      IO.println s!"{etiket} {r.test.kod} [{r.test.konu}] {r.aciklama}"
    let kalan := (rs.filter (fun r => !r.gecti)).length
    IO.println s!"{rs.length - kalan}/{rs.length} kabul testi geçti."
    let ys := yetkiTestleri
    for y in ys do
      let etiket := if yetkiTestiGecti y then "GEÇTİ" else "KALDI"
      let beklenen := if y.izinBeklenir then "izin verilir" else "reddedilir"
      IO.println s!"{etiket} {y.kod} [Yetki] {y.rol}: '{y.satir}' {beklenen}"
    let ykalan := (ys.filter (fun y => !yetkiTestiGecti y)).length
    IO.println s!"{ys.length - ykalan}/{ys.length} yetki testi geçti."
    return (if kalan == 0 && ykalan == 0 then 0 else 1)
  | ["site", uygulama, cikti] =>
    siteUret uygulama cikti
    return 0
  | ["belgeler", kaynak, cikti] =>
    belgelerUret kaynak cikti
    return 0
  | ["json"] =>
    let satirlar ← satirlariOku (← IO.getStdin) #[]
    IO.println (jsonCalistir satirlar.toList)
    return 0
  | ["vitrin"] =>
    let satirlar ← satirlariOku (← IO.getStdin) #[]
    IO.println (vitrinCalistir satirlar.toList)
    return 0
  | ["yetki", rol] =>
    let satir ← (← IO.getStdin).getLine
    IO.println (yetkiJson rol satir)
    return 0
  | ["roller"] =>
    IO.println rollerJson
    return 0
  | ["calistir"] =>
    let d ← dongu (← IO.getStdin) {} 1
    hesapOzeti d
    return 0
  | _ =>
    IO.println "Kullanım: fistik test | fistik site <uygulama> <cikti> | fistik belgeler <kaynak> <cikti> | fistik calistir < olaylar.txt | fistik json < olaylar.txt"
    return 2
