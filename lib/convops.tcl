# KielMail - actions on the selected conversation (DESIGN.md, section 17)
#
# Archive (a), delete (d, Del), read/unread (N), star (F), move (s);
# from the keys,
# the menu "Message" and the toolbar. Only the mails of the conversation
# in the shown folder are affected; own replies stay in the sent folder.
# In search results no folder is shown (folder ""): the actions affect the
# mails in "here", in whatever folder they are (DESIGN.md, section 20).
# The work itself is done by mailops.tcl.
#
# With several conversations selected (convlist.tcl) an action covers all
# of them.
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
    # Search results come from several folders: no folder counts as shown
    set folder [expr {$convlist::query eq "" ? $convlist::folder : ""}]
    return [list $convlist::id $folder \
        [lindex $convlist::conversations $index] $index]
}

# Run an action when mbsync is not busy (mailops::when_free). The files
# are looked up again then: a fetch may have renamed them meanwhile.
proc convops::start {action} {
    set job [job]
    if {$job eq ""} {
        return
    }
    mailops::when_free [lindex $job 0] [list convops::run $action {*}$job]
}

# What an action works on: list {id folder groups unread flagged index}.
# groups: the files of each conversation. unread, flagged: 1 if that is
# true for any of them. index: its place in the list, -1 = several
# conversations. "" if nothing is selected.
proc convops::job {} {
    set several [convlist::marked_conversations]
    if {[llength $several] > 0} {
        set unread 0
        set flagged 0
        set groups {}
        foreach c $several {
            lappend groups [dict get $c here]
            set unread [expr {$unread || [dict get $c unread]}]
            set flagged [expr {$flagged || [dict get $c flagged]}]
        }
        set folder [expr {$convlist::query eq "" ? $convlist::folder : ""}]
        return [list $convlist::id $folder $groups $unread $flagged -1]
    }
    set current [current]
    if {$current eq ""} {
        return ""
    }
    lassign $current id folder conversation index
    return [list $id $folder [list [dict get $conversation here]] \
        [dict get $conversation unread] [dict get $conversation flagged] $index]
}

proc convops::archive {}     { start archive }

# Key "a": ask first, the default answer is "no" (DESIGN.md, section 16)
proc convops::archive_asking {} {
    set job [job]
    if {$job eq ""} {
        return
    }
    # The third value of the job holds one entry per conversation
    set count [llength [lindex $job 2]]
    if {$count == 1} {
        set question [mc "Archive the selected conversation?"]
    } else {
        set question [mc "Archive the %d selected conversations?" $count]
    }
    set reply [tk_messageBox -parent . -icon question -type yesno -default no \
        -title [mc "Archive"] -message $question]
    if {$reply eq "yes"} {
        start archive                    ;# looks up the selection again
    }
}

proc convops::delete {}      { start delete }
proc convops::toggle_read {} { start toggle_read }
proc convops::toggle_star {} { start toggle_star }

# Move: first choose the folder (dialog), then move like the others
proc convops::move {} {
    set job [job]
    if {$job eq ""} {
        return
    }
    lassign $job id folder
    set target [folderpick::choose $id $folder [mc "Move to"] [mc "Move"]]
    if {$target eq ""} {
        return
    }
    mailops::when_free $id [list convops::run move {*}$job $target]
}

