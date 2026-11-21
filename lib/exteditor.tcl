# KielMail - external editor: command and terminal (DESIGN.md, section 8)
#
# Only used if the user has entered a command under Preferences. KielMail
# never looks for an editor by itself and ignores $VISUAL and $EDITOR.
# The command is split into single words and never given to a shell.
#
# Settings (section [general]):
#   external_editor    the command, e.g. "micro" or "code --wait"
#   external_terminal  1 = run it in a terminal
#
# Usage:
#   exteditor::configured          ;# 1 if a command is set
#   exteditor::words <text>        ;# the command as a list ("" if unreadable)
#   exteditor::terminal            ;# start of the terminal call, "" if none
#   exteditor::problem <text> <in_terminal>  ;# what is wrong, "" if fine

namespace eval exteditor {
    # Terminals in the order they are tried, with the options that make
    # them wait until the editor ends and take the command that follows.
    # Without the waiting options some would return at once (konsole,
    # xfce4-terminal and gnome-terminal hand over to a running program).
    variable terminals {
        foot               {}
        alacritty          {-e}
        kitty              {}
        konsole            {--nofork -e}
        xfce4-terminal     {--disable-server -x}
        gnome-terminal     {--wait --}
        xterm              {-e}
        x-terminal-emulator {-e}
    }
}

# 1 if a command is entered
proc exteditor::configured {} {
    return [expr {[string trim [settings::get general external_editor ""]] ne ""}]
}

# Split a command into words. Quotes keep a path with spaces together.
# The words are only data: nothing in them is evaluated.
# Returns "" if the text cannot be read (e.g. a missing quote).
proc exteditor::words {text} {
    set text [string trim [string map {\r " " \n " "} $text]]
    if {$text eq "" || ![string is list $text]} {
        return ""
    }
    return [lrange $text 0 end]
}

# 1 if a program can be started. Tcl remembers earlier answers, so the
# old one is removed: the program may have been installed meanwhile.
proc exteditor::found {program} {
    global auto_execs
    if {[info exists auto_execs($program)]} {
        unset auto_execs($program)
    }
    return [expr {[auto_execok $program] ne ""}]
}

# The start of the terminal call as a list of words, "" if there is none.
# $TERMINAL comes first; a known terminal gets its waiting options.
proc exteditor::terminal {} {
    variable terminals
    if {[info exists ::env(TERMINAL)]} {
        set own [words $::env(TERMINAL)]
        if {[llength $own] > 0 && [found [lindex $own 0]]} {
            set name [file tail [lindex $own 0]]
            if {[llength $own] == 1 && [dict exists $terminals $name]} {
                return [concat $own [dict get $terminals $name]]
            }
            # Unknown terminal, or one with own options: the usual "-e"
            return [concat $own -e]
        }
    }
    dict for {name options} $terminals {
        if {[found $name]} {
            return [concat [list $name] $options]
        }
    }
    return ""
}

# Check the values of the dialog. Returns a translated text, or "" if
# they are fine. An empty command is fine: no external editor.
proc exteditor::problem {text in_terminal} {
    if {[string trim $text] eq ""} {
        return ""
    }
    set command [words $text]
    if {[llength $command] == 0} {
        return [mc "The command cannot be read. Please check the quotation marks."]
    }
    if {![found [lindex $command 0]]} {
        return [mc "The program \"%s\" was not found." [lindex $command 0]]
    }
    if {$in_terminal && [llength [terminal]] == 0} {
        return [mc "No terminal program was found. Please install one or set the variable TERMINAL."]
    }
    return ""
}
