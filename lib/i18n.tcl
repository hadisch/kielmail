# KielMail - translations with msgcat (DESIGN.md, section 10)
#
# The original language in the code is English. Every visible text is
# written as [mc "..."]. Translations live in msgs/<language>.msg.
# If a translation is missing, the English text is shown.
#
# Usage:
#   i18n::init <msgs-dir> ?language?   ;# once at start, before any [mc ...]

package require msgcat
namespace import msgcat::mc          ;# so all code can simply write [mc ...]

namespace eval i18n {}

# Load the translations. Without a language, msgcat picks it from the
# environment (LC_ALL, LC_MESSAGES, LANG) by itself. A language from the
# settings file (e.g. "de" or "en") overrides this.
proc i18n::init {msgsdir {language ""}} {
    if {$language ne ""} {
        # A wrong value, typed by hand into the file (e.g. "de/x"), must not
        # keep KielMail from starting: then the language of the system counts
        catch {msgcat::mclocale $language}
    }
    # mcload stores the texts in the namespace it is called from.
    # Load them into the global namespace, so that [mc] finds them
    # from every module (msgcat falls back to the parent namespaces).
    namespace eval :: [list msgcat::mcload $msgsdir]
}

# Add a menu entry with a translated label. The underlined letter is
# marked with "&" in the text, so every translation can choose its own
# letter (DESIGN.md, section 10):
#   i18n::menu_add .mb.file command "&Quit" -command exit
#   -> German: "&Beenden", B is underlined
proc i18n::menu_add {menu type text args} {
    set text [mc $text]
    set underline [string first & $text]     ;# -1 = nothing underlined
    set label [string map {& ""} $text]
    $menu add $type -label $label -underline $underline {*}$args
}
