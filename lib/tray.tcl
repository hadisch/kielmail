# KielMail - icon in the system tray, only when started with -m
# (DESIGN.md, section 22, "Start im Tray")
#
# Tk 8.6 cannot show a tray icon by itself; the Tk extension tktray
# does it. Without tktray (and on Cinnamon, see tray::cinnamon_bug)
# KielMail simply starts with a visible window.
#
# Usage:
#   tray::wanted $argv      ;# 1 if started with -m, --minimized or --autostart
#   tray::start 3000        ;# icon in the tray; 0 if tray::problem says no
#   tray::wait_time $argv   ;# how long to wait for a tray, in ms
#   tray::mark_new 1        ;# envelope with dot: unread mails in an inbox
#   tray::problem           ;# why there can be no icon; "" if there can

namespace eval tray {}

# Was KielMail started with -m or --minimized? --autostart (when the
# user logs in, lib/autostart.tcl) means the same.
proc tray::wanted {arguments} {
    return [expr {"-m" in $arguments || "--minimized" in $arguments
        || "--autostart" in $arguments}]
}

# How long to wait for a tray, in milliseconds. When the user logs in,
# the panel with the tray often starts after KielMail: then 20 seconds.
proc tray::wait_time {arguments} {
    if {"--autostart" in $arguments} {
        return 20000
    }
    return 3000
}

# Put the icon into the tray. The main window stays hidden; closing it
# from now on only hides it. Returns 0 if there can be no icon
# (tktray missing, Cinnamon: see tray::problem).
# wait: milliseconds until KielMail looks whether the icon found a tray.
proc tray::start {wait} {
    if {[problem] ne ""} {
        return 0                         ;# no tktray, or Cinnamon (see below)
    }
    package require tktray

    # Envelope without and with dot, always light (no light/dark version)
    image create photo img::tray -file [file join $::root images tray.png]
    image create photo img::tray-new -file [file join $::root images tray-new.png]

    tktray::icon .tray -image img::tray
    # The left column has counted before the icon existed: dot now
    foldertree::account_counts
    # Left click: show the main window. Right click: small menu.
    bind .tray <Button-1> tray::show
    bind .tray <Button-3> {tray::popup %X %Y}

    # Closing the main window only hides it, KielMail keeps running
    wm protocol . WM_DELETE_WINDOW tray::hide

    # No tray on this desktop? Then the icon would be invisible and so
    # would KielMail. Look after a while whether the icon found a tray;
    # tktray docks by itself as soon as a tray appears.
    after $wait tray::check_docked
    return 1
}

# Why KielMail cannot put an icon into the tray; "" if it can.
# Also used for the autostart switch in the settings.
proc tray::problem {} {
    if {![syscheck::have tktray]} {
        return [mc "Not available: the Tk extension tktray is not installed."]
    }
    if {[cinnamon_bug]} {
        return [mc "Not available: on Cinnamon the tray icon does not react to clicks."]
    }
    return ""
}

# The tray of Cinnamon does not pass clicks on to the icon of tktray
# 1.3.9: it sends them to the outer window of the icon, tktray only
# listens on the inner one. The icon would show up, but KielMail could
# not be opened from it. A tktray newer than 1.3.9 is expected to be
# fixed (DESIGN.md, section 22, "Start im Tray").
proc tray::cinnamon_bug {} {
    if {![info exists ::env(XDG_CURRENT_DESKTOP)]} {
        return 0                         ;# desktop unknown
    }
    # Desktop names, separated by colons, e.g. "X-Cinnamon" on Linux Mint
    set desktops [split [string tolower $::env(XDG_CURRENT_DESKTOP)] :]
    if {"cinnamon" ni $desktops && "x-cinnamon" ni $desktops} {
        return 0                         ;# another desktop: no problem
    }
    # syscheck has already loaded tktray, so its version is known
    return [expr {[package vcompare [package present tktray] 1.3.9] <= 0}]
}

# Envelope with dot (new = 1) or without (new = 0). Called by the left
# column whenever it counts the mails anew. Does nothing without icon.
proc tray::mark_new {new} {
    if {![winfo exists .tray]} {
        return                           ;# not started with -m, or no tray
    }
    if {$new} {
        .tray configure -image img::tray-new
    } else {
        .tray configure -image img::tray
    }
}

# Show the main window, from the icon or its menu
proc tray::show {} {
    mainwindow::show
    # Give the focus back to the widget that had it last, so the single
    # keys (?, j, k, ...) work at once. "focus ." would give it to the
    # main window itself, which has no single keys (DESIGN.md, section 15).
    set w [focus -lastfor .]
    if {$w eq "."} {
        set w .mid.t                     ;# nothing yet: the conversation list
    }
    focus -force $w                      ;# the desktop may refuse this
}

# Hide the main window; KielMail keeps fetching mail in the background
proc tray::hide {} {
    wm withdraw .
}

# Right click on the icon: menu at the mouse pointer
proc tray::popup {x y} {
    set m .traymenu
    destroy $m                           ;# built anew: colours of the current mode
    menu $m -tearoff 0
    $m add command -label [mc "Show KielMail"] -command tray::show
    $m add separator
    $m add command -label [mc "Quit KielMail"] -command action::quit
    tk_popup $m $x $y
}

# The icon did not find a tray: remove it, show the window and let
# closing quit again, as without -m
proc tray::check_docked {} {
    if {[.tray docked]} {
        return                           ;# everything fine
    }
    destroy .tray
    wm protocol . WM_DELETE_WINDOW action::quit
    tray::show
}
