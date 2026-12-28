# KielMail - dialog "Edit accounts" (DESIGN.md, section 13)
#
# Left the list of accounts with + and -, right the settings of the
# selected account in tabs, below the buttons.
#
# How editing works:
# - When the dialog opens, it makes its own copy of the settings. All
#   changes go into this copy (accdlg::on_copy), so nothing unsaved gets
#   into the file when another part of KielMail saves the settings.
# - "Cancel" throws the copy away, "Save" takes over what was changed.
# - Passwords, signatures, own header lines and removed accounts are only kept in the
#   dialog and handled on "Save", because they live outside the
#   settings file (keyring, signature and header files, mail folders).
#
# Usage:
#   accdlg::show

namespace eval accdlg {
    variable w .accounts       ;# the dialog window
    variable current ""        ;# id of the account shown in the form
    variable loading 0         ;# 1 while the form is filled (see traces)
    variable old_address ""    ;# address before the last change
    variable known_address ""  ;# address the provider was last looked up for
    variable copy {}           ;# the settings as changed in the dialog
    variable snapshot          ;# settings when the dialog was opened
    variable removed {}        ;# accounts to remove: {id delete_mail ...}
    variable gpg_keys {}       ;# secret keys: {label fingerprint ...}
    variable form              ;# values shown in the form
    variable passwords         ;# passwords(<id>) = new mail password
    variable cd_passwords      ;# cd_passwords(<id>) = new CardDAV password
    variable replaced {}       ;# passwords before saving: {entry password ...}
    variable signatures        ;# signatures(<id>) = signature text
    variable headers           ;# headers(<id>) = text of the own header lines
    variable fetch_typed       ;# fetch_typed(<id>) = {automatic minutes}, as typed
    array set form {}
    array set fetch_typed {}
    array set passwords {}
    array set cd_passwords {}
    array set signatures {}
    array set headers {}

    # Account keys shown 1:1 in an entry, radio button or checkbutton
    variable fields {
        name sender_name address aliases
        imap_server imap_port imap_security imap_user
        smtp_server smtp_port smtp_security smtp_user
        gpg_sign carddav_url carddav_user carddav_minutes
        folder_sent folder_drafts folder_templates folder_trash folder_archive folder_spam
    }
    # Default ports for SSL/TLS and STARTTLS
    variable ports {imap,ssl 993 imap,starttls 143 smtp,ssl 465 smtp,starttls 587}
}

# --- Open and build the dialog -------------------------------------------------------

proc accdlg::show {} {
    variable w
    variable copy
    variable snapshot
    variable removed
    variable current
    if {[winfo exists $w]} {
        raise $w                         ;# already open
        return
    }
    set snapshot [settings::snapshot]
    set copy $snapshot
    set removed {}
    set current ""
    array unset ::accdlg::passwords
    array unset ::accdlg::cd_passwords
    array unset ::accdlg::signatures
    array unset ::accdlg::headers
    array unset ::accdlg::fetch_typed
    array unset ::accdlg::folders

    toplevel $w -background [theme::color bg]
    wm title $w [mc "Edit accounts"]
    wm transient $w .
    wm protocol $w WM_DELETE_WINDOW accdlg::cancel
    bind $w <Escape> accdlg::cancel

    ttk::frame $w.f -padding 12
    pack $w.f -fill both -expand 1
    build_list $w.f.left
    build_tabs $w.f.nb
    build_buttons $w.f.btn
    grid $w.f.left $w.f.nb -sticky nsew -padx {0 12}
    grid $w.f.btn - -sticky ew -pady {12 0}
    grid columnconfigure $w.f 1 -weight 1
    grid rowconfigure $w.f 0 -weight 1

    fill_list
    # Show the first account, or an empty, disabled form
    set first [lindex [on_copy accounts::ids] 0]
    if {$first ne ""} {
        $w.f.left.tv selection set $first
    } else {
        form_state disabled
    }
}

# Run one command on the dialog's copy of the settings, e.g.
#   on_copy accounts::get $id address
# The commands of accounts.tcl and toolconf.tcl work on the settings in
# memory, so the copy takes their place for this one command. Only for
# commands that return at once: nothing else may run in this moment.
proc accdlg::on_copy {args} {
    variable copy
    set real [settings::snapshot]
    settings::restore $copy
    set failed [catch {{*}$args} result]
    set copy [settings::snapshot]
    settings::restore $real              ;# in any case, also after an error
    if {$failed} {
        error $result
    }
    return $result
}

# Left: list of accounts (name, below it the address) with + and -
proc accdlg::build_list {f} {
    ttk::frame $f
    # Own style with two lines per row; the folder list keeps its height
    set line [font metrics TkDefaultFont -linespace]
    ttk::style configure Accounts.Treeview -rowheight [expr {2 * $line + 8}]
    ttk::treeview $f.tv -show tree -selectmode browse -style Accounts.Treeview \
        -height 8
    $f.tv column #0 -width 230
    bind $f.tv <<TreeviewSelect>> accdlg::selected
    ttk::frame $f.pm
    ttk::button $f.pm.add -text "+" -width 3 -command accdlg::add
    ttk::button $f.pm.del -text "−" -width 3 -command accdlg::remove
    tooltip::add $f.pm.add [mc "Add account"]
    tooltip::add $f.pm.del [mc "Remove account"]
    pack $f.pm.add $f.pm.del -side left -padx {0 4}
    pack $f.tv -fill both -expand 1
    # Hint below the empty list, shown by fill_list when there is no account
    ttk::label $f.empty -text [mc "No account yet. Add one with \"+\"."] \
        -style Muted.TLabel -wraplength 220 -justify left
    pack $f.pm -fill x -pady {6 0}
}

