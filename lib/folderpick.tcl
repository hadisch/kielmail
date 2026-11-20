# KielMail - dialog to choose a folder of an account (DESIGN.md, section 17)
#
# A search field and a list. Typing filters the list (without regard to
# case, ä = a), Up/Down choose, Enter confirms, Esc cancels.
#
# Usage:
#   folderpick::choose <id> <exclude> <title> <button>
#       ;# returns the folder name (e.g. "INBOX/Vereine/Segeln") or ""

namespace eval folderpick {
    variable answer ""         ;# ok or cancel
    variable search ""         ;# text in the search field
    variable all {}            ;# list of {shown name} of all folders
    variable shown {}          ;# folder names in the list right now
}

# Name of a folder as in the left column: standard folders translated,
# without "INBOX/", subfolders with "/": "Archiv/2026", "Vereine/Segeln"
proc folderpick::folder_label {name standard} {
    # A standard folder or a folder below one: its translated name first
    dict for {role folder} $standard {
        if {$name eq $folder} {
            return [foldertree::title $role]
        }
        if {[string match $folder/* $name] && $role ne "inbox"} {
            return "[foldertree::title $role]/[string range $name [string length $folder]+1 end]"
        }
    }
    if {[string match INBOX/* $name]} {
        return [string range $name 6 end]
    }
    return $name
}

proc folderpick::choose {id exclude title button} {
    variable answer
    variable search
    variable all

    # All real folders of the account except the current one: the
    # standard folders in their order first, then the others alphabetically
    set standard [folders::standard $id]
    set first {}
    foreach role $folders::roles {
        if {[dict exists $standard $role] && [dict get $standard $role] ne $exclude} {
            set name [dict get $standard $role]
            lappend first [list [folder_label $name $standard] $name]
        }
    }
    set others {}
    foreach name [folders::all $id] {
        if {$name eq $exclude || $name in [dict values $standard]} {
            continue
        }
        set shown [folder_label $name $standard]
        lappend others [list [foldertree::sort_key $shown] $shown $name]
    }
    set all $first
    foreach entry [lsort -dictionary -index 0 $others] {
        lappend all [lrange $entry 1 2]
    }

    # --- The dialog
    set d .folderpick
    destroy $d
    toplevel $d -background [theme::color bg]
    wm title $d $title
    wm transient $d .
    set answer ""
    set search ""
    ttk::frame $d.f -padding 12
    pack $d.f -fill both -expand 1
    ttk::entry $d.f.e -textvariable ::folderpick::search -width 36
    listbox $d.f.l -height 12 -activestyle none -exportselection 0 \
        -background [theme::color field] -foreground [theme::color fg] \
        -selectbackground [theme::color selbg] -selectforeground [theme::color selfg] \
        -highlightthickness 1 -highlightcolor [theme::color border] \
        -highlightbackground [theme::color border] -borderwidth 0
    ttk::button $d.f.ok -text $button -command {set ::folderpick::answer ok}
    ttk::button $d.f.cancel -text [mc "Cancel"] -command {set ::folderpick::answer cancel}
    grid $d.f.e - - -sticky ew
    grid $d.f.l - - -sticky nsew -pady 8
    grid x $d.f.cancel $d.f.ok -sticky e -padx {6 0}
    grid columnconfigure $d.f 0 -weight 1
    grid rowconfigure $d.f 1 -weight 1

    # Typing filters; the arrow keys move in the list while the cursor
    # stays in the search field
    bind $d.f.e <KeyRelease> {folderpick::filter}
    bind $d.f.e <Down> {folderpick::move 1; break}
    bind $d.f.e <Up> {folderpick::move -1; break}
    bind $d <Return> {set ::folderpick::answer ok}
    bind $d <Escape> {set ::folderpick::answer cancel}
    bind $d.f.l <Double-Button-1> {set ::folderpick::answer ok}
    wm protocol $d WM_DELETE_WINDOW {set ::folderpick::answer cancel}
    filter
    focus $d.f.e
    grab $d
    # Wait here until a button, Enter or Esc sets the answer
    vwait ::folderpick::answer
    set result [selected]
    destroy $d
    if {$answer ne "ok"} {
        return ""
    }
    return $result
}

# Show the folders that contain the search text; select the first one
proc folderpick::filter {} {
    variable all
    variable search
    variable shown
    set l .folderpick.f.l
    set wanted [foldertree::sort_key [string trim $search]]
    $l delete 0 end
    set shown {}
    foreach entry $all {
        lassign $entry label name
        if {$wanted eq "" || [string first $wanted [foldertree::sort_key $label]] >= 0} {
            $l insert end $label
            lappend shown $name
        }
    }
    if {[llength $shown] > 0} {
        $l selection set 0
        $l see 0
    }
}

# Up/Down in the search field: move the selection in the list
proc folderpick::move {step} {
    set l .folderpick.f.l
    set count [$l size]
    if {$count == 0} {
        return
    }
    set current [lindex [$l curselection] 0]
    if {$current eq ""} {
        set current 0
    } else {
        set current [expr {max(0, min($count - 1, $current + $step))}]
    }
    $l selection clear 0 end
    $l selection set $current
    $l see $current
}

# The folder name of the selected line, or ""
proc folderpick::selected {} {
    variable shown
    set current [lindex [.folderpick.f.l curselection] 0]
    if {$current eq ""} {
        return ""
    }
    return [lindex $shown $current]
}
