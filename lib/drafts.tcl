# KielMail - save drafts in the drafts folder (DESIGN.md, section 8)
#
# A draft is a normal mail in the Maildir of the account, with the flags
# D (draft) and S (read). A compose window remembers its draft as a
# "reference", a list of three: account, folder, start of the file name.
#
# Why not the full path? mbsync renames the file after the upload:
#   1795253322.123_d1.host:2,DS  ->  1795253322.123_d1.host,U=1:2,DS
# The start of the name stays, so the file is looked up every time.
#
# Usage:
#   drafts::store <fields> <old> ?sync? ?allowed?
#                                ;# save, replace draft <old>; returns reference
#   drafts::store_mail <id> <mail> <old> ;# the same for a mail that is built already
#   drafts::remember_sign <mail> <fields> ;# note the switch "Sign" in the mail
#   drafts::remove <reference> ?sync?    ;# delete it (waits for a running fetch)
#   drafts::read_file <reference>        ;# the saved mail as bytes, "" if missing
#   drafts::restore <reference> <bytes> ?like? ;# write a saved mail back as a draft
#   drafts::refresh <id> <folder> ?sync? ;# show the change, fetch soon
# sync = 0: stay local for now (the automatic save every minute)
#   drafts::fields <file> <id> <folder>  ;# dict for compose::open_window
#   drafts::is_draft <file>        ;# 1 if it is in the shown account's drafts
#   drafts::open_file <file>       ;# open it in a compose window
#   drafts::open_selected          ;# the same for the selected conversation

namespace eval drafts {
    variable counter 0         ;# makes file names of this program run unique
}

# All files of a draft (normally one). The name must go on with ":" or
# ",", so that "…_d1.host" does not also find "…_d11.host".
proc drafts::find {reference} {
    lassign $reference id folder base
    set result {}
    foreach sub {cur new} {
        set dir [file join [folders::path $id $folder] $sub]
        foreach file [glob -nocomplain -types f -directory $dir *] {
            set name [file tail $file]
            if {[string first "$base:" $name] == 0 || [string first "$base," $name] == 0} {
                lappend result $file
            }
        }
    }
    return $result
}

# Save the fields of a compose window as a new draft. The old draft is
# deleted only after the new one is safely written, so a failure never
# loses text. Raises an error with a translated text on a problem.
# allowed: command that is asked when the mail is built, just before it is
# written; if it returns 0, nothing is saved and the result is "".
proc drafts::store {fields old {sync 1} {allowed ""}} {
    set mail [outgoing::build [dict merge $fields {for_draft 1}]]
    if {$allowed ne "" && ![{*}$allowed]} {
        return ""
    }
    return [store_mail [dict get $fields id] [remember_sign $mail $fields] $old $sync]
}

# Note in a mail that becomes a draft whether "Sign" was on or off: a header
# line of our own (DESIGN.md, section 8). It is only in drafts; the mail
# that is sent is built anew from the window. fields: see compose::fields.
proc drafts::remember_sign {mail fields} {
    if {![dict exists $fields sign]} {
        return $mail
    }
    return "X-KielMail-Sign: [expr {[dict get $fields sign] ? "yes" : "no"}]\n$mail"
}

# Save a mail built by outgoing::build as a new draft of account id and
# delete the draft <old> afterwards. Used by store, and by send.tcl when
# sending failed (DESIGN.md, section 8).
proc drafts::store_mail {id mail old {sync 1}} {
    variable counter
    set standard [folders::standard $id]
    if {![dict exists $standard drafts]} {
        error [mc "This account has no drafts folder."]
    }
    set folder [dict get $standard drafts]

    set dir [folders::path $id $folder]
    folderops::make_maildir $dir
    incr counter
    set base "[clock seconds].[pid]_d$counter.[info hostname]"
    send::write_mail $dir "$base:2,[flags $old]" $mail
    if {$old ne ""} {
        remove $old $sync
    }
    return [list $id $folder $base]
}

# The flags for a draft that replaces the draft <old>: the star (F) stays
proc drafts::flags {old} {
    if {$old ne ""} {
        foreach file [find $old] {
            if {[regexp {:2,[A-Za-z]*F} [file tail $file]]} {
                return DFS
            }
        }
    }
    return DS
}

# Delete a draft, but not while mbsync works on the account
proc drafts::remove {reference {sync 1}} {
    mailops::when_free [lindex $reference 0] [list drafts::remove_now $reference $sync]
}

# Look the file up only now: mbsync may have renamed it in the meantime
proc drafts::remove_now {reference {sync 1}} {
    lassign $reference id folder
    mailops::destroy [find $reference]
    refresh $id $folder $sync
}

# The saved mail as bytes, to bring it back later ("" if it is missing)
proc drafts::read_file {reference} {
    set file [lindex [find $reference] 0]
    if {$file eq ""} {
        return ""
    }
    set fd [open $file rb]
    set bytes [read $fd]
    close $fd
    return $bytes
}

# Write a mail read with read_file back into its folder, as a new file.
# Returns its reference. like: the draft that takes its place until now, it
# has the star if there is one.
proc drafts::restore {reference bytes {like ""}} {
    variable counter
    lassign $reference id folder
    set dir [folders::path $id $folder]
    folderops::make_maildir $dir
    incr counter
    set base "[clock seconds].[pid]_d$counter.[info hostname]"
    send::write_mail $dir "$base:2,[flags $like]" $bytes
    refresh $id $folder
    return [list $id $folder $base]
}

