#!/usr/bin/env bash
# ==============================================================================
# Umay Sovereign AI - Tek Tıkla Kolay Başlatıcı (macOS / Linux)
# Hiçbir teknik bilgi gerektirmeden sanal ortamı kurar, bağımlılıkları yükler ve başlatır.
# ==============================================================================

set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
cd "$DIR"

echo "======================================================"
echo "          🌸 UMAY SOVEREIGN AI BAŞLATILIYOR           "
echo "======================================================"

# 1. Python kontrolü
if command -v python3 >/dev/null 2>&1; then
    PY_BIN="python3"
elif command -v python >/dev/null 2>&1; then
    PY_BIN="python"
else
    echo "❌ HATA: Bilgisayarınızda Python bulunamadı!"
    echo "Lütfen https://www.python.org/downloads adresinden Python yükleyin."
    exit 1
fi

# 2. Otomatik sanal ortam (venv) kurulumu
if [ ! -d "venv" ]; then
    echo "📦 İlk kurulum: Sanal ortam hazırlanıyor..."
    $PY_BIN -m venv venv
fi

# 3. Ortamı etkinleştir
source venv/bin/activate

# 4. Gerekli paketleri kontrol et / yükle
echo "🔄 Gerekli paketler kontrol ediliyor..."
pip install --quiet --upgrade pip
pip install --quiet -r requirements.txt

# 5. Ayar dosyası oluştur
if [ ! -f ".env" ]; then
    cp .env.example .env
fi

# 6. Yerel IP adresini bul
LOCAL_IP="127.0.0.1"
if command -v ipconfig >/dev/null 2>&1; then
    # macOS
    LOCAL_IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo "127.0.0.1")
elif command -v hostname >/dev/null 2>&1; then
    # Linux
    LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "127.0.0.1")
fi

echo ""
echo "✅ KURULUM TAMAMLANDI! UMAY ÇALIŞIYOR."
echo "------------------------------------------------------"
echo "📱 Tablet veya Telefondan Bağlanmak İçin:"
echo "   Adres : http://${LOCAL_IP}:8999"
echo "   Kod   : UMAY-2026"
echo "------------------------------------------------------"
echo "💻 Bilgisayarınızdan izlemek için:"
echo "   http://127.0.0.1:8999"
echo "======================================================"
echo ""

# Sunucuyu çalıştır
exec python3 umay_server.py
