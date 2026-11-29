@echo off
chcp 65001 >nul
title Umay Sovereign AI Başlatıcı

echo ======================================================
echo           🌸 UMAY SOVEREIGN AI BAŞLATILIYOR           
echo ======================================================

where python >nul 2>nul
if %errorlevel% neq 0 (
    echo [HATA] Python bulunamadi!
    echo Lutfen https://www.python.org/downloads adresinden Python yukleyin.
    pause
    exit /b 1
)

if not exist "venv" (
    echo [*] Ilk kurulum: Sanal ortam olusturuluyor...
    python -m venv venv
)

call venv\Scripts\activate.bat

echo [*] Gerekli kutuphaneler yukleniyor...
pip install --quiet --upgrade pip
pip install --quiet -r requirements.txt

if not exist ".env" (
    copy .env.example .env >nul
)

echo.
echo ======================================================
echo [OK] UMAY CALISIYOR!
echo Tarayicidan veya Telefondan baglanin:
echo http://localhost:8999
echo ======================================================
echo.

python umay_server.py
pause
