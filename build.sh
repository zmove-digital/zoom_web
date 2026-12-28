#!/usr/bin/env bash
set -e

echo "Instalando Flutter..."

git clone https://github.com/flutter/flutter.git \
  --depth 1 -b stable "$HOME/flutter"

export PATH="$HOME/flutter/bin:$PATH"

echo "Verificando Flutter..."
flutter --version

echo "Baixando dependências..."
flutter pub get

echo "Compilando aplicação web..."
flutter build web --release

echo "Build concluído!"