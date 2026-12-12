# KielMail - Help -> Check for updates (DESIGN.md, section 22)
#
# Only when the user clicks the menu entry, never by itself.
# curl asks GitHub for https://github.com/hadisch/kielmail/releases/latest
# without following the redirect. GitHub redirects to
# .../releases/tag/vX.Y.Z of the newest release, so the version is in
# the address. No HTML, no JSON. Drafts and pre-releases do not count.
#
# Usage:
#   update::check            ;# ask in the background, then show the result

namespace eval update {
    variable latest_url https://github.com/hadisch/kielmail/releases/latest
    variable running 0         ;# 1 while curl is asked
    variable output ""         ;# what curl has written so far
}

# Start the question in the background; the window stays usable
proc update::check {} {
    variable latest_url
    variable running
    variable output
    if {$running} {
        return                           ;# already asking
    }
    # Single arguments, no shell. Without --location curl does not follow
    # the redirect; --write-out prints only where it would lead to.
    set cmd [list curl --silent --show-error --max-time 15 \
        --output /dev/null --write-out "%{redirect_url}" $latest_url 2>@1]
    if {[catch {open |$cmd r} fd]} {
        show_error [mc "GitHub could not be reached. Please try again later."] $fd
        return
    }
    set running 1
    set output ""
    mainwindow::status [mc "Checking for updates …"]
    fconfigure $fd -blocking 0 -encoding utf-8
    fileevent $fd readable [list update::on_output $fd]
}

# Called whenever curl has written something, and at its end
proc update::on_output {fd} {
    variable running
    variable output
    append output [read $fd]
    if {![eof $fd]} {
        return
    }
    # Blocking again, so that close waits for curl and reports its exit status
    fconfigure $fd -blocking 1
    set failed [catch {close $fd}]
    set running 0
    # Clear the status line, unless something else has written to it since
    if {[.status.l cget -text] eq [mc "Checking for updates …"]} {
        mainwindow::status ""
    }

    # No connection, time limit, ...: curl has written its error message
    if {$failed} {
        show_error [mc "GitHub could not be reached. Please try again later."] \
            [string trim $output]
        return
    }
    set version [version_from_url [string trim $output]]
    if {$version eq ""} {
        show_error [mc "GitHub sent an unexpected answer."] [string trim $output]
        return
    }
    show_result $version
}

# The version in the address of the redirect, e.g. "0.18.0" from
# https://github.com/hadisch/kielmail/releases/tag/v0.18.0.
# The answer is data: it is only compared with a fixed pattern.
# Returns "" if the address does not look as expected.
proc update::version_from_url {url} {
    if {[regexp {^https://github\.com/hadisch/kielmail/releases/tag/v([0-9]+(?:\.[0-9]+)*)$} \
            $url -> version]} {
        return $version
    }
    return ""
}

# Newer version: ask, then open its page. Otherwise: nothing new.
proc update::show_result {version} {
    # package vcompare compares numbers: 0.10.0 is newer than 0.9.0
    if {[package vcompare $version $::version] <= 0} {
        tk_messageBox -parent . -icon info -title [mc "Check for updates"] \
            -message [mc "No new version available."] \
            -detail [mc "Installed version: %s" $::version]
        return
    }
    set reply [tk_messageBox -parent . -icon question -type yesno -default yes \
        -title [mc "Check for updates"] \
        -message [mc "Version %s is available (installed: %s)." $version $::version] \
        -detail [mc "Open the page of the release in the browser?"]]
    if {$reply ne "yes"} {
        return
    }
    # Built from the checked version only, nothing else from the answer
    set page https://github.com/hadisch/kielmail/releases/tag/v$version
    # xdg-open returns at once; "&": KielMail does not wait for it
    if {[catch {exec xdg-open $page >/dev/null 2>/dev/null &} err]} {
        show_error [mc "The browser could not be started."] $err
    }
}

# Something went wrong: a message the user understands, below it the
# details (e.g. the error message of curl)
proc update::show_error {message details} {
    tk_messageBox -parent . -icon warning -title [mc "Check for updates"] \
        -message $message -detail $details
}
