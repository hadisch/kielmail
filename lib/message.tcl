# KielMail - one mail prepared for the card view (DESIGN.md, sections 4, 5, 7)
#
# mblaze does the work:
#   mhdr          header lines; decoded one by one (RFC 2047)
#   mhdr -D       date as seconds since 1970
#   mshow         the text: text part preferred, HTML as text with w3m,
#                 format=flowed joined with mflow (filters in the mblaze
#                 directory, see toolconf::write_mblaze)
#   mshow -t      list of the parts, for the attachments
#
# Usage:
#   message::header <file>        ;# dict: from to cc subject date address senders
#   message::body <file>          ;# the text as one string
#   message::text <file>          ;# list: the text, 1 if the HTML part was
#                                 ;# used instead of the text part
#   message::attachments <file>   ;# list of dicts: part name size type
#   message::own_attachments <file> ;# the same, for forwarding and drafts
#   message::unnamed_types <file>   ;# types of the parts a draft would lose
#   message::lines <text>         ;# list of {kind level line}, see there
#   message::html_only <file>     ;# 1 if the mail has HTML but no text part
#   message::all_headers <file>   ;# all header lines, decoded

namespace eval message {
    # Order for "mshow -A" when the HTML part is wanted. HTML with embedded
    # images is inside a multipart/related, with attachments in a mixed.
    variable prefer_html text/html:multipart/related:multipart/mixed
    # Characters nobody sees, for a regexp in [...]: white space, no-break
    # space, zero width characters, byte order mark. Newsletters like to
    # fill an empty text part with them.
    variable invisible {\s\u00a0\u200b-\u200d\ufeff}
}

# The header lines of a mail as a list of {name value}, not decoded.
# mhdr prints every header on one line (folded lines are joined).
proc message::raw_headers {file} {
    if {[catch {exec -ignorestderr mhdr $file} text]} {
        return {}
    }
    set result {}
    foreach line [split $text \n] {
        if {[regexp {^([^:]+):\s?(.*)$} $line -> name value]} {
            lappend result [list $name $value]
        }
    }
    return $result
}

# Decode the value of one header line (RFC 2047). An encoded text may
# contain a line break (=0A): "mhdr -d" for the whole header would print
# it, and the rest would look like a line of its own, e.g. a forged
# "From:". So the lines are split first, each value is decoded alone, and
# control characters become spaces.
proc message::decode_value {value} {
    if {[string first "=?" $value] >= 0} {
        set value [reply::decode $value]
    }
    regsub -all {\s*[[:cntrl:]]+\s*} $value " " value
    return [string trim $value]
}

# Header lines of a mail. Returns a dict with the keys from, to, cc,
# subject (decoded text, "" if missing), date (seconds since 1970),
# address (only the address of the sender, see sender_address) and
# senders (names and addresses to show, see senders).
proc message::header {file} {
    set result [dict create from "" to "" cc "" subject "" date 0 address "" senders {}]
    foreach pair [raw_headers $file] {
        lassign $pair name value
        set key [string tolower $name]
        # Only the lines that are shown; the first one counts
        if {$key in {from to cc subject} && [dict get $result $key] eq ""} {
            dict set result $key [decode_value $value]
            if {$key eq "from"} {
                dict set result address [sender_address $value]
                dict set result senders [senders $value]
            }
        }
    }
    # The date as a number; without a readable date the time of the file
    if {[catch {exec -ignorestderr mhdr -D -h date $file} date]
            || ![string is integer -strict [string trim $date]]} {
        set date [file mtime $file]
    }
    dict set result date [string trim $date]
    return $result
}

# The address in a "From" line, "" if there is not exactly one. Taken from
# the line as it is in the mail: in the decoded one, the name could
# contain another address, e.g. "me <me@example.org>" <stranger@...>.
proc message::sender_address {raw} {
    set entries [send::split_addresses $raw]
    if {[llength $entries] != 1} {
        return ""
    }
    # Old form "a@x.de (Name)": the comment is not part of the address
    regsub {\s*\([^()]*\)\s*$} [lindex $entries 0] "" entry
    return [send::address_of $entry]
}

