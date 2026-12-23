#!/usr/bin/env bash
set -euo pipefail

case "$(uname -m)" in
  x86_64) rid=linux-x64 ;;
  aarch64|arm64) rid=linux-arm64 ;;
  *) echo "codews: unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac
if ! command -v apt-get >/dev/null 2>&1; then
  echo "codews: this feature supports Debian and Ubuntu (glibc) containers." >&2
  exit 1
fi

# Self-contained .NET still requires native OS libraries.
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y --no-install-recommends ca-certificates curl jq libicu-dev libssl-dev libgssapi-krb5-2 zlib1g
rm -rf /var/lib/apt/lists/*

asset="codews-$rid"
version="${VERSION:-latest}"
if [ "$version" = latest ]; then
  # Only consider published releases with the binaries for this architecture.
  # Prefer a stable release; fall back to a prerelease when none exists.
  version="$(curl -fsSL --retry 3 'https://api.github.com/repos/Kralizek/VisualStudioCodeWorkspace/releases?per_page=100' |
    jq -er --arg asset "$asset" '
      [.[] | select(.draft == false) |
       select(any(.assets[]; .name == $asset) and any(.assets[]; .name == ($asset + ".sha256")))] |
      ((map(select(.prerelease == false)) | first) // first) | .tag_name')"
fi
version="${version#v}"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "codews: invalid release version: $version" >&2
  exit 1
fi

# The override lets CI exercise the real installer against its unpublished binaries.
base="${CODEWS_RELEASE_DOWNLOAD_BASE:-https://github.com/Kralizek/VisualStudioCodeWorkspace/releases/download}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 "$base/v$version/$asset" -o "$tmp/$asset"
curl -fsSL --retry 3 "$base/v$version/$asset.sha256" -o "$tmp/$asset.sha256"
# Verify exactly the expected executable, not arbitrary paths from the checksum file.
read -r checksum _ < "$tmp/$asset.sha256"
[[ "$checksum" =~ ^[0-9a-fA-F]{64}$ ]]
printf '%s  %s\n' "$checksum" "$tmp/$asset" | sha256sum --check --status
install -m 0755 "$tmp/$asset" /usr/local/bin/codews
echo "Installed codews $version ($rid)"
