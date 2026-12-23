#!/bin/zsh
# Compila la app, la copia a /Applications y la abre.
set -e
cd ${0:A:h}
./build.sh
rm -rf "/Applications/PKG Extractor.app"
ditto "build/PKG Extractor.app" "/Applications/PKG Extractor.app"
open "/Applications/PKG Extractor.app"
