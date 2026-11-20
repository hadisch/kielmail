#!/usr/bin/env tclsh

#  KielMail - Mailclient for Linux
#
#  Authors:  Hans-Dieter Schlabritz <hadisch@zavb.de>
#            Claude (Anthropic)
#
#            (C) 2026 Hans-Dieter Schlabritz
#  License:  GNU GENERAL PUBLIC LICENSE
#            Version 2, June 1991
#
#  Started with tclsh, not wish: Tk is loaded only after the mail font
#  has been checked (DESIGN.md, section 22).

# Version of KielMail: major.feature.fix (see CLAUDE.md)
set version 0.1.0

# Folder of this script = root of the repository
set root [file dirname [file normalize [info script]]]

# --- Before Tk: settings, translations and font -----------------------------------

# Settings file ~/.config/kielmail/kielmail.conf (INI format)
source -encoding utf-8 [file join $root lib settings.tcl]
settings::load

# Translations with msgcat, provides [mc ...]
source -encoding utf-8 [file join $root lib i18n.tcl]
i18n::init [file join $root msgs] [settings::get general language]

# Check the mail font and install it from fonts/ if missing
source -encoding utf-8 [file join $root lib fonts.tcl]
fonts::install_if_missing [file join $root fonts]

# --- Load Tk ---------------------------------------------------------------------
package require Tk 8.6

# Light and dark theme for all widgets
source -encoding utf-8 [file join $root lib theme.tcl]

# --- Start ------------------------------------------------------------------------
fonts::setup                             ;# creates the font "mailfont"
theme::init [file join $root images]     ;# load all images as img::<name>
# Light or dark mode as saved last time; anything else counts as light
set mode [settings::get general mode light]
if {$mode ni {light dark}} {
    set mode light
}
theme::apply $mode

# Main window (built in a later step)
wm title . "KielMail $version"
wm iconphoto . -default img::kielmail-logo-64
wm geometry . 1180x680