# Right: the tabs with the settings of the selected account
proc accdlg::build_tabs {nb} {
    ttk::notebook $nb
    # A click on a tab does not always take the focus from the address
    bind $nb <<NotebookTabChanged>> accdlg::recognize_provider
    tab_general  $nb.general
    tab_server   $nb.server
    tab_folders  $nb.folders
    tab_signature $nb.signature
    $nb add $nb.general   -text [mc "General"]
    $nb add $nb.server    -text [mc "Server"]
    $nb add $nb.folders   -text [mc "Folders"]
    $nb add $nb.signature -text [mc "Signature"]
    # GnuPG only if gpg is installed (DESIGN.md, section 2)
    if {[syscheck::have gpg]} {
        tab_gnupg $nb.gnupg
        $nb add $nb.gnupg -text [mc "GnuPG"]
    }
    tab_contacts $nb.contacts
    $nb add $nb.contacts -text [mc "Contacts"]
    tab_headers $nb.headers
    $nb add $nb.headers -text [mc "Headers"]
}

# Below: check connection and test mail on the left (accountcheck.tcl),
# cancel and save on the right
proc accdlg::build_buttons {f} {
    ttk::frame $f
    ttk::button $f.check -text [mc "Check connection"] \
        -command accdlg::check_connection
    ttk::button $f.test -text [mc "Send test mail to me"] \
        -command accdlg::send_test_mail
    ttk::label $f.status -style Muted.TLabel     ;# "Checking …" while busy
    ttk::button $f.save -text [mc "Save"] -command accdlg::save
    ttk::button $f.cancel -text [mc "Cancel"] -command accdlg::cancel
    pack $f.check $f.test -side left -padx {0 6}
    pack $f.status -side left -padx 6
    pack $f.save $f.cancel -side right -padx {6 0}
}

# One line of a form: label on the left, widget on the right
proc accdlg::row {parent r text widget} {
    ttk::label $parent.l$r -text $text
    grid $parent.l$r -row $r -column 0 -sticky w -padx {0 8} -pady 3
    grid $widget -row $r -column 1 -sticky w -pady 3
}

# A grey note below the fields
proc accdlg::note {w text} {
    ttk::label $w -text $text -style Muted.TLabel -wraplength 420 -justify left
    return $w
}

# --- Tab "General" -------------------------------------------------------------------
proc accdlg::tab_general {t} {
    ttk::frame $t -padding 12
    row $t 0 [mc "Account name"] [ttk::entry $t.name -width 32 \
        -textvariable ::accdlg::form(name)]
    row $t 1 [mc "Sender name"] [ttk::entry $t.sender -width 32 \
        -textvariable ::accdlg::form(sender_name)]
    row $t 2 [mc "Mail address"] [ttk::entry $t.address -width 32 \
        -textvariable ::accdlg::form(address)]
    # Other sender addresses of the same account (DESIGN.md, section 13)
    row $t 3 [mc "Other addresses"] [ttk::entry $t.aliases -width 32 \
        -textvariable ::accdlg::form(aliases)]
    grid [note $t.aliasnote [mc "Separated by commas. A reply to a mail sent to one of these addresses is sent from it."]] \
        -row 4 -column 0 -columnspan 2 -sticky w
    # Automatic fetching: interval in minutes, or only by hand (0)
    ttk::frame $t.fetch
    ttk::checkbutton $t.fetch.auto -text [mc "Fetch mail automatically every"] \
        -variable ::accdlg::form(fetch_auto) -command accdlg::fetch_changed
    ttk::spinbox $t.fetch.min -from 1 -to 1440 -width 5 \
        -textvariable ::accdlg::form(fetch_minutes)
    ttk::label $t.fetch.l -text [mc "minutes"]
    pack $t.fetch.auto $t.fetch.min $t.fetch.l -side left -padx {0 6}
    grid $t.fetch -row 5 -column 0 -columnspan 2 -sticky w -pady {12 3}

    # The user names follow the address (DESIGN.md, section 13)
    trace add variable ::accdlg::form(address) write accdlg::address_changed
    bind $t.address <FocusOut> accdlg::recognize_provider
}

# Spinbox only usable with automatic fetching
proc accdlg::fetch_changed {} {
    variable w
    variable form
    set spin $w.f.nb.general.fetch.min
    if {$form(fetch_auto)} {
        $spin state !disabled
    } else {
        $spin state disabled
    }
}

# --- Tab "Server" -----------------------------------------------------------------------
proc accdlg::tab_server {t} {
    ttk::frame $t -padding 12

    # Provider: chosen automatically from the address, or by hand
    # (needed e.g. for united-domains with an own domain, section 13)
    set labels {}
    foreach id [providers::ids] {
        lappend labels [providers::get $id name]
    }
    lappend labels [mc "Other"]
    ttk::frame $t.prov
    row $t.prov 0 [mc "Provider"] [ttk::combobox $t.prov.cb -state readonly \
        -width 20 -values $labels -textvariable ::accdlg::form(provider_label)]
    bind $t.prov.cb <<ComboboxSelected>> accdlg::provider_selected
    pack $t.prov -fill x -pady {0 6}

    server_frame $t.imap imap [mc "Incoming mail (IMAP)"]
    server_frame $t.smtp smtp [mc "Outgoing mail (SMTP)"]
    pack $t.imap $t.smtp -fill x -pady {0 10}

    # One password for IMAP and SMTP, stored in the keyring
    ttk::frame $t.pw
    row $t.pw 0 [mc "Password"] [ttk::entry $t.pw.e -width 32 -show "•" \
        -textvariable ::accdlg::form(password)]
    grid [note $t.pw.n [mc "Stored in the keyring of the desktop. Leave it empty to keep the saved password."]] \
        -row 1 -column 0 -columnspan 2 -sticky w
    pack $t.pw -fill x
}