# The senders in a "From" line as it is in the mail: a list of {name
# address}, normally with one entry. The name is decoded and without
# addresses, "" if nothing else is in it.
proc message::senders {raw} {
    set result {}
    foreach entry [send::split_addresses $raw] {
        # Old form "a@x.de (Name)"
        set name ""
        regexp {^(.*?)\s*\(([^()]*)\)\s*$} $entry -> entry name
        # Normal form "Name <a@x.de>"
        regexp {^(.*\S)\s*<[^<>]*>\s*$} $entry -> name
        set address [plain_direction [send::address_of $entry] ?]
        lappend result [list [clean_name $name] $address]
    }
    return $result
}

# The name of a sender for the display. A stranger can write any address
# into the name, e.g. "Bank <info@bank.de>" <stranger@...>. Only the real
# address behind it may look like one (DESIGN.md, section 4).
proc message::clean_name {raw} {
    set name [plain_direction [decode_value $raw] ""]
    # Outer quotes, and \" inside of them
    if {[regexp {^"(.*)"$} $name -> inside]} {
        regsub -all {\\(.)} $inside {\1} name
    }
    # \uff20 and \ufe6b look like "@"
    if {![regexp {[@\uff20\ufe6b]} $name]} {
        return [string trim $name]
    }
    # The address itself, then brackets and quotes that are empty now
    regsub -all {[^\s<>()"',;:]*[@\uff20\ufe6b][^\s<>()"',;:]*} $name "" name
    regsub -all {<\s*>|\(\s*\)|"\s*"|'\s*'} $name "" name
    regsub -all {\s+} $name " " name
    return [string trim $name " ,;:<>\"'-"]
}

# Replace the invisible characters that change the direction of a text:
# with them, the parts of a line could appear in another order
proc message::plain_direction {text replacement} {
    regsub -all {[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]} $text $replacement text
    return $text
}

# Short form of the senders: the names; without a name the address
proc message::sender_label {senders} {
    return [join [lmap sender $senders {
        lassign $sender name address
        expr {$name eq "" ? $address : $name}
    }] ", "]
}

# Run mshow for a mail and return what it prints, "" after an error.
#   -n  do not change the "current mail" of mblaze
#   -h  no header lines (they are shown separately)
# options: more options for mshow.
# plain: the bytes of a decrypted mail, instead of the file. They go to
# mshow through a pipe ("-" = standard input), so they never land in a file.
proc message::show {file plain args} {
    if {$plain ne ""} {
        return [encoding convertfrom utf-8 [mime::feed [list mshow -n -h "" {*}$args -] $plain]]
    }
    if {[catch {exec -ignorestderr mshow -n -h "" {*}$args $file} text]} {
        return ""
    }
    return $text
}

# The text of a mail, and whether it comes from the HTML part because the
# text part is of no use (see use_html_part). Returns a list {text as_html}.
# -N: no markers for the MIME parts.
# Spaces at the end of lines are kept (signature "-- ", DESIGN.md section 7).
proc message::text {file {plain ""}} {
    variable prefer_html
    # Not trimmed yet: use_html_part looks at empty lines at the start
    set text [without_notes [show $file $plain -N]]
    if {![use_html_part $text $file $plain]} {
        return [list [trim_lines $text] 0]
    }
    return [list [trim_lines [without_notes [show $file $plain -N -A $prefer_html]]] 1]
}

# Only the text of a mail
proc message::body {file} {
    return [lindex [text $file] 0]
}

# The same for a decrypted mail, given as bytes
proc message::plain_body {plain} {
    return [lindex [text "" $plain] 0]
}

# 1 if the HTML part of a mail must be shown instead of its text part
# (DESIGN.md, section 5). The mail must have both as versions of the same
# text, and the text part is
#   - empty: only white space and invisible characters, or
#   - HTML source by mistake: a whole page, or tags, style sheets or
#     scripts of the HTML part in the text.
# text: what mshow printed, with the empty lines at the start.
# For normal mails these are a few comparisons, no program is started.
proc message::use_html_part {text file {plain ""}} {
    variable prefer_html
    # Nothing to see in the first line of the text. (mshow prints one empty
    # line before it, where the header would end.) Only then the text part
    # can be empty, and it is worth a closer look: mshow also prints
    # attached text files, they must not count.
    if {[starts_blank $text] && [html_version $file $plain] ne ""} {
        set markers [markers_of [part_list $file $plain]]
        if {[is_blank [without_attachments [show $file $plain] $markers]]} {
            return 1
        }
    }
    # The whole text is a page. \ufeff is the byte order mark some programs
    # write at the start.
    if {[regexp -nocase {^[\s\ufeff]*<(!doctype\s+html|html)\M} $text]} {
        return [expr {[html_version $file $plain] ne ""}]
    }
    # HTML source somewhere in the text. This text is partly readable, so
    # without w3m it is better than nothing and stays.
    # A text without a tag and without signs of CSS or a script needs no
    # closer look.
    if {(![has_closing_tag $text] && ![looks_like_code $text]) || ![syscheck::have w3m]} {
        return 0
    }
    set number [html_version $file $plain]
    if {$number eq ""} {
        return 0
    }
    # Compare both versions without attachments: a text file with HTML in it
    # says nothing about the mail
    set markers [markers_of [part_list $file $plain]]
    set text [without_attachments [show $file $plain] $markers]
    set has_tag [has_closing_tag $text]
    set code [code_in $text [code_pieces [part_source $file $number $plain]]]
    if {!$has_tag && [llength $code] == 0} {
        return 0
    }
    # An empty HTML version must not replace the text
    set html [without_attachments [show $file $plain -A $prefer_html] $markers]
    if {[string trim $html] eq ""} {
        return 0
    }
    # What is visible in the HTML version too is there on purpose (a mail
    # about HTML or CSS). Anything else got into the text by mistake.
    if {$has_tag && ![has_closing_tag $html]} {
        return 1
    }
    return [expr {[llength [code_in $html $code]] < [llength $code]}]
}

# 1 if a text could contain CSS or a script: a curly brace, or a line that
# ends with ";". Only a quick check, so that normal mails (also with ";-)")
# start no other program. \u007b is the opening brace: written as it is,
# Tcl would count it as the start of a block.
proc message::looks_like_code {text} {
    return [regexp {\u007b|;\s*(\n|$)} $text]
}

# The content of all <style> and <script> blocks of an HTML page, squeezed
# and cut into pieces at every closing brace (\u007d), so one piece is about
# one CSS rule. A list.
# "string first" instead of a regexp: with a large page a regexp that looks
# for the next closing tag takes half a minute.
proc message::code_pieces {html} {
    set html [squeeze $html]
    set lower [string tolower $html]     ;# tags can be written in any case
    set pieces {}
    foreach tag {style script} {
        set end 0
        while {[set start [string first <$tag $lower $end]] >= 0} {
            # The block: from the end of the tag to the closing tag
            set start [string first > $lower $start]
            set end [string first </$tag $lower $start]
            if {$start < 0 || $end < 0} {
                break                    ;# never closed
            }
            set block [string range $html $start+1 $end-1]
            foreach piece [split $block \u007d] {
                # Something short could be in any text by chance
                if {[string length $piece] >= 10} {
                    lappend pieces $piece
                }
            }
        }
    }
    return $pieces
}

# Those of the pieces (see code_pieces) that are in this text
proc message::code_in {text pieces} {
    set text [squeeze $text]
    return [lmap piece $pieces {
        if {[string first $piece $text] < 0} continue
        set piece
    }]
}

# A text without white space and without everything that is not ASCII. Then
# line breaks and the charset make no difference when texts are compared.
proc message::squeeze {text} {
    return [regsub -all {[^!-~]+} $text ""]
}

# One part of a mail as it is, decoded (base64, quoted-printable) but not
# converted from its charset. plain: the bytes of a decrypted mail.
proc message::part_source {file number {plain ""}} {
    if {$plain ne ""} {
        return [mime::feed [list mshow -O - $number] $plain]
    }
    if {[catch {exec -ignorestderr mshow -O $file $number} source]} {
        return ""
    }
    return $source
}

# 1 if a text has no visible character
proc message::is_blank {text} {
    variable invisible
    return [regexp "^\[$invisible\]*$" $text]
}

# 1 if the first line of the text mshow printed has no visible character.
# The empty line mshow itself prints at the start does not count.
proc message::starts_blank {text} {
    regsub {^\n} $text "" text
    return [is_blank [lindex [split $text \n] 0]]
}

# 1 if a text contains a closing HTML tag that is common in mails. Opening
# tags do not count: "<a@example.org>" and "<https://...>" look similar.
proc message::has_closing_tag {text} {
    return [regexp -nocase {</(table|tr|td|th|div|span|font|p)\s*>} $text]
}

# The number of the HTML part that is another version of the first text part:
# both are in the same multipart/alternative group. "" if there is none.
proc message::html_version {file {plain ""}} {
    # The parts as a list of {depth type named number}
    set parts {}
    foreach line [split [part_list $file $plain] \n] {
        if {[regexp {^( +)([0-9]+): (\S+) size=[0-9]+(.*)$} $line -> indent number type rest]} {
            lappend parts [list [string length $indent] [string tolower $type] \
                [regexp { name="} $rest] $number]
        }
    }
    # The text part, and going back from it the group it is in: the
    # first line that is less indented
    set start [lsearch -exact -index 1 $parts text/plain]
    if {$start < 0} {
        return ""
    }
    set depth [lindex $parts $start 0]
    while {$start >= 0 && [lindex $parts $start 0] >= $depth} {
        incr start -1
    }
    if {$start < 0 || [lindex $parts $start 1] ne "multipart/alternative"} {
        return ""
    }
    # Is there an HTML part in this group? With a name it is an attachment.
    foreach part [lrange $parts $start+1 end] {
        lassign $part part_depth type named number
        if {$part_depth < $depth} {
            break                        ;# the group ends here
        }
        if {$type eq "text/html" && !$named} {
            return $number
        }
    }
    return ""
}

# The attachments of a decrypted mail, like message::attachments
proc message::plain_attachments {plain} {
    return [parse_attachments [part_list "" $plain]]
}

# The text from mshow without its notes: it writes this line for parts it
# cannot show as text (attachments, signatures, encrypted parts)
proc message::without_notes {text} {
    set lines {}
    foreach line [split $text \n] {
        if {$line ne "no filter or default handler"} {
            lappend lines $line
        }
    }
    return [join $lines \n]
}

# A text without the empty lines at the start and the end
proc message::trim_lines {text} {
    regsub {^\n+} $text "" text
    regsub {\n+$} $text "" text
    return $text
}

# The marker lines mshow prints for the parts of this mail, in a short form,
# as a dict: marker -> 1 if the part is an attachment (has a name), else 0.
# They are built from the list of parts ("mshow -t"), e.g.
#   "    3: text/plain size=18 name="a.txt""
#   -> "--- --- text/plain size=18 name"
# The number is left out: the list counts all parts, the markers only the
# parts that are shown. After a text part with an HTML version they differ.
# text: the list of parts (part_list)
proc message::markers_of {text} {
    set result {}
    foreach line [split $text \n] {
        if {[regexp {^( +)[0-9]+: (\S+ size=[0-9]+)( name=")?} $line -> indent part name]} {
            set depth [expr {[string length $indent] / 2}]
            set named [expr {$name ne ""}]
            set marker "[string repeat {--- } $depth]$part[expr {$named ? " name" : ""}]"
            dict set result $marker $named
        }
    }
    return $result
}

# The marker a line belongs to, or "" if it is a normal line of text.
# A marker has the depth, type and size of a real part of this mail and
# ends with " ---", so a line that merely looks similar stays text. E.g.
#   "--- --- 3: text/plain size=18 name="a.txt" render="..." ---"
proc message::marker_of {line markers} {
    if {![regexp {^((?:--- )+)[0-9]+: (\S+ size=[0-9]+)( name=")?.* ---$} $line \
            -> dashes part name]} {
        return ""
    }
    set marker "$dashes$part[expr {$name ne "" ? " name" : ""}]"
    return [expr {[dict exists $markers $marker] ? $marker : ""}]
}

# Only the text a person wrote: like message::body, but without the
# content of attachments, which mshow also prints if they are text.
# For replies, forwards and drafts.
# keep_start = 1 keeps empty lines at the start (a draft stays as written).
# plain: the bytes of a decrypted mail; they only go through pipes.
proc message::own_text {file {keep_start 0} {plain ""}} {
    variable prefer_html
    set markers [markers_of [part_list $file $plain]]
    set text [without_attachments [show $file $plain] $markers]
    # Text part of no use (empty, HTML source): take the HTML part, as in the card
    if {[use_html_part $text $file $plain]} {
        set text [without_attachments [show $file $plain -A $prefer_html] $markers]
    }
    if {$keep_start} {
        # mshow writes one empty line where the header would end
        regsub {^\n} $text "" text
    } else {
        regsub {^\n+} $text "" text
    }
    regsub {\n+$} $text "" text
    return $text
}

# The output of mshow without the marker lines and without the attachments
# below them. markers: see markers_of
proc message::without_attachments {text markers} {
    set lines {}
    set in_attachment 0
    set mail_depth 0                     ;# depth of the attached mail we are in, 0 = none
    foreach line [split $text \n] {
        set marker [marker_of $line $markers]
        if {$marker ne ""} {
            # "--- " once per level
            set depth [regexp -all -- {--- } $marker]
            # Everything deeper than an attached mail belongs to that mail
            if {$mail_depth > 0 && $depth > $mail_depth} {
                continue
            }
            set is_mail [string match -nocase "* message/rfc822 *" $marker]
            set mail_depth [expr {$is_mail ? $depth : 0}]
            set in_attachment [expr {$is_mail || [dict get $markers $marker]}]
            continue
        }
        if {$in_attachment || $line eq "no filter or default handler"} {
            continue
        }
        lappend lines $line
    }
    return [join $lines \n]
}

# 1 if a mail has an HTML part (also next to a text part). HTML in an
# attached mail does not count.
proc message::has_html {file} {
    foreach part [read_parts [part_list $file]] {
        if {[string equal -nocase [dict get $part type] text/html]
                && ![dict get $part in_mail]} {
            return 1
        }
    }
    return 0
}

# --- The list of parts ---

# The parts of a mail, one per line, as "mshow -t" prints them:
#   "    3: application/pdf size=8 name="plan.pdf""
# plain: the bytes of a decrypted mail, instead of the file.
#
# -B also decodes names like "=?UTF-8?Q?...?=". The standard does not allow
# them here, but Outlook and Gmail write them. Undecoded, the name would
# also hide the type of the file from attach::is_risky.
#
# An encoded name can contain line breaks, and mshow prints them as they
# are. Then a name can look like a line of its own, for a part that does
# not exist. So the list is checked, and read part by part if it is odd.
proc message::part_list {file {plain ""}} {
    if {$plain ne ""} {
        set text [encoding convertfrom utf-8 [mime::feed [list mshow -B -t -] $plain]]
    } elseif {[catch {exec -ignorestderr mshow -B -t $file} text]} {
        return ""
    }
    # The first line is the name of the file
    set lines [lrange [split [string trimright $text \n] \n] 1 end]
    # A list without names has nothing a stranger could have written
    if {[string first { name="} $text] < 0 || [list_is_sound $lines $file $plain]} {
        return [join $lines \n]
    }
    return [join [lmap part [parts_one_by_one $file $plain] {
        lassign $part number type size named name
        # Keep the indentation: it shows how deep the part is nested
        set indent "  "
        regexp -line "^( +)$number: " $text -> indent
        string cat "$indent$number: $type size=$size" \
            [expr {$named ? " name=\"$name\"" : ""}]
    }] \n]
}

# 1 if every line is a part: the numbers are 1, 2, 3 ... without a gap, and
# the last one exists. A forged line in between would use up a number, one
# at the end would be a part too many.
proc message::list_is_sound {lines file plain} {
    set number 0
    foreach line $lines {
        incr number
        if {![regexp {^ +([0-9]+): \S+ size=[0-9]+( name=".*")?$} $line -> found]
                || $found ne $number} {
            return 0
        }
    }
    if {$plain ne ""} {
        mime::feed [list mshow -r -O - $number] $plain
        return [expr {!$mime::failed}]
    }
    return [expr {![catch {exec mshow -r -O $file $number >/dev/null 2>/dev/null}]}]
}

# Read every part alone (mshow -r -O) and list it as if it was a mail of
# its own. Then the list has only one line, and all the rest of it belongs
# to the name. Returns a list of {number type size named name}; named is 0
# for a part without a name.
proc message::parts_one_by_one {file plain} {
    set result {}
    # Slower, so there is a limit: nobody sends 200 parts with such names
    for {set number 1} {$number <= 200} {incr number} {
        if {$plain ne ""} {
            set raw [mime::feed [list mshow -r -O - $number] $plain]
            if {$mime::failed} {
                break                    ;# no more parts
            }
            set text [encoding convertfrom utf-8 [mime::feed [list mshow -B -t -] $raw]]
        } elseif {[catch {exec mshow -r -O $file $number 2>/dev/null \
                | mshow -B -t - 2>/dev/null} text]} {
            break
        }
        if {![regexp {^[^\n]*\n +1: (\S+) size=([0-9]+)(.*)$} $text -> type size rest]} {
            continue
        }
        # A part that contains others lists them on the next lines
        if {[string match -nocase multipart/* $type] || [string equal -nocase $type message/rfc822]} {
            set rest [lindex [split $rest \n] 0]
        }
        set name ""
        set named [regexp {^ name="(.*)"\s*$} $rest -> name]
        # Line breaks and other control characters become spaces
        regsub -all {[[:cntrl:]]+} $name " " name
        lappend result [list $number $type $size $named $name]
    }
    return $result
}

# Attachments: parts with a file name. mshow leaves the name empty if it is
# too long for it (about 500 bytes, encoded). The attachment is listed all
# the same; attach::safe_name calls it "Attachment".
# Returns a list of dicts with the keys part (number for mshow -O),
# type, size (bytes) and name.
proc message::attachments {file} {
    return [parse_attachments [part_list $file]]
}

# The attachments from the list of parts (part_list)
proc message::parse_attachments {text} {
    set result {}
    foreach part [read_parts $text] {
        # The signature of a signed mail is shown as a badge. A signature
        # file somebody attached is an attachment like any other.
        if {[dict get $part named] && !([dict get $part signature]
                && [string equal -nocase [dict get $part type] application/pgp-signature])} {
            lappend result $part
        }
    }
    return $result
}

# The attachments to take along when a mail is forwarded or a draft is
# opened. Unlike message::attachments:
#   - what is inside of an attached mail is not listed, that mail has it
#   - an attached mail without a name is listed, as "message.eml"
#   - no signature of the mail: it belongs to the original text and would
#     look invalid in the new mail
# plain: the bytes of a decrypted mail, instead of the file.
proc message::own_attachments {file {plain ""}} {
    set result {}
    foreach part [read_parts [part_list $file $plain]] {
        if {[dict get $part in_mail] || [dict get $part signature]} {
            continue
        }
        if {[dict get $part named]} {
            lappend result $part
        } elseif {[string equal -nocase [dict get $part type] message/rfc822]} {
            dict set part name message.eml
            lappend result $part
        }
    }
    return $result
}

# MIME types of the parts that a draft or template loses when it is opened
# for editing: they are not the text and have no file name, so they are not
# taken over as attachments. E.g. pictures inside of an HTML text.
proc message::unnamed_types {file} {
    set result {}
    foreach part [read_parts [part_list $file]] {
        set type [string tolower [dict get $part type]]
        if {[dict get $part in_mail] || [dict get $part signature] || [dict get $part named]
                || [string match multipart/* $type]
                || $type in {text/plain text/html message/rfc822}} {
            continue
        }
        lappend result $type
    }
    return $result
}

# The list of parts (part_list) as a list of dicts:
#   part type size   number, MIME type and bytes
#   named name       1 if the part has a file name, and this name
#   in_mail          1 if the part is inside of an attached mail
#   signature        1 for the signature of a signed mail (GnuPG, S/MIME):
#                    the second part of a multipart/signed
proc message::read_parts {text} {
    set result {}
    set above {}                         ;# the parts this one is in: {depth type} ...
    set before 0                         ;# depth of the line before
    foreach line [split $text \n] {
        if {![regexp {^( +)([0-9]+): (\S+) size=([0-9]+)(.*)$} $line \
                -> indent part type size rest]} {
            continue
        }
        set depth [string length $indent]
        # Less or equally indented: those parts have ended
        while {[llength $above] > 0 && [lindex $above end 0] >= $depth} {
            set above [lrange $above 0 end-1]
        }
        set name ""
        set named [regexp {^ name="(.*)"$} $rest -> name]
        set in_mail 0
        foreach outer $above {
            if {[string equal -nocase [lindex $outer 1] message/rfc822]} {
                set in_mail 1
            }
        }
        # Not the first part of a multipart/signed: that is the signed one,
        # and its line comes right after the less indented one
        set signature [expr {
            [string equal -nocase [lindex $above end 1] multipart/signed]
            && $before >= $depth
            && [regexp -nocase {^application/(pgp|pkcs7|x-pkcs7)-signature$} $type]}]
        lappend result [dict create part $part type $type size $size \
            named $named name $name in_mail $in_mail signature $signature]
        lappend above [list $depth $type]
        set before $depth
    }
    return $result
}

# All header lines of a mail, decoded (View -> Show all headers)
proc message::all_headers {file} {
    return [join [lmap pair [raw_headers $file] {
        string cat [lindex $pair 0] ": " [decode_value [lindex $pair 1]]
    }] \n]
}

# 1 if a mail has only HTML and no text part (mshow -t lists the parts)
proc message::html_only {file} {
    if {[catch {exec -ignorestderr mshow -t $file} text]} {
        return 0
    }
    set html [regexp {\mtext/html\M} $text]
    set plain [regexp {\mtext/plain\M} $text]
    return [expr {$html && !$plain}]
}

# Split the text into lines and say what each line is (DESIGN.md section 7):
#   text    normal text
#   quote   quoted text; level = number of ">" at the start
#           (spaces between them do not count: ">>" and "> >" are both 2)
#   sig     signature: from the line that is exactly "-- " to the end
# Returns a list of {kind level line}; level is 0 except for quotes.
proc message::lines {text} {
    set result {}
    set in_signature 0
    foreach line [split $text \n] {
        # Exactly "-- " (with the space); "--" alone is not a signature
        if {$line eq "-- "} {
            set in_signature 1
        }
        if {$in_signature} {
            lappend result [list sig 0 $line]
        } elseif {[regexp {^>[> ]*} $line prefix]} {
            set level [regexp -all {>} $prefix]
            lappend result [list quote $level $line]
        } else {
            lappend result [list text 0 $line]
        }
    }
    return $result
}
