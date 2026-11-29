#!/bin/bash
# Umay macOS Native Bilesenlerini Derleme Betigi
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
cd "$DIR"

echo "=== Umay Native Bilesenleri Derleniyor ==="

if command -v swiftc >/dev/null 2>&1; then
    echo "1. umay_hud_window derleniyor..."
    swiftc umay_hud_window.swift -o umay_hud_window -O

    echo "2. umay_vision_cli derleniyor..."
    swiftc umay_vision_cli.swift -o umay_vision_cli -O

    echo "3. umay_acoustic_sentinel derleniyor..."
    swiftc umay_acoustic_sentinel.swift -o umay_acoustic_sentinel -O

    chmod +x umay_hud_window umay_vision_cli umay_acoustic_sentinel
    echo "Tum bilesenler basariyla derlendi!"
else
    echo "Uyari: 'swiftc' bulunamadi. Xcode Command Line Tools kurulu oldugundan emin olun."
    echo "Kurulum: xcode-select --install"
fi
