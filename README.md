# Umay: Sovereign AI & Akıllı Hane Asistanı

Umay, bireysel veri gizliliğini, yerel denetimi ve hane yönetimini odağına alan açık kaynaklı bir egemen yapay zeka asistanıdır.

---

## 🌟 Temel Özellikler

- **Akıllı Ev ve TV Yönetimi**: Tablet ve telefon üzerinden yerel ağdaki televizyonları (açma, kapatma, ses kontrolü, kanal değiştirme) ve akıllı ev aletlerini (klima, ışıklar, vanalar) yönetebilme.
- **Modüler Beceri (Skill) Mimarisi**: Python koduna dokunmadan `skills/*.json` dosyaları ekleyerek topluluk tarafından sıfır kodla genişletilebilen beceri sistemi.
- **Duygusal Durum & Deneyim Motoru**: Görev sonuçlarından ve kullanıcı geri bildirimlerinden dersler çıkaran, içsel güven ve merak durumunu dinamik güncelleyen tecrübe sistemi.
- **Yerel ve Doğal Türkçe**: Akıcı İstanbul Türkçesi ses motoru, zamana duyarlı yerli selamlaşma ve kültürel bilgelik katmanı.
- **Çoklu Cihaz Desteği**: Android tablet/mobil uygulaması, web arayüzü ve macOS için isteğe bağlı yerel HUD penceresi.

---

## 📋 Sistem Gereksinimleri

- **İşletim Sistemi**: macOS, Linux veya Windows (WSL önerilir)
- **Python**: Python 3.9 veya daha yeni bir sürüm
- **Opsiyonel (Tam Çevrimdışı Çalışma İçin)**: [Ollama](https://ollama.ai) (`qwen2.5:3b` veya `deepseek-r1:1.5b`)
- **Mobil/Tablet**: Android 8.0 ve üzeri

---

## 🛠️ Adım Adım Kurulum Rehberi (Masaüstü / Sunucu)

### 1. Depoyu Klonlayın
```bash
git clone https://github.com/brienteth/Umay.git
cd Umay
```

### 2. Sanal Ortam Oluşturun ve Bağımlılıkları Yükleyin
```bash
# Sanal ortam oluşturma
python3 -m venv venv

# Sanal ortamı etkinleştirme
# macOS / Linux:
source venv/bin/activate
# Windows:
venv\Scripts\activate

# Bağımlılıkları yükleme
pip install -r requirements.txt
```

### 3. Yapılandırma Dosyasını Hazırlayın
```bash
cp .env.example .env
```
İsteğe bağlı olarak `.env` dosyasını bir metin düzenleyiciyle açıp port veya cüzdan ayarlarınızı özelleştirebilirsiniz.

### 4. Umay Sunucusunu Başlatın
```bash
python3 umay_server.py
```
Sunucu başarıyla başladığında terminalde şu çıktıyı göreceksiniz:
```text
===========================================================================
   UMAY — KUSURSUZ TÜRKÇE & SIFIR-HALÜSİNASYON MOTORU AKTİF
   Sunucu adresi: http://0.0.0.0:8999
===========================================================================
```

---

## 📱 Mobil ve Tablet Kurulumu & Eşleştirme

1. **APK İndirme**: [GitHub Releases](https://github.com/brienteth/Umay/releases/tag/v1.0.0) sayfasından `Umay-Sovereign-Mobile.apk` dosyasını telefonunuza veya tabletinize indirin ve kurun.
2. **Aynı Ağa Bağlanma**: Cihazınızın Umay sunucusuyla aynı Wi-Fi ağında (veya Tailscale VPN ağında) olduğundan emin olun.
3. **Eşleştirme**:
   - Bilgisayarınızın yerel IP adresini (ör. `192.168.1.50`) ve ekranda görünen eşleşme kodunu uygulamaya girin.
   - Eşleşme tamamlandığında tablet ekranınızda gerçek zamanlı akıllı ev cihaz kartları ve sesli asistan arayüzü belirecektir.

---

## 📺 Akıllı TV ve Ev Aletleri Kullanımı

Umay ev ağınızdaki cihazları otomatik tanır:
- *"tv sesini aç"* / *"tv sesini kıs"*: Televizyonun sesini ayarlar ve tablette canlı kartı günceller.
- *"televizyonu kapat"*: Televizyona bekleme modu (Standby) sinyali gönderir.
- *"televizyonu sessize al"*: Sesi tamamen kapatır.
- *"klimayı aç"* / *"salon ışıklarını kapat"*: Akıllı ev aletlerini kontrol eder.

> **İpucu (Philips TV)**: Yerel ağdan doğrudan kontrol için TV ayarlarından **Kablosuz ve Ağlar > Ağ Kontrolü (JointSpace)** özelliğini açık tutmanız önerilir.

---

## 🧩 Kod Yazmadan Yeni Bir Beceri Eklemek

`skills/` dizinine bir `.json` dosyası bırakarak Umay'a anında yeni bir yetenek kazandırabilirsiniz:

```json
{
  "id": "skill-ornek-selam",
  "name": "Özel Karşılama",
  "author": "Topluluk",
  "version": "1.0.0",
  "enabled": true,
  "description": "Kullanıcıya özel karşılama sunar.",
  "triggers": ["selam ver", "merhaba de"],
  "action_type": "reply",
  "response_template": "Merhaba! Umay sistemi senin için hazır ve dinlemede."
}
```
Ayrıntılar için [CONTRIBUTING.md](CONTRIBUTING.md) dosyasını inceleyebilirsiniz.

---

## 🍎 macOS Yerel Bileşenleri (Opsiyonel)

macOS üzerinde Metal hızlandırmalı yüzen HUD penceresi ve kamera vizyonu için yerel ikilikleri derleyebilirsiniz:
```bash
sh native/build_native.sh
```

---

## 📄 Lisans

Bu proje açık kaynaklıdır ve MIT Lisansı kapsamında sunulmaktadır.
