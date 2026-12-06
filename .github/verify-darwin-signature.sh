#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

# Beta and both Twilight variants use Zen's Developer ID artifacts.
# The pinned mirror must preserve the official artifact bytes.
# See Apple TN3127 for the Developer ID certificate requirements.
requirement='anchor apple generic
    and identifier "app.zen-browser.zen"
    and certificate 1[field.1.2.840.113635.100.6.2.6] exists
    and certificate leaf[field.1.2.840.113635.100.6.1.13] exists
    and certificate leaf[subject.OU] = "9V5K9TP787"'

for package in "$@"; do
    pkg=$(nix build --no-link --print-out-paths ".#${package}")
    name=$(nix eval --raw ".#${package}.applicationName")
    app="${pkg}/Applications/${name}.app"

    /usr/bin/codesign --verify --deep --strict --all-architectures "${app}"

    /usr/bin/codesign --verify --strict --all-architectures -R="${requirement}" "${app}"
done
