# KielMail - forward a mail (DESIGN.md, section 8)
#
# The original text goes unquoted into the compose window, below a block
# with sender, date, subject and recipient. The attachments are copied
# into a folder of their own; the compose window deletes it when it closes.
#
# Usage:
#   forward::fields <file>     ;# dict for compose::open_window, no attachments
#   forward::start <file>      ;# open the window for this mail
#   forward::conversation      ;# the same for the newest shown mail

namespace eval forward {
    variable count 0           ;# for the names of the temporary folders
    # MIME types of signatures (GnuPG, S/MIME); they are not forwarded
    variable signature_types {
        application/pgp-signature
        application/pkcs7-signature
        application/x-pkcs7-signature
    }
}

# "Fwd: " in front; existing Fwd:/Fw:/WG: are not doubled
proc forward::subject {text} {
    regsub -nocase {^(\s*(fwd?|wg)\s*:)+\s*} $text "" text
    return [string trimright "Fwd: $text"]
}

# The block above the original text. Header values come from a foreign
# mail: one_line keeps them on one line, so that a decoded line break
# cannot fake another line of the block.
proc forward::block {header} {
    set when [clock format [dict get $header date] -format [mc "%Y-%m-%d, %H:%M"]]
    set lines [list [mc "-------- Forwarded message --------"]]
    lappend lines "[mc "From:"] [outgoing::one_line [dict get $header from]]"
    lappend lines "[mc "Date:"] $when"
    lappend lines "[mc "Subject:"] [outgoing::one_line [dict get $header subject]]"
    lappend lines "[mc "To:"] [outgoing::one_line [dict get $header to]]"
    return [join $lines \n]
}

# All fields for the compose window, without attachments. No In-Reply-To
# and no References: a forwarded mail starts a new conversation.
proc forward::fields {file {plain ""}} {
    set header [message::header $file]
    # Two empty lines at the start: the first one is for our own text
    set body "\n\n[block $header]\n\n[message::own_text $file 0 $plain]\n"
    set id [reply::account_of $file]
    # Sent to another address of ours: forward from it (DESIGN.md, section 8)
    set result [dict create id $id from [reply::sender $file $id] to "" cc "" \
        subject [subject [dict get $header subject]] body $body]
    # Forwarding an encrypted mail stays encrypted (DESIGN.md, section 8)
    if {$plain ne ""} {
        dict set result encrypt 1
    }
    return $result
}

# A file name from a foreign mail, safe for the attachment line of mmime:
# ">" separates path and name there (outgoing::build refuses it)
proc forward::file_name {name} {
    return [string map {> _} [attach::safe_name $name]]
}

# Copy the attachments of a mail into a new folder. Returns a list of
# three: the folder ("" if there are no attachments), the copied files
# and the names of those that could not be copied.
proc forward::copy_attachments {file} {
    variable count
    variable signature_types
    set parts {}
    foreach part [message::attachments $file] {
        # A signature belongs to the original text and would look invalid
        # in the forwarded mail, so it stays behind
        if {[string tolower [dict get $part type]] ni $signature_types} {
            lappend parts $part
        }
    }
    if {[llength $parts] == 0} {
        return [list "" {} {}]
    }
    set folder [file join $attach::dir "forward-[incr count]"]
    file mkdir $folder
    # Only we may read the copies
    file attributes $attach::dir -permissions 0700
    set files {}
    set failed {}
    foreach part $parts {
        set name [file_name [dict get $part name]]
        # Equal names get " (2)", so that no copy replaces another
        set target [attach::unique $folder $name]
        if {[catch {attach::write_part $file [dict get $part part] $target}]} {
            lappend failed $name
        } else {
            lappend files $target
        }
    }
    return [list $folder $files $failed]
}

# Open the compose window with this mail
proc forward::start {file} {
    if {$file eq ""} {
        return                        ;# no conversation selected
    }
    # An encrypted mail is decrypted first, if that has not happened yet
    cardview::with_plain $file forward::open_with
}

# The window for this mail. plain: its decrypted bytes, "" if not encrypted.
proc forward::open_with {file plain} {
    set fields [fields $file $plain]
    # Attachments of an encrypted mail would need a plain copy on the disk,
    # so they stay behind, and the window says which ones
    if {$plain ne ""} {
        set w [compose::open_window [dict get $fields id] $fields]
        set names {}
        foreach part [message::plain_attachments $plain] {
            lappend names [file_name [dict get $part name]]
        }
        if {[llength $names] > 0} {
            tk_messageBox -parent $w -icon info -title [mc "Forward"] \
                -message [mc "These attachments were not taken over, because KielMail does not write decrypted files to the disk by itself. You can save them from the message and attach them here:"] \
                -detail [join $names \n]
        }
        return
    }
    if {[catch {copy_attachments $file} copied]} {
        mainwindow::status [mc "The attachments could not be copied: %s" $copied] error
        return
    }
    lassign $copied folder files failed
    dict set fields attachments $files
    dict set fields temp_folder $folder
    set w [compose::open_window [dict get $fields id] $fields]
    # Never leave out an attachment without saying so
    if {[llength $failed] > 0} {
        tk_messageBox -parent $w -icon warning -title [mc "Forward"] \
            -message [mc "These attachments could not be copied:"] \
            -detail [join $failed \n]
    }
}

# Menu, toolbar and the key f: the newest mail of the conversation
proc forward::conversation {} {
    start [cardview::newest]
}
