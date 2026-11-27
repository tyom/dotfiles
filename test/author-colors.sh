#!/bin/bash

# gb and gl colour commit authors once a repo has more than a few of them, and
# both must land on the same colour for the same name.

set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() { echo " ✖ $1"; exit 1; }

mkdir -p "$TMP/bin"
printf '#!/bin/bash\ncat\n' >"$TMP/bin/less"
chmod +x "$TMP/bin/less"

commit() { # repo, author, message, email if the name is not to make one
  echo "$3" >>"$1/file"
  git -C "$1" add file
  git -C "$1" -c user.name="$2" -c user.email="${4:-${2// /.}@example.com}" \
    commit -qm "$3" --no-gpg-sign
}

run() { # repo, command, args...
  local repo=$1 cmd=$2
  shift 2
  (cd "$repo" && PATH="$TMP/bin:/usr/bin:/bin" "$ROOT/home/bin/$cmd" "$@")
}

# The colour code right before a name, empty when the name is not coloured.
# All bash, so a name holding a backslash or a bracket stays a plain string
color_of() { # output, name
  local before=${1%%"$2"*}
  before=${before##*$'\033['}
  # A plain name is not a failure, so the caller keeps its exit status
  [[ "$before" == 38\;5\;*m ]] || return 0
  printf '%s' "${before%m}"
}

# One author per colour on the trunk, plus one who commits before all of them
# and so is last in line when the colours are handed out, plus one that only
# ever exists on an orphan branch and never reaches the sample at all. The
# last two have to come out plain
crowd="$TMP/crowd"
git init -q -b main "$crowd"
# As many people as the palette has colours, so a palette too short to give
# them one each leaves someone plain here rather than on a busy repo
palette_size=24
# A backslash is what awk reads an escape sequence out of, so gl has to carry
# this name to its colour by a route that does not. A tab is what the colours
# are written out with, so a name holding one has to survive the round trip
authors=('José Ñuñez' 'Back\bslash' $'Tab\tAuthor')
while ((${#authors[@]} < palette_size)); do
  # Zero padded so no name is a prefix of another and the grep below cannot
  # read one author colour off another author line
  printf -v name 'Dev %02d' "${#authors[@]}"
  authors+=("$name")
done
# Commits first, so every colour is spoken for by the time it asks
overflow='Early Bird'
branch=0
for author in "$overflow" "${authors[@]}"; do
  commit "$crowd" "$author" "work by $author"
  # gb lists branches, so each author needs one for their name to show up.
  # Numbered, because a name is not always a legal ref
  git -C "$crowd" branch "author-$((branch++))"
done
git -C "$crowd" switch -q --orphan stale
commit "$crowd" 'Zoe Orphan' 'stale work'
git -C "$crowd" switch -q main

gb_out=$(run "$crowd" gb)
gl_out=$(run "$crowd" gl --all)

seen=""
for author in "${authors[@]}"; do
  gb_color=$(color_of "$gb_out" "$author")
  gl_color=$(color_of "$gl_out" "$author")
  [[ -n "$gb_color" ]] || fail "gb leaves $author uncoloured"
  [[ "$gb_color" == "$gl_color" ]] ||
    fail "gb and gl disagree on $author: $gb_color vs $gl_color"
  # The colour has to close again, or it bleeds into the subject
  [[ "$gl_out" == *"$gl_color"m"$author"$'\033[37m'* ]] ||
    fail "gl leaves $author's colour open"
  [[ "$seen" != *"[$gb_color]"* ]] ||
    fail "$author shares a colour with another"
  seen="${seen}[$gb_color]"
done

# No colour left, and no place in the list at all: both stay the plain white
for author in "$overflow" 'Zoe Orphan'; do
  [[ "$gb_out" == *$'\033[37m'"$author"* ]] || fail "gb colours $author"
  [[ "$gl_out" == *$'\033[37m'"$author"* ]] || fail "gl colours $author"
done

# macOS ships bash 3.2 and these dotfiles do not install another, so gb has to
# hold to it. An associative array or a mapfile would die here. Compare one
# colour, not the whole output: the relative dates move between two runs
old_bash=$(cd "$crowd" && PATH="$TMP/bin:/usr/bin:/bin" /bin/bash "$ROOT/home/bin/gb")
[[ "$(color_of "$old_bash" "${authors[0]}")" == "$(color_of "$gb_out" "${authors[0]}")" ]] ||
  fail 'gb needs a bash newer than the one macOS ships'

# Someone gets used to a colour on a branch they live on, so a new name must
# not move it. That is what the store in .git is for: work the colours out
# afresh on every run and the newcomer walks in ahead of half of them
before=$(color_of "$gb_out" "${authors[0]}")
commit "$crowd" 'Newcomer Late' 'work by a name nobody has seen'
commit "$crowd" 'Newcomer Late' 'and more of it'
[[ "$(color_of "$(run "$crowd" gb)" "${authors[0]}")" == "$before" ]] ||
  fail 'a new author moved an existing colour'

# A colour is not held for ever by someone who has gone. Hand every one of
# them to a name this repo has never heard of, and the people who are actually
# here have to get them back
store=$crowd/.git/author-colors
for ((i = 0; i < palette_size; i++)); do printf '%s\tGhost %s\n' "$i" "$i"; done >"$store"
# The newest name is first in line, so it is the one to look for
[[ -n "$(color_of "$(run "$crowd" gb)" 'Newcomer Late')" ]] ||
  fail 'a colour never came back from an author who has gone'
grep -q Ghost "$store" && fail 'the departed are still holding colours'

# Below the threshold the author stays the plain white it has always been
solo="$TMP/solo"
git init -q -b main "$solo"
commit "$solo" 'Ada Lovelace' 'solo work'

white=$'\033[37mAda Lovelace'
[[ "$(run "$solo" gb)" == *"$white"* ]] || fail 'gb colours a solo repo'
[[ "$(run "$solo" gl)" == *"$white"* ]] || fail 'gl colours a solo repo'

# GitHub signs a merge with the profile name, the laptop signs with whatever
# user.name holds, and both are one person. A shared email says so without any
# setup. Each commit keeps the name it was made with, and the two share a colour
pairs="$TMP/pairs"
git init -q -b main "$pairs"
# Three more people, enough for colours, and a branch at the commit before
# them: gb only shows branch tips, so that is where it sees the second name
strangers() { # repo
  local other
  for other in 'Dev A' 'Dev B' 'Dev C'; do commit "$1" "$other" "work by $other"; done
  git -C "$1" branch merge-tip HEAD~3
}
# Both names in gl, the same colour on each, and gb agreeing on the second
same_person() { # repo, name, other name
  local gl_out gb_out color
  gl_out=$(run "$1" gl 2>/dev/null)
  gb_out=$(run "$1" gb 2>/dev/null)
  color=$(color_of "$gl_out" "$2")
  [[ -n "$color" ]] || fail "gl leaves $2 uncoloured"
  [[ "$(color_of "$gl_out" "$3")" == "$color" ]] ||
    fail "gl gives $2 and $3 different colours"
  [[ "$(color_of "$gb_out" "$3")" == "$color" ]] ||
    fail "gb and gl disagree on the colour $2 and $3 share"
  [[ "$(color_of "$gl_out" 'Dev A')" != "$color" ]] ||
    fail "$2 shares a colour with a stranger"
}
commit "$pairs" 'sam' 'local work' 'sam@example.com'
commit "$pairs" 'sam' 'more local work' 'sam@example.com'
commit "$pairs" 'Samantha Carter' 'Merge pull request' 'sam@example.com'
strangers "$pairs"
same_person "$pairs" 'sam' 'Samantha Carter'

# A company GitHub that insists on the passport name, under an email the laptop
# never uses: nothing in the commits joins the two, so an edit has to. The
# store is the place: the same number, the same colour
pairs="$TMP/manual"
git init -q -b main "$pairs"
commit "$pairs" 'nick' 'local work' 'nick@laptop.example'
commit "$pairs" 'Nicholas' 'first day' 'nick@laptop.example'
commit "$pairs" 'N. Passport' 'Merge pull request' '7+np@ghe.example'
strangers "$pairs"
store=$pairs/.git/author-colors
renumber() { # name, number
  awk -F'\t' -v name="$1" -v slot="$2" '$2 == name { $1 = slot } { print $1 "\t" $2 }' \
    "$store" >"$store.edit" && mv "$store.edit" "$store"
}
slot_of() { awk -F'\t' -v name="$1" '$2 == name { print $1 }' "$store"; }
run "$pairs" gl >/dev/null
[[ "$(slot_of 'N. Passport')" != "$(slot_of 'nick')" ]] ||
  fail 'names that share nothing start out on one colour'
renumber 'N. Passport' "$(slot_of 'nick')"
same_person "$pairs" 'nick' 'N. Passport'

# The other way round: the script put two names on one colour because they
# share an email, and they are two people at one desk. Part them, and they
# stay parted through a run that has a new name to write down
[[ "$(slot_of 'Nicholas')" == "$(slot_of 'nick')" ]] ||
  fail 'two names on one email start out on different colours'
renumber 'Nicholas' 20
commit "$pairs" 'Dev D' 'a name the store has not seen'
gl_out=$(run "$pairs" gl 2>/dev/null)
[[ -n "$(slot_of 'Dev D')" ]] || fail 'the store was not written again'
[[ "$(slot_of 'Nicholas')" == 20 ]] || fail 'a number changed by hand was changed back'
[[ "$(color_of "$gl_out" 'Nicholas')" != "$(color_of "$gl_out" 'nick')" ]] ||
  fail 'two names parted by hand are back on one colour'

# An editor that turns the tab into spaces must not cost the edit: the line
# still counts, and the name stays on the number it was given
grep -v 'N. Passport' "$store" >"$store.edit"
echo "$(slot_of 'nick')   N. Passport" >>"$store.edit"
mv "$store.edit" "$store"
same_person "$pairs" 'nick' 'N. Passport'

# A line that cannot be read is not thrown away with no word: it stays in the
# file, gl says there is one, and the view shows which
echo '99 Number Too Big' >>"$store"
echo 'no number here' >>"$store"
[[ "$(run "$pairs" gl 2>&1)" == *'2 lines in .git/author-colors cannot be read'* ]] ||
  fail 'gl says nothing about lines it cannot read'
view=$(run "$pairs" git-author-colors)
[[ "$view" == *$'cannot be read, so they do nothing:\n  99 Number Too Big\n  no number here'* ]] ||
  fail 'the view does not show the lines that cannot be read'
commit "$pairs" 'Dev E' 'another name for the store to write down'
run "$pairs" gl >/dev/null 2>&1
[[ -n "$(slot_of 'Dev E')" ]] || fail 'the store was not written again'
grep -q '^99 Number Too Big$' "$store" || fail 'a line that cannot be read was dropped'

# Run by hand the helper says who is grouped with whom: every name, its email
# and its commits, one block a person, and the file to edit
view=$(run "$TMP/pairs" git-author-colors)
[[ "$view" == *$'● Samantha Carter <sam@example.com>  1\n  sam <sam@example.com>              2\n'* ]] ||
  fail "the view does not show one person's names together: $view"
[[ "$view" == *"Colours are kept in .git/author-colors"* ]] ||
  fail 'the view does not say which file to edit'

# Nothing in the commits proves a laptop email and a GitHub noreply address
# are one person, but the same user part on both is worth a word. gl and gb
# say so in one line, the view says who and what to write, and the word stops
# once the two are joined
pairs="$TMP/hint"
git init -q -b main "$pairs"
commit "$pairs" 'robin' 'local work' 'robin@laptop.example'
commit "$pairs" 'Robin Hale' 'Merge pull request' '9+robin@users.noreply.github.com'
strangers "$pairs"
hint='2 authors may be the same person'
[[ "$(run "$pairs" gl 2>&1)" == *"$hint"* ]] || fail 'gl does not hint at a likely pair'
[[ "$(run "$pairs" gb 2>&1)" == *"$hint"* ]] || fail 'gb does not hint at a likely pair'
# The hint is for a person, so a pipe reading stdout must not see it
[[ "$(run "$pairs" gl 2>/dev/null)" != *"$hint"* ]] || fail 'the hint is on stdout'
store=$pairs/.git/author-colors
# Latest first: the three others hold 0 to 2, the merge 3 and the laptop 4
join=$'  3\tRobin Hale\n  3\trobin'
[[ "$(run "$pairs" git-author-colors)" == *"give them one number in that file:"$'\n'"$join"* ]] ||
  fail 'the view does not give the lines that join a likely pair'
renumber 'robin' 3
[[ "$(run "$pairs" gl 2>&1)" != *"$hint"* ]] || fail 'gl still hints at a pair that was joined'
same_person "$pairs" 'robin' 'Robin Hale'

# Two strangers who both commit as me@ get the same word, and a comment
# naming one of the emails is how to say they are not one person. The
# comment has to outlive the next time the store is written
renumber 'robin' 4
echo '# not the same person: <robin@laptop.example>' >>"$store"
[[ "$(run "$pairs" gl 2>&1)$(run "$pairs" gb 2>&1)" != *"$hint"* ]] ||
  fail 'a pair marked as different people is still hinted at'
commit "$pairs" 'Dev D' 'a name the store has not seen'
run "$pairs" gl >/dev/null 2>&1
[[ -n "$(slot_of 'Dev D')" ]] || fail 'the store was not written again'
grep -q '^# not the same person' "$store" || fail 'a comment was lost when the store was written'

# And no word at all where nobody looks alike
[[ "$(run "$crowd" gl 2>&1)$(run "$crowd" gb 2>&1)" != *'may be the same person'* ]] ||
  fail 'a hint where no two authors look alike'

# gb lists every branch and gl takes --all, so a name can be on screen without
# being in the commits behind HEAD. The colour it was given on its own branch
# has to hold when seen from another
git -C "$pairs" switch -q -c side
commit "$pairs" 'Side Only' 'work nobody merged'
side=$(color_of "$(run "$pairs" gb)" 'Side Only')
[[ -n "$side" ]] || fail 'gb leaves an author on the current branch uncoloured'
git -C "$pairs" switch -q main
[[ "$(color_of "$(run "$pairs" gb)" 'Side Only')" == "$side" ]] ||
  fail 'an author lost their colour when seen from another branch'

# The hint is there to improve the colours, so a repo too small to have any
# stays quiet however alike two of its names look
pairs="$TMP/small"
git init -q -b main "$pairs"
commit "$pairs" 'robin' 'local work' 'robin@laptop.example'
commit "$pairs" 'Robin Hale' 'Merge pull request' '9+robin@users.noreply.github.com'
[[ "$(run "$pairs" gl 2>&1)$(run "$pairs" gb 2>&1)" != *'may be the same person'* ]] ||
  fail 'a hint in a repo with no author colours'

echo ' ✔ gb and gl give each author the same colour once a repo has a crowd'
