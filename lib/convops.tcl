# KielMail - actions on the selected conversation (DESIGN.md, section 17)
#
# Archive (a), delete (d, Del), read/unread (N), star (F), move (s);
# from the keys,
# the menu "Message" and the toolbar. Only the mails of the conversation
# in the shown folder are affected; own replies stay in the sent folder.
# The work itself is done by mailops.tcl.
#
# Usage:
#   convops::archive / delete / toggle_read / toggle_star / move
#   convops::empty_folder <id> <folder> <shown>   ;# trash and spam

namespace eval convops {}

# The selected conversation: list {id folder conversation index},
# or "" if nothing is selected
proc convops::current {} {
    set index $convlist::selected
    if {$index < 0 || $convlist::id eq ""} {
        return ""
    }
    return [list $convlist::id $convlist::folder \
        [lindex $convlist::conversations $index] $index]
}

# Run an action when mbsync is not busy (mailops::when_free). The files
# are looked up again then: a fetch may have renamed them meanwhile.
proc convops::start {action} {
    set current [current]
    if {$current eq ""} {
        return
    }
    lassign $current id folder conversation index
    mailops::when_free $id [list convops::run $action $id $folder \
        [dict get $conversation here] [dict get $conversation unread] \
        [dict get $conversation flagged] $index]
}

proc convops::archive {}     { start archive }
proc convops::delete {}      { start delete }
proc convops::toggle_read {} { start toggle_read }
proc convops::toggle_star {} { start toggle_star }

# Move: first choose the folder (dialog), then move like the others
proc convops::move {} {
    set current [current]
    if {$current eq ""} {
        return
    }
    lassign $current id folder conversation index
    set target [folderpick::choose $id $folder [mc "Move to"] [mc "Move"]]
    if {$target eq ""} {
        return
    }
    mailops::when_free $id [list convops::run move $id $folder \
        [dict get $conversation here] [dict get $conversation unread] \
        [dict get $conversation flagged] $index $target]
}

# Do an action. here: files of the conversation in this folder;
# unread, flagged: state of the conversation; index: its place in the list;
# target: folder for "move".
proc convops::run {action id folder here unread flagged index {target ""}} {
    set files [current_files $here]
    if {[llength $files] == 0} {
        return                           ;# gone meanwhile (e.g. deleted elsewhere)
    }
    set standard [folders::standard $id]
    set removed 0                        ;# 1 if the conversation leaves the list
    # catch returns 1 for an error and 2 for "return" (action stopped,
    # e.g. a question answered with "no")
    set code [catch {
        switch $action {
            archive {
                set archive [expr {[dict exists $standard archive] ? [dict get $standard archive] : ""}]
                # Already in the archive (or one of its years): nothing to do
                if {$archive ne "" && ($folder eq $archive || [string match $archive/* $folder])} {
                    mainwindow::status [mc "The conversation is already in the archive."]
                    return
                }
                set problem [mailops::archive $files $id]
                if {$problem ne ""} {
                    tk_messageBox -parent . -icon warning -title "KielMail" -message $problem
                    return
                }
                set removed 1
            }
            delete {
                set removed [delete_files $files $id $folder $standard]
            }
            move {
                mailops::move $files $id $target
                set removed 1
            }
            toggle_read {
                # Something unread: all read; otherwise the newest unread
                if {$unread} {
                    mailops::flag $files S 1
                } else {
                    mailops::flag [list [newest $files]] S 0
                }
            }
            toggle_star {
                # A star somewhere: remove all; otherwise star the newest
                if {$flagged} {
                    mailops::flag $files F 0
                } else {
                    mailops::flag [list [newest $files]] F 1
                }
            }
        }
    } err]
    if {$code == 1} {
        mainwindow::status [mc "The action failed: %s" $err] error
        return
    } elseif {$code == 2} {
        return
    }
    # Show the new state; after archive or delete the next conversation
    if {$removed} {
        convlist::reload_select $index
    } else {
        convlist::show $id $folder
    }
    foldertree::fill
    mailops::sync_soon $id
}

# Delete: into the trash; in the trash itself for ever, after asking.
# Returns 1 if the mails were removed from the folder.
proc convops::delete_files {files id folder standard} {
    if {![dict exists $standard trash]} {
        tk_messageBox -parent . -icon warning -title "KielMail" \
            -message [mc "This account has no trash folder. Please choose one in \"Edit accounts\", tab \"Folders\"."]
        return 0
    }
    set trash [dict get $standard trash]
    if {$folder eq $trash} {
        set reply [tk_messageBox -parent . -icon question -type yesno -default no \
            -title [mc "Delete for ever"] \
            -message [mc "Delete these mails for ever? Mails: %d" [llength $files]]]
        if {$reply ne "yes"} {
            return 0
        }
        mailops::destroy $files
    } else {
        mailops::move $files $id $trash
    }
    return 1
}

# The newest of some mail files (by the date in the conversation list:
# the files of "here" are in the order of time, oldest first)
proc convops::newest {files} {
    return [lindex $files end]
}

# The paths of mails now. A file renamed by mbsync or mflag meanwhile is
# found again by its uid (threads::uid) in cur/ or new/ of its folder.
proc convops::current_files {files} {
    set result {}
    foreach file $files {
        if {[file exists $file]} {
            lappend result $file
            continue
        }
        set dir [file dirname [file dirname $file]]
        set uid [threads::uid $file]
        set found [glob -nocomplain -types f -directory $dir cur/$uid* new/$uid*]
        if {[llength $found] > 0} {
            lappend result [lindex $found 0]
        }
    }
    return $result
}

# Right-click menu of the trash and the spam folder: delete all mails
# for ever, after asking (DESIGN.md, section 18)
proc convops::empty_folder {id folder shown} {
    set count [llength [mailops::files_of $id $folder]]
    if {$count == 0} {
        return
    }
    set reply [tk_messageBox -parent . -icon question -type yesno -default no \
        -title [mc "Empty folder"] \
        -message [mc "Delete all mails in \"%s\" for ever? Mails: %d" $shown $count]]
    if {$reply ne "yes"} {
        return
    }
    mailops::when_free $id [list convops::empty_now $id $folder]
}

proc convops::empty_now {id folder} {
    if {[catch {mailops::empty $id $folder} err]} {
        mainwindow::status [mc "The action failed: %s" $err] error
        return
    }
    # The list shows this folder: it is empty now
    if {$convlist::id eq $id && $convlist::folder eq $folder} {
        convlist::show $id $folder
    }
    foldertree::fill
    mailops::sync_soon $id
}
