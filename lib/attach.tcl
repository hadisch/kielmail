# KielMail - open and save attachments (DESIGN.md, section 4, "Attachments")
#
#   mshow -O <mail> <part>   writes one part, decoded, to stdout
#   xdg-open                 opens a file with the program of the desktop
#
# File names come from the mail, i.e. from strangers: they are cleaned
# (safe_name) before anything is written, and executable file types are
# never opened, only saved.
#
# Usage:
#   attach::open_part <mail> <part> <name>
#   attach::save_part <mail> <part> <name>    ;# asks where
#   attach::save_all <mails>                  ;# asks for a folder
#   attach::cleanup                           ;# delete opened copies

namespace eval attach {
    variable dir [file join $::env(HOME) .cache kielmail attachments]
    variable last_dir $::env(HOME)       ;# folder of the last save dialog
    # File types that can start a program when opened (lower case)
    variable risky {
        desktop sh bash zsh csh ksh fish command run bin appimage
        exe com bat cmd msi scr pif lnk vbs vbe wsf ps1 reg
        jar py pyc pl rb php js jse hta cpl
        deb rpm apk flatpakref snap
    }
}

# Clean a file name from a mail: only the last part (no path, no "../"),
# no control characters, no leading dots, spaces or "~", not too long.
# keep_dot = 1: one dot at the start may stay, for files the user has
# attached themselves (".profile")
proc attach::safe_name {name {keep_dot 0}} {
    # Slashes and backslashes would make it a path: keep the part after them
    set name [lindex [split $name "/\\"] end]
    # Control characters (newline, tab, ...) out
    regsub -all {[\x00-\x1f\x7f]} $name "" name
    # Characters that change the direction of the text, too: with U+202E,
    # "gnp.exe" is shown as "exe.png"
    set name [message::plain_direction $name ""]
    # No hidden file and no name made only of dots ("..", ".")
    set hidden [expr {$keep_dot && [string index $name 0] eq "."}]
    set name [string trimleft $name ". "]
    set name [string trimright $name " "]
    if {$hidden && $name ne ""} {
        set name .$name
    }
    # Tcl 8.6 takes "~name" for the home folder of a user, even after
    # "file join" with a folder: the file could not be written
    regsub {^~} $name "_" name
    if {$name eq ""} {
        set name [mc "Attachment"]
    }
    # Most file systems allow 255 bytes; stay well below, " (2)" or ".eml"
    # may follow. The ending stays: it says what type the file is, also
    # for is_risky. A very long one is no real ending and is cut as well.
    set extension [file extension $name]
    if {[byte_length $extension] > 20} {
        set extension ""
    }
    set root [string range $name 0 end-[string length $extension]]
    if {[byte_length $name] > 200} {
        set root [string trimright [cut_bytes $root [expr {200 - [byte_length $extension]}]]]
    }
    return $root$extension
}

# The name of a file on the disk without its folder. Like "file tail", but
# that would write "./~name" for a name with "~" at the start.
proc attach::file_name {path} {
    return [string range $path [string last / $path]+1 end]
}

# Length of a text in bytes, as in a file name: "ü" has two
proc attach::byte_length {text} {
    return [string length [encoding convertto utf-8 $text]]
}

# The beginning of a text, at most this many bytes, without cutting a
# character in half
proc attach::cut_bytes {text limit} {
    set bytes [encoding convertto utf-8 $text]
    if {[string length $bytes] <= $limit} {
        return $text
    }
    # Bytes of the form 10xxxxxx continue the character before them
    while {$limit > 0 && ([scan [string index $bytes $limit] %c] & 0xC0) == 0x80} {
        incr limit -1
    }
    return [encoding convertfrom utf-8 [string range $bytes 0 $limit-1]]
}

# 1 if the file type could start a program (DESIGN.md: only save these)
proc attach::is_risky {name} {
    variable risky
    # Still encoded ("=?...?="), e.g. with an unknown charset: the real
    # type cannot be seen
    if {[string match {*\?=} $name]} {
        return 1
    }
    # The substitute from safe_name: the real name is not known
    if {$name eq [mc "Attachment"]} {
        return 1
    }
    set extension [string tolower [string trimleft [file extension $name] .]]
    return [expr {$extension in $risky}]
}

# 1 if a file on disk could start a program. The name alone is not enough:
# also the execute permission, and the start of the content ("#!" for
# scripts, ELF for programs), which catches a script called "notiz.txt".
proc attach::is_risky_file {path} {
    if {[is_risky [file_name $path]] || [file executable $path]} {
        return 1
    }
    # A file that cannot be read counts as harmless here: sending reports it
    if {[catch {
        set fd [open $path rb]
        set start [read $fd 4]
        close $fd
    }]} {
        return 0
    }
    return [expr {[string range $start 0 1] eq "#!" || $start eq "\x7fELF"}]
}

# --- Size limit for outgoing attachments (DESIGN.md, section 8) ---------------

# 1 if the text is a usable limit: a whole number of MB, at least 1
proc attach::valid_limit {text} {
    return [regexp {^[1-9][0-9]{0,5}$} $text]
}

