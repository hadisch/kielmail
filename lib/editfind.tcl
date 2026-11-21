# KielMail - find and replace in the compose window (DESIGN.md, section 8)
#
# A small bar below the text. The search text is always taken literally
# (no wildcards, no regular expressions) and capitals do not matter.
#
# Usage:
#   editfind::show <w>         ;# open the bar of compose window <w>
#   editfind::hide <w>         ;# close it
#   editfind::forget <w>       ;# the window is gone: drop its values
#   editfind::next <w> <dir>   ;# dir = 1 forward, -1 backward
#   editfind::replace <w>      ;# replace the marked match, go to the next
#   editfind::replace_all <w>  ;# all matches, except in the signature

namespace eval editfind {
    variable state             ;# state(<w>,needle / replacement / status)
    array set state {}
}

# --- The bar -------------------------------------------------------------------------------

# Open the bar. A selection of one line becomes the search text.
proc editfind::show {w} {
    variable state
    set bar $w.find
    if {![winfo exists $bar]} {
        build $w
    }
    if {[winfo manager $bar] eq ""} {
        pack $bar -side bottom -fill x -before $w.f
    }
    if {[llength [$w.text tag ranges sel]] == 2} {
        set selected [$w.text get sel.first sel.last]
        if {$selected ne "" && [string first \n $selected] < 0} {
            set state($w,needle) $selected
        }
    }
    focus $bar.needle
    $bar.needle selection range 0 end
}

# Build the widgets: two rows, search and replace
proc editfind::build {w} {
    variable state
    set state($w,needle) ""
    set state($w,replacement) ""
    set state($w,status) ""
    # A new search text: the old match no longer counts
    trace add variable ::editfind::state($w,needle) write [list editfind::needle_changed $w]

    set bar $w.find
    ttk::frame $bar -style Toolbar.TFrame -padding {8 5}
    ttk::label $bar.lneedle -style Toolbar.TLabel -text [mc "Find:"]
    ttk::entry $bar.needle -textvariable ::editfind::state($w,needle)
    ttk::button $bar.prev -text [mc "Previous"] -style Toolbutton \
        -command [list editfind::next $w -1]
    ttk::button $bar.next -text [mc "Next"] -style Toolbutton \
        -command [list editfind::next $w 1]
    ttk::button $bar.close -text "×" -style Toolbutton -width 2 \
        -command [list editfind::hide $w]
    tooltip::add $bar.close [mc "Close"]
    ttk::label $bar.lreplacement -style Toolbar.TLabel -text [mc "Replace:"]
    ttk::entry $bar.replacement -textvariable ::editfind::state($w,replacement)
    ttk::button $bar.replace -text [mc "Replace"] -style Toolbutton \
        -command [list editfind::replace $w]
    ttk::button $bar.all -text [mc "Replace all"] -style Toolbutton \
        -command [list editfind::replace_all $w]
    ttk::label $bar.status -style Toolbar.TLabel \
        -textvariable ::editfind::state($w,status)

    grid $bar.lneedle $bar.needle $bar.prev $bar.next $bar.close -sticky ew -padx {0 4} -pady 1
    grid $bar.lreplacement $bar.replacement $bar.replace $bar.all -sticky ew -padx {0 4} -pady 1
    grid $bar.status -row 2 -column 1 -columnspan 4 -sticky w
    grid columnconfigure $bar 1 -weight 1

    # Enter: next match, Shift+Enter: the one before. Enter never replaces
    foreach entry [list $bar.needle $bar.replacement] {
        bind $entry <Return> "[list editfind::next $w 1]; break"
        bind $entry <Shift-Return> "[list editfind::next $w -1]; break"
    }
    foreach child [winfo children $bar] {
        bind $child <Escape> "[list editfind::hide $w]; break"
    }
    # Tab goes straight from the search field to the replace field
    foreach child {lneedle lreplacement status prev next close replace all} {
        $bar.$child configure -takefocus 0
    }
    # The entry fields have no undo of their own: Ctrl+Z and Ctrl+Y act on
    # the mail text, so a replacement can be taken back right here
    foreach entry [list $bar.needle $bar.replacement] {
        bind $entry <<Undo>> [list catch [list $w.text edit undo]]
        bind $entry <<Redo>> [list catch [list $w.text edit redo]]
    }
    bind $w.text <Escape> [list editfind::hide $w]
}

# Close the bar and remove the mark; the cursor goes back to the text
proc editfind::hide {w} {
    if {![winfo exists $w.find] || [winfo manager $w.find] eq ""} {
        return
    }
    pack forget $w.find
    $w.text tag remove found 1.0 end
    focus $w.text
}

