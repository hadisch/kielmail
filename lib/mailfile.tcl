# KielMail - a mail as file: show its source, save it as .eml
# (DESIGN.md, section 4, "Source and saving")
#
# Usage:
#   mailfile::show_source <mail>   ;# window with the raw mail
#   mailfile::save_as <mail>       ;# asks for a file name, saves a copy

namespace eval mailfile {
    variable count 0                     ;# for the names of the windows
    variable last_dir $::env(HOME)       ;# folder of the last save dialog
}

# Subject of a mail for window title and file name ("" if missing)
proc mailfile::subject {mail} {
    return [dict get [message::header $mail] subject]
}

# A window with the raw mail. Not modal: several can be open.
proc mailfile::show_source {mail} {
    variable count
    # Read as it is; the header lines are ASCII, the text may be encoded
    if {[catch {
        set fd [open $mail r]
        fconfigure $fd -encoding utf-8
        set raw [read $fd]
        close $fd
    } err]} {
        mainwindow::status [mc "The message could not be read: %s" $err] error
        return
    }
    incr count
    set w .source$count
    toplevel $w -background [theme::color bg]
    set subject [subject $mail]
    wm title $w [expr {$subject eq "" ? [mc "Source"] : [mc "Source: %s" $subject]}]
    wm geometry $w 820x600
    text $w.t -wrap none -font TkFixedFont -padx 10 -pady 8
    ttk::scrollbar $w.sy -orient vertical   -command [list $w.t yview]
    ttk::scrollbar $w.sx -orient horizontal -command [list $w.t xview]
    $w.t configure -yscrollcommand [list $w.sy set] -xscrollcommand [list $w.sx set]
    grid $w.t $w.sy -sticky nsew
    grid $w.sx -sticky ew
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 0 -weight 1
    $w.t insert end $raw
    # Read only, but text can still be selected and copied
    $w.t configure -state disabled
    theme::register_text $w.t
    bind $w <Escape> [list destroy $w]
    focus $w.t
}

# File name for a subject, without ".eml". A slash in a subject is no path:
# "Rechnung 03/2026" becomes "Rechnung 03-2026" (safe_name alone would
# only keep "2026").
proc mailfile::suggested_name {subject} {
    set name [attach::safe_name [string map {/ - \\ -} $subject]]
    if {$name eq [mc "Attachment"]} {
        return [mc "Message"]            ;# no subject
    }
    return $name
}

# Save a copy of the mail; the suggested name comes from the subject
proc mailfile::save_as {mail} {
    variable last_dir
    set name [suggested_name [subject $mail]]
    set target [tk_getSaveFile -parent . -title [mc "Save message"] \
        -initialdir $last_dir -initialfile $name.eml -defaultextension .eml \
        -filetypes [list [list [mc "Mail files"] {.eml}] [list [mc "All files"] *]]]
    if {$target eq ""} {
        return
    }
    set last_dir [file dirname $target]
    # The save dialog has already asked whether to replace an existing file
    if {[catch {file copy -force $mail $target} err]} {
        mainwindow::status [mc "The message could not be saved: %s" $err] error
        return
    }
    mainwindow::status [mc "Saved: %s" $target]
}
