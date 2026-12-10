#!/bin/bash
# Removes Tab Discarder and its files. Remove the extension from chrome://extensions yourself.
set -euo pipefail
pkill -x TabDiscarder || true
rm -rf "$HOME/Applications/Tab Discarder.app" "$HOME/Library/Application Support/TabDiscarder"
echo "Tab Discarder removed. Also remove \"Tab Discarder Bridge\" in chrome://extensions."
