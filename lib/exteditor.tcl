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
#   exteditor::call <file>         ;# the whole call as a list of words
#   exteditor::edit <w>            ;# edit the text of compose window <w>
#   exteditor::clean_text <old> <new>  ;# text from the editor, made ready
#   exteditor::cleanup             ;# delete the temporary files

namespace eval exteditor {
    variable dir [file join $::env(HOME) .cache kielmail editor]
    variable count 0           ;# for the names of the temporary files
    variable output            ;# output(<file>) = what the program printed
    array set output {}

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
    set result [lrange $text 0 end]
    # Tcl's "open |" would read these as pipes or redirections
    foreach word $result {
        if {[regexp {^(\||<|>|&|[0-9]*>)} $word]} {
            return ""
        }
    }
    return $result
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

# --- Editing -------------------------------------------------------------------------------

# The whole call: terminal (if wanted), command, file as the last word
proc exteditor::call {file} {
    set command [words [settings::get general external_editor ""]]
    if {[settings::get general external_terminal 1] eq "1"} {
        set command [concat [terminal] $command]
    }
    return [concat $command [list $file]]
}

# Write the text into a new private file. Returns its path.
proc exteditor::write_file {text} {
    variable dir
    variable count
    file mkdir $dir
    file attributes $dir -permissions 0700
    set path [file join $dir "mail-[pid]-[incr count].txt"]
    set fd [open $path {WRONLY CREAT TRUNC} 0600]
    fconfigure $fd -encoding utf-8 -translation lf
    puts -nonewline $fd $text
    close $fd
    return $path
}

# Read the text back. Any kind of line ending becomes a plain line break.
proc exteditor::read_file {path} {
    set fd [open $path r]
    fconfigure $fd -encoding utf-8 -translation auto
    set text [read $fd]
    close $fd
    return $text
}

# Make the text from the editor ready. Editors add a line break at the
# end and often remove the space in "-- ": it is put back if the text had
# a signature before (DESIGN.md, section 7).
proc exteditor::clean_text {old new} {
    set new [string trimright $new \n]
    if {"-- " in [split $old \n]} {
        set new [outgoing::fix_signature $new]
    }
    return $new
}

# Button "External editor": start it in the background. KielMail goes
# on working; on_output notices when the program has ended.
proc exteditor::edit {w} {
    # It works on a plain file, which a mail to be encrypted must not become
    if {[compose::wants_encrypting $w]} {
        tk_messageBox -parent $w -icon info -title [mc "External editor"] \
            -message [mc "This mail is to be encrypted. The external editor would need its text in an unencrypted file, so it is not available here."]
        return
    }
    set command [settings::get general external_editor ""]
    set problem [problem $command [expr {[settings::get general external_terminal 1] eq "1"}]]
    if {$problem eq "" && [string trim $command] eq ""} {
        return
    }
    if {$problem ne ""} {
        tk_messageBox -parent $w -icon warning -title [mc "External editor"] -message $problem
        return
    }
    set old [$w.text get 1.0 end-1c]
    if {[catch {
        set path [write_file $old]
        # A list of single words, no shell. 2>@1: errors come through the pipe
        set fd [open |[concat [call $path] [list 2>@1]] r]
    } err]} {
        tk_messageBox -parent $w -icon error -title [mc "External editor"] \
            -message [mc "The external editor could not be started."] -detail $err
        if {[info exists path]} {
            file delete $path
        }
        return
    }
    variable output
    set output($path) ""
    compose::lock_for_editor $w $path
    fconfigure $fd -blocking 0
    fileevent $fd readable [list exteditor::on_output $fd $w $path $old [clock milliseconds]]
}

# The program printed something, or ended
proc exteditor::on_output {fd w path old started} {
    variable output
    append output($path) [read $fd]
    if {![eof $fd]} {
        return
    }
    # A blocking close delivers the exit status
    fconfigure $fd -blocking 1
    set failed [catch {close $fd} err options]
    # Only a real exit code is an error, not a warning on stderr
    set bad [expr {$failed && [lindex [dict get $options -errorcode] 0] in {CHILDSTATUS CHILDKILLED}}]
    set message $output($path)
    unset output($path)
    finish $w $path $old $bad $message [expr {[clock milliseconds] - $started}]
}

# The editor has ended: take the text over, delete the file
proc exteditor::finish {w path old bad message duration} {
    # The window was closed, or its text was given up meanwhile
    if {![compose::is_editing $w $path]} {
        catch {file delete $path}
        return
    }
    compose::unlock_after_editor $w
    set read_failed [catch {read_file $path} new]
    catch {file delete $path}
    if {$bad || $read_failed} {
        tk_messageBox -parent $w -icon error -title [mc "External editor"] \
            -message [mc "The external editor ended with an error. The text was not changed."] \
            -detail [string trim $message]
        return
    }
    set new [clean_text $old $new]
    if {$new eq [string trimright $old \n]} {
        # Back at once and nothing changed: probably it does not wait
        if {$duration < 1500} {
            mainwindow::status [mc "The external editor ended at once. Does it wait until the file is closed?"] error
        }
        return
    }
    compose::take_editor_text $w $new
    mainwindow::status [mc "The text from the external editor was taken over."]
}

# Delete temporary files (at the start and when quitting)
proc exteditor::cleanup {} {
    variable dir
    catch {file delete -force $dir}
}
