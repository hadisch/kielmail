# KielMail - show the HTML part of a mail in the web browser
# (DESIGN.md, section 5, "Open in browser")
#
#   mshow -t        finds the first text/html part
#   mshow -r -O     the part with its header lines: for the charset
#   mshow -O        the part, decoded (base64, quoted-printable)
#   xdg-open        opens the file in the default browser
#
# Without images, a Content-Security-Policy at the start of the file
# stops the browser from loading anything from the net.
#
# Usage:
#   browser::html_part <file>         ;# number of the HTML part, "" if none
#   browser::open_mail <file> <images> ;# images: 0 = blocked, 1 = allowed
#   browser::cleanup                  ;# delete the files (at start and quit)

namespace eval browser {
    variable dir [file join $::env(HOME) .cache kielmail browser]
}

# Number of the first text/html part of a mail, or "" if it has none.
# mshow -t prints lines like "    2: text/html size=216".
proc browser::html_part {file} {
    if {[catch {exec -ignorestderr mshow -t $file} text]} {
        return ""
    }
    foreach line [split $text \n] {
        if {[regexp {^\s*([0-9]+): text/html\M} $line -> part]} {
            return $part
        }
    }
    return ""
}

# Open the HTML part of a mail in the browser. images 0: nothing is
# loaded from the net; 1: everything (only when asked for).
proc browser::open_mail {file images} {
    variable dir
    set part [html_part $file]
    if {$part eq ""} {
        mainwindow::status [mc "This message has no HTML part."]
        return
    }
    if {[catch {
        # Charset from the header lines of the part, e.g. "iso-8859-1"
        set raw [exec -ignorestderr mshow -r -O $file $part]
        # Only the header lines of the part: up to the first empty line
        set header [string range $raw 0 [string first \n\n $raw]]
        set charset ""
        regexp -nocase {charset="?([A-Za-z0-9_.:-]+)} $header -> charset
        # The decoded part as bytes: its charset is left as it is.
        # Error messages of mshow must not end up in the file.
        set fd [open |[list mshow -O $file $part 2>/dev/null] rb]
        set html [read $fd]
        close $fd
    } err]} {
        mainwindow::status [mc "The message could not be opened in the browser: %s" $err] error
        return
    }

    # Lines put in front of the HTML (plain ASCII, so they fit any charset)
    set head ""
    if {$charset ne ""} {
        append head "<meta charset=\"$charset\">\n"
    }
    if {!$images} {
        # Nothing from the net: no images, scripts, fonts, frames.
        # Styles in the mail and images inside it (data:) are allowed.
        append head "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:\">\n"
    }

    # A file only the user can read; its name from the uid of the mail
    file mkdir $dir
    file attributes $dir -permissions 0700
    set target [file join $dir [threads::uid $file].html]
    set out [open $target {WRONLY CREAT TRUNC} 0600]
    fconfigure $out -translation binary
    puts -nonewline $out [encoding convertto ascii $head]
    puts -nonewline $out $html
    close $out

    # xdg-open returns at once; "&": KielMail does not wait for it
    if {[catch {exec xdg-open $target >/dev/null 2>/dev/null &} err]} {
        mainwindow::status [mc "The message could not be opened in the browser: %s" $err] error
    }
}

# Delete the files written for the browser
proc browser::cleanup {} {
    variable dir
    file delete -force $dir
}
