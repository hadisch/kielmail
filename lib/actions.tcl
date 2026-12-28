# KielMail - actions (DESIGN.md, sections 11 and 15)
#
# Every function that can be started from the menu, a key or a toolbar
# button is a command action::<name>. Menu, key and button all call the
# same command, so it is written only once.

namespace eval action {}

# --- Program ----------------------------------------------------------------------

# Quit KielMail (Ctrl+Q, menu, closing the window)
proc action::quit {} {
    # A mail is on its way: wait for it, or cancel sending
    if {[llength [send::active]] > 0 && ![send::ask_quit]} {
        return
    }
    # Open compose windows with unsaved text: ask; "Cancel" stops quitting
    if {![compose::close_all]} {
        return
    }
    # "Send" was clicked while those questions were open
    if {[llength [send::active]] > 0 && ![send::ask_quit]} {
        return
    }
    # The dialog "Edit accounts" is checking a connection, or saving
    if {![accdlg::may_quit]} {
        return
    }
    mailops::finish                      ;# actions that wait for a fetch
    mainwindow::save_geometry            ;# size and column widths for next time
    browser::cleanup                     ;# files written for the browser
    attach::cleanup                      ;# attachments copied for opening
    exteditor::cleanup                   ;# files for the external editor
    exit
}

# F5 / File -> Get mail: fetch all accounts with mbsync
proc action::get_mail {} {
    fetch::all
}

# --- List of conversations (lib/convlist.tcl) -------------------------------------

proc action::next_conv {}   { convlist::next_conv }     ;# j, Down
proc action::prev_conv {}   { convlist::prev_conv }     ;# k, Up
proc action::next_unread {} { convlist::next_unread }   ;# Tab
proc action::open_conv {}   { convlist::open_conv }     ;# Enter
proc action::change_folder {} { foldertree::change_folder } ;# c
proc action::search {}      { search::focus_field }     ;# /
# Escape: first closes the find bar of the cards, then ends a multiple
# selection, then ends a search
proc action::end_search {} {
    if {![mailfind::hide] && ![convlist::clear_marks]} {
        search::stop
    }
}
proc action::page_down {}   { cardview::page_down }     ;# Space

# --- Actions on the selected conversation (lib/convops.tcl) -----------------------

proc action::archive {}     { convops::archive }        ;# menu, toolbar
proc action::archive_key {} { convops::archive_asking } ;# a
proc action::delete {}      { convops::delete }         ;# d, Del
proc action::toggle_read {} { convops::toggle_read }    ;# N
proc action::toggle_star {} { convops::toggle_star }    ;# F
proc action::move {}        { convops::move }           ;# s

# --- File ---------------------------------------------------------------------------

# Ctrl+N, m, "Compose": new mail from the account of the shown folder
# (or the first account) (lib/compose.tcl)
proc action::compose {} {
    set id $convlist::id
    if {$id eq ""} {
        set id [lindex [accounts::ids] 0]
    }
    if {$id eq ""} {
        tk_messageBox -parent . -icon info -title "KielMail" \
            -message [mc "Please set up an account first (Accounts -> Edit accounts)."]
        return
    }
    compose::open_window $id
}

# Ctrl+R, r / Ctrl+Shift+R, g: reply in the shown conversation (lib/reply.tcl)
proc action::reply {}     { reply::conversation 0 }
proc action::reply_all {} { reply::conversation 1 }

# Ctrl+L, f: forward the newest mail of the conversation (lib/forward.tcl)
proc action::forward {}   { forward::conversation }

# Menu "Message": a new mail from the selected template (lib/templates.tcl)
proc action::use_template {} { templates::open_selected }

# All attachments of the shown conversation into a folder (lib/attach.tcl)
proc action::save_attachments {}   { cardview::save_attachments }

# The newest mail of the shown conversation as .eml (lib/mailfile.tcl)
proc action::save_message {} {
    set mail [cardview::newest]
    if {$mail ne ""} {
        mailfile::save_as $mail
    }
}

# --- View ---------------------------------------------------------------------------

# Ctrl++ / Ctrl+-: mail text larger or smaller (lib/cardview.tcl)
proc action::larger_text {}  { cardview::zoom 1 }
proc action::smaller_text {} { cardview::zoom -1 }

# Open or close all cards of the conversation
proc action::expand_all {}   { cardview::set_all 1 }
proc action::collapse_all {} { cardview::set_all 0 }

# Check mark "Always show quotes" changed: remember it, draw again
proc action::quotes_changed {} {
    settings::put general show_quotes $::view(quotes)
    settings::save
    cardview::redraw
}

# Check mark "Show all headers" changed (not remembered)
proc action::headers_changed {} {
    cardview::redraw
}

# Key h: switch "Show all headers"
proc action::toggle_headers {} {
    set ::view(headers) [expr {!$::view(headers)}]
    headers_changed
}

# Ctrl+U: source of the newest mail of the conversation (lib/mailfile.tcl)
proc action::show_source {} {
    set mail [cardview::newest]
    if {$mail ne ""} {
        mailfile::show_source $mail
    }
}

# The newest mail of the conversation in the web browser (lib/browser.tcl)
proc action::open_browser {}        { cardview::open_browser 0 }
proc action::open_browser_images {} { cardview::open_browser 1 }

# Accounts -> Edit accounts
proc action::edit_accounts {} {
    accdlg::show
}

# Help -> System check
proc action::system_check {} {
    syscheck::dialog
}

# --- Light / dark mode ---------------------------------------------------------------
# The variable ::dark (0 = light, 1 = dark) is shared by the switch in the
# toolbar and the menu entry, so both always show the current state.

# Switch to the mode in ::dark and save it in the settings file
proc action::apply_mode {} {
    set mode [expr {$::dark ? "dark" : "light"}]
    theme::apply $mode
    settings::put general mode $mode
    settings::save
}

# Ctrl+D: switch to the other mode
proc action::toggle_mode {} {
    set ::dark [expr {!$::dark}]
    apply_mode
}

# --- Edit menu ------------------------------------------------------------------------
# Tk entry and text widgets already know these as virtual events;
# the menu only sends the event to the widget that has the focus.

proc action::send_event {event} {
    set w [focus]
    if {$w ne ""} {
        event generate $w $event
    }
}

# Accounts -> Sync contacts (lib/carddav.tcl)
proc action::sync_contacts {} { carddav::sync_all }

# ?, Help -> Keyboard shortcuts (lib/shortcuts.tcl)
proc action::shortcuts {} { shortcuts::show }

# Help -> Check for updates (lib/update.tcl)
proc action::check_updates {} { update::check }

# Help -> Report a bug (lib/bugreport.tcl)
proc action::report_bug {} { bugreport::show }

# Help -> About KielMail (lib/about.tcl)
proc action::about {} { about::show }

# Ctrl+,: dialog "Preferences" (lib/prefs.tcl)
proc action::preferences {} { prefs::show }

# Ctrl+F: in a compose window the bar for find and replace (lib/editfind.tcl),
# in the main window the bar for the shown conversation (lib/mailfind.tcl)
proc action::find {} {
    set widget [focus]
    if {$widget eq ""} {
        return
    }
    set w [winfo toplevel $widget]
    if {$w in [compose::windows]} {
        editfind::show $w
    } elseif {$w eq "."} {
        mailfind::show
    }
}

proc action::redo {}       { send_event <<Redo>> }
proc action::undo {}       { send_event <<Undo>> }
proc action::cut {}        { send_event <<Cut>> }
proc action::copy {}       { send_event <<Copy>> }
proc action::paste {}      { send_event <<Paste>> }
proc action::select_all {} { send_event <<SelectAll>> }