# Server, port, security and user for IMAP or SMTP
proc accdlg::server_frame {f proto title} {
    ttk::labelframe $f -text $title -padding 8
    row $f 0 [mc "Server"] [ttk::entry $f.server -width 32 \
        -textvariable ::accdlg::form(${proto}_server)]
    ttk::frame $f.sec
    ttk::radiobutton $f.sec.ssl -text "SSL/TLS" -value ssl \
        -variable ::accdlg::form(${proto}_security) \
        -command [list accdlg::security_changed $proto]
    ttk::radiobutton $f.sec.tls -text "STARTTLS" -value starttls \
        -variable ::accdlg::form(${proto}_security) \
        -command [list accdlg::security_changed $proto]
    pack $f.sec.ssl $f.sec.tls -side left -padx {0 12}
    row $f 1 [mc "Security"] $f.sec
    row $f 2 [mc "Port"] [ttk::entry $f.port -width 6 \
        -textvariable ::accdlg::form(${proto}_port)]
    row $f 3 [mc "User"] [ttk::entry $f.user -width 32 \
        -textvariable ::accdlg::form(${proto}_user)]
}

# Other security: use the usual port, unless a special port was entered
proc accdlg::security_changed {proto} {
    variable form
    variable ports
    set new [dict get $ports $proto,$form(${proto}_security)]
    if {$form(${proto}_port) in [list "" [dict get $ports $proto,ssl] [dict get $ports $proto,starttls]]} {
        set form(${proto}_port) $new
    }
}

# The user names are filled in with the address, as long as they were
# empty or equal to the old address (DESIGN.md, section 13)
proc accdlg::address_changed {args} {
    variable form
    variable loading
    variable old_address
    if {$loading} {
        return                           ;# form is being filled, not typed
    }
    foreach key {imap_user smtp_user} {
        if {$form($key) eq "" || $form($key) eq $old_address} {
            set form($key) $form(address)
        }
    }
    set old_address $form(address)
}

# The address is complete (its field was left, or another tab, account or
# button was chosen). Known domain of another provider: choose it and fill
# in the servers. Not while typing: "web.de" is also the start of
# "web.design". Servers entered by hand stay.
proc accdlg::recognize_provider {} {
    variable form
    variable known_address
    if {![info exists form(address)] || $form(address) eq $known_address} {
        return                           ;# nothing new
    }
    set known_address $form(address)
    set id [providers::for_address $form(address)]
    if {$id eq "" || $id eq $form(provider)} {
        return
    }
    foreach key {imap_server smtp_server} {
        if {$form($key) ne "" && $form($key) ne [providers::get $form(provider) $key]} {
            return                       ;# entered by hand
        }
    }
    use_provider $id
}

# A provider was chosen in the list by hand
proc accdlg::provider_selected {} {
    variable form
    set id ""                            ;# "Other": change nothing
    foreach p [providers::ids] {
        if {[providers::get $p name] eq $form(provider_label)} {
            set id $p
        }
    }
    if {$id eq ""} {
        set form(provider) ""
    } else {
        use_provider $id
    }
}

# Choose a provider and fill in its servers, ports and security.
# The values can be changed afterwards (DESIGN.md, section 13).
proc accdlg::use_provider {id} {
    variable form
    set form(provider) $id
    set form(provider_label) [providers::get $id name]
    foreach key [providers::server_keys] {
        set form($key) [providers::get $id $key]
    }
}

# --- Tab "Folders" ----------------------------------------------------------------------
# Which folder on the server is used for sent mail, drafts, ... The lists
# are filled by "Check connection"; a name can also be typed in.
proc accdlg::tab_folders {t} {
    ttk::frame $t -padding 12
    set r 0
    foreach {key text} [list \
        folder_sent    [mc "Sent mail"] \
        folder_drafts  [mc "Drafts"] \
        folder_templates [mc "Templates"] \
        folder_trash   [mc "Trash"] \
        folder_archive [mc "Archive folder"] \
        folder_spam    [mc "Spam"]] {
        row $t $r $text [ttk::combobox $t.$key -width 32 \
            -textvariable ::accdlg::form($key)]
        incr r
    }
    grid [note $t.n [mc "\"Check connection\" loads the folders from the server and suggests an assignment by their names. The archive folder gets a subfolder for every year."]] \
        -row $r -column 0 -columnspan 2 -sticky w -pady {8 0}
}

# --- Tab "Signature" --------------------------------------------------------------------
proc accdlg::tab_signature {t} {
    ttk::frame $t -padding 12
    pack [note $t.n [mc "KielMail adds the separator line \"-- \" itself; it does not belong here."]] \
        -anchor w -pady {0 6}
    text $t.text -font mailfont -width 60 -height 10 -wrap word -undo 1 \
        -padx 6 -pady 4
    theme::register_text $t.text
    pack $t.text -fill both -expand 1
}

# --- Tab "GnuPG" ----------------------------------------------------------------------
proc accdlg::tab_gnupg {t} {
    variable gpg_keys
    ttk::frame $t -padding 12
    set gpg_keys [secret_keys]
    set labels [list [mc "(none)"]]
    foreach {label fpr} $gpg_keys {
        lappend labels $label
    }
    row $t 0 [mc "Key"] [ttk::combobox $t.key -state readonly -width 50 \
        -values $labels -textvariable ::accdlg::form(gpg_label)]
    ttk::checkbutton $t.sign -text [mc "Sign by default"] \
        -variable ::accdlg::form(gpg_sign)
    grid $t.sign -row 1 -column 1 -sticky w -pady 3
    if {[llength $gpg_keys] == 0} {
        grid [note $t.n [mc "No secret keys found in GnuPG."]] \
            -row 2 -column 0 -columnspan 2 -sticky w -pady {8 0}
    }
}

