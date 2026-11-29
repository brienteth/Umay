# Umay Projesine Katkıda Bulunma Rehberi

Umay açık kaynaklı bir topluluk projesidir. Katkılarınız için teşekkür ederiz!

## 1. Kod Yazmadan Yeni Bir Beceri (Skill) Eklemek

`skills/` dizinine yeni bir `.json` dosyası ekleyerek sisteme anında yeni bir yetenek kazandırabilirsiniz.

Örnek Şablon (`skills/ornek_beceri.json`):

```json
{
  "id": "skill-ornek-id",
  "name": "Beceri Başlığı",
  "author": "Yazar Adı",
  "version": "1.0.0",
  "enabled": true,
  "description": "Becerinin yaptığı işin açıklaması",
  "triggers": [
    "tetikleyici cümle 1",
    "tetikleyici cümle 2"
  ],
  "action_type": "reply",
  "response_template": "Umay'ın vereceği cevap metni"
}
```

## 2. Akıllı Ev ve Donanım Entegrasyonları

Yeni bir akıllı ev cihazı veya protokolü (Zigbee, MQTT, Home Assistant, Tasmota vb.) eklemek için `umay_skills_engine.py` altındaki `RealWifiSmartHomeController` sınıfını geliştirebilirsiniz.

## 3. Katkı Süreci

1. Bu depoyu fork edin.
2. Yeni bir özellik dalı oluşturun (`git checkout -b ozellik/yeni-beceri`).
3. Değişikliklerinizi commit edin (`git commit -m 'Yeni beceri eklendi'`).
4. Dalınıza push yapın (`git push origin ozellik/yeni-beceri`).
5. Bir Pull Request açın.
