# KielMail - menu bar of the main window (DESIGN.md, section 11)
#
# For now only the Help menu; the complete menu bar follows.

namespace eval menus {}

proc menus::build {} {
    menu .mb -tearoff 0
    . configure -menu .mb

    # --- Help ---
    menu .mb.help -tearoff 0
    i18n::menu_add .mb cascade "&Help" -menu .mb.help
    i18n::menu_add .mb.help command "S&ystem check" -command syscheck::dialog
}
