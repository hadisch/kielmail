# KielMail - default mail program: mailto: links from outside
# (DESIGN.md, section 22, "Standard-Mailprogramm")
#
# The desktop starts "kielmail.tcl mailto:...". If KielMail is running
# already, the new process writes the link into a private named pipe and
# ends at once; the running program opens the compose window.
#
# A link from outside is data. It is only passed on as text, and
# links::mailto takes nothing from it but "To" and "Subject".
#
# The same pipe keeps KielMail to one instance: started without a link,
# the new process writes the line "show" and ends; the running program
# brings its main window to the front.
#
# Usage:
#   mailto::link_from_args $argv   ;# the link among the arguments, or ""
#   mailto::hand_over <link|show>  ;# 1 if a running KielMail took it
#   mailto::listen                 ;# receive links from now on
#   mailto::open_link <link>       ;# open the compose window
#   mailto::is_default             ;# 1 if KielMail is the default program
#   mailto::make_default           ;# "" if it worked, otherwise the problem

namespace eval mailto {
    variable channel ""                 ;# open pipe while listening
    variable max_length 2000            ;# fits into one atomic pipe write
    variable scheme x-scheme-handler/mailto
    variable entry kielmail.desktop
}

# 1 if the text is a usable link: starts with mailto:, one line, not too long
proc mailto::is_link {text} {
    variable max_length
    return [expr {[string length $text] <= $max_length
        && [regexp -nocase {^mailto:} $text]
        && ![regexp {[[:cntrl:]]} $text]}]
}

# The first usable link among the program arguments, or ""
proc mailto::link_from_args {arguments} {
    foreach argument $arguments {
        if {[is_link $argument]} {
            return $argument
        }
    }
    return ""
}

# --- Named pipe -----------------------------------------------------------------

# Path of the pipe in a folder only we can use. "" if that is not possible.
proc mailto::pipe_path {} {
    # Normally the private runtime folder of the session
    set base [file join $::env(HOME) .cache]
    if {[info exists ::env(XDG_RUNTIME_DIR)] && [file isdirectory $::env(XDG_RUNTIME_DIR)]} {
        set base $::env(XDG_RUNTIME_DIR)
    }
    set folder [file join $base kielmail-pipe]
    if {[catch {
        file mkdir $folder
        # "file type" does not follow links: a symbolic link is refused
        set usable [expr {[file type $folder] eq "directory" && [file owned $folder]}]
        if {$usable} {
            file attributes $folder -permissions 0700
        }
    }] || !$usable} {
        return ""
    }
    return [file join $folder mailto]
}

# Open the pipe for writing, or "" if no KielMail is reading it. NONBLOCK
# matters: without it, a pipe left over from a crash would hang forever.
proc mailto::connect {} {
    set path [pipe_path]
    if {$path eq "" || [catch {file type $path} type] || $type ne "fifo"} {
        return ""
    }
    if {[catch {open $path {WRONLY NONBLOCK}} pipe]} {
        return ""                        ;# nobody is reading
    }
    fconfigure $pipe -encoding utf-8 -translation lf
    return $pipe
}

# Give a link or the word "show" to a running KielMail.
# Returns 1 if that worked.
proc mailto::hand_over {link} {
    set pipe [connect]
    if {$pipe eq ""} {
        return 0
    }
    set sent [expr {![catch {puts $pipe $link; flush $pipe}]}]
    catch {close $pipe}
    return $sent
}

# Receive links, unless another running KielMail does that already
proc mailto::listen {} {
    variable channel
    set other [connect]
    if {$other ne ""} {
        close $other
        return
    }
    set path [pipe_path]
    if {$path eq ""} {
        return                           ;# KielMail works without it
    }
    if {![file exists $path] && [catch {exec mkfifo -m 600 $path}]} {
        return
    }
    if {[catch {file type $path} type] || $type ne "fifo"} {
        return                           ;# something else has this name
    }
    # RDWR: the pipe stays open when a writer ends, so there is no end of file
    if {[catch {open $path {RDWR NONBLOCK}} channel]} {
        set channel ""
        return
    }
    fconfigure $channel -blocking 0 -encoding utf-8 -translation lf
    fileevent $channel readable mailto::readable
}