# Do an action. folder: the shown folder, "" for search results;
# groups: for each conversation its files in this folder;
# unread, flagged: state of the conversations; index: place in the list
# when the action was started, -1 = several conversations; target: folder
# for "move".
proc convops::run {action id folder groups unread flagged index {target ""}} {
    set here [concat {*}$groups]
    set files [current_files $here]
    # The newest mail of each conversation, for "unread" and "star"
    set newest {}
    foreach group $groups {
        lappend newest {*}[lrange [current_files $group] end end]
    }
    if {[llength $files] == 0} {
        return                           ;# gone meanwhile (e.g. deleted elsewhere)
    }
    # The action may have waited for a fetch. If something else is selected
    # or shown by now, that must stay as it is: selecting a mail would mark
    # it as read. In the same list the place may have changed as well.
    set several [expr {$index < 0}]
    set index [expr {[is_selected $here] ? $convlist::selected : -1}]
    # Search: to recognize the conversation afterwards (reload_next)
    set ids [expr {$convlist::query ne "" ? [message_ids $files] : {}}]
    set standard [folders::standard $id]
    set removed 0                        ;# 1 if the conversation leaves the list
    # catch returns 1 for an error and 2 for "return" (action stopped,
    # e.g. a question answered with "no")
    set code [catch {
        switch $action {
            archive {
                # Search: mails already in the archive stay where they are
                if {$folder eq "" && [dict exists $standard archive]} {
                    set files [outside_archive $files $id [dict get $standard archive]]
                }
                # Already in the archive (or one of its years): nothing to do
                if {[llength $files] == 0 || [in_archive $folder $standard]} {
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
                # Search: mails already in the target folder stay there
                set files [outside_folder $files [folders::path $id $target]]
                if {[llength $files] == 0} {
                    mainwindow::status [mc "The conversation is already in this folder."]
                    return
                }
                mailops::move $files $id $target
                set removed 1
            }
            toggle_read {
                # Something unread: all read; otherwise the newest unread
                if {$unread} {
                    mailops::flag $files S 1
                } else {
                    mailops::flag $newest S 0
                }
            }
            toggle_star {
                # A star somewhere: remove all; otherwise star the newest
                if {$flagged} {
                    mailops::flag $files F 0
                } else {
                    mailops::flag $newest F 1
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
    # Show the new state; after archive or delete the next conversation.
    # Always the list that is shown now (see above).
    if {$several && $removed} {
        # Several: after moving them away nothing is selected, so that no
        # further mail counts as read. Otherwise the selection stays.
        convlist::unmark $here
    }
    if {$several || !$removed || $index < 0} {
        convlist::show $convlist::id $convlist::folder
    } elseif {$convlist::query ne ""} {
        convlist::reload_next $index $ids
    } else {
        convlist::reload_select $index
    }
    foldertree::fill 0                   ;# the list is up to date already
    mailops::sync_soon $id
}

# 1 if the selected conversation is the one with these mails
proc convops::is_selected {files} {
    set current [current]
    if {$current eq ""} {
        return 0
    }
    set uids [lmap file $files {threads::uid $file}]
    foreach file [dict get [lindex $current 2] here] {
        if {[threads::uid $file] in $uids} {
            return 1
        }
    }
    return 0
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

# The Message-IDs of mails (one call of mhdr for all of them)
proc convops::message_ids {files} {
    if {[catch {exec -ignorestderr mhdr -h message-id << [join $files \n]} text]} {
        return {}
    }
    return [reply::message_ids $text]
}

# The files that are not directly in the given folder (full path)
proc convops::outside_folder {files dir} {
    return [lmap file $files {
        if {[file dirname [file dirname $file]] eq $dir} {
            continue
        }
        set file
    }]
}

# 1 if the folder is the archive or lies below it (e.g. one of its years).
# standard: dict role -> folder (folders::standard)
proc convops::in_archive {folder standard} {
    if {![dict exists $standard archive]} {
        return 0
    }
    set archive [dict get $standard archive]
    return [expr {$folder eq $archive || [folders::below $folder $archive]}]
}

# The files that are neither in the archive folder nor below it
proc convops::outside_archive {files id archive} {
    set top [folders::path $id $archive]
    return [lmap file $files {
        set dir [file dirname [file dirname $file]]
        if {$dir eq $top || [search::starts_with $dir $top/]} {
            continue
        }
        set file
    }]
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
        # Characters with a meaning for glob, if a name has them
        set pattern [string map {\\ \\\\ * \\* ? \\? \[ \\\[ \] \\\] \{ \\\{ \} \\\}} $uid]
        foreach found [glob -nocomplain -types f -directory $dir cur/$pattern* new/$pattern*] {
            # Not another mail whose name only begins in the same way
            if {[threads::uid $found] eq $uid} {
                lappend result $found
                break
            }
        }
    }
    return $result
}

# --- One mail (menu "More" and right click on a card) -----------------------------
# The same actions for a single mail, in the folder where it is (e.g. an
# own reply in the sent folder). DESIGN.md, sections 4 and 16.

proc convops::mail {action file} {
    set id $convlist::id
    if {$id eq ""} {
        return
    }
    set target ""
    if {$action eq "move"} {
        set target [folderpick::choose $id [folder_of $id $file] [mc "Move to"] [mc "Move"]]
        if {$target eq ""} {
            return
        }
    }
    mailops::when_free $id [list convops::mail_now $action $id $file $target]
}

# Folder name of a mail file: path between the account folder and cur/new
proc convops::folder_of {id file} {
    set dir [file dirname [file dirname $file]]
    set root [folders::path $id ""]
    return [string range $dir [string length $root]+1 end]
}

proc convops::mail_now {action id file target} {
    set files [current_files [list $file]]
    if {[llength $files] == 0} {
        return
    }
    set file [lindex $files 0]
    set ids [message_ids $files]
    set folder [folder_of $id $file]
    set flags ""
    regexp {:2,([A-Za-z]*)$} [file tail $file] -> flags
    # Was it the only mail of the selected conversation the list shows?
    # Then, if it is moved away, the whole conversation is done with.
    set current [current]
    set only [expr {$current ne ""
        && [current_files [dict get [lindex $current 2] here]] eq $files}]
    set removed 0
    set code [catch {
        switch $action {
            archive {
                # Moving it again would only rename it, and mbsync would
                # take it for a new mail
                if {[in_archive $folder [folders::standard $id]]} {
                    mainwindow::status [mc "This mail is already in the archive."]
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
                set removed [delete_files $files $id $folder [folders::standard $id]]
            }
            move {
                mailops::move $files $id $target
                set removed 1
            }
            toggle_read { mailops::flag $files S [expr {[string first S $flags] < 0}] }
            toggle_star { mailops::flag $files F [expr {[string first F $flags] < 0}] }
        }
    } err]
    if {$code == 1} {
        mainwindow::status [mc "The action failed: %s" $err] error
        return
    } elseif {$code == 2} {
        return
    }
    # Load the list again. If the conversation has no mail in this folder
    # any more, it is gone: then the next one is selected.
    set index $convlist::selected
    convlist::show $convlist::id $convlist::folder
    # In search results the moved mail can still be a hit, or another copy
    # of it has taken its place.
    if {$index >= 0 && ($convlist::selected < 0
            || ($convlist::query ne "" && $only && $removed))} {
        if {$convlist::query ne ""} {
            convlist::reload_next $index $ids
        } else {
            convlist::reload_select $index
        }
    }
    foldertree::fill 0                   ;# the list is up to date already
    mailops::sync_soon $id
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