# Secret keys of the user: list of {label fingerprint ...}.
# Read from "gpg --with-colons", the format meant for programs.
# 2>/dev/null: gpg writes notes like "trustdb created" to stderr even when
# it works; exec would take them for an error and no key would be listed.
proc accdlg::secret_keys {} {
    if {[catch {exec gpg --batch --no-tty --with-colons \
            --list-secret-keys 2>/dev/null} out]} {
        return {}
    }
    set keys {}
    set fpr ""
    foreach line [split $out \n] {
        set f [split $line :]
        switch -- [lindex $f 0] {
            sec { set fpr ""; set uid "" }
            fpr { if {$fpr eq ""} { set fpr [lindex $f 9] } }
            uid {
                # Only the first user id of each key; "\x3a" is a colon
                if {$uid eq ""} {
                    set uid [string map {\\x3a :} [lindex $f 9]]
                    lappend keys "$uid ([string range $fpr end-15 end])" $fpr
                }
            }
        }
    }
    return $keys
}

# Label for a key that is set for the account, but not found by gpg
proc accdlg::missing_key {fingerprint} {
    return [mc "%s (not found)" [string range $fingerprint end-15 end]]
}

# --- Tab "Contacts" -----------------------------------------------------------------------
proc accdlg::tab_contacts {t} {
    ttk::frame $t -padding 12
    row $t 0 [mc "CardDAV address"] [ttk::entry $t.url -width 40 \
        -textvariable ::accdlg::form(carddav_url)]
    row $t 1 [mc "User"] [ttk::entry $t.user -width 32 \
        -textvariable ::accdlg::form(carddav_user)]
    row $t 2 [mc "Password"] [ttk::entry $t.pw -width 32 -show "•" \
        -textvariable ::accdlg::form(carddav_password)]
    ttk::frame $t.int
    ttk::spinbox $t.int.min -from 5 -to 1440 -width 5 \
        -textvariable ::accdlg::form(carddav_minutes)
    ttk::label $t.int.l -text [mc "minutes"]
    pack $t.int.min $t.int.l -side left -padx {0 6}
    row $t 3 [mc "Sync every"] $t.int
    grid [note $t.n [mc "Leave the address empty if you do not use CardDAV. Without a password of its own, the password of the mail account is used."]] \
        -row 4 -column 0 -columnspan 2 -sticky w -pady {8 0}
}

# --- Tab "Headers" ------------------------------------------------------------------------
# Own header lines, one per line "Name: value" (DESIGN.md, section 13)
proc accdlg::tab_headers {t} {
    ttk::frame $t -padding 12
    pack [note $t.n [mc "Own header lines for every mail of this account, one per line in the form \"Name: value\", e.g. \"X-PGP-Key: https://…\"."]] \
        -anchor w -pady {0 6}
    # No line wrapping: every line of the field is one header line
    text $t.text -font mailfont -width 60 -height 10 -wrap none -undo 1 \
        -padx 6 -pady 4 -xscrollcommand [list $t.sx set]
    theme::register_text $t.text
    # Horizontal scrollbar for long lines (e.g. the URL of a key)
    ttk::scrollbar $t.sx -orient horizontal -command [list $t.text xview]
    pack $t.sx -side bottom -fill x
    pack $t.text -fill both -expand 1
}

# --- List of accounts ------------------------------------------------------------------

# Fill the list; removed accounts are not shown
proc accdlg::fill_list {} {
    variable w
    variable removed
    set tv $w.f.left.tv
    $tv delete [$tv children {}]
    foreach id [on_copy accounts::ids] {
        if {[dict exists $removed $id]} {
            continue
        }
        $tv insert {} end -id $id -text [list_text $id]
    }
    # No account: show the hint right above the "+" button
    if {[llength [$tv children {}]] == 0} {
        pack $w.f.left.empty -before $w.f.left.pm -anchor w -pady {6 0}
    } else {
        pack forget $w.f.left.empty
    }
}

# Two lines: account name, below it the address
proc accdlg::list_text {id} {
    return "[on_copy accounts::get $id name]\n[on_copy accounts::get $id address]"
}

# Another account was selected in the list
proc accdlg::selected {} {
    variable w
    variable current
    set id [lindex [$w.f.left.tv selection] 0]
    if {$id eq "" || $id eq $current} {
        return
    }
    if {$current ne ""} {
        store_form $current
    }
    load_form $id
}

# + : ask for the name, then create the account
proc accdlg::add {} {
    variable w
    variable current
    set name [ask_name]
    if {$name eq ""} {
        return                           ;# cancelled
    }
    if {$current ne ""} {
        store_form $current              ;# keep the changes of the old one
        set current ""
    }
    set id [on_copy accounts::create $name]
    fill_list
    form_state normal
    $w.f.left.tv selection set $id
    $w.f.nb select $w.f.nb.general
    focus $w.f.nb.general.address
}

# - : ask, then mark the account as removed (done on "Save")
proc accdlg::remove {} {
    variable w
    variable current
    variable removed
    if {$current eq ""} {
        return
    }
    set delete_mail [ask_remove [on_copy accounts::get $current name]]
    if {$delete_mail eq ""} {
        return                           ;# cancelled
    }
    dict set removed $current $delete_mail
    set current ""
    fill_list
    set first [lindex [$w.f.left.tv children {}] 0]
    if {$first ne ""} {
        $w.f.left.tv selection set $first
    } else {
        clear_form                       ;# last account removed
        form_state disabled
    }
}

# --- Form <-> account ----------------------------------------------------------------------

