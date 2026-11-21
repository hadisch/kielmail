# KielMail - right-click menu on marked text in the compose window
# (DESIGN.md, section 8)
#
# A right click on marked text offers "Copy" and "Cut". Tk does the work
# itself with the events <<Copy>> and <<Cut>>, so Ctrl+Z takes a cut back.
#
# Usage:
#   editmenu::attach <widget>   ;# a text widget or a ttk::entry

namespace eval editmenu {}

# Give a field the menu
proc editmenu::attach {w} {
    bind $w <Button-3> {editmenu::show %W %x %y %X %Y}
}

# 1 if the place x, y lies inside the marked text of the field
proc editmenu::on_selection {w x y} {
    if {[winfo class $w] eq "Text"} {
        return [expr {"sel" in [$w tag names @$x,$y]}]
    }
    if {![$w selection present]} {
        return 0
    }
    set index [$w index @$x]
    return [expr {$index >= [$w index sel.first] && $index < [$w index sel.last]}]
}

# 1 if the text of the field can be changed right now (it cannot while an
# external editor has the mail)
proc editmenu::editable {w} {
    if {[winfo class $w] eq "Text"} {
        return [expr {[$w cget -state] eq "normal"}]
    }
    return [expr {![$w instate disabled] && ![$w instate readonly]}]
}

# Right click: the menu, but only on marked text
proc editmenu::show {w x y rootx rooty} {
    if {![on_selection $w $x $y]} {
        return
    }
    focus $w
    set m .editmenu
    destroy $m
    menu $m -tearoff 0
    $m add command -label [mc "Copy"] -command [list event generate $w <<Copy>>]
    $m add command -label [mc "Cut"] -command [list event generate $w <<Cut>>] \
        -state [expr {[editable $w] ? "normal" : "disabled"}]
    tk_popup $m $rootx $rooty
}
