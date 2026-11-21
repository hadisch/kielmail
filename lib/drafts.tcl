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
#   drafts::store <fields> <old>   ;# save, replace draft <old>; returns reference
#   drafts::remove <reference>     ;# delete it (waits for a running fetch)
#   drafts::refresh <id>           ;# show the change, fetch soon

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
proc drafts::store {fields old} {
    variable counter
    set id [dict get $fields id]
    set standard [folders::standard $id]
    if {![dict exists $standard drafts]} {
        error [mc "This account has no drafts folder."]
    }
    set folder [dict get $standard drafts]
    set mail [outgoing::build $fields]

    set dir [folders::path $id $folder]
    folderops::make_maildir $dir
    incr counter
    set base "[clock seconds].[pid]_d$counter.[info hostname]"
    send::write_mail $dir "$base:2,DS" $mail
    if {$old ne ""} {
        remove $old
    }
    return [list $id $folder $base]
}

# Delete a draft, but not while mbsync works on the account
proc drafts::remove {reference} {
    mailops::when_free [lindex $reference 0] [list drafts::remove_now $reference]
}

# Look the file up only now: mbsync may have renamed it in the meantime
proc drafts::remove_now {reference} {
    mailops::destroy [find $reference]
    refresh [lindex $reference 0]
}

# Show the change in the left column and the list; fetch in 5 seconds
proc drafts::refresh {id} {
    foldertree::fill
    if {$convlist::id eq $id} {
        convlist::show $convlist::id $convlist::folder
    }
    mailops::sync_soon $id
}