# The limit from the preferences in MB; 0 = no check
proc attach::limit_mb {} {
    set value [string trim [settings::get general attachment_limit ""]]
    # A value edited by hand that makes no sense counts as "no check"
    return [expr {[valid_limit $value] ? $value : 0}]
}

# The size of all files together in bytes. A missing file counts as 0:
# sending reports it with a clear message.
proc attach::total_size {files} {
    set total 0
    foreach file $files {
        if {[file isfile $file]} {
            incr total [file size $file]
        }
    }
    return $total
}

# 1 if this many bytes are above the limit
proc attach::over_limit {bytes} {
    set limit [limit_mb]
    return [expr {$limit > 0 && $bytes > $limit * 1024 * 1024}]
}

# Bytes as whole MB, rounded up: 7.2 MB must not read as "7 MB" next to
# a limit of 7 MB
proc attach::rounded_mb {bytes} {
    return [expr {($bytes + 1024 * 1024 - 1) / (1024 * 1024)}]
}

# A name that does not exist yet in the folder: "plan.pdf", "plan (2).pdf" ...
proc attach::unique {folder name} {
    set root [file rootname $name]
    set extension [file extension $name]
    set candidate $name
    set n 1
    while {[file exists [file join $folder $candidate]]} {
        incr n
        set candidate "$root ($n)$extension"
    }
    return [file join $folder $candidate]
}

# Write one part of a mail into a file. The part is read as bytes and
# written as bytes: nothing is changed on the way.
proc attach::write_part {mail part target} {
    # A decrypted mail is only in memory: its part comes through a pipe
    set plain [cardview::plain_of $mail]
    if {$plain ne ""} {
        set data [mime::feed [list mshow -O - $part] $plain]
    } else {
        set in [open |[list mshow -O $mail $part 2>/dev/null] rb]
        set data [read $in]
        close $in
    }
    set out [open $target {WRONLY CREAT TRUNC} 0600]
    fconfigure $out -translation binary
    puts -nonewline $out $data
    close $out
}

# Click on an attachment: copy it to the cache and open it with xdg-open
proc attach::open_part {mail part name} {
    variable dir
    set name [safe_name $name]           ;# checked and shown as it will be saved
    # Opening would need a copy on the disk. A decrypted attachment only
    # lands in a file where the user decides to save it.
    if {[cardview::plain_of $mail] ne ""} {
        save_part $mail $part $name
        return
    }
    if {[is_risky $name]} {
        tk_messageBox -parent . -icon warning -title "KielMail" \
            -message [mc "\"%s\" could start a program. For safety it is not opened. Please save it and check it first." $name]
        return
    }
    if {![syscheck::have xdg-open]} {
        return
    }
    # A folder per mail and part, so that equal names do not collide
    set folder [file join $dir "[threads::uid $mail]-$part"]
    if {[catch {
        file mkdir $folder
        file attributes $dir -permissions 0700
        set target [file join $folder $name]
        write_part $mail $part $target
        # "&": KielMail does not wait for the program
        exec xdg-open $target >/dev/null 2>/dev/null &
    } err]} {
        mainwindow::status [mc "The attachment could not be opened: %s" $err] error
    }
}

# Right click -> "Save as …": ask for the file name, then write it
proc attach::save_part {mail part name} {
    variable last_dir
    set target [tk_getSaveFile -parent . -title [mc "Save attachment"] \
        -initialdir $last_dir -initialfile [safe_name $name]]
    if {$target eq ""} {
        return
    }
    set last_dir [file dirname $target]
    if {[catch {write_part $mail $part $target} err]} {
        mainwindow::status [mc "The attachment could not be saved: %s" $err] error
        return
    }
    mainwindow::status [mc "Saved: %s" $target]
}

# File -> Save attachments …: all attachments of these mails into one
# folder; equal names get " (2)" ..., existing files are never replaced
proc attach::save_all {mails} {
    variable last_dir
    # Collect first, so that nothing is asked when there is nothing
    set list {}
    foreach mail $mails {
        foreach attachment [cardview::attachments_of $mail] {
            lappend list [list $mail [dict get $attachment part] [dict get $attachment name]]
        }
    }
    if {[llength $list] == 0} {
        mainwindow::status [mc "This conversation has no attachments."]
        return
    }
    set folder [tk_chooseDirectory -parent . -title [mc "Save attachments"] \
        -initialdir $last_dir -mustexist 1]
    if {$folder eq ""} {
        return
    }
    set last_dir $folder
    set count 0
    foreach entry $list {
        lassign $entry mail part name
        if {[catch {write_part $mail $part [unique $folder [safe_name $name]]} err]} {
            mainwindow::status [mc "The attachment could not be saved: %s" $err] error
            return
        }
        incr count
    }
    mainwindow::status [mc "Attachments saved: %d" $count]
}

# Delete the copies made for opening (at start and when quitting)
proc attach::cleanup {} {
    variable dir
    file delete -force $dir
}
