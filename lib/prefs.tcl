# KielMail - dialog "Preferences" (Ctrl+,, DESIGN.md, sections 8 and 11)
#
# For now it holds only the external editor; further settings get their
# own group in this dialog.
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
        focus $d.f.editor.command
        return
    }
    # Above the window it was called from (also a compose window)
    set parent .
    if {[focus] ne ""} {
        set parent [winfo toplevel [focus]]
    }
    set form(command) [settings::get general external_editor ""]
    set form(terminal) [expr {[settings::get general external_terminal 1] eq "1"}]

    toplevel $d -background [theme::color bg]
    wm withdraw $d
    wm title $d [mc "Preferences"]
    wm transient $d $parent
    wm protocol $d WM_DELETE_WINDOW prefs::cancel
    ttk::frame $d.f -padding 14
    pack $d.f -fill both -expand 1

    # --- External editor ---
    set e $d.f.editor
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
    focus $e.command
    grab $d
}

# Check and save. On a problem the dialog stays open with its values.
proc prefs::save {} {
    variable form
    set d .prefs
    # One line in the settings file, whatever was pasted
    set command [string trim [string map {\r " " \n " "} $form(command)]]
    set problem [exteditor::problem $command $form(terminal)]
    if {$problem ne ""} {
        tk_messageBox -parent $d -icon warning -title [mc "Preferences"] -message $problem
        focus $d.f.editor.command
        return
    }
    settings::put general external_editor $command
    settings::put general external_terminal [expr {$form(terminal) ? 1 : 0}]
    if {![settings::save]} {
        return                           ;# settings::save has shown the error
    }
    destroy $d
    compose::external_changed            ;# show or hide the button
    mainwindow::status [mc "The preferences were saved."]
}

# Close without saving
proc prefs::cancel {} {
    destroy .prefs
}
