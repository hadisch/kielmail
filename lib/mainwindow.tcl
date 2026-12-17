# KielMail - main window: toolbar and three columns (DESIGN.md, section 3)
#
# Built like the prototype tests/themetest.tcl. The three columns are
# still empty and only show a placeholder text.
#
# Usage:
#   mainwindow::build       ;# once at start, after theme::apply

namespace eval mainwindow {
    variable status_kind normal   ;# status line: normal or error
    variable shown 0              ;# 1 once the window has been visible
}

proc mainwindow::build {} {
    wm title . "KielMail"
    # The square icon for title bar and task bar, in two sizes: the window
    # manager takes the one that fits. All other windows get it as well.
    image create photo img::window-icon-256 -file [file join $::root images kielmail-icon-256.png]
    image create photo img::window-icon-48 -file [file join $::root images kielmail-icon-48.png]
    wm iconphoto . -default img::window-icon-48 img::window-icon-256
    # Size of the last session, or 1180x680 the first time
    wm geometry . [saved_size]
    # Closing the window is the same as Ctrl+Q
    wm protocol . WM_DELETE_WINDOW action::quit

    menus::build
    toolbar
    # Packed before the columns: they take all the remaining space
    statusbar
    columns
    keys::init

    # Colours of the placeholder texts depend on the mode
    theme::on_change mainwindow::colour_tags
    colour_tags
}

# Tooltip with the key, e.g. "Reply (Ctrl+R)"
proc mainwindow::tip {w text action} {
    set key [keys::label $action]
    if {$key ne ""} {
        set text [mc "%s (%s)" $text $key]
    }
    tooltip::add $w $text
}

# --- Toolbar ---------------------------------------------------------------------------
proc mainwindow::toolbar {} {
    ttk::frame .tb -style Toolbar.TFrame -padding {8 5}

    # Left: logo and "Compose"
    ttk::label .tb.logo -image img::kielmail-logo-28 -style Toolbar.TLabel
    ttk::button .tb.compose -text [mc "Compose"] -image img::compose \
        -compound left -style Toolbutton -command action::compose
    tip .tb.compose [mc "New message"] compose

    # Above the list: search field (only with notmuch, DESIGN.md section 22)
    ttk::separator .tb.s1 -orient vertical
    ttk::label .tb.sicon -image img::search -style Toolbar.TLabel
    ttk::entry .tb.search -width 24
    if {![syscheck::have notmuch]} {
        .tb.search state disabled
    }
    tooltip::add .tb.search [mc "Search"]
    # Enter searches, Escape ends the search (DESIGN.md, section 20)
    bind .tb.search <Key-Return> search::submit
    bind .tb.search <Key-KP_Enter> search::submit
    bind .tb.search <Key-Escape> search::stop

    # Above the conversation: reply, reply all, forward
    ttk::separator .tb.s2 -orient vertical
    ttk::button .tb.reply    -image img::reply    -style Toolbutton -command action::reply
    ttk::button .tb.replyall -image img::replyall -style Toolbutton -command action::reply_all
    ttk::button .tb.forward  -image img::forward  -style Toolbutton -command action::forward
    tip .tb.reply    [mc "Reply"]     reply
    tip .tb.replyall [mc "Reply all"] reply_all
    tip .tb.forward  [mc "Forward"]   forward

    # Right of it: archive and delete
    ttk::button .tb.archive -image img::tb-archive -style Toolbutton -command action::archive
    ttk::button .tb.trash   -image img::tb-trash   -style Toolbutton -command action::delete
    tip .tb.archive [mc "Archive"] archive
    tip .tb.trash   [mc "Delete"]  delete

    # Far right: sun - switch - moon (DESIGN.md, section 9).
    # Same variable as the menu entry View -> Light / dark.
    ttk::label .tb.sun  -image img::sun  -style Toolbar.TLabel
    ttk::checkbutton .tb.switch -style Switch.TCheckbutton \
        -variable ::dark -command action::apply_mode -takefocus 1
    ttk::label .tb.moon -image img::moon -style Toolbar.TLabel
    tip .tb.switch [mc "Light / dark"] toggle_mode

    pack .tb.logo .tb.compose -side left -padx {0 8}
    pack .tb.s1 -side left -fill y -padx 6
    pack .tb.sicon .tb.search -side left -padx {0 4}
    pack .tb.s2 -side left -fill y -padx 8
    pack .tb.reply .tb.replyall .tb.forward -side left
    pack .tb.moon .tb.switch .tb.sun -side right -padx 2
    pack .tb.trash .tb.archive -side right -padx {0 16}
    pack .tb -fill x
    ttk::separator .tbline -orient horizontal
    pack .tbline -fill x
}

