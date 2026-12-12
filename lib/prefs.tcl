# KielMail - dialog "Preferences" (Ctrl+,, DESIGN.md, sections 8 and 11)
#
# Three tabs, so that the dialog also fits on small screens:
#   General   language, default mail program, start when logging in
#   Writing   where a reply is written, size of attachments
#   Editor    external editor
#
# Usage:
#   prefs::show

namespace eval prefs {
    variable form              ;# values of the dialog while it is open
    array set form {}
}

# Open the dialog; if it is open already, bring it to the front
proc prefs::show {} {
    variable form
    set d .prefs
    if {[winfo exists $d]} {
        raise $d
        focus $d.f.tabs
        return
    }
    # Above the window it was called from (also a compose window)
    set parent .
    if {[focus] ne ""} {
        set parent [winfo toplevel [focus]]
    }
    set form(command) [settings::get general external_editor ""]
    set form(terminal) [expr {[settings::get general external_terminal 1] eq "1"}]
    set form(reply) [settings::get general reply_position below]
    if {$form(reply) ni {below above}} {
        set form(reply) below            ;# edited by hand: back to the default
    }
    set form(language) [language_label [settings::get general language]]
    set form(limit) [settings::get general attachment_limit ""]
    # Not in the settings file: the autostart file is the setting
    set form(autostart) [autostart::enabled]

    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "Preferences"]
    wm transient $d $parent
    wm protocol $d WM_DELETE_WINDOW prefs::cancel
    ttk::frame $d.f -padding 14
    pack $d.f -fill both -expand 1

    # --- Tabs ---
    set tabs $d.f.tabs
    ttk::notebook $tabs
    ttk::notebook::enableTraversal $tabs ;# Ctrl+Tab changes the tab
    foreach {name title} [list general [mc "General"] writing [mc "Writing"] editor [mc "Editor"]] {
        ttk::frame $tabs.$name -padding 10
        $tabs add $tabs.$name -text $title
    }
    pack $tabs -fill both -expand 1

    # --- Tab "Writing": replies ---
    set r $tabs.writing.reply
    ttk::labelframe $r -text [mc "Replies"] -padding 10
    ttk::radiobutton $r.below -text [mc "Write below the quote"] \
        -variable ::prefs::form(reply) -value below
    ttk::radiobutton $r.above -text [mc "Write above the quote"] \
        -variable ::prefs::form(reply) -value above
    pack $r.below $r.above -anchor w -pady 1
    pack $r -fill x -pady {0 10}

    # --- Tab "General": language ---
    set l $tabs.general.language
    ttk::labelframe $l -text [mc "Language"] -padding 10
    ttk::combobox $l.choice -state readonly -width 30 \
        -textvariable ::prefs::form(language) -values [language_labels]
    ttk::label $l.hint -style Muted.TLabel -wraplength 430 -justify left \
        -text [mc "A new language takes effect the next time KielMail starts."]
    pack $l.choice -anchor w
    pack $l.hint -anchor w -pady {6 0}
    pack $l -fill x -pady {0 10}

    # --- Tab "Writing": size of attachments (valid for all accounts) ---
    set a $tabs.writing.attachments
    ttk::labelframe $a -text [mc "Attachments"] -padding 10
    ttk::label $a.llimit -text [mc "Ask above:"] -padding {0 0 8 0}
    ttk::entry $a.limit -width 7 -textvariable ::prefs::form(limit)
    ttk::label $a.unit -text [mc "MB"] -padding {6 0 0 0}
    ttk::label $a.hint -style Muted.TLabel -wraplength 430 -justify left \
        -text [mc "Size of all files together. Empty means no check. Encoding makes a mail about a third larger: 10 MB at the provider are about 7 MB of files."]
    grid $a.llimit $a.limit $a.unit -sticky w
    grid $a.hint - - - -sticky w -pady {6 0}
    grid columnconfigure $a 3 -weight 1
    pack $a -fill x

    # --- Tab "General": default mail program, changed only by this button ---
    set m $tabs.general.default
    ttk::labelframe $m -text [mc "Default mail program"] -padding 10
    ttk::label $m.state -style Muted.TLabel -wraplength 430 -justify left
    ttk::button $m.set -text [mc "Set as default mail program"] \
        -command prefs::make_default
    pack $m.state -anchor w
    pack $m.set -anchor w -pady {6 0}
    pack $m -fill x -pady {0 10}
    show_default

    # --- Tab "General": start in the tray when logging in ---
    set s $tabs.general.autostart
    ttk::labelframe $s -text [mc "Start"] -padding 10
    ttk::checkbutton $s.on -text [mc "Start KielMail in the tray when logging in"] \
        -variable ::prefs::form(autostart)
    pack $s.on -anchor w
    # Without tktray (or with a difficult folder name) only the reason
    set problem [autostart::problem]
    if {$problem ne ""} {
        $s.on state disabled
        ttk::label $s.hint -style Muted.TLabel -wraplength 430 -justify left \
            -text $problem
        pack $s.hint -anchor w -pady {6 0}
    }
    pack $s -fill x

    # --- Tab "Editor": external editor ---
    set e $tabs.editor.external
    ttk::labelframe $e -text [mc "External editor"] -padding 10
    ttk::label $e.note -style Muted.TLabel -wraplength 430 -justify left \
        -text [mc "You normally write in KielMail's own editor. Enter a command only if you also want to use another program. Without a command KielMail never starts one."]
    ttk::label $e.lcommand -text [mc "Command:"]
    ttk::entry $e.command -width 36 -textvariable ::prefs::form(command)
    ttk::checkbutton $e.terminal -text [mc "Run in a terminal"] \
        -variable ::prefs::form(terminal)
    ttk::label $e.hint -style Muted.TLabel -wraplength 430 -justify left \
        -text [mc "Examples: micro or nano in a terminal, code --wait without one. A graphical editor must wait until the file is closed."]
    grid $e.note - -sticky w -pady {0 10}
    grid $e.lcommand $e.command -sticky ew -pady 2
    grid x $e.terminal -sticky w -pady 4
    grid $e.hint - -sticky w -pady {6 0}
    grid columnconfigure $e 1 -weight 1
    $e.lcommand configure -padding {0 0 8 0}
    pack $e -fill x

    # --- Buttons ---
    ttk::frame $d.f.buttons
    ttk::button $d.f.buttons.cancel -text [mc "Cancel"] -command prefs::cancel
    ttk::button $d.f.buttons.save -text [mc "Save"] -command prefs::save
    pack $d.f.buttons.save $d.f.buttons.cancel -side right -padx {6 0}
    pack $d.f.buttons -fill x -pady {12 0}

    bind $d <Return> prefs::save
    bind $d <Escape> prefs::cancel
    ::tk::PlaceWindow $d widget $parent
    tkwait visibility $d
    focus $tabs                          ;# arrow keys change the tab
    grab $d
}

