# KielMail - folder actions from the right-click menu of the left column
# (DESIGN.md, section 18): new folder, rename, delete, mark all as read.
#
# mbsync can create folders on the server and delete empty ones, but it
# cannot rename them. So:
#   new folder:  create it locally, fetch       -> mbsync creates it on the server
#   delete:      move the mails to the trash, fetch (server folder gets empty),
#                remove cur/, fetch again        -> mbsync deletes it on the server
#   rename:      new folder, move the mails into it, delete the old one as above
#
# Usage:
#   folderops::new_folder <id> <parent>   ;# asks for the name
#   folderops::rename_folder <id> <name> <shown>  ;# asks for the new name
#   folderops::delete_folder <id> <name> <shown>  ;# asks before deleting
#   folderops::mark_read <id> <name>

namespace eval folderops {
    variable answer ""         ;# button pressed in the name dialog
    variable newname ""        ;# text in the name dialog
}

# --- Helpers ------------------------------------------------------------------------

# Name of a folder below a parent ("" = top level)
proc folderops::child {parent name} {
    if {$parent eq ""} {
        return $name
    }
    return $parent/$name
}

# Parent of a folder ("INBOX/Vereine/Segeln" -> "INBOX/Vereine")
proc folderops::parent {name} {
    return [join [lrange [split $name /] 0 end-1] /]
}

