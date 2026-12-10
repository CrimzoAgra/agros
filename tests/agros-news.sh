#!/usr/bin/env bash
# agros-news (Settings' Updates page's "What's new"): the changes newer than the release installed (agros-system's
# r<commits>), newest first, from the first of the [agros] repo's servers whose agros-news has a good signature by
# AgrOS's key; one unsigned or signed by another key passed over; none to be had, or nothing newer: nothing, exit 1.
# The servers a stand-in curl serves from $t/site/<n>; keys of the test's own
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export GNUPGHOME=$t/gnupg
mkdir -m700 "$GNUPGHOME"
for k in agros other; do
    gpg --batch --quiet --passphrase '' --quick-gen-key "$k <$k@agros.invalid>" default sign never >/dev/null 2>&1
done
gpg --batch --export 'agros@agros.invalid' >"$t/agros.gpg"
mkdir -p "$t/site/1" "$t/site/2"
printf '%s\n' $'r1250\tNewest fix' $'r1248\tA new setting' $'r1240\tThe installed one' $'r1239\tOlder' >"$t/news"
stub pacman '[[ "$*" == "-Q agros-system" ]] && echo "agros-system ${HAVE:-r1240.abc1234-1}"'
stub pacman-conf '[[ "$*" == *"--repo agros Server" ]] && printf "%s\n" https://one https://two'
# (curl ... -o <file> <url>?t=<stamp>: the file from the site's folder of that server)
stub curl 'while (($#)); do case $1 in -o) o=$2; shift 2 ;; -*) shift ;; *) u=$1; shift ;; esac; done
u=${u%%\?*}; s=${u#https://}; s=${s%%/*}; [[ $s == one ]] && d=1 || d=2
cp "'"$t"'/site/$d/${u##*/}" "$o" 2>/dev/null'
news() { env AGROS_NEWS_KEYRING="$t/agros.gpg" PATH="$t/bin:$PATH" "$here/.local/bin/agros-news"; }
put() { cp "$t/news" "$t/site/$1/agros-news" && gpg --batch --yes --quiet --local-user "$2@agros.invalid" --detach-sign -o "$t/site/$1/agros-news.sig" "$t/site/$1/agros-news"; }

# The first server's signed by another key: passed over, the second's taken
put 1 other
put 2 agros
out=$(news) || fail "no news from the second server: $out"
[[ $out == $'Newest fix\nA new setting' ]] || fail "not what's newer than the installed release, newest first: $out"
# Changed after its signing (a mirror, a network in between): passed over too, nothing left
echo $'r1260\tInjected' >>"$t/site/2/agros-news"
out=$(news) && fail "news taken with a signature that doesn't match: $out"
[[ -z $out ]] || fail "printed without a good signature: $out"
# Nothing newer than the installed release: nothing, exit 1
put 1 agros
HAVE=r1250.abc-1 news >/dev/null && fail "news said with nothing newer"
# Offline: nothing
rm -rf "$t/site/1"/* "$t/site/2"/*
news >/dev/null && fail "news said with no server answering"
echo "ok agros-news"
