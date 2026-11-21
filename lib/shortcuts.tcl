# KielMail - overview of the keyboard shortcuts (key ?, DESIGN.md, section 15)
#
# The keys themselves come from the central table in keys.tcl, so the
# overview cannot get out of step with what the keys really do. This file
# only says how the actions are grouped and what they are called.
#
# Usage:
#   shortcuts::show         ;# open the window, or close it if it is open

namespace eval shortcuts {
    # Two columns. Each group: title, then pairs of action and description.
    # The texts are translated when the window is built.
    variable columns {
        {
            "Reading" {
                next_conv      "Next conversation"
                prev_conv      "Previous conversation"
                next_unread    "Next unread conversation"
                open_conv      "Open conversation"
                page_down      "Scroll in the message"
                change_folder  "Change folder"
                search         "Search mail"
                find           "Find in message"
                end_search     "Close find bar or end search"
            }
            "Writing" {
                compose        "New message"
                reply          "Reply"
                reply_all      "Reply all"
                forward        "Forward"
            }
            "Message" {
                archive        "Archive"
                move           "Move to folder"
                delete         "Delete"
                toggle_read    "Mark as read / unread"
                toggle_star    "Add / remove star"
            }
        }
        {
            "View" {
                toggle_headers "Show all headers"
                show_source    "Show source"
                toggle_mode    "Light / dark"
                larger_text    "Larger text"
                smaller_text   "Smaller text"
            }
            "Editing" {
                undo           "Undo"
                redo           "Redo"
                cut            "Cut"
                copy           "Copy"
                paste          "Paste"
                select_all     "Select all"
            }
            "Program" {
                get_mail       "Get mail"
                preferences    "Preferences"
                shortcuts      "Keyboard shortcuts"
                quit           "Quit"
            }
        }
    }
}

# All actions named in the overview (also used by the test)
proc shortcuts::actions {} {
    variable columns
    set result {}
    foreach column $columns {
        foreach {title group} $column {
            foreach {action text} $group {
                lappend result $action
            }
        }
    }
    return $result
}

# Open the window. Pressed again, the same key closes it.
proc shortcuts::show {} {
    variable columns
    set d .shortcuts
    if {[winfo exists $d]} {
        destroy $d
        return
    }
    set parent .
    if {[focus] ne ""} {
        set parent [winfo toplevel [focus]]
    }
    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "Keyboard shortcuts"]
    wm transient $d $parent
    wm resizable $d 0 0
    ttk::frame $d.f -padding 16
    pack $d.f -fill both -expand 1

    # One frame per column, one grid row per shortcut
    set c 0
    foreach column $columns {
        set f $d.f.c$c
        ttk::frame $f
        grid $f -row 0 -column $c -sticky n -padx [expr {$c == 0 ? "0 28" : "0"}]
        set row 0
        foreach {title group} $column {
            ttk::label $f.h$row -text [mc $title] -font boldfont
            grid $f.h$row -row $row -column 0 -columnspan 2 -sticky w \
                -pady [expr {$row == 0 ? "0 4" : "12 4"}]
            incr row
            foreach {action text} $group {
                ttk::label $f.k$row -style Accent.TLabel \
                    -text [join [keys::texts $action] ", "]
                ttk::label $f.t$row -text [mc $text]
                grid $f.k$row -row $row -column 0 -sticky w -padx {0 14} -pady 1
                grid $f.t$row -row $row -column 1 -sticky w -pady 1
                incr row
            }
        }
        incr c
    }
    # The single keys only work outside of entry fields (DESIGN.md, section 15)
    ttk::label $d.f.note -style Muted.TLabel -wraplength 620 -justify left \
        -text [mc "Keys without Ctrl work in the conversation list and in the message view."]
    grid $d.f.note -row 1 -column 0 -columnspan 2 -sticky w -pady {14 0}
    ttk::button $d.f.close -text [mc "Close"] -command [list destroy $d]
    grid $d.f.close -row 2 -column 0 -columnspan 2 -pady {12 0}

    bind $d <Return> [list destroy $d]
    bind $d <Escape> [list destroy $d]
    bind $d <Key-question> [list destroy $d]
    ::tk::PlaceWindow $d widget $parent
    wm deiconify $d
    focus $d.f.close
}