# Show the tab of a field with a problem and put the cursor there
proc prefs::show_field {tab field} {
    .prefs.f.tabs select .prefs.f.tabs.$tab
    update idletasks                     ;# a hidden field cannot get the focus
    focus $field
}

# Check and save. On a problem the dialog stays open with its values.
proc prefs::save {} {
    variable form
    set d .prefs
    # Limit for attachments: empty or a whole number of MB
    set limit [string trim $form(limit)]
    if {$limit ne "" && ![attach::valid_limit $limit]} {
        tk_messageBox -parent $d -icon warning -title [mc "Preferences"] \
            -message [mc "Please enter the size of attachments as a whole number of MB, or leave it empty."]
        show_field writing $d.f.tabs.writing.attachments.limit
        return
    }
    # One line in the settings file, whatever was pasted
    set command [string trim [string map {\r " " \n " "} $form(command)]]
    set problem [exteditor::problem $command $form(terminal)]
    if {$problem ne ""} {
        tk_messageBox -parent $d -icon warning -title [mc "Preferences"] -message $problem
        show_field editor $d.f.tabs.editor.external.command
        return
    }
    # Autostart: only touch the file if the check box was changed, so that
    # a file switched off by the desktop stays as it is
    if {$form(autostart) != [autostart::enabled]} {
        set problem [autostart::set_enabled $form(autostart)]
        if {$problem ne ""} {
            tk_messageBox -parent $d -icon warning -title [mc "Preferences"] -message $problem
            return
        }
    }
    settings::put general external_editor $command
    settings::put general external_terminal [expr {$form(terminal) ? 1 : 0}]
    settings::put general reply_position $form(reply)
    settings::put general language [language_code $form(language)]
    settings::put general attachment_limit $limit
    if {![settings::save]} {
        return                           ;# settings::save has shown the error
    }
    destroy $d
    compose::external_changed            ;# show or hide the button
    mainwindow::status [mc "The preferences were saved."]
}

# --- Default mail program ------------------------------------------------------------

# Show whether KielMail is the default; then the button is not needed
proc prefs::show_default {} {
    set m .prefs.f.tabs.general.default
    if {[mailto::is_default]} {
        $m.state configure -text [mc "KielMail is the default mail program."]
        $m.set state disabled
    } else {
        $m.state configure -text [mc "KielMail is not the default mail program."]
        $m.set state !disabled
    }
}

# The button: takes effect at once, independent of "Save" and "Cancel"
proc prefs::make_default {} {
    set problem [mailto::make_default]
    if {$problem ne ""} {
        tk_messageBox -parent .prefs -icon warning \
            -title [mc "Default mail program"] -message $problem
    }
    show_default
}

# --- Language ------------------------------------------------------------------------

# The languages there are: English (the language of the code) and one for
# every file in msgs/. A new .msg file appears here by itself.
proc prefs::language_codes {} {
    set codes {en}
    foreach file [glob -nocomplain -directory [file join $::root msgs] *.msg] {
        lappend codes [file rootname [file tail $file]]
    }
    return [lsort -unique $codes]
}

# The name of a language in that language; otherwise its code.
# English is the language of the code and has no file. Every .msg file
# names its language in a comment line near the top, e.g.
#   # Language name: Deutsch
# The file is only read as text here, never executed.
proc prefs::language_name {code} {
    if {$code eq "en"} {
        return English
    }
    set file [file join $::root msgs $code.msg]
    if {[catch {open $file r} chan]} {
        return $code                         ;# no such file: show the code
    }
    fconfigure $chan -encoding utf-8
    set name $code
    # Only the first lines are looked at; the name is in the header
    for {set i 0} {$i < 10 && [gets $chan line] >= 0} {incr i} {
        if {[regexp {^#\s*Language name:\s*(.+?)\s*$} $line -> found]} {
            set name $found
            break
        }
    }
    close $chan
    return $name
}

# What the list shows for a code; "" = taken from the system
proc prefs::language_label {code} {
    if {$code eq "" || $code ni [language_codes]} {
        return [mc "Automatic (from the system)"]
    }
    return [language_name $code]
}

# All entries of the list
proc prefs::language_labels {} {
    set labels [list [mc "Automatic (from the system)"]]
    foreach code [language_codes] {
        lappend labels [language_name $code]
    }
    return $labels
}

# The code for an entry of the list; "" = taken from the system
proc prefs::language_code {label} {
    foreach code [language_codes] {
        if {[language_name $code] eq $label} {
            return $code
        }
    }
    return ""
}

# Close without saving
proc prefs::cancel {} {
    destroy .prefs
}
