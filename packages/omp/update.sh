#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

echo "Fetching latest oh-my-pi release info..."
tag=$(curl -sfL -o /dev/null -w "%{url_effective}" https://github.com/can1357/oh-my-pi/releases/latest | sed 's|.*/tag/||')
if [ -z "$tag" ] || [[ "$tag" == */* ]]; then
  echo "Error: failed to resolve latest oh-my-pi release tag" >&2
  exit 1
fi
version="${tag#v}"
sums=$(curl -sfL "https://github.com/can1357/oh-my-pi/releases/download/${tag}/SHA256SUMS.txt")

hex_hash=$(echo "$sums" | grep -E '[0-9a-f]{64}[ \t]+omp-linux-x64' | awk '{print $1}')
if [ -z "$hex_hash" ]; then
  echo "Error: omp-linux-x64 not found in SHA256SUMS.txt" >&2
  exit 1
fi

sri_hash=$(nix hash to-sri --type sha256 "$hex_hash")

cat > pin.json <<EOF
{
  "version": "$version",
  "hash": "$sri_hash"
}
EOF

echo "Successfully updated omp pin to $version ($sri_hash)"
