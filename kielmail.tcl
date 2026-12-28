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
set version 0.21.0

# Folder of this script = root of the repository
set root [file dirname [file normalize [info script]]]

# --- Before Tk: settings, translations and font -----------------------------------

# Settings file ~/.config/kielmail/kielmail.conf (INI format)
source -encoding utf-8 [file join $root lib settings.tcl]
settings::load

# mailto: links from the desktop, handed over to a running KielMail
source -encoding utf-8 [file join $root lib mailto.tcl]
set start_link [mailto::link_from_args $argv]
# Only one KielMail at a time (DESIGN.md, section 22): a running one
# gets the link, or without a link the request to show its window
set request $start_link
if {$request eq ""} {
    set request show
}
if {[mailto::hand_over $request]} {
    exit 0
}

# Translations with msgcat, provides [mc ...]
source -encoding utf-8 [file join $root lib i18n.tcl]
i18n::init [file join $root msgs] [settings::get general language]

# Check the mail font and install it from fonts/ if missing
source -encoding utf-8 [file join $root lib fonts.tcl]
fonts::install_if_missing [file join $root fonts]

# --- Load Tk ---------------------------------------------------------------------
package require Tk 8.6

# The settings file is there but cannot be read: say so and end, before
# anything is written (DESIGN.md, section 12)
if {$settings::load_error ne ""} {
    wm withdraw .
    settings::show_load_error
    exit 1
}

# Light and dark theme for all widgets
source -encoding utf-8 [file join $root lib theme.tcl]
# Check for the external programs (mbsync, msmtp, ...)
source -encoding utf-8 [file join $root lib syscheck.tcl]
# Central table of keyboard shortcuts
source -encoding utf-8 [file join $root lib keys.tcl]
# Actions started from menus, keys and toolbar buttons
source -encoding utf-8 [file join $root lib actions.tcl]
# Small tooltips for the toolbar
source -encoding utf-8 [file join $root lib tooltip.tcl]
# Passwords in the keyring of the desktop (secret-tool)
source -encoding utf-8 [file join $root lib keyring.tcl]
# Mail accounts in the settings file
source -encoding utf-8 [file join $root lib accounts.tcl]
# Configuration files for mbsync and msmtp
source -encoding utf-8 [file join $root lib toolconf.tcl]
# List of known mail providers (data/providers.conf)
source -encoding utf-8 [file join $root lib providers.tcl]
# Header lines of outgoing mails (RFC 2047)
source -encoding utf-8 [file join $root lib mime.tcl]
# Dialog "Edit accounts"
source -encoding utf-8 [file join $root lib accountdialog.tcl]
# "Check connection" and test mail in that dialog
source -encoding utf-8 [file join $root lib accountcheck.tcl]
# Local mail folders of an account and their roles
source -encoding utf-8 [file join $root lib folders.tcl]
# Storage used by an account, asked from the server with curl
source -encoding utf-8 [file join $root lib quota.tcl]
# Left column: accounts and folders
source -encoding utf-8 [file join $root lib foldertree.tcl]
# Conversations of a folder (mthread, mscan, mshow)
source -encoding utf-8 [file join $root lib threads.tcl]
# One mail prepared for the card view (mhdr, mshow)
source -encoding utf-8 [file join $root lib message.tcl]
# Actions on mails: move, archive, delete, flags
source -encoding utf-8 [file join $root lib mailops.tcl]
# Dialog to choose a folder (move to …)
source -encoding utf-8 [file join $root lib folderpick.tcl]
# Archive, delete, read/unread and star on the selected conversation
source -encoding utf-8 [file join $root lib convops.tcl]
# HTML part of a mail in the web browser
source -encoding utf-8 [file join $root lib browser.tcl]
# Open and save attachments
source -encoding utf-8 [file join $root lib attach.tcl]
# Build outgoing mails: format=flowed, mmime
source -encoding utf-8 [file join $root lib outgoing.tcl]
# Prepare replies: recipients, subject, thread headers, quote
source -encoding utf-8 [file join $root lib reply.tcl]
# Prepare forwarded mails: text block and copies of the attachments
source -encoding utf-8 [file join $root lib forward.tcl]
# Save drafts in the drafts folder of the account
source -encoding utf-8 [file join $root lib drafts.tcl]
# Templates for recurring mails
source -encoding utf-8 [file join $root lib templates.tcl]
# External editor: command and terminal, only if set by the user
source -encoding utf-8 [file join $root lib exteditor.tcl]
# Collected addresses of recipients
source -encoding utf-8 [file join $root lib contacts.tcl]
# Sync contacts with vdirsyncer, in the background
source -encoding utf-8 [file join $root lib carddav.tcl]
# Address completion with Tab in the fields To, Cc and Bcc
source -encoding utf-8 [file join $root lib completion.tcl]
# Overview of the keyboard shortcuts
source -encoding utf-8 [file join $root lib shortcuts.tcl]
# Dialog "About KielMail"
source -encoding utf-8 [file join $root lib about.tcl]
# Dialog "Preferences"
source -encoding utf-8 [file join $root lib prefs.tcl]
# Find and replace in the window for writing a mail
source -encoding utf-8 [file join $root lib editfind.tcl]
# Right-click menu on marked text: copy and cut
source -encoding utf-8 [file join $root lib editmenu.tcl]
# Window for writing a mail
source -encoding utf-8 [file join $root lib compose.tcl]
# Send a mail with msmtp, copy into the sent folder
source -encoding utf-8 [file join $root lib send.tcl]
# Source of a mail, save a mail as .eml
source -encoding utf-8 [file join $root lib mailfile.tcl]
# GnuPG: check signatures
source -encoding utf-8 [file join $root lib gpg.tcl]
# Links in the text of a mail
source -encoding utf-8 [file join $root lib links.tcl]
# Find in the shown conversation (Ctrl+F)
source -encoding utf-8 [file join $root lib mailfind.tcl]
# Right column: a conversation as cards
source -encoding utf-8 [file join $root lib cardview.tcl]
# Middle column: list of conversations
source -encoding utf-8 [file join $root lib convlist.tcl]
# Right-click menu actions: new folder, rename, delete, mark as read
source -encoding utf-8 [file join $root lib folderops.tcl]
# Fetch mail with mbsync, in the background
source -encoding utf-8 [file join $root lib fetch.tcl]
# Search with notmuch: keeps the search index up to date
source -encoding utf-8 [file join $root lib search.tcl]
# Menu bar of the main window
source -encoding utf-8 [file join $root lib menus.tcl]
# Main window: toolbar and three columns
source -encoding utf-8 [file join $root lib mainwindow.tcl]
# Icon in the system tray when started with -m (tktray)
source -encoding utf-8 [file join $root lib tray.tcl]
# Start in the tray when the user logs in (file in ~/.config/autostart)
source -encoding utf-8 [file join $root lib autostart.tcl]
# Help -> Check for updates: asks GitHub with curl
source -encoding utf-8 [file join $root lib update.tcl]
# Help -> Report a bug: system information, GitHub page or mail
source -encoding utf-8 [file join $root lib bugreport.tcl]

