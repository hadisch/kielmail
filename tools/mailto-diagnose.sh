#!/bin/sh
# KielMail - collect why KielMail cannot be set as default mail program.
#
# Only reads, changes no setting and sends nothing. The result is a small
# text file in the home folder. It holds file paths and the desktop name,
# but no passwords and no mail.
#
# Usage: sh tools/mailto-diagnose.sh

out="$HOME/kielmail-diagnose.txt"
scheme="x-scheme-handler/mailto"

# The same folders xdg-mime searches for menu entries
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
data_dirs="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
config_dirs="${XDG_CONFIG_DIRS:-/etc/xdg}"

{
    echo "Desktop: ${XDG_CURRENT_DESKTOP:-(leer)} / Sitzung: ${DESKTOP_SESSION:-(leer)}"
    echo "xdg-mime: $(command -v xdg-mime || echo fehlt)"
    echo "Standard: $(xdg-mime query default "$scheme" 2>&1)"

    # Every menu entry of KielMail, with the program it starts
    echo "--- Menüeinträge"
    old_ifs=$IFS
    IFS=:
    for dir in $data_home $data_dirs; do
        IFS=$old_ifs
        file="$dir/applications/kielmail.desktop"
        [ -f "$file" ] || continue
        echo "$file"
        grep -E '^(Exec|TryExec|MimeType)=' "$file"
        program=$(sed -n 's/^Exec="\{0,1\}\([^" ]*\).*/\1/p' "$file" | head -n 1)
        ls -lL "$program" 2>&1
        echo "gefunden als: $(command -v "$program" || echo 'nicht ausführbar oder fehlt')"
    done
    IFS=$old_ifs

    # Every file that assigns a program to mailto: links
    echo "--- Zuordnungen"
    IFS=:
    for dir in $config_home $config_dirs $data_home/applications; do
        IFS=$old_ifs
        for file in "$dir"/*mimeapps.list; do
            [ -f "$file" ] || continue
            ls -l "$file"
            grep -H "$scheme" "$file"
        done
    done
    IFS=$old_ifs

    # How xdg-mime arrives at its answer
    echo "--- Ablauf von xdg-mime"
    XDG_UTILS_DEBUG_LEVEL=3 xdg-mime query default "$scheme" 2>&1
} > "$out" 2>&1

echo "Fertig: $out"