# --- Three columns --------------------------------------------------------------------
proc mainwindow::columns {} {
    ttk::panedwindow .pw -orient horizontal
    pack .pw -fill both -expand 1

    # Left: accounts and folders (ttk::treeview, DESIGN.md section 18)
    ttk::frame .left
    ttk::treeview .left.tv -show tree -columns count -selectmode browse
    # Wide enough for folder names and for the placeholder text
    # (+ 30 pixels for the indent of the tree)
    set placeholder [mc "No accounts set up yet"]
    set width [expr {[font measure TkDefaultFont $placeholder] + 30}]
    if {$width < 190} {
        set width 190
    }
    .left.tv column #0 -width $width
    # Counter column: room for four digits in bold, e.g. "1667"
    # -stretch 0: when the column gets narrower, only the names get less room
    .left.tv column count -width [expr {[font measure TkDefaultFont 0000] * 5 / 4 + 10}] \
        -anchor e -stretch 0
    ttk::scrollbar .left.sb -orient vertical -command {.left.tv yview}
    .left.tv configure -yscrollcommand {.left.sb set}
    pack .left.sb -side right -fill y
    pack .left.tv -fill both -expand 1
    # Account names in bold (DESIGN.md, section 18)
    font create boldfont {*}[font actual TkDefaultFont] -weight bold
    # A little smaller, for the folder of a search result. The size can
    # be negative (pixels), so one step towards zero in both cases.
    set size [font actual TkDefaultFont -size]
    font create smallfont {*}[font actual TkDefaultFont] \
        -size [expr {$size < 0 ? $size + 1 : $size - 1}]
    .left.tv tag configure account -font boldfont
    # Folders with unread mails in bold as well
    .left.tv tag configure unread -font boldfont
    # Opening or closing an account shows or hides its counter. The
    # events come just before the row changes, hence "after idle".
    bind .left.tv <<TreeviewOpen>>  {after idle foldertree::account_counts}
    bind .left.tv <<TreeviewClose>> {after idle foldertree::account_counts}
    # Right-click menu: new folder, rename, delete, mark all as read
    bind .left.tv <Button-3> {foldertree::context_menu %W %x %y %X %Y}
    # The address of an account as tooltip (DESIGN.md, section 18)
    bind .left.tv <Motion> {foldertree::account_tip %W %x %y}
    bind .left.tv <Leave> {set foldertree::tip_item ""; tooltip::hide}
    # Accounts and folders (lib/foldertree.tcl)
    foldertree::fill
    .pw add .left -weight 0

    # Middle: list of conversations (text widget, DESIGN.md section 17)
    ttk::frame .mid
    # Bar above the list while a search is shown (lib/convlist.tcl)
    ttk::frame .mid.bar -style Toolbar.TFrame -padding {8 2}
    ttk::button .mid.bar.end -text [mc "End search"] -style Toolbutton \
        -command search::stop
    ttk::label .mid.bar.l -style Toolbar.TLabel
    pack .mid.bar.end -side right
    pack .mid.bar.l -side left -fill x -expand 1
    # -wrap none: every line of an entry stays one line (lib/convlist.tcl)
    text .mid.t -wrap none -width 40 -cursor arrow -padx 12 -pady 12 \
        -font TkDefaultFont
    ttk::scrollbar .mid.sb -orient vertical -command {.mid.t yview}
    .mid.t configure -yscrollcommand {.mid.sb set}
    pack .mid.sb -side right -fill y
    pack .mid.t -fill both -expand 1
    theme::register_text .mid.t bg   ;# list lies on the window background
    keys::attach .mid.t
    # Tags, colours and the empty list (lib/convlist.tcl)
    convlist::colours
    theme::on_change convlist::colours
    convlist::render
    # Click selects a conversation; "break": no text selection by dragging
    bind .mid.t <Button-1> {convlist::click %x %y; break}
    bind .mid.t <B1-Motion> {break}
    # Several conversations: Ctrl+click and Shift+click (also when quick,
    # otherwise the second click would count as a double click)
    bind .mid.t <Control-Button-1> {convlist::toggle_mark %x %y; break}
    bind .mid.t <Control-Double-Button-1> {convlist::toggle_mark %x %y; break}
    bind .mid.t <Shift-Button-1> {convlist::range_mark %x %y; break}
    bind .mid.t <Shift-Double-Button-1> {convlist::range_mark %x %y; break}
    # The list is no text to mark: Ctrl+A does nothing here
    bind .mid.t <<SelectAll>> {break}
    bind .mid.t <Double-Button-1> {convlist::open_conv; break}
    # Right click: menu with the actions on the conversation
    bind .mid.t <Button-3> {convlist::context_menu %x %y %X %Y; break}
    # New width: shorten the lines anew and move the date to the right edge
    bind .mid.t <Configure> {after idle convlist::resized}
    # Folder chosen in the left column: show its conversations
    bind .left.tv <<TreeviewSelect>> convlist::plan_folder_selected
    # A click on the folder already selected ends a search
    bind .left.tv <ButtonRelease-1> {convlist::tree_clicked %x %y}
    .pw add .mid -weight 0

    # Right: conversation as cards (text widget, DESIGN.md section 4)
    ttk::frame .right
    text .right.t -wrap word -cursor arrow -padx 14 -pady 12 -font mailfont
    ttk::scrollbar .right.sb -orient vertical -command {.right.t yview}
    .right.t configure -yscrollcommand {.right.sb set}
    pack .right.sb -side right -fill y
    pack .right.t -fill both -expand 1
    theme::register_text .right.t
    keys::attach .right.t
    # Tags, colours and the empty view (lib/cardview.tcl)
    cardview::colours
    theme::on_change cardview::colours
    cardview::render
    # Click on the head of a card opens or closes it; no "break", so that
    # text can still be selected and copied
    bind .right.t <Button-1> {cardview::click %x %y}
    # A link opens on release, so that dragging over it only marks text
    bind .right.t <ButtonRelease-1> {cardview::release %x %y %s}
    .right.t tag bind link <Enter> {cardview::link_motion %x %y}
    .right.t tag bind link <Motion> {cardview::link_motion %x %y}
    .right.t tag bind link <Leave> {cardview::link_leave}
    # Badge of a signature: reason and fingerprint as a tooltip
    .right.t tag bind gpgbadge <Enter> {cardview::badge_motion %x %y}
    .right.t tag bind gpgbadge <Motion> {cardview::badge_motion %x %y}
    .right.t tag bind gpgbadge <Leave> {cardview::badge_leave}
    bind .right.t <Configure> {after idle cardview::resized}
    # Right click on the head of a card: menu with the actions on this mail
    bind .right.t <Button-3> {cardview::context_menu %x %y %X %Y}
    .pw add .right -weight 1
}

