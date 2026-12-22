#!/usr/bin/env bash
# test: update (run via ./test.bash)
source ./test/common.sh

echo "# update"
UB=$T/ubin; mkdir -p "$UB"
RC=$T/rc; : > "$RC"
# git case: PATH entry is a symlink into a clone; a newer commit sits on origin
# (origin dir path matches the casperdcl/shtory remote pattern, so no off-origin warning)
git init -q -b main "$T/casperdcl/shtory"
git -C "$T/casperdcl/shtory" -c commit.gpgsign=false -c user.email=t -c user.name=t commit -qm c1 --allow-empty
git clone -q "$T/casperdcl/shtory" "$T/clone"
git -C "$T/casperdcl/shtory" -c commit.gpgsign=false -c user.email=t -c user.name=t commit -qm c2 --allow-empty
# stand-in for the updated binary on disk: installs with the new code
cp "$B" "$T/clone/shtory"
chmod +x "$T/clone/shtory"
ln -s "$T/clone/shtory" "$UB/shtory"
PATH="$UB:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update.out" 2>&1
assert_rc "git pull runs" 0 $?
assert_eq "clone fast-forwarded" 2 "$(git -C "$T/clone" rev-list --count HEAD)"
grep -q "block written" "$T/update.out" && ok "install re-run after update" || bad "install re-run after update"
PATH="$UB:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update2.out" 2>&1
assert_rc "no-op pull runs" 0 $?
grep -q "block written" "$T/update2.out" && bad "no install on no-op pull" || ok "no install on no-op pull"
grep -q "not casperdcl@main" "$T/update.out" && bad "no warn on casperdcl@main" || ok "no warn on casperdcl@main"
# off-main branch / off-remote: warns, still pulls
git -C "$T/clone" checkout -qb dev
PATH="$UB:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update3.out" 2>&1
assert_rc "update on dev branch (no upstream) rc 1" 1 $?
grep -q "not casperdcl@main" "$T/update3.out" && ok "warns off main" || bad "warns off main"
git -C "$T/clone" checkout -q main
git -C "$T/clone" remote set-url origin "$T/other"
PATH="$UB:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update3.out" 2>&1
assert_rc "update on off-remote (pull fails) rc 1" 1 $?
grep -q "not casperdcl@main" "$T/update3.out" && ok "warns off casperdcl remote" || bad "warns off casperdcl remote"
# curl case: PATH entry outside a git repo; fake curl records the invocation
# and (when $T/rewrite exists) rewrites the file as a download would
mkdir -p "$T/plain" "$T/fbin"
cp "$T/clone/shtory" "$T/plain/"
cat > "$T/fbin/curl" <<EOF
#!/bin/sh
echo "curl \$*"
[ -f "\$2" ] || : > "\$2"
[ -f $T/rewrite ] && cp "$B" "\$2" && printf "# updated\n" >> "\$2"
exit 0
EOF
chmod +x "$T/fbin/curl"
touch "$T/rewrite"
PATH="$T/plain:$T/fbin:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update.out" 2>&1
assert_rc "curl path runs" 0 $?
grep -q "^curl -fsSLo $T/plain/.tui-shtory\.[A-Za-z0-9]* https://raw.githubusercontent.com/casperdcl/shtory/main/tui-shtory$" "$T/update.out" \
  && grep -q "^curl -fsSLo $T/plain/.shtory\.[A-Za-z0-9]* https://raw.githubusercontent.com/casperdcl/shtory/main/shtory$" "$T/update.out" \
  && ok "curl downloads to temp files" || bad "curl downloads to temp files ($(grep '^curl' "$T/update.out" | tr '\n' ' '))"
grep -q "block written" "$T/update.out" && ok "install re-run after download" || bad "install re-run after download"
rm "$T/rewrite"
PATH="$T/plain:$T/fbin:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update2.out" 2>&1
assert_rc "no-op download runs" 0 $?
grep -q "block written" "$T/update2.out" && bad "no install on unchanged download" || ok "no install on unchanged download"
# relative symlink target (like ~/.local/bin/shtory -> ../../shtory/shtory); cwd is outside the bin dir
git init -q -b main "$T/casperdcl/shtory2"
git -C "$T/casperdcl/shtory2" -c commit.gpgsign=false -c user.email=t -c user.name=t commit -qm c1 --allow-empty
git clone -q "$T/casperdcl/shtory2" "$T/clone2"
git -C "$T/casperdcl/shtory2" -c commit.gpgsign=false -c user.email=t -c user.name=t commit -qm c2 --allow-empty
cp "$B" "$T/clone2/shtory"
chmod +x "$T/clone2/shtory"
mkdir -p "$T/rbin"
ln -s ../clone2/shtory "$T/rbin/shtory"
PATH="$T/rbin:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update.out" 2>&1
assert_rc "relative-symlink pull runs" 0 $?
assert_eq "relative-symlink clone fast-forwarded" 2 "$(git -C "$T/clone2" rev-list --count HEAD)"
grep -q "block written" "$T/update.out" && ok "install re-run after relative-symlink pull" || bad "install re-run after relative-symlink pull"
# no shtory on PATH
mkdir -p "$T/npbin"
for c in bash env grep tail cut; do ln -s "$(command -v $c)" "$T/npbin/"; done
PATH=$T/npbin "$B" update > "$T/update.out" 2>&1
assert_rc "no shtory on PATH rc 1" 1 $?
grep -q "no shtory on PATH" "$T/update.out"

# failing curl: rc 1, existing install untouched
cat > "$T/fbin/curl" <<'EOF'
#!/bin/sh
exit 22
EOF
chmod +x "$T/fbin/curl"
before=$(cksum < "$T/plain/shtory")
PATH="$T/plain:$T/fbin:$PATH" HOME=$T SHTORY_BASHRC=$RC "$B" update > "$T/update.out" 2>&1
assert_rc "curl failure rc 1" 1 $?
assert_eq "curl failure leaves install untouched" "$before" "$(cksum < "$T/plain/shtory")"
grep -q "download of tui-shtory failed" "$T/update.out" && ok "curl failure reported" || bad "curl failure reported"
