# KielMail - menu bar of the main window (DESIGN.md, section 11)
#
# Texts are English with "&" before the underlined letter; the German
# texts are in msgs/de.msg. Keys shown in the menus come from the
# table in keys.tcl.

namespace eval menus {}

# Add a normal menu entry that starts an action
proc menus::item {menu text action args} {
    i18n::menu_add $menu command $text -command action::$action \
        -accelerator [keys::label $action] {*}$args
}

# Add a menu to the menu bar
proc menus::cascade {name text} {
    menu .mb.$name -tearoff 0
    i18n::menu_add .mb cascade $text -menu .mb.$name
    return .mb.$name
}

# Menu "Message" opens: "Use as new message" only for a selected template
proc menus::update_message {menu index} {
    $menu entryconfigure $index \
        -state [expr {[templates::in_folder] ? "normal" : "disabled"}]
}

proc menus::build {} {
    # The menu bar has the toolbar colour (DESIGN.md, section 19);
    # theme::apply keeps it that way after a switch
    menu .mb -tearoff 0 -background [theme::color panel]
    . configure -menu .mb

    # --- File ---
    set m [cascade file "&File"]
    item $m "&New message"         compose
    item $m "&Get mail"            get_mail
    $m add separator
    item $m "&Save message as …"   save_message
    item $m "Save &attachments …"  save_attachments
    $m add separator
    item $m "&Quit"                quit

    # --- Edit ---
    set m [cascade edit "&Edit"]
    item $m "&Undo"                undo
    item $m "&Redo"                redo
    item $m "Cu&t"                 cut
    item $m "&Copy"                copy
    item $m "&Paste"               paste
    item $m "Select &all"          select_all
    $m add separator
    item $m "&Find in message"     find
    $m add separator
    item $m "P&references …"       preferences

    # --- View ---
    set m [cascade view "&View"]
    # Check mark shows the mode; same variable as the switch in the toolbar
    i18n::menu_add $m checkbutton "Light / &dark" -variable ::dark \
        -command action::apply_mode -accelerator [keys::label toggle_mode]
    $m add separator
    item $m "&Larger text"         larger_text
    item $m "&Smaller text"        smaller_text
    $m add separator
    item $m "&Expand all messages"   expand_all
    item $m "&Collapse all messages" collapse_all
    i18n::menu_add $m checkbutton "Always show &quotes" -variable ::view(quotes) \
        -command action::quotes_changed
    i18n::menu_add $m checkbutton "Show all &headers"   -variable ::view(headers) \
        -command action::headers_changed
    $m add separator
    item $m "Show sou&rce"         show_source
    # Only possible with xdg-open (DESIGN.md, section 22)
    item $m "Open in &browser"     open_browser \
        -state [expr {[syscheck::have xdg-open] ? "normal" : "disabled"}]
    item $m "Open in browser with &images" open_browser_images \
        -state [expr {[syscheck::have xdg-open] ? "normal" : "disabled"}]

    # --- Message ---
    set m [cascade message "&Message"]
    item $m "&Reply"               reply
    item $m "Reply &all"           reply_all
    item $m "&Forward"             forward
    $m add separator
    item $m "&Mark as read / unread" toggle_read
    item $m "&Star"                toggle_star
    $m add separator
    item $m "Mo&ve to …"           move
    item $m "Arc&hive"             archive
    item $m "&Delete"              delete
    item $m "&Use as new message"  use_template
    # Greyed out outside the templates folder (DESIGN.md section 23):
    # the state is set each time the menu opens
    $m configure -postcommand [list menus::update_message $m [$m index end]]

    # --- Accounts ---
    set m [cascade accounts "&Accounts"]
    item $m "&Edit accounts …"     edit_accounts
    # Only possible with vdirsyncer (DESIGN.md, section 22)
    item $m "&Sync contacts"       sync_contacts \
        -state [expr {[syscheck::have vdirsyncer] ? "normal" : "disabled"}]

    # --- Help ---
    set m [cascade help "&Help"]
    item $m "&Keyboard shortcuts"  shortcuts
    item $m "S&ystem check"        system_check
    # Only possible with curl and xdg-open (DESIGN.md, section 22)
    item $m "Check for &updates"   check_updates \
        -state [expr {[syscheck::have curl] && [syscheck::have xdg-open] ? "normal" : "disabled"}]
    item $m "Report a &bug …"      report_bug
    $m add separator
    item $m "&About KielMail"      about
}
