#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Builds asustor-platform-driver-dkms_<version>_all.deb into the output
# directory (default: current directory). The version comes from
# scripts/version.sh unless overridden with --version.
#
# Usage: scripts/build-deb.sh [--version VERSION] [--output DIR] [--notes-file FILE]
set -eu

repo_root=$(cd "$(dirname "$0")/.." && pwd)
out_dir=$(pwd)
version=
notes_file=

while [ $# -gt 0 ]; do
	case "$1" in
	--version)
		version=$2
		shift 2
		;;
	--output)
		out_dir=$2
		shift 2
		;;
	--notes-file)
		notes_file=$2
		shift 2
		;;
	*)
		echo "Usage: $0 [--version VERSION] [--output DIR] [--notes-file FILE]" >&2
		exit 1
		;;
	esac
done

if [ -z "$version" ]; then
	version=$("$repo_root/scripts/version.sh")
fi

# Convert git-describe versions into valid native Debian versions (no hyphens):
#   X.Y.Z           -> X.Y.Z
#   X.Y.Z-N-gHASH   -> X.Y.Z+N.gHASH
#   0-gHASH         -> 0~gHASH
#   ...-dirty       -> ...+dirty
deb_version=$(printf '%s' "$version" | sed \
	-e 's/-dirty$/+dirty/' \
	-e 's/^0-g/0~g/' \
	-e 's/-\([0-9][0-9]*\)-g/+\1.g/' \
	-e 's/-/+/g')

mkdir -p "$out_dir"
out_dir=$(cd "$out_dir" && pwd)

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

src_dir="$tmpdir/asustor-platform-driver-$deb_version"
mkdir -p "$src_dir"

cp -R "$repo_root/debian" "$src_dir/debian"
cp "$repo_root/Kbuild" "$repo_root/README.md" "$src_dir/"
for f in "$repo_root"/*.c; do
	case "$f" in
	*.mod.c) continue ;;
	esac
	cp "$f" "$src_dir/"
done

sed "s/^PACKAGE_VERSION=.*/PACKAGE_VERSION=\"$deb_version\"/" \
	"$repo_root/dkms.conf" >"$src_dir/dkms.conf"

# Ensure non-executable debhelper config files (e.g. on Windows/WSL mounts).
find "$src_dir/debian" -type f -exec chmod 644 {} +
chmod 755 "$src_dir/debian/rules"

format_notes() {
	awk '
	{
		sub(/\r$/, "")
		if ($0 ~ /^[[:space:]]*$/) {
			blank = 1
			next
		}
		if (started && blank) {
			print ""
		}
		started = 1
		blank = 0
		if ($0 ~ /^#+[[:space:]]+/) {
			sub(/^#+[[:space:]]+/, "")
			printf "  [ %s ]\n", $0
		} else if ($0 ~ /^[*-][[:space:]]+/) {
			sub(/^[*-][[:space:]]+/, "")
			printf "  * %s\n", $0
		} else if ($0 ~ /^[[:space:]]+/) {
			sub(/^[[:space:]]+/, "")
			printf "    %s\n", $0
		} else {
			gsub(/\*\*/, "")
			printf "  * %s\n", $0
		}
	}
	'
}

changelog_body=
if [ -n "$notes_file" ] && [ -s "$notes_file" ]; then
	changelog_body=$(format_notes <"$notes_file")
elif [ "$(git -C "$repo_root" rev-parse --show-toplevel 2>/dev/null || true)" = "$repo_root" ]; then
	prev_tag=$(git -C "$repo_root" describe --tags --abbrev=0 \
		--match 'v[0-9]*' --exclude 'v*[!0-9.]*' HEAD^ 2>/dev/null || true)
	if [ -n "$prev_tag" ]; then
		range="$prev_tag..HEAD"
	else
		range="HEAD"
	fi
	changelog_body=$(git -C "$repo_root" log "$range" --no-merges --max-count=50 \
		--pretty=format:'  * %s (%an)' 2>/dev/null || true)
fi

if [ -z "$changelog_body" ]; then
	changelog_body="  * Release $version."
fi

date_rfc2822=$(date -u -R)
{
	printf 'asustor-platform-driver (%s) stable; urgency=medium\n\n' "$deb_version"
	printf '%s\n\n' "$changelog_body"
	printf ' -- Mathias Fredriksson <mafredri@gmail.com>  %s\n' "$date_rfc2822"
} >"$src_dir/debian/changelog"

(
	cd "$src_dir"
	dpkg-buildpackage -us -uc -b
)

deb_file="$tmpdir/asustor-platform-driver-dkms_${deb_version}_all.deb"
cp "$deb_file" "$out_dir/"
echo "$out_dir/$(basename "$deb_file")"
