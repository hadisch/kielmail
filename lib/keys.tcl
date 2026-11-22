# KielMail - central table of keyboard shortcuts (DESIGN.md, section 15)
#
# All key bindings are defined here and nowhere else. To change a key,
# change the table. Every action is a command action::<name> (actions.tcl).
#
# Usage:
#   keys::init              ;# once at start: bind the global keys
#   keys::attach <widget>   ;# single keys (j, k, r, ...) for this widget
#   keys::label <action>    ;# text for menus and tooltips, e.g. "Ctrl+N"
#   keys::texts <action>    ;# all keys of an action, for the overview

namespace eval keys {
    # One line per entry:
    #   action   name of the action (command action::<action>)
    #   scope    global = everywhere in KielMail (Ctrl keys)
    #            mail   = only in the conversation list and the card view,
    #                     never in entry fields (single keys like Mutt)
    #            tk     = Tk handles the key itself; only shown in the menu
    #   events   Tk key events; written as Tk itself reports them
    #            (<Control-Key-n>, not <Control-n>), see keys::init
    #   shown    text in menus and tooltips ("" = none). "Ctrl", "Shift"
    #            and "Del" are translated by keys::label.
    variable table {
        compose        global {<Control-Key-n>}                 "Ctrl+N"
        get_mail       global {<Key-F5>}                        "F5"
        quit           global {<Control-Key-q>}                 "Ctrl+Q"
        find           global {<Control-Key-f>}                 "Ctrl+F"
        preferences    global {<Control-Key-comma>}             "Ctrl+,"
        toggle_mode    global {<Control-Key-d>}                 "Ctrl+D"
        larger_text    global {<Control-Key-plus> <Control-Key-KP_Add> <Control-Key-equal>} "Ctrl++"
        smaller_text   global {<Control-Key-minus> <Control-Key-KP_Subtract>} "Ctrl+-"
        show_source    global {<Control-Key-u>}                 "Ctrl+U"
        reply          global {<Control-Key-r>}                 "Ctrl+R"
        reply_all      global {<Control-Key-R>}                 "Ctrl+Shift+R"
        forward        global {<Control-Key-l>}                 "Ctrl+L"

        undo           tk     {}                                "Ctrl+Z"
        redo           tk     {}                                "Ctrl+Y"
        cut            tk     {}                                "Ctrl+X"
        copy           tk     {}                                "Ctrl+C"
        paste          tk     {}                                "Ctrl+V"
        select_all     tk     {}                                "Ctrl+A"

        next_conv      mail   {<Key-j> <Key-Down>}              ""
        prev_conv      mail   {<Key-k> <Key-Up>}                ""
        open_conv      mail   {<Key-Return>}                    ""
        page_down      mail   {<Key-space>}                     ""
        next_unread    mail   {<Key-Tab>}                       ""
        change_folder  mail   {<Key-c>}                         ""
        compose        mail   {<Key-m>}                         ""
        reply          mail   {<Key-r>}                         ""
        reply_all      mail   {<Key-g>}                         ""
        forward        mail   {<Key-f>}                         ""
        archive        mail   {<Key-a>}                         ""
        move           mail   {<Key-s>}                         ""
        delete         mail   {<Key-d> <Key-Delete>}            "Del"
        toggle_read    mail   {<Key-N>}                         ""
        toggle_star    mail   {<Key-F>}                         ""
        toggle_headers mail   {<Key-h>}                         ""
        search         mail   {<Key-slash>}                     ""
        end_search     mail   {<Key-Escape>}                    ""
        shortcuts      mail   {<Key-question>}                  ""
    }
}

