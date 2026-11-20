# KielMail - small tooltips (Tk 8.6 has none built in)
#
# Usage:
#   tooltip::add <widget> <text>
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

# Show the tip after a moment, so it does not flicker while moving the mouse
proc tooltip::schedule {w text} {
    variable pending
    variable delay
    hide
    set pending [after $delay [list tooltip::show $w $text]]
}

proc tooltip::show {w text} {
    if {![winfo exists $w]} {
        return
    }
    # A small window without frame from the window manager.
    # Created anew each time, so it always has the colours of the current mode.
    set t .tooltip
    toplevel $t -background [theme::color border]   ;# 1 pixel border line
    wm overrideredirect $t 1
    label $t.l -text $text -background [theme::color field] \
        -foreground [theme::color fg] -padx 6 -pady 2
    pack $t.l -padx 1 -pady 1

    # Below the widget, aligned with its left edge
    set x [winfo rootx $w]
    set y [expr {[winfo rooty $w] + [winfo height $w] + 4}]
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
