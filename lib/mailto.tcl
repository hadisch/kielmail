# KielMail - default mail program: mailto: links from outside
# (DESIGN.md, section 22, "Standard-Mailprogramm")
#
# The desktop starts "kielmail.tcl mailto:...". If KielMail is running
# already, the new process writes the link into a private named pipe and
# ends at once; the running program opens the compose window.
#
# A link from outside is data. It is only passed on as text. KielMail
# takes To, Cc, Bcc, Subject, Body and attach= from it (RFC 6068); files
# to attach must pass mailto::checked_file, and the user must agree to
# them (mailto::ask_files). Links in mails are handled by
# links::mailto and give only To and Subject.
#
# The same pipe keeps KielMail to one instance: started without a link,
# the new process writes the line "show" and ends; the running program
# brings its main window to the front.
#
# Usage:
#   mailto::link_from_args $argv   ;# link among the arguments (with --attach), or ""
#   mailto::hand_over <link|show>  ;# 1 if a running KielMail took it
#   mailto::listen                 ;# receive links from now on
#   mailto::open_link <link>       ;# open the compose window
#   mailto::fields <link>          ;# the parts of a link as a dict
#   mailto::checked_file <path>    ;# the real path if it may be attached, else ""
#   mailto::is_default             ;# 1 if KielMail is the default program
#   mailto::make_default           ;# "" if it worked, otherwise the problem

namespace eval mailto {
    variable channel ""                 ;# open pipe while listening
    variable max_length 4000            ;# bytes; fits into one atomic pipe write (4096)
    variable scheme x-scheme-handler/mailto
    variable entry kielmail.desktop
    variable answer                     ;# answer(<dialog>) = attach or no
    array set answer {}
    variable dialogs 0                  ;# number of dialogs so far, for their names
}

# 1 if the text is a usable link: starts with mailto:, one line, not too long
proc mailto::is_link {text} {
    variable max_length
    return [expr {[string length [encoding convertto utf-8 $text]] <= $max_length
        && [regexp -nocase {^mailto:} $text]
        && ![regexp {[[:cntrl:]]} $text]}]
}

# The link to open, built from the program arguments, or "" if there is none.
#   kielmail mailto:anna@example.org?subject=Hallo
#   kielmail --attach a.pdf b.pdf [mailto:…]
# The files after --attach become attach= parts of the link, with their
# full path: the running KielMail may have another working folder.
# A link that gets too long for the pipe counts as no link.
proc mailto::link_from_args {arguments} {
    set link ""
    set files {}
    set collecting 0                     ;# 1 = after --attach
    foreach argument $arguments {
        if {[regexp -nocase {^mailto:} $argument]} {
            if {$link eq ""} {
                set link $argument
            }
            set collecting 0
        } elseif {$argument eq "--attach"} {
            set collecting 1
        } elseif {$collecting && [string index $argument 0] ne "-"} {
            lappend files [file normalize $argument]
        } else {
            set collecting 0             ;# another option, e.g. -m
        }
    }
    if {[llength $files] > 0} {
        if {$link eq ""} {
            set link mailto:
        }
        foreach file $files {
            # "?" before the first part, "&" before every other one
            set joiner [expr {[string first ? $link] < 0 ? "?" : "&"}]
            append link "${joiner}attach=[encode $file]"
        }
    }
    if {![is_link $link]} {
        return ""
    }
    return $link
}

# Percent-encode a text for a link: everything but letters, digits and
# / . _ ~ - becomes %XX, byte by byte in UTF-8
proc mailto::encode {text} {
    set result ""
    foreach byte [split [encoding convertto utf-8 $text] ""] {
        if {[regexp {[A-Za-z0-9/._~-]} $byte]} {
            append result $byte
        } else {
            binary scan $byte H2 hex
            append result %[string toupper $hex]
        }
    }
    return $result
}

# --- Parts of a link (RFC 6068) -------------------------------------------------

