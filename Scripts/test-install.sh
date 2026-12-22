#!/bin/bash
# Exercise the real rename syscall with disposable bundles and no desktop access.
source "$(dirname "$0")/common.sh" || exit 1
mkdir -p build
sandbox="$(mktemp -d "$(pwd -P)/build/install.XXXXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
mkdir "$sandbox/Scripts"
cp Scripts/{common.sh,install.sh,rename-bundle.c} "$sandbox/Scripts/"
cd "$sandbox"
export HOME="$sandbox/Test Home"
cat >> Scripts/common.sh <<'STUB'
name=WidgetFixture
app="$PWD/incoming"
pgrep() { return 1; }
codesign() { [[ ! -e "$app/unsigned" ]]; }
open() { echo opened >> events; }
STUB
printf '#!/bin/bash\nexit 0\n' > Scripts/build.sh
cat > Scripts/repair-widget.sh <<'STUB'
#!/bin/bash
set -eu
[[ "$1" == --installed ]]
version="$(cat "$HOME/Applications/WidgetFixture.app/version")"
echo "$version" >> events
[[ "$version" != broken ]]
STUB
cat > Scripts/widget-login.sh <<'STUB'
#!/bin/bash
[[ "$1" == enable ]] || exit 1
echo enabled >> events
STUB
chmod +x Scripts/{build,repair-widget,widget-login}.sh

expect_failure() {
    if ./Scripts/install.sh >out 2>&1; then fail "Unexpected successful install."; fi
}
dest="$HOME/Applications/WidgetFixture.app"
mkdir -p incoming/Contents
plutil -create xml1 incoming/Contents/Info.plist
plutil -insert CFBundleIdentifier -string "$identifier" incoming/Contents/Info.plist
echo broken > incoming/version
expect_failure
[[ ! -e "$dest" && "$(cat events)" == broken ]]
echo old > incoming/version
./Scripts/install.sh
touch "$dest/removed"
echo broken > incoming/version
: > events
expect_failure
[[ -f "$dest/removed" && "$(cat events)" == $'broken\nold' ]]
echo new > incoming/version
touch incoming/unsigned
expect_failure
[[ -f "$dest/removed" ]]
rm incoming/unsigned
./Scripts/install.sh
[[ ! -e "$dest/removed" && "$(cat "$dest/version")" == new ]]
[[ "$(tail -1 events)" == opened ]]
./Scripts/install.sh --with-widget-login
[[ "$(tail -1 events)" == enabled ]]
: > events
if ./Scripts/install.sh --unknown >/dev/null 2>&1; then fail "Accepted an invalid option."; fi
[[ ! -s events ]]
mv "$dest" original
ln -s "$sandbox/original" "$dest"
expect_failure
[[ -L "$dest" && "$(cat original/version)" == new ]]
plutil -replace CFBundleIdentifier -string invalid.bundle original/Contents/Info.plist
unlink "$dest"
mv original "$dest"
expect_failure
[[ "$(cat "$dest/version")" == new && ! -s events ]]
echo "PASS first install, atomic replacement, registration rollback, signature, identity and symlink guards"
