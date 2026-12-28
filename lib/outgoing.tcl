# KielMail - build an outgoing mail (DESIGN.md, section 8)
#
# Only plain text, sent as format=flowed (RFC 3676). The encoding is done
# by mmime (mblaze):
#   - the text always with "mmime -r": quoted-printable keeps the spaces
#     at the end of lines ("-- ", soft line breaks), and lines starting
#     with "#" are NOT read as "attach this file" (security!)
#   - attachments with a second call of mmime, without the text;
#     KielMail puts the encoded text in front as the first part
# KielMail itself only adds "format=flowed" to the Content-Type.
#
# Usage:
#   outgoing::build <fields>    ;# the whole mail as bytes, see there
#   outgoing::flowed <text>     ;# text of the editor -> format=flowed

namespace eval outgoing {
    variable width 72          ;# lines are broken at about this length
}

# --- format=flowed --------------------------------------------------------------------

# Text of the editor -> format=flowed. In the editor every paragraph is
# one line; here it is broken into lines of about 72 characters, every
# line but the last of a paragraph ends with a space ("soft" break).
# Quotes and the signature are not broken (tables, ASCII art stay).
# for_draft 1: the text comes back into the editor. mflow removes a space
# too many from indented quotes (">  a" becomes "> a"), so they get one
# more. In a mail that is sent it would be wrong for the recipient.
proc outgoing::flowed {text {for_draft 0}} {
    variable width
    set result {}
    set in_signature 0
    foreach line [split $text \n] {
        # The signature starts with exactly "-- " and is left as it is,
        # only spaces at the end are removed (they would mean "soft")
        if {$line eq "-- "} {
            set in_signature 1
            lappend result "-- "
            continue
        }
        set line [string trimright $line " "]
        if {[string index $line 0] eq ">"} {
            if {$for_draft} {
                regsub {^>+(?=  )} $line {& } line
            }
            lappend result $line
            continue
        }
        # Lines starting with a space or "From " get one more space at the
        # start ("space stuffing", RFC 3676); the reader removes it
        if {[string index $line 0] eq " " || [string match "From *" $line]} {
            set line " $line"
        }
        if {$in_signature} {
            lappend result $line
            continue
        }
        lappend result {*}[wrap $line $width]
    }
    return [join $result \n]
}

# Break one line at spaces. Every piece but the last keeps its space
# at the end: that marks the soft break. A word longer than the width
# stays whole.
proc outgoing::wrap {line width} {
    set pieces {}
    while {[string length $line] > $width} {
        # Last good space within the width; none: the first one after it
        set cut $width
        while {$cut > 0 && ![can_break $line $cut]} {
            incr cut -1
        }
        if {$cut == 0} {
            set cut $width
            while {$cut < [string length $line] && ![can_break $line $cut]} {
                incr cut
            }
            if {$cut == [string length $line]} {
                break                    ;# e.g. one long word: leave it
            }
        }
        lappend pieces [string range $line 0 $cut]        ;# with the space
        set line [string range $line $cut+1 end]
    }
    lappend pieces $line
    return $pieces
}

# 1 if the line may be broken after the character at this place. It must be
# a space, and the two lines must not get another meaning: a line starting
# with ">" is a quote, exactly "-- " starts the signature, and a space or
# "From " at the start would need space stuffing.
proc outgoing::can_break {line place} {
    if {[string index $line $place] ne " "} {
        return 0
    }
    set before [string trim [string range $line 0 $place]]
    set after [string range $line $place+1 end]
    return [expr {$before ni {"" "--"} && $after ne ""
        && [string index $after 0] ni {" " ">"} && ![string match "From *" $after]}]
}

# The separator of the signature must be exactly "-- " (DESIGN.md
# section 8). Editors often remove the space; the last line that is
# "--" (spaces at the end do not matter) is set right.
proc outgoing::fix_signature {text} {
    set lines [split $text \n]
    for {set i [expr {[llength $lines] - 1}]} {$i >= 0} {incr i -1} {
        if {[string trimright [lindex $lines $i] " "] eq "--"} {
            lset lines $i "-- "
            break
        }
    }
    return [join $lines \n]
}

# --- The mail ---------------------------------------------------------------------------

