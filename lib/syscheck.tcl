# KielMail - check for the external programs (DESIGN.md, section 22)
#
# Usage:
#   syscheck::run               ;# find out which programs are installed
#   syscheck::check_required    ;# required program missing: dialog, then exit
#   syscheck::notify_optional   ;# optional program missing: notice, only once
#   syscheck::have gpg          ;# 1 if installed, else 0
#   syscheck::dialog            ;# menu Help -> System check

namespace eval syscheck {
    # One line per program:
    #   name        name shown to the user
    #   commands    commands that must all be found; "tcl:<name>" is not a
    #               command but a Tcl package (package require <name>)
    #   required    1 = KielMail cannot run without it
    #   debian      package name in Debian
    #   arch        package name in Arch / Artix
    #   effect      what does not work if it is missing (English, see mc)
    # Package names checked on 20.11.2026: Debian 13 (package contents),
    # Arch (files database of core/extra, AUR) and Artix (packages.artixlinux.org).
    # tktray checked on 02.12.2026 (Debian 13, AUR).
    variable tools {
        mbsync      {mbsync}                  1 isync           isync         "Required: KielMail does not start without it"
        msmtp       {msmtp}                   1 msmtp           msmtp         "Required: KielMail does not start without it"
        mblaze      {mlist mthread mscan mflag mshow minc mpick mhdr mflow} 1 mblaze "mblaze (AUR)" "Required: KielMail does not start without it"
        secret-tool {secret-tool}             1 libsecret-tools libsecret     "Required: KielMail does not start without it"
        notmuch     {notmuch}                 0 notmuch         notmuch-runtime "Search is not available"
        khard       {khard}                   0 khard           khard         "No CardDAV contacts; address completion only from collected addresses"
        vdirsyncer  {vdirsyncer}              0 vdirsyncer      vdirsyncer    "No CardDAV contacts; address completion only from collected addresses"
        w3m         {w3m}                     0 w3m             w3m           "Messages that contain only HTML can only be viewed with \"Open in browser\""
        gpg         {gpg}                     0 gnupg           gnupg         "No signing and encryption"
        xdg-open    {xdg-open}                0 xdg-utils       xdg-utils     "\"Open in browser\", opening attachments and the check for updates are not available"
        curl        {curl}                    0 curl            curl          "The storage used by an account is not shown; no check for updates"
        tktray      {tcl:tktray}              0 tk-tktray       "tktray (AUR)" "No tray icon: starting with -m shows the window; no start in the tray when logging in"
    }
    variable found          ;# found(<name>) = 1 if installed, else 0
    array set found {}
}

# Look up every program in the PATH
proc syscheck::run {} {
    variable tools
    variable found
    # Tcl remembers where a program is, and also that there is none
    array unset ::auto_execs
    foreach {name commands required debian arch effect} $tools {
        set found($name) 1
        foreach cmd $commands {
            if {[string match tcl:* $cmd]} {
                # A Tcl package: try to load it (needs Tk for tktray)
                if {[catch {package require [string range $cmd 4 end]}]} {
                    set found($name) 0
                }
            } elseif {[auto_execok $cmd] eq ""} {
                set found($name) 0       ;# one command missing is enough
            }
        }
    }
}

# Is the program installed? Used to hide or disable functions.
proc syscheck::have {name} {
    variable found
    return $found($name)
}

# A required program is missing: show which ones, then end the program
proc syscheck::check_required {} {
    variable tools
    variable found
    set lines {}
    foreach {name commands required debian arch effect} $tools {
        if {$required && !$found($name)} {
            lappend lines [mc "%s (package in Debian: %s, in Arch: %s)" $name $debian $arch]
        }
    }
    if {[llength $lines] == 0} {
        return                           ;# everything there
    }
    tk_messageBox -icon error -title [mc "Programs missing"] \
        -message [mc "KielMail needs the following programs, which are not installed:"] \
        -detail "[join $lines \n]\n\n[mc "Please install them and start KielMail again."]"
    exit 1
}

# Optional programs missing: tell the user once which functions are missing.
# The names already reported are stored in the settings file, so the
# notice appears again only if another program goes missing.
proc syscheck::notify_optional {} {
    variable tools
    variable found

    set missing {}        ;# names of all missing optional programs
    set lines {}          ;# lines for the notice: only newly missing ones
    set reported [settings::get general reported_missing]
    foreach {name commands required debian arch effect} $tools {
        if {$required || $found($name)} {
            continue
        }
        lappend missing $name
        if {$name ni $reported} {
            lappend lines "$name: [mc $effect]"
        }
    }

    # Remember the current list (also if a program was installed meanwhile)
    if {$missing ne $reported} {
        settings::put general reported_missing $missing
        settings::save
    }
    if {[llength $lines] > 0} {
        tk_messageBox -icon info -title [mc "Optional programs missing"] \
            -message [mc "KielMail works without these programs, but some functions are not available:"] \
            -detail "[join $lines \n]\n\n[mc "You can see this list at any time under Help → System check."]"
    }
}

# Dialog Help -> System check: all programs with their status
proc syscheck::dialog {} {
    variable tools
    variable found
    set d .syscheck
    if {[winfo exists $d]} {
        raise $d                         ;# already open
        return
    }
    run                                  ;# check again, something may have changed
    search::set_available                ;# notmuch: the search field

    toplevel $d -background [theme::color bg]
    wm title $d [mc "System check"]
    wm transient $d .

    ttk::frame $d.f -padding 12
    pack $d.f -fill both -expand 1

    # Table: one row per program
    set tv $d.f.tv
    ttk::treeview $tv -show headings -selectmode none \
        -columns {name status debian arch effect} \
        -height [expr {[llength $tools] / 6}]
    $tv heading name   -text [mc "Program"]   -anchor w
    $tv heading status -text [mc "Status"]    -anchor w
    $tv heading debian -text [mc "Debian"]    -anchor w
    $tv heading arch   -text [mc "Arch"]      -anchor w
    $tv heading effect -text [mc "If it is missing"] -anchor w
    # Missing programs in bold, so they stand out
    if {"syscheck_bold" ni [font names]} {
        font create syscheck_bold {*}[font actual TkDefaultFont] -weight bold
    }
    $tv tag configure missing -font syscheck_bold

    foreach {name commands required debian arch effect} $tools {
        if {$found($name)} {
            set status [mc "installed"]
            set tags {}
        } else {
            set status [mc "missing"]
            set tags missing
        }
        $tv insert {} end -values [list $name $status $debian $arch [mc $effect]] \
            -tags $tags
    }

    # Every column as wide as its longest text, measured in bold (the
    # widest case). So translations and long package names always fit.
    foreach col {name status debian arch effect} {
        set width [font measure syscheck_bold [$tv heading $col -text]]
        foreach item [$tv children {}] {
            set w [font measure syscheck_bold [$tv set $item $col]]
            if {$w > $width} {
                set width $w
            }
        }
        $tv column $col -width [expr {$width + 20}] -stretch 0
    }
    pack $tv -fill both -expand 1

    # Close button, also with Escape
    ttk::button $d.f.close -text [mc "Close"] -command [list destroy $d]
    pack $d.f.close -side right -pady {10 0}
    bind $d <Escape> [list destroy $d]
    focus $d.f.close
}
