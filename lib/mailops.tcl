# KielMail - actions on mails: move, archive, delete, flags
# (DESIGN.md, sections 16 and 17)
#
# All procedures take full paths of mail files. The server learns about
# the changes with the next fetch; sync_soon starts one 5 seconds after
# the last action.
#
# Usage:
#   mailops::when_free <id> <cmd>          ;# run cmd when mbsync is not busy
#   mailops::move <files> <id> <folder>    ;# into another folder
#   mailops::archive <files> <id>          ;# into the year folders of the archive
#   mailops::destroy <files>               ;# delete for ever
#   mailops::flag <files> <flag> <on>      ;# S = read, F = star; on 1 or 0
#   mailops::empty <id> <folder>           ;# delete all mails of a folder
#   mailops::sync_soon <id>                ;# fetch the account in 5 seconds

namespace eval mailops {
    variable timers            ;# timers(<id>) = "after" id of the planned fetch
    array set timers {}
}

# Run a command as soon as mbsync does not work on the account. While a
# fetch runs, check again every half second (DESIGN.md, section 17).
# cmd is a list (command and arguments), it is never evaluated as script.
proc mailops::when_free {id cmd} {
    if {[fetch::busy $id]} {
        after 500 [list mailops::when_free $id $cmd]
        return
    }
    {*}$cmd
}

# Fetch the account 5 seconds after the last action; every further action
# moves the time back, so several actions end up in one fetch.
proc mailops::sync_soon {id} {
    variable timers
    if {[info exists timers($id)]} {
        after cancel $timers($id)
    }
    set timers($id) [after 5000 [list fetch::add $id]]
}

# Move mails into a folder. The part ",U=<number>" is removed from the
# file name: it is the number of the mail in the OLD folder on the
# server and would confuse mbsync (DESIGN.md, section 16). The flags
# (":2,S" ...) stay. Mails from new/ go to new/, the others to cur/.
# Returns the new paths.
proc mailops::move {files id folder} {
    set target [folders::path $id $folder]
    folderops::make_maildir $target      ;# e.g. a new year folder
    set result {}
    foreach file $files {
        set sub [file tail [file dirname $file]]      ;# cur or new
        regsub {,U=[0-9]+} [file tail $file] "" name
        set new [file join $target $sub $name]
        file rename $file $new
        lappend result $new
    }
    return $result
}

# Archive: every mail into "<archive folder>/<year>", the year from the
# date of the mail, not from today (DESIGN.md, section 16). Missing year
# folders are created without asking. Returns "" or an error text.
proc mailops::archive {files id} {
    set standard [folders::standard $id]
    if {![dict exists $standard archive]} {
        return [mc "This account has no archive folder. Please choose one in \"Edit accounts\", tab \"Folders\"."]
    }
    set archive [dict get $standard archive]
    foreach file $files {
        move [list $file] $id $archive/[year $file]
    }
    return ""
}

# Year of a mail: header "Date:" (mhdr -D gives seconds since 1970),
# otherwise the time of the file
proc mailops::year {file} {
    if {[catch {exec -ignorestderr mhdr -D -h date $file} time]
            || ![string is integer -strict [string trim $time]]} {
        set time [file mtime $file]
    }
    return [clock format [string trim $time] -format %Y]
}

# Delete mails for ever. mbsync deletes them on the server with the next
# fetch ("Expunge Both").
proc mailops::destroy {files} {
    foreach file $files {
        file delete $file
    }
}

# Set (on 1) or remove (on 0) a flag: S = read, F = star.
# Mails in new/ first go to cur/ (minc, like every Maildir program),
# because flags belong to mails in cur/. Then mflag changes the names.
proc mailops::flag {files flag on} {
    # minc works on whole folders; it prints the new names
    set new_name {}
    set folders {}
    foreach file $files {
        if {[file tail [file dirname $file]] eq "new"} {
            set dir [file dirname [file dirname $file]]
            if {$dir ni $folders} {
                lappend folders $dir
            }
        }
    }
    foreach dir $folders {
        foreach moved [split [exec -ignorestderr minc $dir] \n] {
            dict set new_name [threads::uid $moved] $moved
        }
    }
    set list {}
    foreach file $files {
        set uid [threads::uid $file]
        lappend list [expr {[dict exists $new_name $uid] ? [dict get $new_name $uid] : $file}]
    }
    # mflag: upper case letter sets the flag, lower case removes it
    set option [expr {$on ? "-[string toupper $flag]" : "-[string tolower $flag]"}]
    exec -ignorestderr mflag $option << [join $list \n]
}

# All mails of a folder (cur/ and new/)
proc mailops::files_of {id folder} {
    set dir [folders::path $id $folder]
    return [concat \
        [glob -nocomplain -types f -directory [file join $dir cur] *] \
        [glob -nocomplain -types f -directory [file join $dir new] *]]
}

# Delete all mails of a folder for ever (trash, spam)
proc mailops::empty {id folder} {
    destroy [files_of $id $folder]
}