# The address a mail is sent from: the one chosen in "From" (key "from" of
# the fields). Only an address of the account counts; anything else gives
# its main address. Used for the line From and by send.tcl for msmtp.
proc outgoing::sender_address {id fields} {
    if {[dict exists $fields from]} {
        foreach own [accounts::aliases $id] {
            if {[string equal -nocase [dict get $fields from] $own]} {
                return $own
            }
        }
    }
    return [accounts::get $id address]
}

# Build the mail. fields is a dict with the keys
#   id           account (sender name and address come from it)
#   from         optional: another address of this account (DESIGN.md, section 13)
#   to cc bcc    recipients as typed, e.g. "Jürgen <j@x.de>, anna@x.de"
#   subject body text of the fields
#   attachments  list of file paths (may be empty)
#   in_reply_to references   for replies (may be empty)
#   for_draft    optional: 1 = the mail is opened for writing again
# Returns the mail as bytes (lines with \n), ready for msmtp and the
# sent folder. Bytes and not text: an attached mail can have any charset,
# or several, and must stay as it is. So nobody may decode the result.
# Raises an error with a translated text on a problem.
proc outgoing::build {fields} {
    set id [dict get $fields id]
    set address [sender_address $id $fields]
    set name [accounts::get $id sender_name]

    # --- Header lines. From and Subject are encoded here (mime.tcl);
    #     names in To/Cc/Bcc by encode_recipients.
    set head ""
    append head "From: [mime::address $name $address]\n"
    foreach {key label} {to To cc Cc bcc Bcc} {
        set value [encode_recipients [dict get $fields $key]]
        if {$value ne ""} {
            append head "$label: $value\n"
        }
    }
    append head "Subject: [mime::encode_header [one_line [dict get $fields subject]]]\n"
    append head "Date: [mime::date]\n"
    append head "Message-ID: [mime::message_id $address]\n"
    foreach {key label} {in_reply_to In-Reply-To references References} {
        if {[dict exists $fields $key] && [dict get $fields $key] ne ""} {
            append head "$label: [one_line [dict get $fields $key]]\n"
        }
    }
    append head "User-Agent: KielMail $::version\n"
    # Own header lines of the account (DESIGN.md, section 13); already
    # checked, the value is encoded if it is not plain ASCII
    foreach {label value} [accounts::header_lines $id] {
        append head "$label: [mime::encode_header $value]\n"
    }

    # --- Text: signature separator, format=flowed, encoded by mmime -r
    set for_draft [expr {[dict exists $fields for_draft] && [dict get $fields for_draft]}]
    set body [flowed [fix_signature [dict get $fields body]] $for_draft]
    set text_mail [mmime_call [list -r] [encoding convertto utf-8 "$head\n$body\n"]]
    # Split into header and encoded text at the first empty line
    set split [string first \n\n $text_mail]
    set text_head [string range $text_mail 0 $split-1]
    set text_body [string range $text_mail $split+2 end]
    # mmime writes "Content-Type: text/plain; charset=UTF-8"; add flowed
    if {![regsub {(?n)^Content-Type: text/plain; charset=UTF-8$} $text_head \
            "Content-Type: text/plain; charset=UTF-8; format=flowed" text_head]} {
        error [mc "The mail could not be built (unexpected output of mmime)."]
    }

    set attachments [expr {[dict exists $fields attachments] ? [dict get $fields attachments] : {}}]
    if {[llength $attachments] == 0} {
        return "$text_head\n\n$text_body"
    }

    # --- With attachments: mmime builds the multipart message from lines
    #     "#type path>name"; the text is NOT among these lines.
    set lines ""
    set links {}
    try {
        foreach path $attachments {
            if {![file isfile $path]} {
                error [mc "The attachment cannot be added: %s" $path]
            }
            set type [mime_type $path]
            # The user's own file: a dot at the start (".profile") may stay
            set name [string map {> _} [attach::safe_name [attach::file_name $path] 1]]
            # ">" or a line break in the path would confuse the line of
            # mmime: such a file is given to it under another name
            if {[regexp {[>\n]} $path]} {
                set path [attachment_link $path]
                lappend links $path
            }
            append lines "#$type $path>$name\n"
        }
        set multi [mmime_call {} [encoding convertto utf-8 "$head\n$lines"]]
    } finally {
        file delete {*}$links            ;# only the links, not the files
    }
    # Boundary of the multipart message, from its Content-Type
    if {![regexp {boundary="([^"]+)"} $multi -> boundary]} {
        error [mc "The mail could not be built (unexpected output of mmime)."]
    }
    set multi [protect_spaces $multi $boundary]
    # The encoded text as first part: its Content-Type and
    # Content-Transfer-Encoding from the text-only mail above
    regexp {(?n)^Content-Type: .*$} $text_head type_line
    regexp {(?n)^Content-Transfer-Encoding: .*$} $text_head encoding_line
    set part "--$boundary\n$type_line\nContent-Disposition: inline\n$encoding_line\n\n$text_body\n"
    # Insert it before the first part of the attachments
    set first [string first "--$boundary\n" $multi]
    return "[string range $multi 0 $first-1]$part[string range $multi $first end]"
}

