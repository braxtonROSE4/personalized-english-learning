#!/bin/zsh
set -e
umask 077
cd "${0:A:h}/.."
[[ -f ios/Generated/library.json ]] || python3 -B ios/Tools/prepare.py
target="$HOME/Downloads/EnglishPractice-$(date +%Y%m%d-%H%M%S).json"
python3 -B ios/Tools/export_study.py "$target"
open -R "$target"
