#!/usr/bin/env bash
# Corre DENTRO del emulador ya levantado (android-emulator-runner). Un solo comando porque el runner ejecuta cada linea del script por separado.
# Env: APK_A (release firmado con la llave de prueba) y APK_B (el mismo con la depuracion web prendida). La version sale de version.json.
set -u
cd "$(dirname "$0")/../.."
export VERSION=$(node -p "require('./capacitor-mi/version.json').version") BUILD=$(node -p "require('./capacitor-mi/version.json').build")
export APK_A="${APK_A:-apk/prueba-firmada.apk}" APK_B="${APK_B:-apk/prueba-cdp.apk}" APK_C="${APK_C:-apk/prueba-sin-firebase.apk}"
mkdir -p cap
node capacitor-mi/ci/medir-release.mjs 2>&1 | tee cap/salida.txt
