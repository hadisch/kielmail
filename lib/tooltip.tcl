# KielMail - small tooltips (Tk 8.6 has none built in)
#
# Usage:
#   tooltip::add <widget> <text>          ;# one tip for the whole widget
#   tooltip::schedule <widget> <text> pointer
#       ;# show a tip at the mouse pointer, e.g. for single rows of a list
#   tooltip::hide
#
# The tip appears after a short moment over the widget and disappears
# when the mouse leaves it or a button is pressed.

namespace eval tooltip {
    variable pending ""     ;# id of the "after" that will show the tip
    variable delay 600      ;# milliseconds until the tip appears
}

proc tooltip::add {w text} {
    bind $w <Enter>       [list tooltip::schedule $w $text]
    bind $w <Leave>       tooltip::hide
    bind $w <ButtonPress> tooltip::hide
}

# Show the tip after a moment, so it does not flicker while moving the mouse.
# where: "below" = below the widget, "pointer" = next to the mouse pointer
proc tooltip::schedule {w text {where below}} {
    variable pending
    variable delay
    hide
    set pending [after $delay [list tooltip::show $w $text $where]]
}

proc tooltip::show {w text where} {
    if {![winfo exists $w]} {
        return
    }
    # A small window without frame from the window manager.
    # Created anew each time, so it always has the colours of the current mode.
    set t .tooltip
    toplevel $t -background [theme::color border]   ;# 1 pixel border line
    wm overrideredirect $t 1
    label $t.l -text $text -background [theme::color field] \
        -foreground [theme::color fg] -padx 6 -pady 2 -justify left
    pack $t.l -padx 1 -pady 1

    if {$where eq "pointer"} {
        # A little below and right of the mouse pointer
        set x [expr {[winfo pointerx $w] + 12}]
        set y [expr {[winfo pointery $w] + 18}]
    } else {
        # Below the widget, aligned with its left edge
        set x [winfo rootx $w]
        set y [expr {[winfo rooty $w] + [winfo height $w] + 4}]
    }
    # Do not go past the right edge of the screen
    update idletasks
    set maxx [expr {[winfo screenwidth $w] - [winfo reqwidth $t]}]
    if {$x > $maxx} {
        set x $maxx
    }
    wm geometry $t +$x+$y
}

proc tooltip::hide {} {
    variable pending
    after cancel $pending
    destroy .tooltip                  ;# no error if it does not exist
}