# A symbolic link to a file, in our own folder for attachments. Returns its path.
proc outgoing::attachment_link {path} {
    file mkdir $attach::dir
    file attributes $attach::dir -permissions 0700
    set n 1
    # "file type" also finds a link that points nowhere, "file exists" not
    while {![catch {file type [file join $attach::dir link-[pid]-$n]}]} {
        incr n
    }
    set link [file join $attach::dir link-[pid]-$n]
    file link -symbolic $link [file normalize $path]
    return $link
}

# mmime sends attachments of plain ASCII text as "7bit", as they are. Some
# servers remove spaces at the end of lines there: the file is changed, and
# the signature of a signed mail becomes invalid. So such parts are encoded
# as quoted-printable, like the text of the mail.
#   multi     multipart mail from mmime
#   boundary  the line between its parts
proc outgoing::protect_spaces {multi boundary} {
    set separator "\n--$boundary\n"
    set result ""
    set rest $multi
    # Take one part after the other from the start of the rest
    while {$rest ne ""} {
        set end [string first $separator $rest]
        if {$end < 0} {
            # The last part; it ends with "--boundary--"
            set end [string first "\n--$boundary--" $rest]
            if {$end < 0} {
                return $result$rest      ;# never lose anything
            }
            set after [string range $rest $end end]
            set rest_next ""
        } else {
            set after $separator
            set rest_next [string range $rest $end+[string length $separator] end]
        }
        append result [protect_part [string range $rest 0 $end-1]] $after
        set rest $rest_next
    }
    return $result
}

# One part (header lines, empty line, content): encoded anew if it is
# "7bit" and has a space or tab at the end of a line, otherwise unchanged
proc outgoing::protect_part {part} {
    set split [string first \n\n $part]
    set head [string range $part 0 $split-1]
    # An attached mail (message/...) must not be encoded (RFC 2046). But
    # its lines may end with CR LF: when sent, every line does, and a CR
    # too many would make the signature of our mail invalid.
    if {$split >= 0 && [regexp -line -nocase {^Content-Type: *message/} $head]} {
        return [string map {\r\n \n} $part]
    }
    if {$split < 0 || [regexp -line -nocase {^Content-Type: *multipart/} $head]
            || ![regsub -line {^Content-Transfer-Encoding: 7bit$} $head \
                "Content-Transfer-Encoding: quoted-printable" head]} {
        return $part
    }
    set content [string range $part $split+2 end]
    if {![regexp -line {[ \t]$} $content]} {
        return $part
    }
    # mmime -r encodes a whole mail: a header line is needed, and the line
    # break added at the end is taken off again by mmime_call
    set encoded [mmime_call -r "Subject: x\n\n$content\n"]
    return "$head\n\n[string range $encoded [string first \n\n $encoded]+2 end]"
}

# Split a finished mail into its outer header lines and the part that gets
# signed: the Content-* lines with the body. Returns {outer entity}.
proc outgoing::split_entity {mail} {
    set mark [string first \n\n $mail]
    set outer {}
    set inner {}
    set in_entity 0
    foreach line [split [string range $mail 0 $mark-1] \n] {
        # A folded line belongs to the header before it
        if {![regexp {^[ \t]} $line]} {
            set in_entity [regexp -nocase {^content-[^:]*:} $line]
        }
        if {$in_entity} {
            lappend inner $line
        } else {
            lappend outer $line
        }
    }
    return [list [join $outer \n] "[join $inner \n]\n\n[string range $mail $mark+2 end]"]
}

