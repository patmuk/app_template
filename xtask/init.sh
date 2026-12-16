#!/usr/bin/env bash
# Turns a copy of the template into an app's repository, once: the app's
# name in place of the placeholder, Amboss and the general rules where they
# are, the app's licence, the shells it does not take, the
# template's own plan and this script removed.
#
#   xtask/init.sh            # asks
#   xtask/init.sh --name tally_board --author "Ada Example" \
#       --amboss ../amboss --rules ../llm_rules --licence MIT
#
#   --name          the crates' and the repository's name: lower case, digits, _
#   --display-name  the app's name in Xcode and Swift (default: from --name)
#   --bundle-id     the id the stores know the app by (default: app.<name>)
#   --author        the copyright holder and the manifest's author
#   --amboss        the folder of the Amboss checkout, or `github`
#   --rules         the folder of the llm_rules checkout, or `github`
#   --licence       an SPDX id; the text is written for MIT only
#   --shells        the shells the app keeps, of swift_ui,kotlin,flutter
#                   (default: all; the CLI always stays)
#
# It starts no repository and makes no commit. Needs bash, perl, find.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
amboss_url="https://github.com/dr-mukherjees-smithery/amboss"
rules_url="https://github.com/patmuk/llm_rules"

name="" display="" bundle="" author="" amboss="" rules="" licence="" shells=""

refuse() {
    echo "init: $1" >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help)
            sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'
            exit 0
            ;;
    esac
    [ $# -ge 2 ] || refuse "$1 needs a value"
    case "$1" in
        --name) name="$2" ;;
        --display-name) display="$2" ;;
        --bundle-id) bundle="$2" ;;
        --author) author="$2" ;;
        --amboss) amboss="$2" ;;
        --rules) rules="$2" ;;
        --licence | --license) licence="$2" ;;
        --shells)
            [ -n "$2" ] || refuse "no shell is chosen (--shells): the app keeps at least one"
            shells="$2"
            ;;
        *) refuse "unknown option $1 (the options: the head of xtask/init.sh)" ;;
    esac
    shift 2
done

# ask <variable> <question> [default]: an answer not given by its flag is
# asked for; without a terminal it takes its default or is an error.
ask() {
    local variable="$1" question="$2" default="${3:-}" answer=""
    [ -z "${!variable}" ] || return 0
    if [ -t 0 ]; then
        read -r -p "$question${default:+ [$default]}: " answer
    fi
    answer="${answer:-$default}"
    [ -n "$answer" ] || refuse "no answer to: $question (give it by its flag)"
    printf -v "$variable" '%s' "$answer"
}

# tally_board → TallyBoard
camel_case() {
    local word out=""
    local IFS=_
    for word in $1; do
        out="$out$(printf '%s' "${word:0:1}" | tr '[:lower:]' '[:upper:]')${word:1}"
    done
    printf '%s' "$out"
}

