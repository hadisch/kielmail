#!/bin/sh
# KielMail - add KielMail to the application menu (DESIGN.md, section 22)
#
# A .desktop file needs absolute paths, and the repository can be anywhere.
# So this script takes kielmail.desktop, puts in the real folder and writes
# the result to ~/.local/share/applications/. It changes nothing else.
#
# Usage: sh tools/install-desktop.sh

# Stop at the first error
set -e

# The folder of the repository: one level above this script
root=$(dirname "$(dirname "$(readlink -f "$0")")")

# These characters would need special quoting in a .desktop file
case "$root" in
    *[\"\`\$\\%\|\&]*)
        echo "Der Ordner enthält Sonderzeichen, die hier nicht gehen: $root" >&2
        exit 1
        ;;
esac

# Quotation marks in "Exec" only where the path needs them: xdg-mime does
# not understand them and would then ignore KielMail as default program
program="$root/kielmail.tcl"
case "$root" in
    *[[:space:]\'\<\>~\;\*\?\#\(\)]*)
        program="\"$program\""
        ;;
esac

folder="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
target="$folder/kielmail.desktop"
mkdir -p "$folder"

# An existing entry is kept as a backup, never just overwritten
if [ -e "$target" ]; then
    cp "$target" "$target.bak"
    echo "Bisheriger Eintrag gesichert: $target.bak"
fi

# Write to a temporary file first, so that the entry is never half-written
sed -e "s|@EXEC@|$program|" -e "s|@ROOT@|$root|g" "$root/kielmail.desktop" > "$target.tmp"
mv "$target.tmp" "$target"

# Not every desktop has this tool, and it is not needed for the entry to work
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$folder" >/dev/null 2>&1 || true
fi

echo "KielMail ist jetzt im Anwendungsmenü: $target"
