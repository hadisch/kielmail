# KielMail - templates for recurring mails (DESIGN.md, section 23)
#
# A template is a normal mail in the templates folder of the account,
# marked as read (flag S). Saving always makes a new template; to change
# one, the user saves a new one and deletes the old one.
#
# Usage:
#   templates::has_folder <id>            ;# 1 if the account has the folder
#   templates::without_signature <id> <text>  ;# text without the account's signature
#   templates::store <fields> ?allowed?   ;# save; returns the folder name
#   templates::fields <file> <id>         ;# dict for compose::open_window
#   templates::is_template <file>         ;# 1 if it is in the shown account's folder
#   templates::in_folder                  ;# 1 if a template is selected in the list
#   templates::open_file <file>           ;# new mail from this template
#   templates::open_selected              ;# the same for the selected conversation

namespace eval templates {
    variable counter 0         ;# makes file names of this program run unique
}

# 1 if the account has a templates folder
proc templates::has_folder {id} {
    return [dict exists [folders::standard $id] templates]
}

# Remove the exact signature of the account, so that every new mail gets
# the current one. A signature written by hand is different and stays.
proc templates::without_signature {id text} {
    set place [accounts::find_signature $id $text]
    if {$place eq ""} {
        return $text
    }
    return [string replace $text {*}$place]
}

# Save the fields of a compose window as a new template. Raises an error
# with a translated text on a problem. Returns the name of the folder.
# allowed: as in drafts::store.
proc templates::store {fields {allowed ""}} {
    variable counter
    set id [dict get $fields id]
    set standard [folders::standard $id]
    if {![dict exists $standard templates]} {
        error [mc "This account has no templates folder."]
    }
    set folder [dict get $standard templates]

    # A template belongs to no conversation
    dict set fields in_reply_to ""
    dict set fields references ""
    dict set fields body [without_signature $id [dict get $fields body]]
    dict set fields for_draft 1
    set mail [outgoing::build $fields]
    if {$allowed ne "" && ![{*}$allowed]} {
        return ""
    }

    set dir [folders::path $id $folder]
    folderops::make_maildir $dir
    incr counter
    send::write_mail $dir "[clock seconds].[pid]_t$counter.[info hostname]:2,S" $mail
    return $folder
}

# --- New mail from a template --------------------------------------------------------------

# The fields for a new mail, without attachments. Nothing else is taken
# over: Message-ID and date are made when sending, and a new mail belongs
# to no conversation. A template with its own "-- " keeps that signature;
# otherwise the window adds the one of the account (DESIGN.md section 23).
proc templates::fields {file id} {
    set body [message::own_text $file 1]
    set result [dict create id $id \
        subject [dict get [message::header $file] subject] body $body]
    foreach key {to cc bcc} {
        dict set result $key [drafts::recipients $file $key]
    }
    if {"-- " in [split $body \n]} {
        dict set result own_signature 1
    }
    return $result
}

# 1 if a mail is in the templates folder of the shown account
proc templates::is_template {file} {
    set id $convlist::id
    if {$id eq "" || ![has_folder $id]} {
        return 0
    }
    set folder [dict get [folders::standard $id] templates]
    set path [file normalize [folders::path $id $folder]]
    return [expr {[file normalize [file dirname [file dirname $file]]] eq $path}]
}

# The selected conversation, if the templates folder is shown ("" if not)
proc templates::selected {} {
    set current [convops::current]
    if {$current eq ""} {
        return ""
    }
    lassign $current id folder
    set standard [folders::standard $id]
    if {![dict exists $standard templates] || $folder ne [dict get $standard templates]} {
        return ""
    }
    return $current
}

# 1 if a template is selected (for the menu "Message")
proc templates::in_folder {} {
    return [expr {[selected] ne ""}]
}

# Open a new mail with a copy of the template. The file itself is only
# read, so the template stays as it is. Every call opens a new window.
proc templates::open_file {file} {
    if {![file exists $file]} {
        mainwindow::status [mc "This mail is no longer available."] error
        return
    }
    if {[gpg::is_encrypted $file]} {
        tk_messageBox -parent . -icon info -title [mc "Use as new message"] \
            -message [mc "This mail is encrypted and cannot be opened for editing here."]
        return
    }
    if {[gpg::is_smime $file]} {
        tk_messageBox -parent . -icon info -title [mc "Use as new message"] \
            -message [mc "This mail uses S/MIME and cannot be opened for editing here."]
        return
    }
    set id $convlist::id
    set values [fields $file $id]
    if {[catch {forward::copy_attachments $file 1} copied]} {
        mainwindow::status [mc "The attachments could not be copied: %s" $copied] error
        return
    }
    lassign $copied temp files failed
    dict set values attachments $files
    dict set values temp_folder $temp
    set w [compose::open_window $id $values]
    if {[llength $failed] > 0} {
        tk_messageBox -parent $w -icon warning -title [mc "Use as new message"] \
            -message [mc "These attachments could not be copied:"] \
            -detail [join $failed \n]
    }
    drafts::say_unnamed $w $file [mc "Use as new message"]
    if {[message::has_html $file]} {
        tk_messageBox -parent $w -icon info -title [mc "Use as new message"] \
            -message [mc "This template contains HTML. KielMail only writes plain text, so the new mail has no formatting."]
    }
}

# Enter, double click, menus: the newest template of the selected
# conversation. Returns 0 if the shown folder is not the templates folder.
proc templates::open_selected {} {
    set current [selected]
    if {$current eq ""} {
        return 0
    }
    set files [convops::current_files [dict get [lindex $current 2] here]]
    if {[llength $files] == 0} {
        return 0
    }
    open_file [lindex $files end]
    return 1
}