# --- Status line (DESIGN.md, sections 3 and 12) -----------------------------------------
proc mainwindow::statusbar {} {
    ttk::frame .status -style Toolbar.TFrame -padding {8 2}
    ttk::label .status.l -style Toolbar.TLabel -text ""
    pack .status.l -side left
    pack .status -side bottom -fill x
    ttk::separator .statusline -orient horizontal
    pack .statusline -side bottom -fill x
    # A click shows the details, but only after an error
    bind .status.l <Button-1> {
        if {$mainwindow::status_kind eq "error"} {
            {*}$mainwindow::status_click
        }
    }
}

# --- Remember size and column widths (DESIGN.md, sections 3 and 12) ---------------

# Read a saved number from [window]. Returns "" if it is missing,
# not a whole number or smaller than the minimum.
proc mainwindow::saved_number {key minimum} {
    set value [settings::get window $key]
    if {![string is integer -strict $value] || $value < $minimum} {
        return ""
    }
    return $value
}

# Window size for "wm geometry", e.g. "1180x680"
proc mainwindow::saved_size {} {
    set width  [saved_number width 400]
    set height [saved_number height 300]
    if {$width eq "" || $height eq ""} {
        return 1180x680                    ;# first start: default size
    }
    # Not larger than the screen (e.g. saved on a bigger monitor)
    set width  [expr {min($width,  [winfo screenwidth .])}]
    set height [expr {min($height, [winfo screenheight .])}]
    return ${width}x$height
}

# Show the main window and bring it to the front, also when it is
# minimized or hidden in the tray. The first time it also does what needs
# the visible window. With -m that is not at start (DESIGN.md, section 22).
proc mainwindow::show {} {
    variable shown
    wm deiconify .                       ;# undo "minimized" and "hidden"
    raise .                              ;# on top of other windows
    mailto::raise_questions              ;# but not on top of these
    if {!$shown} {
        set shown 1
        restore_columns
        # Notice about missing optional programs, shown over the window
        after idle syscheck::notify_optional
    }
}

# Put the column borders back where they were. Only possible once the
# window is visible, so it is called by mainwindow::show.
proc mainwindow::restore_columns {} {
    set left   [saved_number left 50]
    set middle [saved_number middle 50]
    if {$left eq "" || $middle eq ""} {
        return                             ;# first start: default widths
    }
    update idletasks                       ;# let Tk lay out the window first
    # Border 0 lies right of the left column, border 1 right of the middle one
    .pw sashpos 0 $left
    .pw sashpos 1 [expr {[.pw sashpos 0] + $middle}]
}

# On quit: save the size of the window and the widths of the columns
proc mainwindow::save_geometry {} {
    variable shown
    # Never visible (started with -m): Tk knows no real size, keep the old one
    if {!$shown} {
        return
    }
    settings::put window width  [winfo width .]
    settings::put window height [winfo height .]
    settings::put window left   [.pw sashpos 0]
    settings::put window middle [expr {[.pw sashpos 1] - [.pw sashpos 0]}]
    settings::save
}

# Show a text in the status line. kind: normal, or error (red, clickable).
# on_click: command that shows the details of the error.
proc mainwindow::status {text {kind normal} {on_click fetch::show_errors}} {
    variable status_kind $kind
    variable status_click $on_click
    .status.l configure -text $text
    # Hand cursor shows that the error can be clicked
    .status.l configure -cursor [expr {$kind eq "error" ? "hand2" : ""}]
    colour_status
}

# Colour of the status text; called again after every switch of the mode
proc mainwindow::colour_status {} {
    variable status_kind
    set colour [expr {$status_kind eq "error" ? "error" : "muted"}]
    .status.l configure -foreground [theme::color $colour]
}

# Placeholder texts in grey; called again after every switch of the mode
proc mainwindow::colour_tags {} {
    .left.tv tag configure placeholder -foreground [theme::color muted]
    colour_status
}