# Parent for a new folder on the top level: on servers that keep all
# folders below INBOX (Dovecot), the standard folders are there, too
proc folderops::top_parent {id} {
    dict for {role name} [folders::standard $id] {
        if {[string match INBOX/* $name]} {
            return INBOX
        }
    }
    return ""
}

# 1 if the folder has subfolders
proc folderops::has_children {id name} {
    foreach other [folders::all $id] {
        if {[string match $name/* $other]} {
            return 1
        }
    }
    return 0
}

# Number of mails in a folder
proc folderops::count {path} {
    return [llength [concat \
        [glob -nocomplain -types f -directory [file join $path cur] *] \
        [glob -nocomplain -types f -directory [file join $path new] *]]]
}

# Problem with a new name, translated; "" if the name is fine
proc folderops::check_name {id parent name} {
    if {$name eq ""} {
        return [mc "Please enter a name."]
    }
    # "/" and "." separate the levels on the server; this also excludes
    # names starting with a dot (hidden directories)
    if {[string first / $name] >= 0 || [string first . $name] >= 0} {
        return [mc "The name must not contain \"/\" or \".\"."]
    }
    # Compared without case: two folders "Kiel" and "kiel" would be
    # confusing, and some servers treat them as the same
    set new [string tolower [child $parent $name]]
    foreach other [folders::all $id] {
        if {[string tolower $other] eq $new} {
            return [mc "A folder with this name already exists."]
        }
    }
    return ""
}

# Create an empty Maildir folder
proc folderops::make_maildir {path} {
    foreach sub {cur new tmp} {
        file mkdir [file join $path $sub]
    }
}

# Move all mails from one folder to another. The part ",U=<number>" is
# removed from the file name: it is the number of the mail on the server
# in the OLD folder and would confuse mbsync (DESIGN.md, section 16).
proc folderops::move_mails {from to} {
    foreach sub {cur new} {
        foreach file [glob -nocomplain -types f -directory [file join $from $sub] *] {
            regsub {,U=[0-9]+} [file tail $file] "" newname
            file rename $file [file join $to $sub $newname]
        }
    }
}

# Refuse folder actions while mbsync works on the account
proc folderops::busy {id} {
    if {[fetch::busy $id]} {
        tk_messageBox -parent . -icon info -title "KielMail" \
            -message [mc "Mail is being fetched for this account right now. Please try again in a moment."]
        return 1
    }
    return 0
}

# Show an error of a file operation or a tool
proc folderops::show_error {message detail} {
    tk_messageBox -parent . -icon error -title "KielMail" \
        -message $message -detail $detail
}

# --- Dialog for a folder name -----------------------------------------------------------

# Ask for a name. Returns "" if cancelled. The name is checked; on a
# problem the dialog says so and opens again with the text typed.
proc folderops::ask_name {id parent title prompt button {initial ""}} {
    variable answer
    variable newname
    set newname $initial
    while 1 {
        set d .askfolder
        toplevel $d -background [theme::color bg]
        wm title $d $title
        wm transient $d .
        set answer ""
        ttk::frame $d.f -padding 12
        pack $d.f -fill both -expand 1
        ttk::label $d.f.l -text $prompt
        ttk::entry $d.f.e -width 32 -textvariable ::folderops::newname
        ttk::button $d.f.ok -text $button -command {set ::folderops::answer ok}
        ttk::button $d.f.cancel -text [mc "Cancel"] -command {set ::folderops::answer cancel}
        grid $d.f.l - - -sticky w
        grid $d.f.e - - -sticky ew -pady 8
        grid x $d.f.cancel $d.f.ok -sticky e -padx {6 0}
        grid columnconfigure $d.f 0 -weight 1
        bind $d <Return> {set ::folderops::answer ok}
        bind $d <Escape> {set ::folderops::answer cancel}
        wm protocol $d WM_DELETE_WINDOW {set ::folderops::answer cancel}
        $d.f.e selection range 0 end
        focus $d.f.e
        grab $d
        # Wait here until a button sets the answer
        vwait ::folderops::answer
        destroy $d
        if {$answer ne "ok"} {
            return ""
        }
        set name [string trim $newname]
        set problem [check_name $id $parent $name]
        if {$problem eq ""} {
            return $name
        }
        tk_messageBox -parent . -icon warning -title $title -message $problem
    }
}

# --- New folder --------------------------------------------------------------------------

# parent: folder name, or "" for the top level of the account
proc folderops::new_folder {id parent} {
    if {[busy $id]} {
        return
    }
    if {$parent eq ""} {
        set parent [top_parent $id]
    }
    set name [ask_name $id $parent [mc "New folder"] \
        [mc "Name of the new folder:"] [mc "Create"]]
    if {$name eq ""} {
        return
    }
    if {[catch {make_maildir [folders::path $id [child $parent $name]]} err]} {
        show_error [mc "The folder could not be created."] $err
        return
    }
    foldertree::fill
    fetch::add $id                       ;# mbsync creates it on the server
}

# --- Rename ---------------------------------------------------------------------------------

proc folderops::rename_folder {id name shown} {
    if {[busy $id]} {
        return
    }
    set parent [parent $name]
    set newname [ask_name $id $parent [mc "Rename folder"] \
        [mc "New name of the folder \"%s\":" $shown] [mc "Rename"] $shown]
    if {$newname eq ""} {
        return
    }
    set from [folders::path $id $name]
    set to   [folders::path $id [child $parent $newname]]
    if {[catch {
        make_maildir $to
        move_mails $from $to
    } err]} {
        show_error [mc "The folder could not be renamed."] $err
        foldertree::fill
        return
    }
    foldertree::fill
    # The new folder and its mails go to the server; the old one is
    # empty now and is deleted in two more steps
    fetch::then $id [list folderops::remove_step2 $id $name]
}

# --- Delete --------------------------------------------------------------------------------------

proc folderops::delete_folder {id name shown} {
    if {[busy $id]} {
        return
    }
    set path [folders::path $id $name]
    set n [count $path]
    set standard [folders::standard $id]

    # Mails go to the trash; without a trash folder only empty folders
    if {$n > 0 && ![dict exists $standard trash]} {
        tk_messageBox -parent . -icon warning -title [mc "Delete folder"] \
            -message [mc "The folder \"%s\" is not empty and the account has no trash folder. Please move the mails to another folder first." $shown]
        return
    }
    set detail [expr {$n > 0 ? [mc "Mails in it: %d. They are moved to the trash." $n] : ""}]
    set reply [tk_messageBox -parent . -icon question -type yesno -default no \
        -title [mc "Delete folder"] -message [mc "Delete the folder \"%s\"?" $shown] \
        -detail $detail]
    if {$reply ne "yes"} {
        return
    }
    if {$n > 0} {
        set trash [folders::path $id [dict get $standard trash]]
        if {[catch {move_mails $path $trash} err]} {
            show_error [mc "The mails could not be moved to the trash."] $err
            foldertree::fill
            return
        }
    }
    foldertree::fill
    # Fetch: the folder on the server gets empty, then step 2
    fetch::then $id [list folderops::remove_step2 $id $name]
}

# Step 2 of deleting: the folder is empty on both sides now. Removing
# cur/ marks it as deleted for mbsync ("Remove Both"), then fetch again.
# ok: 0 if the fetch before failed; then the empty folder simply stays.
proc folderops::remove_step2 {id name ok} {
    if {!$ok} {
        return                           ;# the status line shows the error
    }
    set path [folders::path $id $name]
    if {[count $path] > 0} {
        return                           ;# new mails arrived meanwhile: keep it
    }
    file delete -force [file join $path cur]
    foldertree::fill
    fetch::then $id [list folderops::remove_step3 $id $name]
}

# Step 3: mbsync has deleted the folder on the server; remove the rest
# of the local folder (new/, tmp/, the state file of mbsync).
# If mbsync could not delete it, the folder appears again after the next
# fetch: then nothing is lost.
proc folderops::remove_step3 {id name ok} {
    set path [folders::path $id $name]
    # Only if no subfolder appeared meanwhile and no mails are left
    if {$ok && ![has_children $id $name] && [count $path] == 0} {
        file delete -force $path
    }
    foldertree::fill
}

# --- Mark all as read ---------------------------------------------------------------------------

# With mblaze: minc moves new mails from new/ to cur/, mlist -s lists
# the unread ones, mflag -S marks them as read (list given on stdin).
proc folderops::mark_read {id name} {
    if {[busy $id]} {
        return
    }
    set path [folders::path $id $name]
    if {[catch {
        exec minc $path
        set unread [exec mlist -s $path]
        if {$unread ne ""} {
            exec mflag -S << $unread
        }
    } err]} {
        show_error [mc "The mails could not be marked as read."] $err
    }
    foldertree::fill
    fetch::add $id                       ;# the server learns it with the next fetch
}