# Show the change in the left column, and in the list if this folder is
# shown there; with sync = 1 also fetch in 5 seconds
proc drafts::refresh {id folder {sync 1}} {
    foldertree::fill
    if {$convlist::id eq $id && $convlist::folder eq $folder} {
        convlist::show $id $folder
    }
    if {$sync} {
        mailops::sync_soon $id
    }
}

# --- Opening a draft again -----------------------------------------------------------------

# The reference of a draft file: the part of the name before ":" or ","
proc drafts::reference {id folder file} {
    regexp {^[^:,]+} [file tail $file] base
    return [list $id $folder $base]
}

# The recipients of a header, for the fields of the window. Unlike a
# reply, an unfinished entry like "Hans" stays: it is the user's own text.
# Split first, then decode (see the security note in lib/reply.tcl).
proc drafts::recipients {file header} {
    set result {}
    foreach raw [send::split_addresses [reply::raw_header $file $header]] {
        if {[regexp {^(.*)<([^<>]*)>\s*$} $raw -> name address]
                && [accounts::valid_address [string trim $address]]} {
            lappend result [reply::entry [reply::decode $name] [string trim $address]]
        } else {
            lappend result [reply::decode $raw]
        }
    }
    return [join $result ", "]
}

# All fields of a draft for the compose window, without attachments
proc drafts::fields {file id folder} {
    set result [dict create id $id draft [reference $id $folder $file] \
        subject [dict get [message::header $file] subject] \
        body [message::own_text $file 1]]
    foreach key {to cc bcc} {
        dict set result $key [recipients $file $key]
    }
    # "Sign" as it was when the draft was saved; other drafts do not have it
    switch -- [string trim [reply::raw_header $file x-kielmail-sign]] {
        yes { dict set result sign 1 }
        no  { dict set result sign 0 }
    }
    # The sender address; the window only takes it if it belongs to the account
    set from [lindex [send::split_addresses [reply::raw_header $file from]] 0]
    dict set result from [send::address_of $from]
    # The thread headers come back as they were saved
    dict set result in_reply_to [lindex [reply::message_ids [reply::raw_header $file in-reply-to]] 0]
    dict set result references [join [reply::message_ids [reply::raw_header $file references]] " "]
    return $result
}

# 1 if a mail is in the drafts folder of the shown account
proc drafts::is_draft {file} {
    set id $convlist::id
    if {$id eq ""} {
        return 0
    }
    set standard [folders::standard $id]
    if {![dict exists $standard drafts]} {
        return 0
    }
    set folder [file normalize [folders::path $id [dict get $standard drafts]]]
    return [expr {[file normalize [file dirname [file dirname $file]]] eq $folder}]
}

# Open a draft of the shown account. If a window already has it, that
# window comes to the front instead of a second copy.
proc drafts::open_file {file} {
    if {![file exists $file]} {
        mainwindow::status [mc "This mail is no longer available."] error
        return
    }
    # E.g. a draft from another program: saving would destroy its content
    if {[gpg::is_encrypted $file]} {
        tk_messageBox -parent . -icon info -title [mc "Edit draft"] \
            -message [mc "This mail is encrypted and cannot be opened for editing here."]
        return
    }
    if {[gpg::is_smime $file]} {
        tk_messageBox -parent . -icon info -title [mc "Edit draft"] \
            -message [mc "This mail uses S/MIME and cannot be opened for editing here."]
        return
    }
    set id $convlist::id
    set folder [dict get [folders::standard $id] drafts]
    set open [compose::window_of_draft [reference $id $folder $file]]
    if {$open ne ""} {
        wm deiconify $open
        raise $open
        focus $open.text
        return
    }
    set values [fields $file $id $folder]
    if {[catch {forward::copy_attachments $file 1} copied]} {
        mainwindow::status [mc "The attachments could not be copied: %s" $copied] error
        return
    }
    lassign $copied temp files failed
    dict set values attachments $files
    dict set values temp_folder $temp
    set w [compose::open_window $id $values]
    # Say what would get lost, before anything is saved over the draft
    if {[llength $failed] > 0} {
        tk_messageBox -parent $w -icon warning -title [mc "Edit draft"] \
            -message [mc "These attachments could not be copied:"] \
            -detail [join $failed \n]
    }
    drafts::say_unnamed $w $file [mc "Edit draft"]
    if {[message::has_html $file]} {
        tk_messageBox -parent $w -icon info -title [mc "Edit draft"] \
            -message [mc "This draft contains HTML. KielMail only writes plain text, so its formatting is lost when you save or send it."]
    }
}

# Say which parts the window could not take over (also for templates).
# w: the new window; title: for the message
proc drafts::say_unnamed {w file title} {
    set types [message::unnamed_types $file]
    if {[llength $types] == 0} {
        return
    }
    tk_messageBox -parent $w -icon warning -title $title \
        -message [mc "Some parts have no file name, e.g. pictures inside of the text. KielMail cannot take them over; they are lost when you save or send:"] \
        -detail [join $types \n]
}

# Enter, double click, menu: open the newest draft of the selected
# conversation. Returns 0 if the shown folder is not the drafts folder.
proc drafts::open_selected {} {
    set current [convops::current]
    if {$current eq ""} {
        return 0
    }
    lassign $current id folder conversation
    set standard [folders::standard $id]
    if {![dict exists $standard drafts] || $folder ne [dict get $standard drafts]} {
        return 0
    }
    set files [convops::current_files [dict get $conversation here]]
    if {[llength $files] == 0} {
        return 0
    }
    open_file [lindex $files end]
    return 1
}