# Something arrived in the pipe: take all complete lines
proc mailto::readable {} {
    variable channel
    while {[gets $channel line] >= 0} {
        if {$line eq "show"} {
            # A second KielMail was started: show this one instead
            after idle mailto::show_window
        } elseif {[is_link $line]} {
            # Later, so that a dialog does not block this handler
            after idle [list mailto::open_link $line]
        }
    }
}

# Bring the main window to the front, also when it is minimized
proc mailto::show_window {} {
    wm deiconify .                       ;# undo "minimized"
    raise .                              ;# on top of other windows
    focus -force .                       ;# the desktop may refuse this
}

# Open the compose window for a link from outside
proc mailto::open_link {link} {
    # Only mailto: here: links::follow would open anything else in the browser
    if {![is_link $link] || [links::mailto $link] eq ""} {
        mainwindow::status [mc "This mailto link is not valid."] error
        return
    }
    links::follow $link
    # The newest compose window to the front
    set windows [compose::windows]
    if {[llength $windows] > 0} {
        raise [lindex $windows end]
    }
}

# --- Default mail program -------------------------------------------------------

# 1 if the desktop opens mailto: links with KielMail
proc mailto::is_default {} {
    variable scheme
    variable entry
    if {[auto_execok xdg-mime] eq ""
            || [catch {exec xdg-mime query default $scheme 2>/dev/null} current]} {
        return 0
    }
    if {[string trim $current] ne $entry} {
        return 0
    }
    # XFCE decides with a setting of its own, whatever xdg-mime says
    return [expr {![is_xfce] || [xfce_is_default]}]
}

# --- XFCE: its own "preferred mail reader" ---------------------------------------

# 1 if the session is XFCE
proc mailto::is_xfce {} {
    if {![info exists ::env(XDG_CURRENT_DESKTOP)]} {
        return 0
    }
    return [expr {"xfce" in [split [string tolower $::env(XDG_CURRENT_DESKTOP)] :]}]
}

# XFCE's file with the preferred programs
proc mailto::xfce_settings_file {} {
    set config [file join $::env(HOME) .config]
    if {[info exists ::env(XDG_CONFIG_HOME)] && $::env(XDG_CONFIG_HOME) ne ""} {
        set config $::env(XDG_CONFIG_HOME)
    }
    return [file join $config xfce4 helpers.rc]
}

# The file that describes KielMail to XFCE
proc mailto::xfce_helper_file {} {
    set data [file join $::env(HOME) .local share]
    if {[info exists ::env(XDG_DATA_HOME)] && $::env(XDG_DATA_HOME) ne ""} {
        set data $::env(XDG_DATA_HOME)
    }
    return [file join $data xfce4 helpers kielmail.desktop]
}

# 1 if XFCE has KielMail as its preferred mail reader
proc mailto::xfce_is_default {} {
    if {![file exists [xfce_helper_file]] || [catch {
        set fd [open [xfce_settings_file]]
        set text [read $fd]
        close $fd
    }]} {
        return 0
    }
    return [expr {[regexp -line {^MailReader=(.*)$} $text -> name]
        && [string trim $name] eq "kielmail"}]
}

