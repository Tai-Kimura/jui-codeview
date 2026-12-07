#!/bin/zsh
# Checks build.sh's choice of signature (README: the signing certificate) with made-up find-identity outputs given in
# SIGN_IDENTITIES (-v) and SIGN_IDENTITIES_ALL (without -v): `./build.sh sign-check` only prints the line (no build, no
# signing, the keychain is not asked). Last, one build in this checkout with a certificate that is not there: codesign
# only looks it up (reads), fails, and the app is signed ad-hoc with the "failed" line.
#   tools/check-build-sign.sh   → BUILD SIGN CHECK OK <n> | BUILD SIGN CHECK FAIL: <case>
set -e
HERE=${0:A:h}
H1=0123456789ABCDEF0123456789ABCDEF01234567
H2=89ABCDEF0123456789ABCDEF0123456789ABCDEF
NAME=$(awk -F'"' '/^SIGN_NAME=/ { print $2; exit }' $HERE/../build.sh)
ADHOC="signed ad-hoc (no code signing certificate \"$NAME\" in the keychain; README: the signing certificate)"
n=0
check() {   # <case> <find-identity -v output> <expected line> [<output without -v>, default the -v one]
  local got
  got=$(SIGN_IDENTITIES=$2 SIGN_IDENTITIES_ALL=${4-$2} $HERE/../build.sh sign-check)
  [[ $got == "$3" ]] || { print -r -- "BUILD SIGN CHECK FAIL: $1: expected '$3' got '$got'"; exit 1 }
  n=$((n + 1))
}
check found "  1) $H1 \"$NAME\"
     1 valid identities found" "signed with \"$NAME\" ($H1)"
check second "  1) $H2 \"Apple Development: someone (TEAM)\"
  2) $H1 \"$NAME\"
     2 valid identities found" "signed with \"$NAME\" ($H1)"
check twice "  1) $H1 \"$NAME\"
  2) $H2 \"$NAME\"
     2 valid identities found" "signed with \"$NAME\" ($H1)"
check longer-name "  1) $H1 \"$NAME 2\"
     1 valid identities found" "$ADHOC"
check none "     0 valid identities found" "$ADHOC"
check empty "" "$ADHOC"
check not-valid "     0 valid identities found" "signed ad-hoc (certificate \"$NAME\" is in the keychain but not valid for code signing; README: the signing certificate)" "  1) $H1 \"$NAME\" (CSSMERR_TP_NOT_TRUSTED)
     1 identities found"
check other-not-valid "     0 valid identities found" "$ADHOC" "  1) $H1 \"$NAME 2\" (CSSMERR_TP_NOT_TRUSTED)
     1 identities found"
# a build whose signing with the certificate fails (no such certificate): ad-hoc, the "failed" line, never a stop
GONE=FEDCBA9876543210FEDCBA9876543210FEDCBA98
out=$(SIGN_IDENTITIES="  1) $GONE \"$NAME\"
     1 valid identities found" SIGN_IDENTITIES_ALL="" $HERE/../build.sh 2>&1) || { print -r -- "BUILD SIGN CHECK FAIL: sign-fails: the build stopped: ${${(f)out}[-1]}"; exit 1 }
line=$(print -r -- "$out" | grep '^signed ')
[[ $line == "signed ad-hoc (signing with \"$NAME\" failed: "*"$GONE"*"; README: the signing certificate)" ]]   # codesign's first line names it || { print -r -- "BUILD SIGN CHECK FAIL: sign-fails: line '$line'"; exit 1 }
codesign -dv $HERE/../build/CodeView.app 2>&1 | grep -qx 'Signature=adhoc' || { print -r -- "BUILD SIGN CHECK FAIL: sign-fails: not ad-hoc"; exit 1 }
n=$((n + 1))
echo "BUILD SIGN CHECK OK $n"
