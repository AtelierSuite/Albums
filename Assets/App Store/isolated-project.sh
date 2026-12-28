#!/bin/zsh
set -euo pipefail
base=${0:A:h}/../..
[[ -n ${DERIVED_DATA:-} && $DERIVED_DATA == /* && ${DERIVED_DATA:A} != / &&
    ${DERIVED_DATA:A} != ${base:A} && ${DERIVED_DATA:A} != ${base:A}/* ]] || exit 2
copy=$(mktemp -d "$DERIVED_DATA/Sources.XXXXXX")
cd "$base"
rsync -a --exclude xcuserdata --exclude .DS_Store PicMate.xcodeproj Engine App Mac Shared Importer Photostand \
    'Save to Last Used' 'Save to Photos' PicMateUITests "$copy/"
cd "$copy"
files=( **/*.swift(.) )
(( ${#files} > 0 )) || exit 1
/usr/bin/perl -pi -e 's/group\.com\.tsubuzaki\.IllustMate/com.tsubuzaki.AtelierScreenshots.Albums/g' "${files[@]}"
if grep -Fl 'group.com.tsubuzaki.IllustMate' "${files[@]}" >&2; then exit 1; fi
print -r -- "$copy/PicMate.xcodeproj"
