# KielMail - find in the shown conversation (Ctrl+F, DESIGN.md, section 4)
#
# A small bar below the cards. The search text is always taken literally
# and capitals do not matter. A match in a closed card or a hidden quote
# opens it (cardview::reveal).
#
# Usage:
#   mailfind::show         ;# open the bar
#   mailfind::hide         ;# close it; returns 1 if it was open
#   mailfind::next <dir>   ;# dir = 1 forward, -1 backward
#   mailfind::reset        ;# the cards were drawn anew

namespace eval mailfind {
    variable needle ""         ;# the search text
    variable status ""         ;# message in the bar
}

# Open the bar. A selection of one line becomes the search text.
proc mailfind::show {} {
    variable needle
    set bar .right.find
    if {![winfo exists $bar]} {
        build
    }
    if {[winfo manager $bar] eq ""} {
        pack $bar -side bottom -fill x -before .right.sb
    }
    set t .right.t
    if {[llength [$t tag ranges sel]] == 2} {
        set selected [$t get sel.first sel.last]
        if {$selected ne "" && [string first \n $selected] < 0} {
            set needle $selected
        }
    }
    focus $bar.needle
    $bar.needle selection range 0 end
}

# Build the widgets of the bar
proc mailfind::build {} {
    # A new search text: the old match no longer counts
    trace add variable ::mailfind::needle write mailfind::needle_changed
    set bar .right.find
    ttk::frame $bar -style Toolbar.TFrame -padding {8 5}
    ttk::label $bar.lneedle -style Toolbar.TLabel -text [mc "Find:"]
    ttk::entry $bar.needle -textvariable ::mailfind::needle
    ttk::button $bar.prev -text [mc "Previous"] -style Toolbutton \
        -command {mailfind::next -1}
    ttk::button $bar.next -text [mc "Next"] -style Toolbutton \
        -command {mailfind::next 1}
    ttk::button $bar.close -text "×" -style Toolbutton -width 2 \
        -command mailfind::hide
    tooltip::add $bar.close [mc "Close"]
    ttk::label $bar.status -style Toolbar.TLabel -textvariable ::mailfind::status
    grid $bar.lneedle $bar.needle $bar.prev $bar.next $bar.close -sticky ew -padx {0 4} -pady 1
    grid $bar.status -row 1 -column 1 -columnspan 4 -sticky w
    grid columnconfigure $bar 1 -weight 1

    # Enter: next match, Shift+Enter: the one before, Escape: close
    bind $bar.needle <Return> {mailfind::next 1; break}
    bind $bar.needle <KP_Enter> {mailfind::next 1; break}
    bind $bar.needle <Shift-Return> {mailfind::next -1; break}
    foreach child [winfo children $bar] {
        bind $child <Escape> {mailfind::hide; break}
    }
}

# Close the bar and remove the mark; the keys work in the cards again.
# Returns 1 if the bar was open (Escape then does nothing else).
proc mailfind::hide {} {
    variable status
    if {![winfo exists .right.find] || [winfo manager .right.find] eq ""} {
        return 0
    }
    pack forget .right.find
    .right.t tag remove found 1.0 end
    set status ""
    focus .right.t
    return 1
}

# The search text changed: remove the mark and the last message
proc mailfind::needle_changed {args} {
    variable status
    .right.t tag remove found 1.0 end
    set status ""
}

# The cards were drawn anew: the old match is gone, so is its message
proc mailfind::reset {} {
    variable status ""
}

# Go to the next (dir = 1) or previous (dir = -1) match and mark it.
# Tk goes on at the other end of the text by itself. Returns 1 if found.
proc mailfind::next {dir} {
    variable needle
    variable status
    set t .right.t
    if {$needle eq ""} {
        return 0
    }
    # Start behind (or before) the marked match, otherwise at the top of
    # what can be seen right now
    set marked [$t tag ranges found]
    if {[llength $marked] == 2} {
        set start [lindex $marked [expr {$dir > 0 ? 1 : 0}]]
    } else {
        set start [$t index @0,0]
    }
    $t tag remove found 1.0 end
    set way [expr {$dir > 0 ? "-forwards" : "-backwards"}]
    # -elide: hidden text counts as well. Some of it is no real match (see
    # cardview::no_match), then the search goes on from there.
    set position $start
    set seen {}
    while 1 {
        # "--": a search text starting with "-" is not an option
        set index [$t search $way -elide -nocase -exact -count length -- $needle $position]
        # Nothing, or once around the text without a real match
        if {$index eq "" || $index in $seen} {
            set status [mc "Not found"]
            return 0
        }
        if {![cardview::no_match $index $needle]} {
            break
        }
        lappend seen $index
        set position [expr {$dir > 0 ? [$t index "$index + $length chars"] : $index}]
    }
    # Did the search pass the end of the text?
    if {$dir > 0 && [$t compare $index < $start]} {
        set status [mc "Continued from the top"]
    } elseif {$dir < 0 && [$t compare $index >= $start]} {
        set status [mc "Continued from the bottom"]
    } else {
        set status ""
    }
    cardview::reveal $index              ;# open a closed card or quote
    $t tag add found $index "$index + $length chars"
    $t tag raise found
    update idletasks                     ;# the opened text needs its place
    $t see $index
    return 1
}