# Bind all keys of the table
proc keys::init {} {
    variable table

    # Ctrl+A selects all (Tk itself only uses Ctrl+/ on Linux and
    # moves to the start of the line with Ctrl+A, like Emacs)
    free <Control-Key-a>
    event add <<SelectAll>> <Control-Key-a>

    # Ctrl+Y repeats what was undone. Tk on Linux uses it for "paste"
    # (like Emacs); Ctrl+Shift+Z already means "redo" in Tk.
    free <Control-Key-y>
    free <Control-Lock-Key-Y>
    event add <<Redo>> <Control-Key-y> <Control-Lock-Key-Y>

    foreach {action scope events shown} $table {
        foreach ev $events {
            if {$scope eq "global"} {
                free $ev
                bind all $ev [list action::$action]
                # Also in the list and the card view: there the single key
                # (e.g. "d" = delete) would otherwise catch Ctrl+D as well,
                # because a binding for "d" also matches "d" with Ctrl.
                # The exact binding <Control-Key-d> wins over <Key-d>.
                bind MailKeys $ev "[list action::$action]; break"
            } elseif {$scope eq "mail"} {
                # "break": the widget itself must not handle the key too
                bind MailKeys $ev "[list action::$action]; break"
            }
        }
    }

    # The key "a" is easy to hit by mistake, so unlike the menu and the
    # toolbar button it asks first (DESIGN.md, section 16)
    bind MailKeys <Key-a> "action::archive_key; break"

    # A binding for "a" also matches Ctrl+A and Alt+A: copying with Ctrl+C
    # would change the folder and Ctrl+A would archive. Tk always takes the
    # most exact binding, so these combinations get one of their own that
    # does nothing. Without "break" the widget and the menus still get them.
    foreach {action scope events shown} $table {
        if {$scope ne "mail"} {
            continue
        }
        foreach ev $events {
            foreach modifier {Control Alt} {
                set combination [string map [list <Key- <$modifier-Key-] $ev]
                if {[bind MailKeys $combination] eq ""} {
                    bind MailKeys $combination {# not a single key}
                }
            }
        }
    }
}

# Tk uses some Ctrl keys in entry and text fields like Emacs does
# (Ctrl+D deletes a character, Ctrl+F moves forward, ...). Remove those
# bindings, otherwise Ctrl+D would delete a character AND switch the mode.
proc keys::free {ev} {
    # 1. Virtual events such as <<NextChar>> that contain this key
    foreach virtual [event info] {
        if {$ev in [event info $virtual]} {
            event delete $virtual $ev
        }
    }
    # 2. Direct bindings of the widget classes; a comment as binding
    #    means "do nothing", the binding on "all" still works.
    foreach class {Text Entry TEntry Spinbox TSpinbox TCombobox} {
        if {[bind $class $ev] ne ""} {
            bind $class $ev {# used by KielMail, see keys.tcl}
        }
    }
}

# Give a widget the single keys (scope "mail"). The tag MailKeys comes
# first, so its bindings are handled before those of the widget class.
proc keys::attach {w} {
    bindtags $w [linsert [bindtags $w] 0 MailKeys]
}

# Text of the key for menus and tooltips, e.g. "Strg+N" in German.
# Returns "" if the action has no key to show.
proc keys::label {action} {
    variable table
    foreach {name scope events shown} $table {
        if {$name eq $action && $shown ne ""} {
            return [string map [list Ctrl [mc "Ctrl"] Shift [mc "Shift"] Del [mc "Del"]] $shown]
        }
    }
    return ""
}

# All keys of an action as readable texts, e.g. {Strg+N m}. Ctrl keys come
# from the column "shown", single keys from their events.
proc keys::texts {action} {
    variable table
    set result {}
    foreach {name scope events shown} $table {
        if {$name ne $action} {
            continue
        }
        if {$scope eq "mail"} {
            foreach ev $events {
                lappend result [single_key $ev]
            }
        } elseif {$shown ne ""} {
            lappend result [string map [list Ctrl [mc "Ctrl"] Shift [mc "Shift"] Del [mc "Del"]] $shown]
        }
    }
    return $result
}

# Readable name of a single key, e.g. <Key-Down> -> the arrow
proc keys::single_key {ev} {
    regexp {^<Key-(.+)>$} $ev -> key
    switch $key {
        Down     { return "↓" }
        Up       { return "↑" }
        Return   { return [mc "Enter"] }
        space    { return [mc "Space"] }
        Tab      { return "Tab" }
        Delete   { return [mc "Del"] }
        Escape   { return "Esc" }
        slash    { return "/" }
        question { return "?" }
        default  { return $key }
    }
}
