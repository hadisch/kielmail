# KielMail - left column: accounts and their folders (DESIGN.md, section 18)
#
# The widget .left.tv (ttk::treeview) is created in mainwindow.tcl;
# this file fills it. Order per account:
#   Inbox, Drafts, Sent, Archive (with the years, newest first), Spam,
#   Trash, then the own folders alphabetically with their subfolders.
#
# Row ids:  account:<id>          one row per account
#           f:<id>:<folder name>  one row per folder, e.g. f:privat:INBOX/Kiel
# The tree takes a LIST of rows for the selection: always [list $row], as
# folder names may contain spaces or braces, e.g. "Gesendete Elemente".
#
# Usage:
#   foldertree::fill        ;# at start, after a fetch, after "Edit accounts"

namespace eval foldertree {
    variable tip_item ""      ;# row with the tooltip of the mouse pointer
    variable filled 0         ;# 1 once the tree has been filled
    variable inbox_unread     ;# inbox_unread(<id>) = unread mails in the inbox
    array set inbox_unread {}
}

# (Re)build the whole tree. Open/closed rows and the selection are kept.
# reload = 1: mails may have changed, the middle column is loaded again.
# 0: it has just been loaded (after an action, lib/convops.tcl).
proc foldertree::fill {{reload 1}} {
    variable filled
    if {$reload} {
        set ::convlist::outdated 1
    }
    set tv .left.tv

    # Remember which rows were there, which were open, which was selected
    set before [rows $tv {}]
    set open {}
    foreach row $before {
        if {[$tv item $row -open]} {
            lappend open $row
        }
    }
    set selected [$tv selection]

    $tv delete [$tv children {}]
    foreach id [accounts::ids] {
        # Accounts are open, other rows closed, unless known from before
        # The image is the dot of the storage display (quota.tcl)
        $tv insert {} end -id account:$id -text [accounts::get $id name] \
            -image [quota::image $id] -tags account -open 1
        fill_account $id
    }
    if {[llength [$tv children {}]] == 0} {
        $tv insert {} end -text [mc "No accounts set up yet"] -tags placeholder
    }

    # Rows that existed before keep their state
    if {$filled} {
        foreach row [rows $tv {}] {
            if {$row in $before} {
                $tv item $row -open [expr {$row in $open}]
            }
        }
        foreach row $selected {
            if {[$tv exists $row]} {
                $tv selection set [list $row]
            }
        }
    }
    set filled 1
    account_counts
}

# All rows below a row, at every level
proc foldertree::rows {tv parent} {
    set result {}
    foreach row [$tv children $parent] {
        lappend result $row {*}[rows $tv $row]
    }
    return $result
}

# Translated name of a standard folder (DESIGN.md, section 18),
# e.g. "inbox" -> "Posteingang"
proc foldertree::title {role} {
    set titles [dict create \
        inbox   [mc "Inbox"] \
        drafts  [mc "Drafts"] \
        templates [mc "Templates"] \
        sent    [mc "Sent mail"] \
        archive [mc "Archive folder"] \
        spam    [mc "Spam"] \
        trash   [mc "Trash"]]
    return [dict get $titles $role]
}

