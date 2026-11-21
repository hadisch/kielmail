# KielMail - templates for recurring mails (DESIGN.md, section 23)
#
# A template is a normal mail in the templates folder of the account,
# marked as read (flag S). Saving always makes a new template; to change
# one, the user saves a new one and deletes the old one.
#
# Usage:
#   templates::has_folder <id>            ;# 1 if the account has the folder
#   templates::without_signature <id> <text>  ;# text without the account's signature
#   templates::store <fields>             ;# save; returns the folder name

namespace eval templates {
    variable counter 0         ;# makes file names of this program run unique
}

# 1 if the account has a templates folder
proc templates::has_folder {id} {
    return [dict exists [folders::standard $id] templates]
}

# Remove the exact signature of the account, so that every new mail gets
# the current one. A signature written by hand is different and stays.
# Built as a string: the space in "-- " must stay (DESIGN.md section 7).
proc templates::without_signature {id text} {
    set signature [string trimright [accounts::signature $id] \n]
    if {$signature eq ""} {
        return $text
    }
    set block "\n-- \n$signature"
    set start [string last $block $text]
    if {$start < 0} {
        return $text
    }
    set end [expr {$start + [string length $block] - 1}]
    return [string replace $text $start $end]
}

# Save the fields of a compose window as a new template. Raises an error
# with a translated text on a problem. Returns the name of the folder.
proc templates::store {fields} {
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
    set mail [outgoing::build $fields]

    set dir [folders::path $id $folder]
    folderops::make_maildir $dir
    incr counter
    send::write_mail $dir "[clock seconds].[pid]_t$counter.[info hostname]:2,S" $mail
    return $folder
}