# The signed mail (PGP/MIME, RFC 3156). entity must stay byte for byte as
# it was signed; the line break before a boundary belongs to the boundary.
proc outgoing::wrap_signed {outer entity signature micalg} {
    # A boundary that does not occur in the signed part
    set boundary kielmail-[format %08x [expr {int(rand() * 0xFFFFFFFF)}]][clock microseconds]
    while {[string first $boundary $entity] >= 0} {
        append boundary x
    }
    set mail "$outer\n"
    append mail "Content-Type: multipart/signed; micalg=$micalg;\n"
    append mail " protocol=\"application/pgp-signature\"; boundary=\"$boundary\"\n\n"
    append mail "--$boundary\n$entity\n--$boundary\n"
    append mail "Content-Type: application/pgp-signature; name=\"signature.asc\"\n"
    append mail "Content-Description: OpenPGP digital signature\n"
    append mail "Content-Disposition: attachment; filename=\"signature.asc\"\n\n"
    append mail [string trimright $signature] "\n--$boundary--\n"
    return $mail
}

# The encrypted mail (PGP/MIME, RFC 3156). The subject stays readable.
proc outgoing::wrap_encrypted {outer armored} {
    set boundary kielmail-[format %08x [expr {int(rand() * 0xFFFFFFFF)}]][clock microseconds]
    set mail "$outer\n"
    append mail "Content-Type: multipart/encrypted;\n"
    append mail " protocol=\"application/pgp-encrypted\"; boundary=\"$boundary\"\n\n"
    append mail "--$boundary\nContent-Type: application/pgp-encrypted\n"
    append mail "Content-Description: PGP/MIME version identification\n\nVersion: 1\n\n"
    append mail "--$boundary\n"
    append mail "Content-Type: application/octet-stream; name=\"encrypted.asc\"\n"
    append mail "Content-Description: OpenPGP encrypted message\n"
    append mail "Content-Disposition: inline; filename=\"encrypted.asc\"\n\n"
    append mail [string trimright $armored] "\n--$boundary--\n"
    return $mail
}

# Run mmime with these bytes on stdin; returns its output, also as bytes.
# Without -r it reads "#type path" lines; only built by KielMail itself.
proc outgoing::mmime_call {options input} {
    # Through a pipe, never through a file (see mime::feed)
    set bytes [mime::feed [list mmime {*}$options] $input]
    if {$mime::failed || $bytes eq ""} {
        error [mc "The mail could not be built: %s" mmime]
    }
    # One line break at the end does not belong to the result
    regsub {\n$} $bytes "" bytes
    return $bytes
}

# MIME type of a file with "file", e.g. "application/pdf"
proc outgoing::mime_type {path} {
    if {[catch {exec -ignorestderr file --brief --mime-type $path} type]
            || ![regexp {^[a-z0-9.+-]+/[a-z0-9.+-]+$} $type]} {
        return application/octet-stream
    }
    return $type
}

# Recipients for a header line. Names with non-ASCII characters are
# encoded here and not by mmime, because mmime would put the quote of
# "Müller, Eva" inside the encoded part (DESIGN.md section 8).
proc outgoing::encode_recipients {text} {
    set result {}
    foreach entry [send::split_addresses [one_line $text]] {
        # Plain ASCII entries stay exactly as they were typed
        if {[mime::is_ascii $entry]} {
            lappend result $entry
            continue
        }
        # Unfinished, only possible in a draft (no address yet, or one with
        # an umlaut): encoded as a whole. mmime would encode it together
        # with the entries after it, and opening the draft would mix them up.
        if {![regexp {^(.*)<([^<>]*)>\s*$} $entry -> name address]
                || ![mime::is_ascii $address]} {
            lappend result [mime::encode_header $entry]
            continue
        }
        set name [string trim $name]
        # "Name" in quotes: take the text inside, undo the backslashes
        if {[regexp {^"(.*)"$} $name -> inner]} {
            regsub -all {\\(.)} $inner {\1} name
        }
        lappend result [mime::address $name [string trim $address]]
    }
    return [join $result ", "]
}

# A header value on one line: line breaks typed or pasted become spaces
# (a line break would start a new header line)
proc outgoing::one_line {text} {
    return [string trim [regsub -all {[\r\n]+} $text " "]]
}
