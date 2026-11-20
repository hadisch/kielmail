# KielMail - translations with msgcat (DESIGN.md, section 10)
#
# The original language in the code is English. Every visible text is
# written as [mc "..."]. Translations live in msgs/<language>.msg.
# If a translation is missing, the English text is shown.
#
# Usage:
#   i18n::init <msgs-dir>     ;# once at start, before any [mc ...]

package require msgcat
namespace import msgcat::mc          ;# so all code can simply write [mc ...]

namespace eval i18n {}

# Load the translations. msgcat picks the language from the environment
# (LC_ALL, LC_MESSAGES, LANG) by itself.
proc i18n::init {msgsdir} {
    # mcload stores the texts in the namespace it is called from.
    # Load them into the global namespace, so that [mc] finds them
    # from every module (msgcat falls back to the parent namespaces).
    namespace eval :: [list msgcat::mcload $msgsdir]
}