# The parts of a link as a dict with to, cc, bcc, subject, body (text)
# and attach (list of paths, not checked yet). Several addresses are
# joined with ", ". Unknown parts (e.g. in-reply-to) are ignored.
proc mailto::fields {link} {
    set rest [string range $link 7 end]  ;# text after "mailto:"
    set query ""
    set mark [string first ? $rest]
    if {$mark >= 0} {
        set query [string range $rest $mark+1 end]
        set rest [string range $rest 0 $mark-1]
    }
    set result [dict create to {} cc {} bcc {} subject "" body "" attach {}]
    # The addresses before "?" belong to "To"
    add_addresses result to $rest
    foreach pair [split $query &] {
        set mark [string first = $pair]
        if {$mark <= 0} {
            continue
        }
        set name [string tolower [links::decode [string range $pair 0 $mark-1]]]
        set value [string range $pair $mark+1 end]
        switch -- $name {
            to - cc - bcc {
                add_addresses result $name $value
            }
            subject {
                # Only the first one, on one line, not endless
                if {[dict get $result subject] eq ""} {
                    set subject [one_line [links::decode $value]]
                    dict set result subject [string range $subject 0 199]
                }
            }
            body {
                # Only the first one. Line breaks are %0D%0A in a link.
                if {[dict get $result body] eq ""} {
                    set body [string map {\r\n \n \r \n} [links::decode $value]]
                    # Other control characters are dropped (tab stays)
                    regsub -all {[\x00-\x08\x0b-\x1f\x7f]} $body "" body
                    dict set result body $body
                }
            }
            attach {
                dict lappend result attach [links::decode $value]
            }
        }
    }
    # Lists of addresses become the text of the field
    foreach key {to cc bcc} {
        dict set result $key [join [dict get $result $key] ", "]
    }
    return $result
}

# Add the addresses of one part (encoded, separated by commas) to the
# list "key" of the dict in the variable "var". They are only text for
# the field: the compose window checks them before sending.
proc mailto::add_addresses {var key text} {
    upvar 1 $var result
    foreach entry [send::split_addresses [one_line [links::decode $text]]] {
        dict lappend result $key $entry
    }
}

# Control characters (line breaks!) become spaces: a header has one line
proc mailto::one_line {text} {
    regsub -all {[[:cntrl:]]+} $text " " text
    return [string trim $text]
}

# --- Files from a link ------------------------------------------------------------

