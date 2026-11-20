# KielMail - font for the mail text (DESIGN.md, sections 6 and 22)
#
# Tk reads the list of available fonts only once, when it is loaded.
# So the font must be checked and installed BEFORE "package require Tk":
#
#   fonts::install_if_missing <fonts-dir>   ;# before Tk is loaded
#   package require Tk
#   fonts::setup                            ;# after Tk: creates "mailfont"

namespace eval fonts {
    variable family  "Courier Prime"   ;# font we ship in fonts/
    variable fallbacks {"IBM Plex Mono"} ;# used if it is not available
    variable size 12                   ;# point size of the mail text
    variable installed_now 0           ;# 1 = copied by us during this start
}

# Is the font known to fontconfig (system-wide or for this user)?
proc fonts::is_installed {} {
    variable family
    # fc-list prints one line per matching font file, nothing if none
    if {[catch {exec fc-list $family} out]} {
        return 0                       ;# fc-list failed: treat as missing
    }
    return [expr {[string trim $out] ne ""}]
}

# Copy the shipped font files to ~/.local/share/fonts/kielmail/
# and update the fontconfig cache for that folder.
proc fonts::install_if_missing {fontsdir} {
    variable installed_now
    global env

    # Without fontconfig we can neither check nor install
    if {[auto_execok fc-list] eq "" || [auto_execok fc-cache] eq ""} {
        return
    }
    if {[is_installed]} {
        return                         ;# nothing to do
    }

    set target [file join $env(HOME) .local share fonts kielmail]
    # Copy the font files; on any error simply use the fallback font
    if {[catch {
        file mkdir $target
        foreach f [glob -directory $fontsdir *.ttf] {
            file copy -force $f $target
        }
        # Copy the licence along with the fonts (required by the OFL)
        file copy -force [file join $fontsdir OFL.txt] $target
        # Only this folder has to be scanned, so this is fast
        exec fc-cache $target
    }]} {
        return
    }
    set installed_now 1
}

# Choose the mail font and create the named font "mailfont".
# Must be called after "package require Tk".
proc fonts::setup {} {
    variable family
    variable fallbacks
    variable size
    variable installed_now

    set available [font families]
    set chosen ""
    # First available family: Courier Prime, then the fallbacks
    foreach f [concat [list $family] $fallbacks] {
        if {$f in $available} {
            set chosen $f
            break
        }
    }
    # Nothing found: Tk's standard fixed-width font
    if {$chosen eq ""} {
        set chosen [font actual TkFixedFont -family]
    }
    # Size from the settings (View -> Larger / smaller text), 8 to 24 points
    set saved [settings::get general mail_font_size $size]
    if {[string is integer -strict $saved] && $saved >= 8 && $saved <= 24} {
        set size $saved
    }
    font create mailfont -family $chosen -size $size

    # Installed during this start, but Tk did not see it yet
    if {$installed_now && $chosen ne $family} {
        tk_messageBox -icon info -title [mc "Font installed"] \
            -message [mc "The font %s has been installed. It will be used after a restart of KielMail." $family]
    }
}
