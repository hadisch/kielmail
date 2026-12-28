# KielMail - start in the tray when the user logs in
# (DESIGN.md, section 22, "Beim Anmelden im Tray starten")
#
# The desktop starts every program that has a file in ~/.config/autostart/
# (freedesktop.org "Desktop Application Autostart"). So KielMail writes
# kielmail.desktop there to switch it on and deletes it to switch it off.
# The file itself is the setting: nothing about it is in kielmail.conf.
#
# Usage:
#   autostart::enabled      ;# 1 if KielMail starts when the user logs in
#   autostart::problem      ;# "" or why it cannot be switched on
#   autostart::set_enabled 1 ;# write (1) or delete (0) the file; "" or error text
#   autostart::repair       ;# at start: write the command anew if it is outdated

namespace eval autostart {}

# Path of the autostart file, also under $XDG_CONFIG_HOME
proc autostart::file_path {} {
    set config [file join $::env(HOME) .config]
    if {[info exists ::env(XDG_CONFIG_HOME)] && $::env(XDG_CONFIG_HOME) ne ""} {
        set config $::env(XDG_CONFIG_HOME)
    }
    return [file join $config autostart kielmail.desktop]
}

# Content of the autostart file, or "" if there is none
proc autostart::read_file {} {
    if {[catch {
        set fd [open [file_path] r]
        fconfigure $fd -encoding utf-8
        set text [read $fd]
        close $fd
    }]} {
        return ""
    }
    return $text
}

# 1 if the file exists and the desktop has not switched it off.
# XFCE writes "Hidden=true" into the file when the user switches the
# entry off under "Session and Startup", GNOME a key of its own.
proc autostart::enabled {} {
    if {![file exists [file_path]]} {
        return 0
    }
    set text [read_file]
    return [expr {![regexp -line -nocase {^Hidden\s*=\s*true\s*$} $text]
        && ![regexp -line -nocase {^X-GNOME-Autostart-enabled\s*=\s*false\s*$} $text]}]
}

# 1 if KielMail runs from the Debian package (DESIGN.md, section 22)
proc autostart::from_package {} {
    return [expr {$::root eq "/usr/share/kielmail"}]
}

# Why the autostart cannot be switched on; "" if it can
proc autostart::problem {} {
    # Without a usable tray icon (no tktray, Cinnamon) the same reason
    set problem [tray::problem]
    if {$problem ne ""} {
        return $problem
    }
    # These characters would need special escaping in a .desktop file.
    # tools/install-desktop.sh refuses them as well.
    if {![from_package] && [regexp {["`$\\%|&]} $::root]} {
        return [mc "Not available: the name of the KielMail folder contains special characters."]
    }
    return ""
}

# The line "Exec=..." that the file must contain
proc autostart::exec_line {} {
    if {[from_package]} {
        set program kielmail             ;# /usr/bin/kielmail
    } else {
        set program [file join $::root kielmail.tcl]
        # Quotation marks only where the path needs them
        if {[regexp {[[:space:]'<>~;*?#()]} $program]} {
            set program "\"$program\""
        }
    }
    return "Exec=$program --autostart"
}

# Write (on = 1) or delete (on = 0) the autostart file.
# Returns "" if it worked, otherwise a text for the user.
proc autostart::set_enabled {on} {
    set path [file_path]
    if {!$on} {
        if {[catch {file delete $path} err]} {
            return [mc "The autostart could not be switched off: %s" $err]
        }
        return ""
    }

    # Icon: from the Debian package by name, otherwise from the repository
    if {[from_package]} {
        set icon kielmail
    } else {
        set icon [file join $::root images kielmail-icon-256.png]
    }
    set text "\[Desktop Entry\]\n"
    append text "Type=Application\n"
    append text "Name=KielMail\n"
    # Shown e.g. by XFCE under "Session and Startup", in the user's language
    append text "Comment=[mc "Start KielMail in the tray"]\n"
    append text "[exec_line]\n"
    append text "Icon=$icon\n"
    append text "Terminal=false\n"

    # Temporary file first, so that the file is never half-written
    if {[catch {
        file mkdir [file dirname $path]
        set fd [open $path.tmp w]
        fconfigure $fd -encoding utf-8
        puts -nonewline $fd $text
        close $fd
        file rename -force $path.tmp $path
    } err]} {
        return [mc "The autostart could not be switched on: %s" $err]
    }
    return ""
}

# Called once at start: if the repository has been moved, the command in
# the file points to the old folder. Then the file is written anew,
# without asking. A switched-off file stays as it is.
proc autostart::repair {} {
    if {![enabled] || [problem] ne ""} {
        return
    }
    if {[regexp -line {^Exec=.*$} [read_file] line] && $line eq [exec_line]} {
        return                           ;# everything up to date
    }
    set_enabled 1                        ;# an error only shows at the next start
}