# A file named by attach=. A web page could name ~/.ssh/id_rsa, so only
# ordinary files are allowed (DESIGN.md, section 22):
#   - a full path, also as file:///… or file://localhost/…
#   - after following all symbolic links: no part of the path starts
#     with "." (hidden files and folders like ~/.ssh, ~/.gnupg)
#   - not in /proc, /sys or /dev
#   - an ordinary file that can be read
# Returns the real path, or "" if the file may not be attached.
proc mailto::checked_file {path} {
    if {[regexp -nocase {^file://(localhost)?(/.*)$} $path -> host local]} {
        set path $local
    }
    if {[file pathtype $path] ne "absolute"} {
        return ""
    }
    # realpath -e: the path with all links followed; fails if it is missing
    if {[catch {exec realpath -e -- $path 2>/dev/null} real]} {
        return ""
    }
    set parts [file split $real]
    if {[lindex $parts 1] in {proc sys dev}} {
        return ""
    }
    foreach part [lrange $parts 1 end] {
        if {[string index $part 0] eq "."} {
            return ""
        }
    }
    if {![file isfile $real] || ![file readable $real]} {
        return ""
    }
    return $real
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
# or hidden in the tray
proc mailto::show_window {} {
    mainwindow::show
    focus -force .                       ;# the desktop may refuse this
}

# Open the compose window for a link from outside
proc mailto::open_link {link} {
    if {![is_link $link]} {
        mainwindow::status [mc "This mailto link is not valid."] error
        return
    }
    set id [links::account]
    if {$id eq ""} {
        return
    }
    set fields [fields $link]
    # Only files that pass the check; the others are named afterwards
    set accepted {}
    set refused {}
    foreach path [dict get $fields attach] {
        set real [checked_file $path]
        if {$real eq ""} {
            lappend refused [file tail $path]
        } elseif {$real ni $accepted} {
            lappend accepted $real
        }
    }
    # Never attach anything without asking: the link may come from a web page
    set declined [expr {[llength $accepted] > 0 && ![ask_files $accepted]}]
    if {$declined} {
        set accepted {}
    }
    dict unset fields attach
    dict set fields attachments $accepted
    set w [compose::open_window $id $fields]
    raise $w
    if {$declined} {
        mainwindow::status [mc "The files from the link were not attached."]
    } elseif {[llength $refused] > 0} {
        mainwindow::status [mc "These files were not attached: %s" [join $refused ", "]] error
    }
}

# Ask whether the files named in a link may be attached (DESIGN.md,
# section 22). Shows every full path; the default is "no". Returns 1 or 0.
# Not a tk_messageBox: a link can name hundreds of files, and then the
# paths or the buttons would lie outside of the screen.
proc mailto::ask_files {files} {
    variable answer
    variable dialogs
    # A name and an answer of its own: another link may arrive while this
    # question is open, and its answer must not count for both
    set d .mailtofiles[incr dialogs]
    set answer($d) ""
    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "Attach files?"]
    wm protocol $d WM_DELETE_WINDOW [list set ::mailto::answer($d) no]
    ttk::frame $d.f -padding 14
    pack $d.f -fill both -expand 1
    ttk::label $d.f.l -font boldfont -wraplength 520 -justify left \
        -text [mc "A link wants to attach files from your computer to a new mail. Number of files: %d" [llength $files]]
    # One path per line; long ones are wrapped, so nothing is cut off
    ttk::frame $d.f.list
    text $d.f.list.t -width 70 -height [expr {min(12, [llength $files] + 2)}] \
        -wrap char -font TkDefaultFont -padx 8 -pady 6 \
        -background [theme::color field] -foreground [theme::color fg] \
        -borderwidth 0 -highlightthickness 1 \
        -highlightbackground [theme::color border] -highlightcolor [theme::color border]
    ttk::scrollbar $d.f.list.sb -orient vertical -command [list $d.f.list.t yview]
    $d.f.list.t configure -yscrollcommand [list $d.f.list.sb set]
    # The second line of a long path is indented
    $d.f.list.t tag configure path -lmargin2 24
    foreach file $files {
        $d.f.list.t insert end [shown_path $file]\n path
    }
    $d.f.list.t delete end-1c
    $d.f.list.t configure -state disabled
    pack $d.f.list.sb -side right -fill y
    pack $d.f.list.t -side left -fill both -expand 1
    ttk::label $d.f.hint -wraplength 520 -justify left \
        -text [mc "Only agree if you have just chosen these files yourself, for example in the file manager. Web pages can offer such links, too."]
    ttk::button $d.f.yes -text [mc "Attach these files"] \
        -command [list set ::mailto::answer($d) attach]
    ttk::button $d.f.no -text [mc "Do not attach"] \
        -command [list set ::mailto::answer($d) no]
    grid $d.f.l - - -sticky w
    grid $d.f.list - - -sticky nsew -pady 10
    grid $d.f.hint - - -sticky w -pady {0 12}
    grid x $d.f.yes $d.f.no -sticky e -padx {6 0}
    grid columnconfigure $d.f 0 -weight 1
    grid rowconfigure $d.f 1 -weight 1
    # Enter presses the button that has the focus: "Do not attach" at first
    bind $d <Return> {catch {[focus] invoke}}
    bind $d <Escape> [list set ::mailto::answer($d) no]
    # In the middle of the screen: the main window may be in the tray
    ::tk::PlaceWindow $d
    tkwait visibility $d
    focus $d.f.no
    grab $d
    # Wait here until a button sets the answer
    while {$answer($d) eq ""} {
        vwait ::mailto::answer($d)
    }
    set result [expr {$answer($d) eq "attach"}]
    unset answer($d)
    grab release $d
    destroy $d
    return $result
}

# Open questions stay above the main window. Called by mainwindow::show;
# behind it they could not be seen, and KielMail would seem to hang.
proc mailto::raise_questions {} {
    variable answer
    foreach d [lsort -dictionary [array names answer]] {
        raise $d
    }
}

# A path for the question. Control characters and those that change the
# direction of the text could make it look like another file: shown as "?"
proc mailto::shown_path {path} {
    regsub -all {[[:cntrl:]\u200b-\u200f\u2028-\u202e\u2066-\u2069]} $path ? path
    return $path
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
