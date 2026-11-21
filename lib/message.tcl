# KielMail - one mail prepared for the card view (DESIGN.md, sections 4, 5, 7)
#
# mblaze does the work:
#   mhdr -d       header lines, decoded (RFC 2047)
#   mhdr -D       date as seconds since 1970
#   mshow         the text: text part preferred, HTML as text with w3m,
#                 format=flowed joined with mflow (filters in the mblaze
#                 directory, see toolconf::write_mblaze)
#   mshow -t      list of the parts, for the attachments
#
# Usage:
#   message::header <file>        ;# dict: from to cc subject date
#   message::body <file>          ;# the text as one string
#   message::attachments <file>   ;# list of dicts: part name size type
#   message::lines <text>         ;# list of {kind level line}, see there
#   message::html_only <file>     ;# 1 if the mail has HTML but no text part
#   message::all_headers <file>   ;# all header lines, decoded

namespace eval message {}

# Header lines of a mail. Returns a dict with the keys from, to, cc,
# subject (decoded text, "" if missing) and date (seconds since 1970).
proc message::header {file} {
    set result [dict create from "" to "" cc "" subject "" date 0]
    if {[catch {exec -ignorestderr mhdr -d $file} text]} {
        return $result
    }
    # "Name: value"; a line starting with a space or tab continues the
    # line before (long header lines are folded)
    set name ""
    foreach line [split $text \n] {
        if {[regexp {^[ \t]} $line]} {
            if {$name ne ""} {
                dict append result $name " [string trim $line]"
            }
            continue
        }
        set name ""
        if {[regexp {^([^:]+):\s?(.*)$} $line -> key value]} {
            set key [string tolower $key]
            # Only the lines that are shown; the first one counts
            if {$key in {from to cc subject} && [dict get $result $key] eq ""} {
                dict set result $key $value
                set name $key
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

# The text of a mail. mshow options:
#   -n  do not change the "current mail" of mblaze
#   -N  no markers for the MIME parts
#   -h  no header lines (they are shown separately)
# Spaces at the end of lines are kept (signature "-- ", DESIGN.md section 7).
proc message::body {file} {
    if {[catch {exec -ignorestderr mshow -n -N -h "" $file} text]} {
        return ""
    }
    return [clean_body $text]
}

# The same for a decrypted mail, given as bytes. It goes to mshow through
# a pipe ("-" = standard input), so it never lands in a file.
proc message::plain_body {plain} {
    set bytes [mime::feed [list mshow -n -N -h "" -] $plain]
    return [clean_body [encoding convertfrom utf-8 $bytes]]
}

# The attachments of a decrypted mail, like message::attachments
proc message::plain_attachments {plain} {
    set bytes [mime::feed [list mshow -t -] $plain]
    return [parse_attachments [encoding convertfrom utf-8 $bytes]]
}

# The text from mshow without its notes
proc message::clean_body {text} {
    set lines {}
    foreach line [split $text \n] {
        # mshow writes this for parts it cannot show as text
        # (attachments, signatures, encrypted parts)
        if {$line eq "no filter or default handler"} {
            continue
        }
        lappend lines $line
    }
    # Empty lines at the start and the end are not needed
    set text [join $lines \n]
    regsub {^\n+} $text "" text
    regsub {\n+$} $text "" text
    return $text
}

# The start of the marker lines mshow prints for the parts of this mail,
# as a dict: start -> 1 if the part is an attachment (has a name), else 0.
# They are built from the list of parts ("mshow -t"), e.g.
#   "    3: text/plain size=18 name="a.txt""
#   -> "--- --- 3: text/plain size=18"
# The rest of a marker differs (charset=, render=), so it is not compared.
proc message::part_markers {file} {
    if {[catch {exec -ignorestderr mshow -t $file} text]} {
        return {}
    }
    return [markers_of $text]
}

# The same from the list of parts of "mshow -t"
proc message::markers_of {text} {
    set result {}
    foreach line [split $text \n] {
        if {[regexp {^( +)([0-9]+: \S+ size=[0-9]+)(.*)$} $line -> indent part rest]} {
            set depth [expr {[string length $indent] / 2}]
            set start "[string repeat {--- } $depth]$part"
            dict set result $start [regexp { name="} $rest]
        }
    }
    return $result
}

# The marker a line belongs to, or "" if it is a normal line of text.
# A marker has the number, type and size of a real part of this mail and
# ends with " ---", so a line that merely looks similar stays text.
proc message::marker_of {line markers} {
    if {[string range $line end-3 end] ne " ---"} {
        return ""
    }
    dict for {start attachment} $markers {
        if {[string first "$start " $line] == 0} {
            return $start
        }
    }
    return ""
}

# Only the text a person wrote: like message::body, but without the
# content of attachments, which mshow also prints if they are text.
# For replies, forwards and drafts.
# keep_start = 1 keeps empty lines at the start (a draft stays as written).
# plain: the bytes of a decrypted mail; they only go through pipes.
proc message::own_text {file {keep_start 0} {plain ""}} {
    if {$plain ne ""} {
        set text [encoding convertfrom utf-8 [mime::feed [list mshow -n -h "" -] $plain]]
        set markers [markers_of [encoding convertfrom utf-8 [mime::feed [list mshow -t -] $plain]]]
    } else {
        if {[catch {exec -ignorestderr mshow -n -h "" $file} text]} {
            return ""
        }
        set markers [part_markers $file]
    }
    set lines {}
    set in_attachment 0
    foreach line [split $text \n] {
        set marker [marker_of $line $markers]
        if {$marker ne ""} {
            set in_attachment [dict get $markers $marker]
            continue
        }
        if {$in_attachment || $line eq "no filter or default handler"} {
            continue
        }
        lappend lines $line
    }
    set text [join $lines \n]
    if {$keep_start} {
        # mshow writes one empty line where the header would end
        regsub {^\n} $text "" text
    } else {
        regsub {^\n+} $text "" text
    }
    regsub {\n+$} $text "" text
    return $text
}

# 1 if a mail has an HTML part (also next to a text part)
proc message::has_html {file} {
    if {[catch {exec -ignorestderr mshow -t $file} text]} {
        return 0
    }
    return [regexp {\mtext/html\M} $text]
}

# Attachments: parts with a file name. mshow -t prints lines like
#   "    3: application/pdf size=8 name="plan.pdf""
# Returns a list of dicts with the keys part (number for mshow -O),
# type, size (bytes) and name.
proc message::attachments {file} {
    if {[catch {exec -ignorestderr mshow -t $file} text]} {
        return {}
    }
    return [parse_attachments $text]
}

# The attachments from the list of parts of "mshow -t"
proc message::parse_attachments {text} {
    set result {}
    foreach line [split $text \n] {
        if {[regexp {^\s*([0-9]+): (\S+) size=([0-9]+) name="(.*)"$} $line \
                -> part type size name] && $name ne ""
                && ![string equal -nocase $type application/pgp-signature]} {
            lappend result [dict create part $part type $type size $size name $name]
        }
    }
    return $result
}

# All header lines of a mail, decoded (View -> Show all headers)
proc message::all_headers {file} {
    if {[catch {exec -ignorestderr mhdr -d $file} text]} {
        return ""
    }
    return $text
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
