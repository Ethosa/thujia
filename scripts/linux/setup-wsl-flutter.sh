#!/usr/bin/env bash
set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
if [[ ! -x "$HOME/flutter/bin/flutter" ]]; then
  echo "Cloning Flutter 3.44.1 into $HOME/flutter ..."
  git clone --depth 1 --branch 3.44.1 https://github.com/flutter/flutter.git "$HOME/flutter"
fi
export PATH="$HOME/flutter/bin:$PATH"
echo "Using $(command -v flutter)"
flutter --version
flutter precache --linux
echo "Flutter Linux SDK ready."