# Show the values of an account in the form
proc accdlg::load_form {id} {
    variable w
    variable form
    variable fields
    variable current
    variable loading
    variable old_address
    variable passwords
    variable cd_passwords
    variable signatures
    variable headers
    variable gpg_keys
    variable fetch_typed

    set loading 1
    foreach key $fields {
        set form($key) [on_copy accounts::get $id $key]
    }
    # Provider: its name, or "Other" if none was chosen
    set form(provider) [on_copy accounts::get $id provider]
    if {$form(provider) ne ""} {
        set form(provider_label) [providers::get $form(provider) name]
    } else {
        set form(provider_label) [mc "Other"]
    }
    # 0 minutes means: fetch only by hand
    set minutes [on_copy accounts::get $id fetch_minutes]
    set form(fetch_auto) [expr {$minutes > 0}]
    set form(fetch_minutes) [expr {$minutes > 0 ? $minutes : 15}]
    if {[info exists fetch_typed($id)]} {
        # Changed in this dialog; maybe not a number yet
        lassign $fetch_typed($id) form(fetch_auto) form(fetch_minutes)
    }
    # Passwords: only what was typed in this dialog; empty = keep
    set form(password) [expr {[info exists passwords($id)] ? $passwords($id) : ""}]
    set form(carddav_password) [expr {[info exists cd_passwords($id)] ? $cd_passwords($id) : ""}]
    # GnuPG key: the label that belongs to the stored fingerprint
    set form(gpg_label) [mc "(none)"]
    foreach {label fpr} $gpg_keys {
        if {$fpr eq [on_copy accounts::get $id gpg_key]} {
            set form(gpg_label) $label
        }
    }
    # gpg does not find it at the moment (e.g. key on a smartcard): show
    # that, so that the choice is not lost when saving
    set stored [on_copy accounts::get $id gpg_key]
    if {$stored ne "" && $form(gpg_label) eq [mc "(none)"]} {
        set form(gpg_label) [missing_key $stored]
    }
    # Signature: changed in this dialog, or from its file
    set text $w.f.nb.signature.text
    $text delete 1.0 end
    if {[info exists signatures($id)]} {
        $text insert end $signatures($id)
    } else {
        $text insert end [accounts::signature $id]
    }
    # Own header lines: changed in this dialog, or from their file
    set text $w.f.nb.headers.text
    $text delete 1.0 end
    if {[info exists headers($id)]} {
        $text insert end $headers($id)
    } else {
        $text insert end [accounts::headers $id]
    }
    set old_address $form(address)
    set ::accdlg::known_address $form(address)
    set current $id
    set loading 0
    fetch_changed
    fill_folder_lists $id                ;# folders from an earlier check
}

# Take the values from the form into the account (in memory)
proc accdlg::store_form {id} {
    variable w
    variable form
    variable fields
    variable passwords
    variable cd_passwords
    variable signatures
    variable headers
    variable gpg_keys
    variable fetch_typed

    recognize_provider                   ;# the cursor may still be in the address
    foreach key $fields {
        on_copy accounts::put $id $key [string trim $form($key)]
    }
    on_copy accounts::put $id provider $form(provider)
    # What was typed is kept as it is, saving checks it (interval_problems)
    set fetch_typed($id) [list $form(fetch_auto) $form(fetch_minutes)]
    set minutes [accounts::minutes $form(fetch_minutes)]
    on_copy accounts::put $id fetch_minutes \
        [expr {$form(fetch_auto) && $minutes ne "" ? $minutes : 0}]
    set minutes [accounts::minutes $form(carddav_minutes)]
    if {$minutes ne ""} {
        on_copy accounts::put $id carddav_minutes $minutes
    }
    set passwords($id) $form(password)
    set cd_passwords($id) $form(carddav_password)
    # Label of the GnuPG key -> fingerprint ("" = none). A key that gpg does
    # not find at the moment stays.
    set fingerprint ""
    set stored [on_copy accounts::get $id gpg_key]
    if {$stored ne "" && $form(gpg_label) eq [missing_key $stored]} {
        set fingerprint $stored
    }
    foreach {label fpr} $gpg_keys {
        if {$label eq $form(gpg_label)} {
            set fingerprint $fpr
        }
    }
    on_copy accounts::put $id gpg_key $fingerprint
    # end-1c: without the newline the text widget always adds at the end
    set signatures($id) [$w.f.nb.signature.text get 1.0 end-1c]
    set headers($id) [$w.f.nb.headers.text get 1.0 end-1c]
    # Name or address may have changed
    $w.f.left.tv item $id -text [list_text $id]
}

# Are the intervals of an account numbers? Returns a list of problems.
# Only those that are used: automatic fetching on, CardDAV set up.
proc accdlg::interval_problems {id} {
    variable fetch_typed
    set problems {}
    if {[info exists fetch_typed($id)]} {
        lassign $fetch_typed($id) auto minutes
        if {$auto && [accounts::minutes $minutes] eq ""} {
            lappend problems [mc "Fetch mail automatically: please enter the minutes as a whole number from 1 on."]
        }
    }
    if {[on_copy accounts::get $id carddav_url] ne ""
            && [accounts::minutes [on_copy accounts::get $id carddav_minutes]] eq ""} {
        lappend problems [mc "Contacts: please enter the minutes as a whole number from 1 on."]
    }
    return $problems
}

# Empty form, when no account is left
proc accdlg::clear_form {} {
    variable w
    variable form
    variable loading
    set loading 1
    foreach key [array names form] {
        set form($key) ""
    }
    set form(fetch_auto) 0
    $w.f.nb.signature.text delete 1.0 end
    $w.f.nb.headers.text delete 1.0 end
    set loading 0
}

# Enable or disable all fields (disabled while there is no account)
proc accdlg::form_state {state} {
    variable w
    set_state $w.f.nb $state
    set flag [expr {$state eq "normal" ? "!disabled" : "disabled"}]
    $w.f.left.pm.del state $flag
    $w.f.btn.check state $flag
    $w.f.btn.test state $flag
}

proc accdlg::set_state {widget state} {
    foreach child [winfo children $widget] {
        switch -- [winfo class $child] {
            Text {
                $child configure -state $state
            }
            TEntry - TSpinbox - TCheckbutton - TRadiobutton {
                $child state [expr {$state eq "normal" ? "!disabled" : "disabled"}]
            }
            TCombobox {
                $child state [expr {$state eq "normal" ? "!disabled" : "disabled"}]
            }
        }
        set_state $child $state
    }
}

# --- Save and cancel ----------------------------------------------------------------------

