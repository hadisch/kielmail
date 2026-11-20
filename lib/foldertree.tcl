# KielMail - left column: accounts and their folders (DESIGN.md, section 18)
#
# The widget .left.tv (ttk::treeview) is created in mainwindow.tcl;
# this file fills it. Order per account:
#   Inbox, Drafts, Sent, Archive (with the years, newest first), Spam,
#   Trash, then the own folders alphabetically with their subfolders.
#
# Row ids:  account:<id>          one row per account
#           f:<id>:<folder name>  one row per folder, e.g. f:privat:INBOX/Kiel
#
# Usage:
#   foldertree::fill        ;# at start, after a fetch, after "Edit accounts"

namespace eval foldertree {
    variable tip_item ""      ;# row with the tooltip of the mouse pointer
    variable filled 0         ;# 1 once the tree has been filled
}

# (Re)build the whole tree. Open/closed rows and the selection are kept.
proc foldertree::fill {} {
    variable filled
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
        $tv insert {} end -id account:$id -text [accounts::get $id name] \
            -tags account -open 1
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
                $tv selection set $row
            }
        }
    }
    set filled 1
}

# All rows below a row, at every level
proc foldertree::rows {tv parent} {
    set result {}
    foreach row [$tv children $parent] {
        lappend result $row {*}[rows $tv $row]
    }
    return $result
}

# The folders of one account
proc foldertree::fill_account {id} {
    set tv .left.tv
    # Translated names of the standard folders (DESIGN.md, section 18)
    set titles [dict create \
        inbox   [mc "Inbox"] \
        drafts  [mc "Drafts"] \
        sent    [mc "Sent mail"] \
        archive [mc "Archive folder"] \
        spam    [mc "Spam"] \
        trash   [mc "Trash"]]

    # Standard folders first, in the fixed order
    set standard [folders::standard $id]
    foreach role $folders::roles {
        if {[dict exists $standard $role]} {
            set name [dict get $standard $role]
            $tv insert account:$id end -id f:$id:$name \
                -text [dict get $titles $role] -open 0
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
            row $id $name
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
        row $id [lindex $pair 1]
    }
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
# Returns the row id.
proc foldertree::row {id name} {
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
        set parent_row [row $id $parent]
    }
    $tv insert $parent_row end -id $row -text [lindex $parts end] -open 1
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
        set address [accounts::get $id address]
        if {$address ne ""} {
            tooltip::schedule $tv $address pointer
        }
    }
}
