#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Builds a GPG-signed static APT repository (suitable for GitHub Pages) from
# a directory of .deb packages.
#
# Usage: scripts/build-apt-repo.sh --debs DIR --output DIR [--repo-url URL]
#
# Environment:
#   APT_GPG_KEY_ID      GPG key ID or fingerprint to sign with (default: first
#                       secret key in the active keyring).
#   APT_GPG_PASSPHRASE  Optional passphrase for the signing key.
set -eu

debs_dir=
out_dir=
repo_url="https://mafredri.github.io/asustor-platform-driver"

while [ $# -gt 0 ]; do
	case "$1" in
	--debs)
		debs_dir=$2
		shift 2
		;;
	--output)
		out_dir=$2
		shift 2
		;;
	--repo-url)
		repo_url=${2%/}
		shift 2
		;;
	*)
		echo "Usage: $0 --debs DIR --output DIR [--repo-url URL]" >&2
		exit 1
		;;
	esac
done

if [ -z "$debs_dir" ] || [ -z "$out_dir" ]; then
	echo "Usage: $0 --debs DIR --output DIR [--repo-url URL]" >&2
	exit 1
fi

debs_dir=$(cd "$debs_dir" && pwd)
if ! ls "$debs_dir"/*.deb >/dev/null 2>&1; then
	echo "build-apt-repo.sh: no .deb files found in $debs_dir" >&2
	exit 1
fi

key_id=${APT_GPG_KEY_ID:-}
if [ -z "$key_id" ]; then
	key_id=$(gpg --list-secret-keys --with-colons | awk -F: '$1 == "fpr" { print $10; exit }')
fi
if [ -z "$key_id" ]; then
	echo "build-apt-repo.sh: no GPG secret key found in keyring" >&2
	exit 1
fi

gpg_sign() {
	if [ -n "${APT_GPG_PASSPHRASE:-}" ]; then
		printf '%s' "$APT_GPG_PASSPHRASE" | gpg --batch --yes --pinentry-mode loopback \
			--passphrase-fd 0 --digest-algo SHA256 -u "$key_id" "$@"
	else
		gpg --batch --yes --pinentry-mode loopback --digest-algo SHA256 -u "$key_id" "$@"
	fi
}

rm -rf "$out_dir"
mkdir -p "$out_dir/pool/main" \
	"$out_dir/dists/stable/main/binary-all" \
	"$out_dir/dists/stable/main/binary-amd64"

cp "$debs_dir"/*.deb "$out_dir/pool/main/"

(
	cd "$out_dir"
	dpkg-scanpackages --multiversion pool/main >dists/stable/main/binary-all/Packages
	gzip -9 -n -k -f dists/stable/main/binary-all/Packages

	: >dists/stable/main/binary-amd64/Packages
	gzip -9 -n -k -f dists/stable/main/binary-amd64/Packages

	apt-ftparchive \
		-o APT::FTPArchive::Release::Origin="asustor-platform-driver" \
		-o APT::FTPArchive::Release::Label="asustor-platform-driver" \
		-o APT::FTPArchive::Release::Suite="stable" \
		-o APT::FTPArchive::Release::Codename="stable" \
		-o APT::FTPArchive::Release::Architectures="amd64 all" \
		-o APT::FTPArchive::Release::Components="main" \
		-o APT::FTPArchive::Release::Description="DKMS kernel modules for ASUSTOR NAS hardware" \
		release dists/stable >dists/stable/Release
)

gpg_sign --armor --detach-sign --output "$out_dir/dists/stable/Release.gpg" "$out_dir/dists/stable/Release"
gpg_sign --clearsign --output "$out_dir/dists/stable/InRelease" "$out_dir/dists/stable/Release"
gpg --batch --yes --export "$key_id" >"$out_dir/asustor-platform-driver.gpg"

touch "$out_dir/.nojekyll"

cat >"$out_dir/index.html" <<HTML
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>asustor-platform-driver APT repository</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 48rem; margin: 2rem auto; padding: 0 1rem; line-height: 1.5; }
    pre { background: #f4f4f4; padding: 1rem; overflow-x: auto; border-radius: 6px; }
  </style>
</head>
<body>
  <h1>asustor-platform-driver APT repository</h1>
  <p>DKMS Debian package (<code>asustor-platform-driver-dkms</code>) for all supported ASUSTOR NAS models.</p>
  <h2>Setup</h2>
  <pre>curl -fsSL ${repo_url}/asustor-platform-driver.gpg \\
  | sudo tee /usr/share/keyrings/asustor-platform-driver.gpg &gt;/dev/null

sudo tee /etc/apt/sources.list.d/asustor-platform-driver.sources &lt;&lt;'EOF'
Types: deb
URIs: ${repo_url}
Suites: stable
Components: main
Signed-By: /usr/share/keyrings/asustor-platform-driver.gpg
EOF

sudo apt update
sudo apt install asustor-platform-driver-dkms</pre>
</body>
</html>
HTML