# The compose window was closed
proc editfind::forget {w} {
    variable state
    array unset state $w,*
}

# The search text changed: remove the mark and the last message
proc editfind::needle_changed {w args} {
    variable state
    if {[winfo exists $w.text]} {
        $w.text tag remove found 1.0 end
    }
    set state($w,status) ""
}

# --- Finding -------------------------------------------------------------------------------

# Go to the next (dir = 1) or previous (dir = -1) match and mark it.
# Tk goes on at the other end of the text by itself. Returns 1 if found.
proc editfind::next {w dir} {
    variable state
    set t $w.text
    set needle $state($w,needle)
    if {$needle eq ""} {
        return 0
    }
    # Start behind (or before) the marked match, otherwise at the cursor
    set marked [$t tag ranges found]
    if {[llength $marked] == 2} {
        set start [lindex $marked [expr {$dir > 0 ? 1 : 0}]]
    } else {
        set start [$t index insert]
    }
    $t tag remove found 1.0 end
    set way [expr {$dir > 0 ? "-forwards" : "-backwards"}]
    # "--": a search text starting with "-" is not an option
    set index [$t search $way -nocase -exact -count length -- $needle $start]
    if {$index eq ""} {
        set state($w,status) [mc "Not found"]
        return 0
    }
    # Did the search pass the end of the text?
    if {$dir > 0 && [$t compare $index < $start]} {
        set state($w,status) [mc "Continued from the top"]
    } elseif {$dir < 0 && [$t compare $index >= $start]} {
        set state($w,status) [mc "Continued from the bottom"]
    } else {
        set state($w,status) ""
    }
    set end [$t index "$index + $length chars"]
    $t tag add found $index $end
    $t mark set insert $end
    $t see $index
    return 1
}

# The marked match as {first last}, or "" if the text there has been
# changed in the meantime and is no longer the search text
proc editfind::current {w} {
    variable state
    set marked [$w.text tag ranges found]
    if {[llength $marked] != 2} {
        return ""
    }
    lassign $marked first last
    if {![string equal -nocase [$w.text get $first $last] $state($w,needle)]} {
        return ""
    }
    return $marked
}

# --- Replacing -----------------------------------------------------------------------------

# Everything between these two calls is one step for Ctrl+Z
proc editfind::begin_edit {t} {
    $t configure -autoseparators 0
    $t edit separator
}

proc editfind::end_edit {t} {
    $t edit separator
    $t configure -autoseparators 1
}

# Replace the marked match and go to the next one. Without a marked
# match the first press only finds one, so nothing changes unseen.
proc editfind::replace {w} {
    variable state
    set t $w.text
    if {[$t cget -state] eq "disabled"} {
        return                           ;# locked for the external editor
    }
    set match [current $w]
    if {$match eq ""} {
        $t tag remove found 1.0 end
        next $w 1
        return
    }
    lassign $match first last
    begin_edit $t
    $t tag remove found 1.0 end
    $t delete $first $last
    $t insert $first $state($w,replacement)
    end_edit $t
    # Behind the new text, so that a replacement with the search text in
    # it is not found again
    $t mark set insert "$first + [string length $state($w,replacement)] chars"
    next $w 1
}

# 1 if a match overlaps the signature of the account (marks of compose.tcl)
proc editfind::in_signature {t first last} {
    return [expr {[$t compare sigstart < sigend]
        && [$t compare $first < sigend] && [$t compare $last > sigstart]}]
}

# Replace all matches, but not in the signature. One step for Ctrl+Z.
proc editfind::replace_all {w} {
    variable state
    set t $w.text
    set needle $state($w,needle)
    # Locked for the external editor: nothing could be changed
    if {$needle eq "" || [$t cget -state] eq "disabled"} {
        return
    }
    set replacement $state($w,replacement)
    $t tag remove found 1.0 end
    begin_edit $t
    set count 0
    set position 1.0
    while 1 {
        # With a stop index the search does not start again at the top
        set index [$t search -forwards -nocase -exact -count length -- $needle $position end]
        if {$index eq ""} {
            break
        }
        set last [$t index "$index + $length chars"]
        if {[in_signature $t $index $last]} {
            set position $last
            continue
        }
        $t delete $index $last
        $t insert $index $replacement
        set position [$t index "$index + [string length $replacement] chars"]
        incr count
    }
    end_edit $t
    set state($w,status) [expr {$count > 0 ? [mc "%d replaced" $count] : [mc "Not found"]}]
}
