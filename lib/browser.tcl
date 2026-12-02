# KielMail - show the HTML part of a mail in the web browser
# (DESIGN.md, section 5, "Open in browser")
#
#   mshow -t        finds the first text/html part
#   mshow -r -O     the part with its header lines: for the charset
#   mshow -O        the part, decoded (base64, quoted-printable)
#   xdg-open        opens the file in the default browser
#
#   iconv           turns the HTML into UTF-8, whatever its charset
#
# Without images, a Content-Security-Policy at the start of the file
# stops the browser from loading anything from the net. The CSP does
# not cover everything, so browser::neutralize takes care of the rest
# (always, also with images).
#
# Usage:
#   browser::html_part <file>         ;# number of the HTML part, "" if none
#   browser::open_mail <file> <images> ;# images: 0 = blocked, 1 = allowed
#   browser::cleanup                  ;# delete the files (at start and quit)
#   browser::head <images>           ;# <meta> lines put in front of the HTML
#   browser::charset <header> <html>  ;# charset of the HTML part, "" if unknown
#   browser::to_utf8 <bytes> <charset> ;# the HTML as a Tcl string
#   browser::neutralize <html>        ;# HTML without refresh and <link>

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
# loaded from the net; 1: everything but scripts (only when asked for).
proc browser::open_mail {file images} {
    variable dir
    set part [html_part $file]
    if {$part eq ""} {
        mainwindow::status [mc "This message has no HTML part."]
        return
    }
    if {[catch {
        # The part with its header lines: for the charset
        set raw [exec -ignorestderr mshow -r -O $file $part]
        # Only the header lines of the part: up to the first empty line
        set header [string range $raw 0 [string first \n\n $raw]]
        # The decoded part as bytes, still in the charset of the mail.
        # Error messages of mshow must not end up in the file.
        set fd [open |[list mshow -O $file $part 2>/dev/null] rb]
        set bytes [read $fd]
        close $fd
        # As UTF-8 the checks below see what the browser will see
        set html [to_utf8 $bytes [charset $header $bytes]]
    } err]} {
        mainwindow::status [mc "The message could not be opened in the browser: %s" $err] error
        return
    }

    # No automatic redirect, no early connections (also with images)
    set html [neutralize $html]

    # Charset and Content-Security-Policy in front of the HTML
    set head [head $images]

    # A file only the user can read; its name from the uid of the mail
    file mkdir $dir
    file attributes $dir -permissions 0700
    set target [file join $dir [threads::uid $file].html]
    set out [open $target {WRONLY CREAT TRUNC} 0600]
    fconfigure $out -translation binary
    puts -nonewline $out [encoding convertto utf-8 $head$html]
    close $out

    # xdg-open returns at once; "&": KielMail does not wait for it
    if {[catch {exec xdg-open $target >/dev/null 2>/dev/null &} err]} {
        mainwindow::status [mc "The message could not be opened in the browser: %s" $err] error
    }
}

# The lines put in front of the HTML. The file is always UTF-8, and
# the first <meta charset> wins over any one inside the mail.
# Scripts are always blocked: a script could send the browser to
# another page (DESIGN.md, section 5).
proc browser::head {images} {
    set head "<meta charset=\"utf-8\">\n"
    if {$images} {
        # Images, styles and fonts from the net, but no scripts
        set policy "script-src 'none'"
    } else {
        # Nothing from the net: no images, scripts, fonts, frames.
        # Styles in the mail and images inside it (data:) are allowed.
        set policy "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:"
    }
    append head "<meta http-equiv=\"Content-Security-Policy\" content=\"$policy\">\n"
    return $head
}

# Charset of the HTML part: from its header lines (e.g. "iso-8859-1"),
# else from a <meta ... charset=...> in the HTML itself, else "".
proc browser::charset {header html} {
    set charset ""
    if {[regexp -nocase {charset="?([A-Za-z0-9_.:-]+)} $header -> charset]} {
        return $charset
    }
    # Only the start of the HTML, like a browser does
    set start [string range $html 0 4095]
    regexp -nocase {<meta[^>]*charset\s*=\s*["']?([A-Za-z0-9_.:-]+)} $start -> charset
    return $charset
}

# The HTML bytes of a mail as a Tcl string. iconv converts them from
# their charset to UTF-8. Why always convert: the checks in
# browser::neutralize compare text. On the raw bytes they would miss
# "http-equiv" in charsets that are not ASCII on the byte level:
# UTF-16 and UTF-32 have zero bytes between the letters, and ISO-2022-JP
# may put escape sequences between them ("http" ESC ( B "-equiv"),
# which the browser drops. After the conversion the text is plain.
# Without a charset: UTF-8 if the bytes are valid UTF-8, else
# windows-1252 (what browsers assume for western mails).
# An unknown charset is an error: the mail is not opened.
proc browser::to_utf8 {bytes charset} {
    if {$bytes eq ""} {
        return ""
    }
    if {$charset eq ""} {
        # Valid UTF-8? iconv without -c stops at the first wrong byte.
        set out [mime::feed [list iconv --from-code=UTF-8 --to-code=UTF-8] $bytes]
        if {$mime::failed} {
            set charset WINDOWS-1252
        } else {
            return [encoding convertfrom utf-8 $out]
        }
    }
    # -c: leave out single wrong bytes instead of giving up.
    # iconv then still ends with an error, so only an empty result
    # counts as a failure (e.g. unknown charset).
    set out [mime::feed [list iconv -c --from-code=$charset --to-code=UTF-8] $bytes]
    if {$out eq ""} {
        error [mc "Unknown charset: %s" $charset]
    }
    return [encoding convertfrom utf-8 $out]
}

# Make HTML harmless that would fetch something from the net without
# a click, even though the Content-Security-Policy is set:
#
# - <meta http-equiv="refresh" content="0;url=https://...">: the CSP
#   (default-src 'none') does not cover navigation. The browser would
#   load the page at once, and the sender would learn that and when the
#   mail was read, and the IP address of the user.
#   Every "http-equiv" (any case) becomes "data-kielmail-removed", an
#   attribute without effect. Renaming only the name of the attribute
#   does not depend on quotes, spaces or the order of the attributes.
#   Our own CSP <meta> is put in front later and stays untouched.
#   Side effect: the word "http-equiv" in the visible text changes too.
#
# - <link rel="dns-prefetch"> and <link rel="preconnect">: some
#   browsers open these connections despite the CSP. Checking the rel
#   value is not safe (in values the browser decodes "&#99;" etc.),
#   so every <link> tag becomes the unknown tag <kielmail-removed-link>,
#   which does nothing. External style sheets are lost with it; HTML
#   mails put their styles inline anyway, as most mail programs drop
#   <link> as well. A tag name always follows "<" directly.
proc browser::neutralize {html} {
    regsub -all -nocase {http-equiv} $html data-kielmail-removed html
    regsub -all -nocase {<link\M} $html <kielmail-removed-link html
    return $html
}

# Delete the files written for the browser
proc browser::cleanup {} {
    variable dir
    file delete -force $dir
}
