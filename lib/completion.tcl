# KielMail - address completion in the fields To and Cc (DESIGN.md, section 14)
#
# Type a part of a name or an address, then press Tab:
#   one hit        it is inserted at once
#   several hits   a small list below the field; Up/Down (or Tab) choose,
#                  Enter inserts, Escape closes the list
#   no hit         Tab goes on to the next field, as usual
# The keyboard focus stays in the field the whole time.
#
# Usage:
#   completion::attach <entry>   ;# give a field the completion

namespace eval completion {
    variable top .completion   ;# the small window with the list
    variable entry ""          ;# field the list belongs to
    variable hits {}           ;# entries shown in the list
    variable first 0           ;# start of the part being completed
    variable last 0            ;# end of that part (the character after it)
    variable text ""           ;# text of the field when the list was opened
    variable rows 8            ;# the list is at most this high
}

# Bind the keys of one field. A key only does something special while it
# has a job here; otherwise it keeps its normal meaning.
proc completion::attach {e} {
    bind $e <Key-Tab>      {if {[completion::on_tab %W]} {break}}
    # A binding for Tab also matches Shift+Tab: that one stays "go back"
    bind $e <Shift-Key-Tab> {# normal meaning, see completion::attach}
    bind $e <Key-Down>     {if {[completion::move 1]} {break}}
    bind $e <Key-Up>       {if {[completion::move -1]} {break}}
    bind $e <Key-Return>   {if {[completion::choose]} {break}}
    bind $e <Key-KP_Enter> {if {[completion::choose]} {break}}
    bind $e <Key-Escape>   {if {[completion::close]} {break}}
    bind $e <KeyRelease>   {completion::text_changed %W}
    bind $e <FocusOut>     {completion::close}
    bind $e <Destroy>      {completion::close}
    # The window was moved or resized: the list would stay behind
    bind [winfo toplevel $e] <Configure> {+completion::close}
}

# --- Working on the text (no window needed) ----------------------------------------

# The part of the field around the cursor: list {start end}, end is the
# position of the next separator or the end of the text. Commas inside
# quotes or (comments) do not separate, as in send::split_addresses.
proc completion::part {text cursor} {
    set start 0
    set end [string length $text]
    set quoted 0
    set depth 0
    set escaped 0
    set i 0
    foreach char [split $text ""] {
        if {$escaped} {
            set escaped 0
        } elseif {$char eq "\\" && ($quoted || $depth > 0)} {
            set escaped 1
        } elseif {$char eq "\"" && $depth == 0} {
            set quoted [expr {!$quoted}]
        } elseif {$char eq "(" && !$quoted} {
            incr depth
        } elseif {$char eq ")" && !$quoted && $depth > 0} {
            incr depth -1
        } elseif {($char eq "," || $char eq ";") && !$quoted && $depth == 0} {
            if {$i < $cursor} {
                set start [expr {$i + 1}]
            } else {
                set end $i
                break
            }
        }
        incr i
    }
    return [list $start $end]
}

# All collected entries that contain the search text, in their order
# (most recently used first). Taken literally, without regard to case.
proc completion::matches {term} {
    set term [string tolower $term]
    set result {}
    foreach entry [contacts::all] {
        if {[string first $term [string tolower $entry]] >= 0} {
            lappend result $entry
        }
    }
    return $result
}

# The text with the part replaced by an entry: list {new_text cursor}.
# At the end of the field ", " follows, ready for the next recipient.
proc completion::replaced {text start end entry} {
    set before [string trimright [string range $text 0 $start-1]]
    if {$before ne ""} {
        append before " "
    }
    set after [string range $text $end end]
    set new $before$entry
    if {[string trim $after] eq ""} {
        append new ", "
        return [list $new [string length $new]]
    }
    return [list $new$after [string length $new]]
}

# --- Keys ----------------------------------------------------------------------------

# Tab. Returns 1 if it was used here, 0 = on to the next field.
proc completion::on_tab {e} {
    variable top
    # List open: Tab goes through it like the arrow key
    if {[winfo exists $top]} {
        return [move 1]
    }
    # Nothing can be changed while an external editor has the mail
    if {[$e instate disabled] || [$e instate readonly]} {
        return 0
    }
    set value [$e get]
    lassign [part $value [$e index insert]] start end
    set term [string trim [string range $value $start $end-1]]
    # Nothing typed, or already a complete entry "Name <address>"
    if {$term eq "" || [string first < $term] >= 0} {
        return 0
    }
    set found [matches $term]
    if {[llength $found] == 0} {
        return 0
    }
    # The only hit is exactly what is there already
    if {[llength $found] == 1 && [string equal -nocase [lindex $found 0] $term]} {
        return 0
    }
    if {[llength $found] == 1} {
        insert $e $value $start $end [lindex $found 0]
    } else {
        show_list $e $value $start $end $found
    }
    return 1
}

# Put an entry into the field
proc completion::insert {e value start end entry} {
    lassign [replaced $value $start $end $entry] new cursor
    $e delete 0 end
    $e insert 0 $new
    $e icursor $cursor
    $e xview $cursor
}

# Up/Down in the open list. Returns 1 if there is a list.
proc completion::move {step} {
    variable top
    if {![winfo exists $top]} {
        return 0
    }
    set l $top.l
    set count [$l size]
    set now [lindex [$l curselection] 0]
    # Round and round: after the last entry the first one again
    set next [expr {($now + $step + $count) % $count}]
    $l selection clear 0 end
    $l selection set $next
    $l see $next
    return 1
}

# Enter: insert the chosen entry. Returns 1 if there is a list.
proc completion::choose {} {
    variable top
    variable entry
    variable hits
    variable first
    variable last
    variable text
    if {![winfo exists $top]} {
        return 0
    }
    set chosen [lindex $hits [lindex [$top.l curselection] 0]]
    set e $entry
    set value $text
    set start $first
    set end $last
    close
    insert $e $value $start $end $chosen
    return 1
}

# Close the list. Returns 1 if it was open.
proc completion::close {} {
    variable top
    if {![winfo exists $top]} {
        return 0
    }
    destroy $top
    return 1
}

# Typing goes on: the list no longer fits the text
proc completion::text_changed {e} {
    variable top
    variable text
    if {[winfo exists $top] && [$e get] ne $text} {
        close
    }
}

# --- The list ------------------------------------------------------------------------

# A small window without a frame directly below the field. It never gets
# the keyboard focus: the keys stay in the field.
proc completion::show_list {e value start end found} {
    variable top
    variable entry $e
    variable hits $found
    variable first $start
    variable last $end
    variable text $value
    variable rows

    toplevel $top -background [theme::color border]
    wm withdraw $top
    wm overrideredirect $top 1
    wm transient $top [winfo toplevel $e]
    listbox $top.l -height [expr {min([llength $found], $rows)}] \
        -activestyle none -exportselection 0 -takefocus 0 -borderwidth 0 \
        -highlightthickness 0 -background [theme::color field] \
        -foreground [theme::color fg] -selectbackground [theme::color selbg] \
        -selectforeground [theme::color selfg]
    foreach hit $found {
        $top.l insert end $hit           ;# always one row, plain text
    }
    pack $top.l -fill both -expand 1 -padx 1 -pady 1
    $top.l selection set 0
    # A click chooses; "break": the list must not take the focus
    bind $top.l <Button-1> {completion::click %y; break}

    # Directly below the field and as wide as the field
    update idletasks
    set x [winfo rootx $e]
    set y [expr {[winfo rooty $e] + [winfo height $e]}]
    wm geometry $top [winfo width $e]x[winfo reqheight $top]+$x+$y
    wm deiconify $top
    raise $top
}

# Click in the list
proc completion::click {y} {
    variable top
    set l $top.l
    $l selection clear 0 end
    $l selection set [$l nearest $y]
    choose
}
