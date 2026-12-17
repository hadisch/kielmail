#!/bin/sh
# KielMail - build a Debian package from a release tag (DESIGN.md, section 22)
#
# The package contains only what KielMail needs to run: kielmail.tcl, lib/,
# msgs/, images/ and data/. The font goes to the system font folder,
# a small start script to /usr/bin, plus menu entry, icons and licences.
# tools/, tests/ and the documentation for developers are left out.
#
# Usage: sh tools/build-deb.sh [tag [revision]]
#        Without a tag the newest tag is used (e.g. v0.17.3).
#        The revision counts changes to the package only, not to KielMail
#        (default 1). It starts at 1 again for every new KielMail version.
#        The package is written to dist/kielmail_<version>-<revision>_all.deb.

# Stop at the first error
set -e

# The folder of the repository: one level above this script
repo=$(dirname "$(dirname "$(readlink -f "$0")")")
cd "$repo"

# Which release: given as argument, otherwise the newest tag
tag=${1:-$(git describe --tags --abbrev=0)}
version=${tag#v}
# Version of the package: KielMail version plus revision, e.g. 0.17.3-1
debversion="$version-${2:-1}"

# Package files belong to root and have fixed permissions, whatever the
# umask of the person building it is
umask 022

# Work in a temporary folder that is removed at the end, even after errors
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src="$work/src"
pkg="$work/pkg"
mkdir -p "$src" "$pkg"

# --- Exactly the files of the release, not the working copy --------------------

git archive "$tag" | tar -x -C "$src"

# The version in kielmail.tcl must match the tag, or the package lies
if ! grep -q "^set version $version\$" "$src/kielmail.tcl"; then
    echo "Version in kielmail.tcl passt nicht zum Tag $tag" >&2
    exit 1
fi

# --- Program files ----------------------------------------------------------------

app="$pkg/usr/share/kielmail"
mkdir -p "$app"
cp "$src/kielmail.tcl" "$app/"
cp -r "$src/lib" "$src/msgs" "$src/images" "$src/data" "$app/"
# The licence of the icons is in the copyright file
rm "$app/images/LICENSE-tabler-icons.txt"

# Start script: a symbolic link would not work, because kielmail.tcl finds
# its other files through its own path. tclsh8.6, because KielMail is
# written for Tcl/Tk 8.6 and "tclsh" could one day be Tcl 9.
mkdir -p "$pkg/usr/bin"
cat > "$pkg/usr/bin/kielmail" <<'EOF'
#!/bin/sh
# Start KielMail (installed by the Debian package)
exec tclsh8.6 /usr/share/kielmail/kielmail.tcl "$@"
EOF

# --- Font: Courier Prime system-wide --------------------------------------------
# Debian's own package fonts-courier-prime gives every style the same
# weight, so normal text would be bold. Hence our own copy. fontconfig
# notices new files in /usr/share/fonts by itself (dpkg trigger).

fonts="$pkg/usr/share/fonts/truetype/kielmail"
mkdir -p "$fonts"
cp "$src"/fonts/*.ttf "$fonts/"

# --- Menu entry and icons ---------------------------------------------------------

mkdir -p "$pkg/usr/share/applications"
# Fill in the template: program from the PATH, icon from the icon theme
sed -e "s|^TryExec=.*|TryExec=kielmail|" \
    -e "s|^Exec=@EXEC@|Exec=kielmail|" \
    -e "s|^Icon=.*|Icon=kielmail|" \
    "$src/kielmail.desktop" > "$pkg/usr/share/applications/kielmail.desktop"

for size in 48 256; do
    icons="$pkg/usr/share/icons/hicolor/${size}x$size/apps"
    mkdir -p "$icons"
    cp "$src/images/kielmail-icon-$size.png" "$icons/kielmail.png"
done

# --- Documentation: copyright and changelog ---------------------------------------

doc="$pkg/usr/share/doc/kielmail"
mkdir -p "$doc"

# A licence text inside the copyright file: each line indented by one
# space, empty lines become " ." (Debian copyright format)
indent() {
    sed -e 's/[[:space:]]*$//' -e 's/^$/./' -e 's/^/ /' "$1"
}

{
    echo "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/"
    echo "Upstream-Name: KielMail"
    echo "Source: https://github.com/hadisch/kielmail"
    echo
    echo "Files: *"
    echo "Copyright: 2026 Hans-Dieter Schlabritz"
    echo "License: GPL-2"
    echo " On Debian systems the full text of the GNU General Public License"
    echo " version 2 is in /usr/share/common-licenses/GPL-2."
    echo
    echo "Files: usr/share/fonts/truetype/kielmail/*"
    echo "Copyright: 2015 The Courier Prime Project Authors"
    echo "License: OFL-1.1"
    indent "$src/fonts/OFL.txt"
    echo
    echo "Files: usr/share/kielmail/images/*"
    echo "Copyright: 2020-2026 Paweł Kuna (Tabler Icons)"
    echo "License: Expat"
    indent "$src/images/LICENSE-tabler-icons.txt"
} > "$doc/copyright"

# Date of the release, in the format Debian expects
date=$(LC_ALL=C git log -1 --format=%aD "$tag")
cat > "$work/changelog" <<EOF
kielmail ($debversion) unstable; urgency=medium

  * KielMail $version, see the Git history for the changes.

 -- Hans-Dieter Schlabritz <hadisch@zavb.de>  $date
EOF
gzip -9n -c "$work/changelog" > "$doc/changelog.Debian.gz"

# --- Permissions --------------------------------------------------------------------

find "$pkg" -type d -exec chmod 755 {} +
find "$pkg" -type f -exec chmod 644 {} +
chmod 755 "$pkg/usr/bin/kielmail" "$app/kielmail.tcl"

# --- Control file -------------------------------------------------------------------

mkdir -p "$pkg/DEBIAN"
# All tools are "Depends", also the optional ones: some systems (e.g. MX
# Linux) do not install "Recommends", and then half of KielMail is missing
# Size of the installed files in KiB
size=$(du -sk --exclude=DEBIAN "$pkg" | cut -f1)
cat > "$pkg/DEBIAN/control" <<EOF
Package: kielmail
Version: $debversion
Architecture: all
Maintainer: Hans-Dieter Schlabritz <hadisch@zavb.de>
Installed-Size: $size
Depends: tcl8.6, tk8.6, fontconfig, isync (>= 1.5), msmtp, mblaze, libsecret-tools, notmuch, khard, vdirsyncer, w3m, gnupg, xdg-utils, curl, tk-tktray, procps
Section: mail
Priority: optional
Homepage: https://github.com/hadisch/kielmail
Description: simple mail client written in Tcl/Tk
 KielMail brings existing tools together under one window instead of
 rebuilding them: isync fetches the mail, msmtp sends it, mblaze reads
 it, notmuch searches it. Contacts come from khard and vdirsyncer
 (CardDAV), signing and encryption from GnuPG, passwords stay in the
 keyring via secret-tool.
EOF

# --- Build ------------------------------------------------------------------------

mkdir -p "$repo/dist"
deb="$repo/dist/kielmail_${debversion}_all.deb"
dpkg-deb --root-owner-group -Zxz --build "$pkg" "$deb"
echo "Paket gebaut: $deb"
