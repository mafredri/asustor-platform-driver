#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Tests building asustor-platform-driver-dkms_*.deb, publishing it into a
# GPG-signed APT repository, installing it with apt-get, upgrading to a newer
# version, verifying DKMS builds all three modules for every installed kernel
# headers tree under /lib/modules, and purging cleanly.
set -eu

pkg=asustor-platform-driver
deb_pkg=asustor-platform-driver-dkms
ver=$(scripts/version.sh)
# Keep in sync with scripts/build-deb.sh version normalization.
deb_ver=$(printf '%s' "$ver" | sed \
	-e 's/-dirty$/+dirty/' \
	-e 's/^0-g/0~g/' \
	-e 's/-\([0-9][0-9]*\)-g/+\1.g/' \
	-e 's/-/+/g')
upgrade_ver=99.0.0

fail() {
	echo "test-deb.sh: $*" >&2
	dkms status >&2 || true
	for k in $kvers; do
		echo "== /lib/modules/$k" >&2
		ls -la "/lib/modules/$k" "/lib/modules/$k/updates/dkms" >&2 || true
	done
	exit 1
}

kvers=
for kdir in /lib/modules/*/build; do
	[ -d "$kdir" ] && kvers="$kvers $(basename "$(dirname "$kdir")")"
done
[ -n "$kvers" ] || fail "no kernel headers under /lib/modules."

installed() {
	find "/lib/modules/$1/" -name "$2.ko*" | grep -q .
}

tmpdir=$(mktemp -d)
# apt drops privileges to _apt when reading file:// repositories.
chmod 755 "$tmpdir"
keyring="/usr/share/keyrings/asustor-platform-driver-test.gpg"
sources="/etc/apt/sources.list.d/asustor-platform-driver-test.sources"
cleanup() {
	apt-get purge -y "$deb_pkg" >/dev/null 2>&1 || true
	rm -f "$keyring" "$sources"
	rm -rf "$tmpdir"
}
trap cleanup EXIT

export GNUPGHOME="$tmpdir/gnupg"
mkdir -p "$GNUPGHOME" "$tmpdir/debs" "$tmpdir/repo"
chmod 700 "$GNUPGHOME"

gpg --batch --passphrase '' --quick-generate-key \
	"asustor-platform-driver test <test@example.invalid>" rsa2048 sign 1d

# 1. Build current version and publish into a signed APT repo.
scripts/build-deb.sh --output "$tmpdir/debs"
scripts/build-apt-repo.sh --debs "$tmpdir/debs" --output "$tmpdir/repo" \
	--repo-url "file://$tmpdir/repo"

install -m 644 "$tmpdir/repo/asustor-platform-driver.gpg" "$keyring"
cat >"$sources" <<EOF
Types: deb
URIs: file://$tmpdir/repo
Suites: stable
Components: main
Signed-By: $keyring
EOF

# 2. Install from the signed APT repo.
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$deb_pkg"

# Container uname -r is the host kernel, so ensure DKMS builds for every
# installed distro headers tree (dh-dkms builds for /lib/modules/* kernels
# that have headers, and this verifies each one is installed).
for k in $kvers; do
	if ! dkms status -m "$pkg" -v "$deb_ver" -k "$k" | grep -q ': installed'; then
		dkms install -m "$pkg" -v "$deb_ver" -k "$k"
	fi
	for mod in asustor asustor_it87 asustor_gpio_it87; do
		installed "$k" "$mod" || fail "$mod is not installed for $k after apt install."
	done
done
dkms status

# 3. Publish an upgrade version with GitHub-style generated release notes and
# test `apt-get upgrade` plus changelog.gz contents.
cat >"$tmpdir/release-notes.md" <<'EOF'
## What's Changed
* test: add changelog note by @octocat in https://github.com/mafredri/asustor-platform-driver/pull/1

## New Contributors
* @octocat made their first contribution in https://github.com/mafredri/asustor-platform-driver/pull/1

**Full Changelog**: https://github.com/mafredri/asustor-platform-driver/compare/v0.1.0...v99.0.0
EOF

scripts/build-deb.sh --version "$upgrade_ver" --notes-file "$tmpdir/release-notes.md" --output "$tmpdir/debs"
scripts/build-apt-repo.sh --debs "$tmpdir/debs" --output "$tmpdir/repo" \
	--repo-url "file://$tmpdir/repo"

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$deb_pkg"

changelog_gz="/usr/share/doc/$deb_pkg/changelog.gz"
[ -f "$changelog_gz" ] || fail "missing $changelog_gz after upgrade."
zcat "$changelog_gz" | grep -q '\[ What'\''s Changed \]' || fail "changelog.gz missing What's Changed section."
zcat "$changelog_gz" | grep -q '@octocat made their first contribution' || fail "changelog.gz missing New Contributors entry."

[ ! -d "/usr/src/$pkg-$deb_ver" ] || fail "old /usr/src/$pkg-$deb_ver left after upgrade."
for k in $kvers; do
	if ! dkms status -m "$pkg" -v "$upgrade_ver" -k "$k" | grep -q ': installed'; then
		dkms install -m "$pkg" -v "$upgrade_ver" -k "$k"
	fi
	for mod in asustor asustor_it87 asustor_gpio_it87; do
		installed "$k" "$mod" || fail "$mod is not installed for $k after upgrade."
	done
done
dkms status

# 4. Purge and verify everything is removed.
DEBIAN_FRONTEND=noninteractive apt-get purge -y "$deb_pkg"
[ ! -d "/usr/src/$pkg-$upgrade_ver" ] || fail "/usr/src/$pkg-$upgrade_ver left after purge."
if ls "/var/lib/dkms/$pkg"/*/source >/dev/null 2>&1; then
	fail "$pkg is still registered in DKMS after purge."
fi
for k in $kvers; do
	for mod in asustor asustor_it87 asustor_gpio_it87; do
		if installed "$k" "$mod"; then
			fail "$mod left installed for $k after purge."
		fi
	done
done

echo "test-deb.sh: OK"
