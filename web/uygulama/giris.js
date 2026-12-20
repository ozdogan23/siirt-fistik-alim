// Giriş ekranı: kullanıcı adı ve parolayı sunucuya gönderir. Parola tarayıcıda saklanmaz.
"use strict";

const form = document.getElementById("giris-form");
const hata = document.getElementById("giris-hata");

document.getElementById("parola-goster").addEventListener("click", e => {
  const p = form.elements.parola;
  p.type = p.type === "password" ? "text" : "password";
  e.target.textContent = p.type === "password" ? "Göster" : "Gizle";
});

form.addEventListener("submit", async e => {
  e.preventDefault();
  hata.textContent = "";
  const dugme = form.querySelector(".giris-dugme");
  dugme.disabled = true;
  try {
    const r = await fetch("/api/giris", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ kullanici: form.elements.kullanici.value, parola: form.elements.parola.value,
                             hatirla: form.elements.hatirla.checked })
    });
    const c = await r.json();
    if (c.tamam) { location.href = c.parolaDegismeli ? "panel.html#hesap" : "panel.html"; return; }
    hata.textContent = c.mesaj || "Giriş yapılamadı.";
    form.elements.parola.value = "";
    form.elements.parola.focus();
  } catch (err) {
    hata.textContent = "Sunucuya ulaşılamadı.";
  } finally {
    dugme.disabled = false;
  }
});

// Sunum modu: sunucu açıksa demo kullanıcılar listelenir; birine tıklayınca form dolar.
(async () => {
  try {
    const c = await (await fetch("/api/demo-giris")).json();
    if (!c.acik) return;
    const kutu = document.createElement("div");
    kutu.className = "demo-giris";
    const baslik = document.createElement("p");
    baslik.className = "demo-baslik";
    baslik.textContent = "Demo hesapları (tıklayınca form dolar)";
    kutu.appendChild(baslik);
    for (const k of c.kullanicilar) {
      const d = document.createElement("button");
      d.type = "button";
      d.className = "demo-satir";
      const ad = document.createElement("b"); ad.textContent = k.ad;
      const kod = document.createElement("code"); kod.textContent = k.kullanici + " / " + k.parola;
      d.append(ad, kod);
      d.addEventListener("click", () => {
        form.elements.kullanici.value = k.kullanici;
        form.elements.parola.value = k.parola;
        form.querySelector(".giris-dugme").focus();
      });
      kutu.appendChild(d);
    }
    form.insertBefore(kutu, form.querySelector(".giris-not"));
  } catch (err) { /* liste gelmezse giriş ekranı olduğu gibi kalır */ }
})();