# --- Start ------------------------------------------------------------------------
fonts::setup                             ;# creates the font "mailfont"
providers::load [file join $root data providers.conf]
theme::init [file join $root images]     ;# load all images as img::<name>
# Light or dark mode as saved last time; anything else counts as light
set mode [settings::get general mode light]
if {$mode ni {light dark}} {
    set mode light
}
# Shared by the switch in the toolbar and the menu: 0 = light, 1 = dark
set dark [expr {$mode eq "dark"}]
theme::apply $mode

# Hide the main window while checking: without the required
# programs only the error dialog appears, then the program ends.
wm withdraw .
syscheck::run
syscheck::check_required
# Autostart file with the path of a moved repository: write it anew
autostart::repair

# Main window with menus, toolbar and three columns
mainwindow::build
# Started with -m: only the icon in the tray, the window stays hidden.
# Without tktray the window is shown as usual (DESIGN.md, section 22).
if {![tray::wanted $argv] || ![tray::start [tray::wait_time $argv]]} {
    # Visible window; also restores the column widths of the last session
    # and shows the notice about missing optional programs
    mainwindow::show
}
# Start with the inbox of the first account (DESIGN.md, section 17)
foldertree::select_start
focus .mid.t
# Write the configuration of mbsync and msmtp anew: a newer KielMail may
# need new settings in it (e.g. "Remove Both" since version 0.3.0).
# Problems with single accounts are shown in "Edit accounts".
toolconf::write_all
# Files for the browser and opened attachments left over from the last
# run (e.g. after a crash)
browser::cleanup
attach::cleanup
exteditor::cleanup
# Fetch all accounts once, then every account in its interval
after idle fetch::start
# Contacts: changed addresses at once, then every account in its interval
after 3000 carddav::start
# Receive mailto: links from now on
mailto::listen
# Started by a mailto: link: open its compose window
if {$start_link ne ""} {
    after idle [list mailto::open_link $start_link]
}