proc accdlg::cancel {} {
    variable w
    variable busy
    if {[winfo exists $w.ask]} {
        # A small question is still open: it would wait for ever, and the
        # next "+" would then answer both
        set ::accdlg::answer cancel
    }
    if {$busy} {
        keyring::cancel                  ;# do not wait any longer
        stop_check
        return
    }
    close_dialog                         ;# forget all changes
}

# Run a command that needs the keyring. If that is locked, the command can
# take long: the dialog is locked meanwhile, only "Cancel" works. If the
# keyring cannot be asked at all, the user is told why.
proc accdlg::with_keyring {args} {
    variable busy
    if {$busy} {
        return                           ;# e.g. Enter pressed again
    }
    busy_on [mc "Waiting for the keyring …"]
    try {
        return [{*}$args]
    } trap KEYRING {message} {
        keyring_problem [mc "The password could not be read from the keyring."] $message
        return ""
    } finally {
        busy_off
    }
}

# Is the dialog open? While it is, no fetch is started (fetch.tcl), because
# saving may have to delete or rename local folders.
proc accdlg::is_open {} {
    variable w
    return [winfo exists $w]
}

proc accdlg::close_dialog {} {
    variable w
    # Passwords must not stay in memory longer than needed
    array unset ::accdlg::passwords
    array unset ::accdlg::cd_passwords
    array unset ::accdlg::form
    set ::accdlg::replaced {}
    destroy $w
}

proc accdlg::save {} {
    with_keyring accdlg::save_now
}

proc accdlg::save_now {} {
    variable w
    variable current
    variable removed
    variable passwords
    variable signatures
    variable headers

    if {$current ne ""} {
        store_form $current
    }

    # 1. Check all accounts that stay; stop at the first with problems
    set keep {}
    foreach id [on_copy accounts::ids] {
        if {![dict exists $removed $id]} {
            lappend keep $id
        }
    }
    foreach id $keep {
        set problems [on_copy accounts::check $id]
        # Checked here and not in accounts::check: a bad address typed by
        # hand into the file must not stop the fetching of the account
        lappend problems {*}[accounts::check_aliases [on_copy accounts::get $id aliases]]
        lappend problems {*}[interval_problems $id]
        set new_pw [expr {[info exists passwords($id)] ? $passwords($id) : ""}]
        if {$new_pw eq "" && [old_password $id] eq ""} {
            lappend problems [mc "No password has been entered."]
        }
        # Own header lines, only if they were shown in this dialog
        set header_problems {}
        if {[info exists headers($id)]} {
            set header_problems [accounts::check_headers $headers($id)]
        }
        lappend problems {*}$header_problems
        if {[llength $problems] > 0} {
            $w.f.left.tv selection set $id
            # Only header problems: show the tab with the header lines
            if {[llength $header_problems] == [llength $problems]} {
                $w.f.nb select $w.f.nb.headers
            }
            tk_messageBox -parent $w -icon warning -title [mc "Edit accounts"] \
                -message [mc "Please check the account \"%s\":" [on_copy accounts::get $id name]] \
                -detail [join $problems \n]
            return
        }
    }

    # A new CardDAV address without encryption: only if the user wants it
    foreach id $keep {
        set url [on_copy accounts::get $id carddav_url]
        if {$url eq [accounts::get $id carddav_url] || ![accounts::is_plain_http $url]} {
            continue
        }
        if {[tk_messageBox -parent $w -icon warning -title [mc "Edit accounts"] \
                -type yesno -default no \
                -message [mc "The CardDAV address of the account \"%s\" is not encrypted. Use it anyway?" [on_copy accounts::get $id name]] \
                -detail [mc "With http:// the password and the contacts can be read on the way to the server. With https:// they are protected."]] ne "yes"} {
            $w.f.left.tv selection set $id
            $w.f.nb select $w.f.nb.contacts
            return
        }
    }

    # 2. Another server or user, or a new account that finds the mails of a
    # removed one: the same mailbox or another one? The local
    # folder of another mailbox is put aside (DESIGN.md, section 13).
    set aside {}
    foreach id $keep {
        if {![mailbox_changed $id]} {
            continue
        }
        set dir [accounts::old_maildir $id]
        set answer [ask_mailbox [on_copy accounts::get $id name] $dir [is_new $id]]
        grab $w.f.btn                    ;# the question had taken it (busy_on)
        if {$answer eq ""} {
            return                       ;# cancelled: go on editing
        }
        if {$answer eq "other"} {
            lappend aside $id $dir
        }
    }

    # 3. mbsync must not work on a folder that is deleted or put aside. It
    # could take the missing mails for deleted ones, also on the server.
    set touched [dict keys $aside]
    dict for {id delete_mail} $removed {
        if {$delete_mail} {
            lappend touched $id
        }
    }
    foreach id $touched {
        if {[fetch::busy $id]} {
            tk_messageBox -parent $w -icon info -title [mc "Edit accounts"] \
                -message [mc "Mail is being fetched for this account right now. Please try again in a moment."] \
                -detail [on_copy accounts::get $id name]
            return
        }
    }

    # 4. Passwords into the keyring. All old ones are read before the first
    # one is written, because accounts may take over addresses.
    if {![store_passwords [wanted_passwords $keep]]} {
        return
    }

    # 5. Put the folders of old mailboxes aside, before the new server is
    # in any file: so mbsync can never bring the two together
    if {![rename_folders $aside]} {
        undo_passwords
        return
    }

    # 6. The settings file, without the removed accounts. If it cannot be
    # written, everything is put back and the dialog stays open.
    set before [settings::snapshot]
    take_over $keep
    foreach id [dict keys $removed] {
        settings::remove_section "account $id"
    }
    if {![settings::save]} {
        settings::restore $before
        restore_folders $aside
        undo_passwords
        return
    }

    # 7. Signatures, header lines and the files for mbsync and msmtp
    foreach id $keep {
        if {[info exists signatures($id)]} {
            accounts::set_signature $id $signatures($id)
        }
        if {[info exists headers($id)]} {
            accounts::set_headers $id $headers($id)
        }
    }
    toolconf::write_all

    # 8. Only now, with everything saved, delete what is not needed any more:
    # files of removed accounts, maybe their mails, passwords
    dict for {id delete_mail} $removed {
        accounts::delete_data $id $delete_mail
    }
    accounts::forget_passwords [old_addresses]

    foldertree::fill                     ;# show the accounts in the main window
    # The shown folder may be gone (account removed, another mailbox)
    convlist::plan_folder_selected
    carddav::sync_changed                ;# new or removed CardDAV address
    close_dialog
}