ask name "The app's name for crates and files (lower case, digits, _)"
[[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] \
    || refuse "'$name' is no crate name: a lower-case letter, then lower-case letters, digits or _"
# Rust's keywords, strict and reserved: cargo takes none as a package name.
rust_keywords=" abstract as async await become box break const continue crate do dyn else enum
    extern false final fn for gen if impl in let loop macro match mod move mut override priv pub
    ref return self static struct super trait true try type typeof unsafe unsized use virtual
    where while yield "
[[ "${rust_keywords//[[:space:]]/ }" != *" $name "* ]] \
    || refuse "'$name' is a Rust keyword: cargo takes none as a package name"
ask display "The app's name in Xcode and Swift" "$(camel_case "$name")"
[[ "$display" =~ ^[A-Z][A-Za-z0-9]*$ ]] \
    || refuse "'$display' is no Swift module name: an upper-case letter, then letters or digits"
ask bundle "The bundle id" "app.${name//_/}"
# What both stores take: Apple allows letters, digits and -, Android
# letters, digits and _, each part starting with a letter.
[[ "$bundle" =~ ^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+$ ]] \
    || refuse "'$bundle' is no bundle id for both stores: parts of letters and digits, each starting with a letter, joined by dots"
# The bundle id is the Kotlin package and the Android namespace, whose
# BuildConfig is Java: no part may be a hard keyword of either.
package_keywords=" abstract as assert boolean break byte case catch char class const continue
    default do double else enum extends false final finally float for fun goto if implements
    import in instanceof int interface is long native new null object package private protected
    public return short static strictfp super switch synchronized this throw throws transient
    true try typealias typeof val var void volatile when while "
IFS=. read -r -a bundle_parts <<<"$bundle"
for part in "${bundle_parts[@]}"; do
    [[ "${package_keywords//[[:space:]]/ }" != *" $part "* ]] \
        || refuse "'$bundle' holds '$part', a Kotlin or Java keyword: the Android package takes none"
done
ask author "The author (the copyright holder)"
[[ "$author" != *[\"\\]* ]] || refuse "the author's name holds a quote or a backslash"
ask amboss "The folder of the Amboss checkout, or 'github'" "../amboss"
ask rules "The folder of the llm_rules checkout, or 'github'" "../llm_rules"
ask licence "The app's licence, an SPDX id" "MIT"
[[ "$licence" =~ ^[A-Za-z0-9.+-]+$ ]] || refuse "'$licence' is no SPDX id"
every_shell="swift_ui kotlin flutter"
# The default: every shell that is here; one may have been removed before.
here=""
for shell in $every_shell; do
    if [ -d "$root/shells/shell_$shell" ]; then here="$here${here:+,}$shell"; fi
done
ask shells "The shells the app keeps" "$here"
read -r -a chosen <<<"$(printf '%s' "$shells" | tr -s ',[:space:]' ' ')"
[ ${#chosen[@]} -gt 0 ] || refuse "no shell is chosen (--shells): the app keeps at least one"
kept=" ${chosen[*]} "
for shell in "${chosen[@]}"; do
    [[ " $every_shell " == *" $shell "* ]] || refuse "'$shell' is no shell: one of ${every_shell// /, }"
    [ -d "$root/shells/shell_$shell" ] || refuse "there is no shell_$shell here (it was removed before)"
done
# checkout <variable> <a file it must hold>: `github`, or a folder — a
# leading ~ is the home folder; a folder that is not there yet is taken
# with a warning, the checkout may follow.
checkout() {
    local variable="$1" marker="$2" path="${!1%/}"
    if [ "$path" != github ]; then
        case "$path" in "~"*) path="$HOME${path#\~}" ;; esac
        [[ "$path" != *[\"\\[:space:]]* ]] \
            || refuse "'$path' holds a space, a quote or a backslash: cargo and the rules' import take none"
        local from="$path"
        case "$path" in /*) ;; *) from="$root/$path" ;; esac
        [ -e "$from/$marker" ] || echo "init: warning: $from holds no $marker yet" >&2
    fi
    printf -v "$variable" '%s' "$path"
}
checkout amboss Cargo.toml
checkout rules LLM_RULES.md

[ -f "$root/Cargo.toml" ] && grep -q 'app_id = "app.myapp"' "$root/Cargo.toml" \
    || refuse "$root is no fresh copy of the template (init ran here before?)"

# replace <from> <to> <file>…: every occurrence, as plain text.
replace() {
    local from="$1" to="$2"
    shift 2
    FROM="$from" TO="$to" perl -pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "$@"
}

cd "$root"

# The shells the app does not take; those a run that failed below removed
# are gone already.
for shell in $every_shell; do
    if [[ "$kept" != *" $shell "* ]] && [ -d "shells/shell_$shell" ]; then
        bash xtask/remove_shell.sh "$shell"
    fi
done

# amboss_from <git|path>: the lines of Cargo.toml that take Amboss from
# there are in use, the others are commented out.
amboss_from() {
    FROM="$1" perl -pi -e 'next unless /^(?:# )?amboss\w* = \{/; s/^# //; s/^/# / unless / $ENV{FROM} = /' Cargo.toml
}

# Amboss and the rules, where they are.
if [ "$amboss" = github ]; then
    amboss_from git
    replace "The \`path\` lines are in use" "The \`git\` lines are in use" Cargo.toml
    replace "the sibling checkout \`../amboss\`" "$amboss_url" LLM/LLM_REPO_MAP.md
    replace "\`../amboss/" "\`$amboss_url/blob/main/" LLM/LLM_REPO_MAP.md
    replace "@../amboss/LLM_AMBOSS_APP_RULES.md" \
        "No checkout is imported: read LLM_AMBOSS_APP_RULES.md of $amboss_url in full before any work." AGENTS.md
    replace "(imported below); they are mandatory, as" "(read online, see below); they are mandatory, as" AGENTS.md
else
    amboss_from path
    replace "../amboss" "$amboss" Cargo.toml LLM/LLM_REPO_MAP.md AGENTS.md
fi
if [ "$rules" = github ]; then
    replace "@../llm_rules/LLM_RULES.md" \
        "No checkout is imported: read LLM_RULES.md of $rules_url in full before any work." AGENTS.md
    replace "../llm_rules/LLM_RULES.md" "$rules_url (LLM_RULES.md)" AGENTS.md
    replace "(imported below)" "(read online, see below)" AGENTS.md
    perl -0pi -e 's/If the directory is missing.*?local version\.\n\n//s' AGENTS.md
else
    replace "../llm_rules" "$rules" AGENTS.md
fi

# The licence.
replace 'license = "MIT"' "license = \"$licence\"" Cargo.toml
rm -f LICENSE
if [ "$licence" = MIT ]; then
    cat >LICENSE <<LICENCE
MIT License

Copyright (c) $(date +%Y) $author

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
LICENCE
fi

# The name: in the files' text, then in the files' and folders' names
# (deepest first, so a renamed folder does not move what is still to do).
replace 'authors = ["MyApp authors"]' "authors = [\"$author\"]" Cargo.toml
text_files=()
while IFS= read -r -d '' file; do
    if grep -Iq -e myapp -e MyApp "$file"; then text_files+=("$file"); fi
done < <(find . \( -name .git -o -name .jj -o -name target -o -name .direnv \) -prune \
    -o -type f ! -path ./xtask/init.sh -print0)
# One pass: a name that holds the placeholder itself is not replaced twice.
if [ ${#text_files[@]} -gt 0 ]; then
    BUNDLE="$bundle" DISPLAY_NAME="$display" NAME="$name" perl -pi -e \
        's/(app\.myapp|MyApp|myapp)/$1 eq "app.myapp" ? $ENV{BUNDLE} : $1 eq "MyApp" ? $ENV{DISPLAY_NAME} : $ENV{NAME}/ge' \
        "${text_files[@]}"
fi
while IFS= read -r -d '' path; do
    base="$(basename "$path")"
    base="${base//MyApp/$display}"
    mv "$path" "$(dirname "$path")/${base//myapp/$name}"
done < <(find . -depth \( -name '*myapp*' -o -name '*MyApp*' \) \
    ! -path './.git/*' ! -path './.jj/*' ! -path './target/*' ! -path './.direnv/*' -print0)


# What is the template's own goes last: a run that fails before here can
# be run again.
rm -rf xtask/tests plan
perl -0pi -e 's/\n# >>> init.*?# <<< init\n//s' justfile
for folder in todos/todos_for_mvp todos/todos_for_prod todos/todos_tech_debt \
    todos/future_extension_ideas done design_decisions; do
    mkdir -p "plan/$folder"
    : >"plan/$folder/.gitkeep"
done
cat >todo.md <<'TODO'
# Todo

The index: one line per open todo; the linked doc is the source of
truth.

## blocked

## to be tested

## startable
TODO
cat >README.md <<README
# $display

<What the app is, in a paragraph.>

## How it is built

On [Amboss]($amboss_url): the logic once, in pure Rust; thin shells per
platform. The layout: \`LLM/LLM_REPO_MAP.md\`.

## Build and run

\`nix develop\` (or direnv) gives the toolchain; \`just\` lists the recipes.

## Licence

$licence.
README

rm -f xtask/init.sh

cat <<DONE
$display is set up in $root.

Next:
  - start its history: jj git init --colocate (a copy must not keep the template's)
  - take a look at the sample app (a todo list, in every shell: \`just\` lists the
    recipes), then replace it with your app or clean it up with \`just remove-sample\`
  - README.md: what the app is
  - Cargo.toml: the version, the keywords
DONE
if [ "$licence" != MIT ]; then
    echo "  - LICENSE: the text of $licence (init writes the MIT text only)"
fi
