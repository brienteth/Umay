# Umay: Sovereign AI & Akıllı Hane Asistanı

Umay, bireysel gizliliği, yerel denetimi ve hane yönetimini odağına alan açık kaynaklı bir yapay zeka asistanıdır.

## Temel Özellikler

- **Akıllı Ev ve TV Yönetimi**: Tablet ve mobil cihazlar üzerinden Wi-Fi ağındaki televizyonları (açma, kapatma, ses kontrolü) ve akıllı ev aletlerini yönetebilme.
- **Modüler Beceri (Skill) Mimarisi**: Python koduna dokunmadan, `skills/*.json` dosyaları aracılığıyla topluluk tarafından kolayca genişletilebilen beceri sistemi.
- **Duygusal Durum & Deneyim Motoru**: Başarılı görevleri ve kullanıcı düzeltmelerini hafızaya kaydeden ve içsel durumunu dinamik güncelleyen tecrübe sistemi.
- **Çoklu Arayüz**: Mobil/tablet eşleşmeli web arayüzü ve yerel ses motoru entegrasyonu.

## Hızlı Başlangıç

1. Gereksinimleri yükleyin:
   ```bash
   pip install -r requirements.txt
   ```
2. Örnek yapılandırmayı hazırlayın:
   ```bash
   cp .env.example .env
   ```
3. Sunucuyu başlatın:
   ```bash
   python umay_server.py
   ```
4. Tarayıcınızda veya tabletinizde `http://<IP_ADRESI>:8999` adresini açarak eşleşmeyi tamamlayın.

## Mobil ve Tablet Kurulumu

Hazır Android APK dosyasını [GitHub Releases](https://github.com/brienteth/Umay/releases) sekmesinden indirebilirsiniz.

## Katkıda Bulunma

Yeni beceriler eklemek veya projeye katkı sunmak için `CONTRIBUTING.md` kılavuzunu inceleyebilirsiniz.

## Lisans

Bu proje açık kaynaklıdır ve MIT Lisansı kapsamında sunulmaktadır.