# Take the changes of the dialog over into the settings. Only values that
# differ from those at the opening: others may have been changed meanwhile
# by another part of KielMail, e.g. after a fetch.
proc accdlg::take_over {keep} {
    variable copy
    foreach id $keep {
        dict for {key value} [dict get $copy "account $id"] {
            if {$value ne [snapshot_get $id $key]} {
                accounts::put $id $key $value
            }
        }
    }
}

# --- Another mailbox (DESIGN.md, section 13) -----------------------------------------------

# 1 if the account was added in this dialog
proc accdlg::is_new {id} {
    variable snapshot
    return [expr {![dict exists $snapshot "account $id"]}]
}

# 1 if there are local folders that may belong to another mailbox: the
# account now has another IMAP server or user, or it is new and has the
# name of a removed account whose mails were kept
proc accdlg::mailbox_changed {id} {
    if {[llength [folders::all $id]] == 0} {
        return 0                         ;# never fetched
    }
    set server [snapshot_get $id imap_server]
    return [expr {[is_new $id] || ![string equal -nocase $server [on_copy accounts::get $id imap_server]]
        || [snapshot_get $id imap_user] ne [on_copy accounts::get $id imap_user]}]
}

# Rename the local folders. aside: {id new-path ...}. If one fails, those
# before it get their names back. Returns 1 on success.
proc accdlg::rename_folders {aside} {
    variable w
    set done {}
    foreach {id dir} $aside {
        if {[catch {file rename [accounts::maildir $id] $dir} err]} {
            restore_folders $done
            tk_messageBox -parent $w -icon error -title [mc "Edit accounts"] \
                -message [mc "The folder with the local mails could not be renamed."] \
                -detail $err
            return 0
        }
        lappend done $id $dir
    }
    return 1
}

# Give the folders their old names back
proc accdlg::restore_folders {aside} {
    foreach {id dir} $aside {
        file rename $dir [accounts::maildir $id]
    }
}

# --- Passwords -----------------------------------------------------------------------------

# All passwords as they have to be after saving: a dict entry -> password.
# Only reads the keyring, changes nothing. keep: ids of the accounts.
proc accdlg::wanted_passwords {keep} {
    variable passwords
    variable cd_passwords
    set wanted {}
    # First the mail passwords stored so far, then those typed in the dialog:
    # if two accounts have the same address, the new password counts
    foreach id $keep {
        dict set wanted [on_copy accounts::get $id address] [old_password $id]
    }
    foreach id $keep {
        if {[info exists passwords($id)] && $passwords($id) ne ""} {
            dict set wanted [on_copy accounts::get $id address] $passwords($id)
        }
    }
    # CardDAV: the one typed, the one stored before, or the mail password
    foreach id $keep {
        if {[on_copy accounts::get $id carddav_url] eq ""} {
            continue
        }
        set address [on_copy accounts::get $id address]
        set password [expr {[info exists cd_passwords($id)] ? $cd_passwords($id) : ""}]
        if {$password eq ""} {
            set password [keyring::lookup carddav:[snapshot_get $id address]]
            # Equal to the old mail password: it is a copy of it, so it
            # follows the new one
            if {$password eq "" || $password eq [old_password $id]} {
                set password [dict get $wanted $address]
            }
        }
        dict set wanted carddav:$address $password
    }
    return $wanted
}

# Write these passwords into the keyring. If one fails, those already
# written are put back. Returns 1 on success.
proc accdlg::store_passwords {wanted} {
    variable replaced
    set replaced {}
    # First read all, so that an error comes before the first change
    set old {}
    foreach key [dict keys $wanted] {
        dict set old $key [keyring::lookup $key]
    }
    dict for {key password} $wanted {
        if {[dict get $old $key] eq $password} {
            continue                     ;# nothing to change
        }
        if {![store_password $key $password]} {
            undo_passwords
            return 0
        }
        dict set replaced $key [dict get $old $key]
    }
    return 1
}

# Put back what store_passwords has replaced
proc accdlg::undo_passwords {} {
    variable replaced
    dict for {key old} $replaced {
        if {$old eq ""} {
            keyring::delete $key         ;# there was no entry before
        } else {
            keyring::store $key $old
        }
    }
    set replaced {}
}

# The addresses of all accounts at the time the dialog was opened
proc accdlg::old_addresses {} {
    variable snapshot
    set result {}
    dict for {section keys} $snapshot {
        if {[string match "account *" $section] && [dict exists $keys address]} {
            lappend result [dict get $keys address]
        }
    }
    return $result
}

# Value of an account as it was when the dialog was opened
proc accdlg::snapshot_get {id key} {
    variable snapshot
    if {[dict exists $snapshot "account $id" $key]} {
        return [dict get $snapshot "account $id" $key]
    }
    return ""
}

# Password stored before this dialog (under the address of that time)
proc accdlg::old_password {id} {
    set address [snapshot_get $id address]
    if {$address eq ""} {
        return ""                        ;# account is new
    }
    return [keyring::lookup $address]
}

# Store a password; on error explain what is missing. Returns 1 on success.
proc accdlg::store_password {key password} {
    set err [keyring::store $key $password]
    if {$err eq ""} {
        return 1
    }
    keyring_problem [mc "The password could not be stored in the keyring."] $err
    return 0
}

