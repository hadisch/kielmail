# KielMail - Help -> Report a bug (DESIGN.md, section 22)
#
# Shows some information about the system and offers two ways to report a
# bug: the issue page on GitHub or a mail. Nothing is ever sent by itself:
# the user submits the page or sends the mail.
#
# The information contains versions only: no mail addresses, no names of
# accounts, no paths and nothing from mails.
#
# Usage:
#   bugreport::show             ;# open the dialog
#   bugreport::system_info      ;# the information as text, one line per entry

namespace eval bugreport {
    # The page for a new issue and the address for reports by mail
    variable issue_url https://github.com/hadisch/kielmail/issues/new
    variable address info@kielmail.org
}

# --- Information about the system ---------------------------------------------------

# All lines, e.g. "KielMail: 0.20.0"
proc bugreport::system_info {} {
    set lines {}
    lappend lines "KielMail: $::version"
    lappend lines "Tcl/Tk: [info patchlevel]"
    lappend lines [mc "Distribution: %s" [distribution]]
    foreach tool {mbsync msmtp gpg} {
        lappend lines "$tool: [tool_version $tool]"
    }
    return [join $lines \n]
}

# Name of the distribution, e.g. "Debian GNU/Linux 13 (trixie)".
# The second file is the fallback named in the manual page os-release(5).
proc bugreport::distribution {{files {/etc/os-release /usr/lib/os-release}}} {
    foreach file $files {
        if {[catch {open $file r} fd]} {
            continue                     ;# not there: try the next one
        }
        fconfigure $fd -encoding utf-8
        set text [read $fd]
        close $fd
        # The file is data: only this one line is read, nothing is executed.
        # The value may be in double or single quotes.
        if {[regexp -line {^PRETTY_NAME=(.+)$} $text -> name]} {
            return [string trim $name " \t\"'"]
        }
    }
    # No such file: at least the system, e.g. "FreeBSD 14.1-RELEASE"
    return "$::tcl_platform(os) $::tcl_platform(osVersion)"
}

# Version of a program, e.g. "1.5.1". Only the number from the first line
# is used: msmtp and gpg also print paths in the home folder, and those
# contain the name of the user.
proc bugreport::tool_version {tool} {
    if {[auto_execok $tool] eq ""} {
        return [mc "not installed"]
    }
    # Error messages are not needed, a missing version is shown as unknown
    if {[catch {exec $tool --version </dev/null 2>/dev/null} output]} {
        return [mc "unknown"]
    }
    set first [lindex [split $output \n] 0]
    if {[regexp {[0-9]+(?:\.[0-9]+)+} $first number]} {
        return $number
    }
    return [mc "unknown"]
}

# --- Dialog -------------------------------------------------------------------------

# Open the dialog; if it is open already, bring it to the front
proc bugreport::show {} {
    set d .bugreport
    if {[winfo exists $d]} {
        raise $d
        focus $d.f.b.close
        return
    }
    # Asked only once, so that all buttons use exactly the text shown
    set info [system_info]

    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "Report a bug"]
    wm transient $d .
    wm resizable $d 0 0
    ttk::frame $d.f -padding 16
    pack $d.f -fill both -expand 1
    set f $d.f

    ttk::label $f.intro -wraplength 520 -justify left \
        -text [mc "This information about your system helps to find the bug:"]
    ttk::label $f.info -justify left -text $info
    ttk::label $f.note -style Muted.TLabel -wraplength 520 -justify left \
        -text [mc "It contains no mail addresses, account names or mail contents. KielMail never sends anything by itself: you submit the report on GitHub or send the mail."]
    pack $f.intro -anchor w
    pack $f.info -anchor w -padx 12 -pady 12
    pack $f.note -anchor w

    # --- Buttons ---
    ttk::frame $f.b
    pack $f.b -fill x -pady {16 0}
    ttk::button $f.b.copy -text [mc "Copy"] -command [list bugreport::copy $info]
    # Only possible with xdg-open (DESIGN.md, section 22)
    ttk::button $f.b.github -text [mc "Report on GitHub"] \
        -command [list bugreport::open_github $info] \
        -state [expr {[syscheck::have xdg-open] ? "normal" : "disabled"}]
    ttk::button $f.b.mail -text [mc "Report by mail"] \
        -command [list bugreport::open_mail $info]
    ttk::button $f.b.close -text [mc "Close"] -command [list destroy $d]
    pack $f.b.copy $f.b.github $f.b.mail -side left -padx {0 8}
    pack $f.b.close -side right

    bind $d <Escape> [list destroy $d]
    ::tk::PlaceWindow $d widget .
    wm deiconify $d
    focus $f.b.close
}

# Button "Copy": put the text on the clipboard
proc bugreport::copy {info} {
    clipboard clear
    clipboard append $info
    mainwindow::status [mc "The system information was copied."]
}

# --- Report on GitHub ---------------------------------------------------------------

# Address of the page for a new issue. "system" is the id of the field in
# .github/ISSUE_TEMPLATE/bug_report.yml; GitHub fills it with the text.
proc bugreport::github_url {info} {
    variable issue_url
    return "$issue_url?template=bug_report.yml&system=[mailto::encode $info]"
}

# Open the page in the browser. The user fills in the rest and submits it.
proc bugreport::open_github {info} {
    # xdg-open returns at once; "&": KielMail does not wait for it
    if {[catch {exec xdg-open [github_url $info] >/dev/null 2>/dev/null &} err]} {
        tk_messageBox -parent .bugreport -icon warning -title [mc "Report a bug"] \
            -message [mc "The browser could not be started."] -detail $err
    }
}

# --- Report by mail -----------------------------------------------------------------

# Fields for compose::open_window: room to write, below it the information
proc bugreport::mail_fields {info} {
    variable address
    return [dict create to $address \
        subject [mc "Bug report for KielMail %s" $::version] \
        body "\n\n[mc "System information:"]\n$info\n"]
}

# Open a new mail with these fields; the user writes the rest and sends it
proc bugreport::open_mail {info} {
    set id [links::account]
    if {$id eq ""} {
        return                           ;# no account yet, the user was told
    }
    destroy .bugreport                   ;# it would cover the new window
    compose::open_window $id [mail_fields $info]
}