# Make KielMail XFCE's mail reader. All other lines of the file stay as
# they are. An error is passed on to the caller.
proc mailto::xfce_make_default {} {
    # The program of the menu entry, without quotation marks
    set fd [open [entry_file]]
    set text [read $fd]
    close $fd
    regexp -line {^Exec=(.*?)\s+%[uU]} $text -> program
    set program [string trim $program "\""]

    # XFCE removes "mailto:" from the link, so the command adds it again
    set helper [xfce_helper_file]
    file mkdir [file dirname $helper]
    set fd [open $helper w]
    puts $fd "\[Desktop Entry\]"
    puts $fd "Version=1.0"
    puts $fd "Icon=[file join $::root images kielmail-icon-256.png]"
    puts $fd "Type=X-XFCE-Helper"
    puts $fd "Name=KielMail"
    puts $fd "StartupNotify=false"
    puts $fd "X-XFCE-Binaries=$program;"
    puts $fd "X-XFCE-Category=MailReader"
    puts $fd "X-XFCE-Commands=%B;"
    puts $fd "X-XFCE-CommandsWithParameter=%B \"mailto:%s\";"
    close $fd

    # Read and write as bytes: nothing else in the file may change
    set path [xfce_settings_file]
    file mkdir [file dirname $path]
    set old ""
    if {[file exists $path]} {
        set fd [open $path rb]
        set old [read $fd]
        close $fd
    }
    set lines {}
    foreach line [split [string trimright $old \n] \n] {
        if {$line ne "" && ![string match MailReader=* $line]} {
            lappend lines $line
        }
    }
    lappend lines MailReader=kielmail
    # Temporary file first, so that the file is never half-written
    set fd [open $path.tmp wb]
    puts -nonewline $fd "[join $lines \n]\n"
    close $fd
    file rename -force $path.tmp $path
}

# The menu entry the desktop uses, or "". Searched in the same order as
# xdg-mime does: first the user's folder, then the system folders
# (e.g. /usr/local/share/applications).
proc mailto::entry_file {} {
    variable entry
    set user [file join $::env(HOME) .local share]
    if {[info exists ::env(XDG_DATA_HOME)] && $::env(XDG_DATA_HOME) ne ""} {
        set user $::env(XDG_DATA_HOME)
    }
    set system /usr/local/share:/usr/share
    if {[info exists ::env(XDG_DATA_DIRS)] && $::env(XDG_DATA_DIRS) ne ""} {
        set system $::env(XDG_DATA_DIRS)
    }
    foreach folder [concat [list $user] [split $system :]] {
        set path [file join $folder applications $entry]
        if {[file readable $path]} {
            return $path
        }
    }
    return ""
}

# What is wrong with the menu entry; "" if it can handle mailto: links
proc mailto::entry_problem {} {
    variable scheme
    set path [entry_file]
    if {$path eq "" || [catch {
        set fd [open $path]
        set text [read $fd]
        close $fd
    }]} {
        return [mc "KielMail is not in the application menu yet. Please run this once in the KielMail folder:\n\nsh tools/install-desktop.sh"]
    }
    set command ""
    regexp -line {^Exec=(.*)$} $text -> command
    # Quotation marks around a path without spaces confuse xdg-mime
    if {![regexp -line "^MimeType=.*$scheme" $text]
            || ![regexp {%[uU]} $command]
            || [regexp {^"[^"[:space:]]+"} $command]} {
        return [mc "The menu entry %s is out of date. It needs the line\n\nMimeType=x-scheme-handler/mailto;\n\nand in the line Exec a %%u at the end and no quotation marks around the program." $path]
    }
    return ""
}

# Make KielMail the default. Only called by the button in the preferences.
# Returns "" if it worked, otherwise a text for the user.
proc mailto::make_default {} {
    variable scheme
    variable entry
    if {[auto_execok xdg-mime] eq ""} {
        return [mc "The program xdg-mime (package xdg-utils) is not installed."]
    }
    set problem [entry_problem]
    if {$problem ne ""} {
        return $problem
    }
    if {[catch {exec xdg-mime default $entry $scheme 2>@1} result]} {
        return [mc "KielMail could not be set as the default mail program: %s" $result]
    }
    if {[is_xfce] && [catch {xfce_make_default} result]} {
        return [mc "KielMail could not be set as the default mail program: %s" $result]
    }
    if {![is_default]} {
        return [mc "KielMail could not be set as the default mail program: %s" [mc "The desktop did not accept the setting."]]
    }
    return ""
}