# Something is wrong with the keyring (DESIGN.md, section 12). message: what
# did not work; err: the reason
proc accdlg::keyring_problem {message err} {
    variable w
    if {$err eq [mc "Cancelled."]} {
        return                           ;# by the user, see keyring::cancel
    }
    tk_messageBox -parent $w -icon error -title [mc "Keyring"] \
        -message $message \
        -detail "$err\n\n[mc "KielMail keeps passwords only in the keyring of the desktop (Secret Service, e.g. GNOME Keyring, KeePassXC or KWallet). Please make sure that one is installed, running and unlocked."]"
}

# --- Small dialogs ------------------------------------------------------------------------

# Ask for the name of a new account. Returns "" if cancelled.
proc accdlg::ask_name {} {
    variable w
    set d $w.ask
    toplevel $d -background [theme::color bg]
    wm title $d [mc "Add account"]
    wm transient $d $w
    set ::accdlg::answer ""
    set ::accdlg::newname ""
    ttk::frame $d.f -padding 12
    pack $d.f -fill both -expand 1
    ttk::label $d.f.l -text [mc "Name of the new account, e.g. \"Private\" or \"Club\":"]
    ttk::entry $d.f.e -width 32 -textvariable ::accdlg::newname
    ttk::button $d.f.ok -text [mc "Add"] -command {set ::accdlg::answer ok}
    ttk::button $d.f.cancel -text [mc "Cancel"] -command {set ::accdlg::answer cancel}
    grid $d.f.l - - -sticky w
    grid $d.f.e - - -sticky ew -pady 8
    grid x $d.f.cancel $d.f.ok -sticky e -padx {6 0}
    grid columnconfigure $d.f 0 -weight 1
    bind $d <Return> {set ::accdlg::answer ok}
    bind $d <Escape> {set ::accdlg::answer cancel}
    wm protocol $d WM_DELETE_WINDOW {set ::accdlg::answer cancel}
    focus $d.f.e
    grab $d
    # Wait here until a button sets the answer
    vwait ::accdlg::answer
    destroy $d
    if {$::accdlg::answer ne "ok"} {
        return ""
    }
    return [string trim $::accdlg::newname]
}

# Ask before removing an account. Returns "" if cancelled,
# otherwise 1 or 0: also delete the local mails or not.
proc accdlg::ask_remove {name} {
    variable w
    set d $w.ask
    toplevel $d -background [theme::color bg]
    wm title $d [mc "Remove account"]
    wm transient $d $w
    set ::accdlg::answer ""
    set ::accdlg::delete_mail 0          ;# default: keep the mails (section 13)
    ttk::frame $d.f -padding 12
    pack $d.f -fill both -expand 1
    ttk::label $d.f.l -text [mc "Remove the account \"%s\"? The mails on the server are not affected." $name] \
        -wraplength 380 -justify left
    ttk::checkbutton $d.f.c -text [mc "Also delete the local mails"] \
        -variable ::accdlg::delete_mail
    ttk::button $d.f.ok -text [mc "Remove"] -command {set ::accdlg::answer ok}
    ttk::button $d.f.cancel -text [mc "Cancel"] -command {set ::accdlg::answer cancel}
    grid $d.f.l - - -sticky w
    grid $d.f.c - - -sticky w -pady 8
    grid x $d.f.cancel $d.f.ok -sticky e -padx {6 0}
    grid columnconfigure $d.f 0 -weight 1
    bind $d <Escape> {set ::accdlg::answer cancel}
    wm protocol $d WM_DELETE_WINDOW {set ::accdlg::answer cancel}
    focus $d.f.cancel
    grab $d
    vwait ::accdlg::answer
    destroy $d
    if {$::accdlg::answer ne "ok"} {
        return ""
    }
    return $::accdlg::delete_mail
}

# There are local mails that may belong to another mailbox. folder: where
# they go in this case. is_new: 1 = new account, 0 = its server or user has
# changed. Returns same, other or "" (cancelled).
proc accdlg::ask_mailbox {name folder is_new} {
    variable w
    if {$is_new} {
        set question [mc "There are still local mails of an earlier account for the new account \"%s\". Does it use the same mailbox?" $name]
    } else {
        set question [mc "The incoming mail server or its user has changed for the account \"%s\". Is it still the same mailbox?" $name]
    }
    set d $w.ask
    toplevel $d -background [theme::color bg]
    wm title $d [mc "Another mailbox?"]
    wm transient $d $w
    set ::accdlg::answer ""
    ttk::frame $d.f -padding 12
    pack $d.f -fill both -expand 1
    ttk::label $d.f.l -wraplength 460 -justify left -text $question
    accdlg::note $d.f.n [mc "Same mailbox: the local mails stay as they are.\nAnother mailbox: the account starts empty. The old mails are kept in this folder and are no longer shown:\n%s" $folder]
    $d.f.n configure -wraplength 460
    ttk::button $d.f.same -text [mc "Same mailbox"] -command {set ::accdlg::answer same}
    ttk::button $d.f.other -text [mc "Another mailbox"] -command {set ::accdlg::answer other}
    ttk::button $d.f.cancel -text [mc "Cancel"] -command {set ::accdlg::answer cancel}
    grid $d.f.l - - - -sticky w
    grid $d.f.n - - - -sticky w -pady 10
    grid x $d.f.cancel $d.f.other $d.f.same -sticky e -padx {6 0}
    grid columnconfigure $d.f 0 -weight 1
    bind $d <Escape> {set ::accdlg::answer cancel}
    wm protocol $d WM_DELETE_WINDOW {set ::accdlg::answer cancel}
    focus $d.f.cancel                    ;# a wrong answer would be harmful
    grab $d
    vwait ::accdlg::answer
    destroy $d
    return [expr {$::accdlg::answer eq "cancel" ? "" : $::accdlg::answer}]
}