# The folders of one account
proc foldertree::fill_account {id} {
    set tv .left.tv

    # Standard folders first, in the fixed order
    set standard [folders::standard $id]
    foreach role $folders::roles {
        if {[dict exists $standard $role]} {
            set name [dict get $standard $role]
            # Image named like the role, e.g. img::inbox (DESIGN.md, section 18)
            $tv insert account:$id end -id f:$id:$name \
                -text [title $role] -image img::$role -open 0
        }
    }

    # All other folders
    set rest {}
    foreach name [folders::all $id] {
        if {$name ni [dict values $standard]} {
            lappend rest $name
        }
    }

    # Years of the archive below it, newest first
    set archive ""
    if {[dict exists $standard archive]} {
        set archive [dict get $standard archive]
        set years {}
        set others {}
        foreach name $rest {
            set parent [join [lrange [split $name /] 0 end-1] /]
            set last [lindex [split $name /] end]
            if {$parent eq $archive && [regexp {^[0-9]{4}$} $last]} {
                lappend years $name
            } else {
                lappend others $name
            }
        }
        foreach name [lsort -decreasing $years] {
            row $id $name img::year
        }
        set rest $others
    }

    # Own folders alphabetically by the name shown, i.e. without "INBOX/"
    set pairs {}
    foreach name $rest {
        set shown [expr {[string match INBOX/* $name] ? [string range $name 6 end] : $name}]
        lappend pairs [list [sort_key $shown] $name]
    }
    foreach pair [lsort -dictionary -index 0 $pairs] {
        set name [lindex $pair 1]
        # Other folders below the archive look like the years
        if {$archive ne "" && [folders::below $name $archive]} {
            row $id $name img::year
        } else {
            row $id $name
        }
    }

    show_counts $id $standard
}

# --- Counters (DESIGN.md, section 18) ---------------------------------------------
#   Inbox, Spam, own folders:   unread mails, row in bold (only if > 0)
#   Drafts:                     all mails, normal font
#   Templates, Sent, Archive (with years), Trash: no counter
proc foldertree::show_counts {id standard} {
    variable inbox_unread
    set tv .left.tv
    set counts [folders::counts $id]
    # Folders without a counter
    set silent {}
    foreach role {templates sent archive trash} {
        if {[dict exists $standard $role]} {
            lappend silent [dict get $standard $role]
        }
    }
    set archive [expr {[dict exists $standard archive] ? [dict get $standard archive] : ""}]
    set drafts  [expr {[dict exists $standard drafts]  ? [dict get $standard drafts]  : ""}]

    set inbox_unread($id) 0
    dict for {name pair} $counts {
        lassign $pair unread total
        set row f:$id:$name
        if {$name eq $drafts} {
            if {$total > 0} {
                $tv set $row count $total
            }
        } elseif {$name in $silent || ($archive ne "" && [folders::below $name $archive])} {
            continue
        } elseif {$unread > 0} {
            $tv set $row count $unread
            $tv item $row -tags unread           ;# name and number in bold
        }
        if {$name eq "INBOX"} {
            set inbox_unread($id) $unread
        }
    }
}

# Next to the account name: unread mails in the inbox, but only while
# the account is closed (when open, the inbox row shows the number).
# Also sets the dot on the tray icon (DESIGN.md, section 22).
proc foldertree::account_counts {} {
    variable inbox_unread
    set tv .left.tv
    set all 0                            ;# unread mails in all inboxes
    foreach id [accounts::ids] {
        set row account:$id
        set unread [expr {[info exists inbox_unread($id)] ? $inbox_unread($id) : 0}]
        incr all $unread
        if {![$tv item $row -open] && $unread > 0} {
            $tv set $row count $unread
        } else {
            $tv set $row count ""
        }
    }
    tray::mark_new [expr {$all > 0}]
}

# Key for sorting folder names like a German phone book:
# no difference between upper and lower case, umlauts like the plain
# letter (ä = a), and the levels compared one after the other.
# The character \x01 is smaller than all others, so "Vereine/Segeln"
# comes before "vereine-alt" (otherwise "-" would come before "/").
proc foldertree::sort_key {name} {
    set key [string tolower $name]
    set key [string map {ä a ö o ü u ß ss} $key]
    return [string map [list / \x01] $key]
}

# Row of a folder; created if missing, together with missing parent rows.
# image: img::year below the archive, otherwise the purple folder.
# Returns the row id.
proc foldertree::row {id name {image img::folder}} {
    set tv .left.tv
    set row f:$id:$name
    if {[$tv exists $row]} {
        return $row                      ;# e.g. a standard folder or a parent
    }
    set parts [split $name /]
    set parent [join [lrange $parts 0 end-1] /]
    # Top level and folders directly below INBOX: right under the account
    if {$parent eq "" || $parent eq "INBOX"} {
        set parent_row account:$id
    } else {
        set parent_row [row $id $parent $image]
    }
    $tv insert $parent_row end -id $row -text [lindex $parts end] \
        -image $image -open 1
    return $row
}

# Mouse over the left column: tooltip with the address of the account.
# Only when the mouse moves to another row, so the tip does not flicker.
proc foldertree::account_tip {tv x y} {
    variable tip_item
    set item [$tv identify item $x $y]
    if {$item eq $tip_item} {
        return
    }
    set tip_item $item
    tooltip::hide
    if {[string match account:* $item]} {
        set id [string range $item 8 end]          ;# text after "account:"
        # Address and, if known, the storage used; empty parts are left out
        set lines {}
        foreach line [list [accounts::get $id address] [quota::tip $id]] {
            if {$line ne ""} {
                lappend lines $line
            }
        }
        if {[llength $lines] > 0} {
            tooltip::schedule $tv [join $lines \n] pointer
        }
    }
}

# --- Right-click menu (DESIGN.md, section 18) -------------------------------------------

# Right click on a row: select it and show the menu.
# x, y: position in the tree; rootx, rooty: position on the screen.
proc foldertree::context_menu {tv x y rootx rooty} {
    set row [$tv identify item $x $y]
    if {$row eq ""} {
        return
    }
    # Account row or folder row; the placeholder has neither
    if {[regexp {^account:(.+)$} $row -> id]} {
        set name ""
    } elseif {![regexp {^f:([^:]+):(.*)$} $row -> id name]} {
        return
    }
    $tv selection set [list $row]
    set shown [$tv item $row -text]

    set m .left.menu
    destroy $m
    menu $m -tearoff 0
    # Values from the server are added as list elements, never as script
    $m add command -label [mc "New folder …"] \
        -command [list folderops::new_folder $id $name]
    if {$name ne ""} {
        # Own folder = not a standard folder; only without subfolders
        set own [expr {$name ni [dict values [folders::standard $id]]}]
        set real [file isdirectory [file join [folders::path $id $name] cur]]
        set alone [expr {![folderops::has_children $id $name]}]
        set change [expr {$own && $real && $alone ? "normal" : "disabled"}]
        $m add command -label [mc "Rename …"] -state $change \
            -command [list folderops::rename_folder $id $name $shown]
        $m add command -label [mc "Delete …"] -state $change \
            -command [list folderops::delete_folder $id $name $shown]
        $m add separator
        $m add command -label [mc "Mark all as read"] \
            -state [expr {$real ? "normal" : "disabled"}] \
            -command [list folderops::mark_read $id $name]
        # Trash and spam can be emptied (DESIGN.md, section 18)
        set standard [folders::standard $id]
        foreach {role label} [list trash [mc "Empty trash"] spam [mc "Empty spam"]] {
            if {[dict exists $standard $role] && [dict get $standard $role] eq $name} {
                $m add command -label $label \
                    -command [list convops::empty_folder $id $name $shown]
            }
        }
    }
    # The menu is created anew each time, so it gets the colours of the
    # current mode from the option database (theme.tcl)
    tk_popup $m $rootx $rooty
}

# Key c: choose a folder of the current account in the dialog of "Move to"
# and show it. During a search the current folder is offered as well:
# choosing it ends the search.
proc foldertree::change_folder {} {
    set id [search::account]
    if {$id eq ""} {
        return
    }
    set exclude [expr {$convlist::query eq "" ? $convlist::folder : ""}]
    set target [folderpick::choose $id $exclude [mc "Change folder"] [mc "Open"]]
    focus .mid.t                         ;# the keys work in the list again
    if {$target eq ""} {
        return
    }
    set row f:$id:$target
    # The row already selected reports no change: only the search ends
    if {$row eq [lindex [.left.tv selection] 0]} {
        convlist::end_search
        return
    }
    .left.tv selection set [list $row]
    .left.tv see $row                    ;# also opens the rows above it
}

# At start: select the inbox of the first account (DESIGN.md, section 17).
# The selection shows its conversations in the middle column.
proc foldertree::select_start {} {
    set id [lindex [accounts::ids] 0]
    if {$id eq ""} {
        return
    }
    set standard [folders::standard $id]
    if {[dict exists $standard inbox]} {
        set row f:$id:[dict get $standard inbox]
        .left.tv selection set [list $row]
        .left.tv see $row
    }
}
