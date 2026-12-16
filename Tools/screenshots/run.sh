#!/bin/zsh
# Zrzuty ekranu do README: kopia testowa aplikacji + serwer SFTP na 127.0.0.1 + dane demonstracyjne na własnym obrazie dysku.
# Użycie: run.sh <OpenCommander.app z kompilacji Debug> <katalog roboczy> ; zrzuty trafiają do docs/screenshots.
# Nie dotyka zwykłej instalacji: używa identyfikatora org.opencommander.OpenCommander.test, a jego ustawienia na końcu przywraca.
set -u
REPO=${0:A:h:h:h}; SRC=${1:?}; W=${2:?}/oc-screens; OUT=${3:-$REPO/docs/screenshots}; ID=org.opencommander.OpenCommander.test   # OC_SCREEN_SET=themes: przegląd motywów
[ -e $W ] && { echo "usuń najpierw $W"; exit 1; }
[ -e /Volumes/Dysk ] && { echo "/Volumes/Dysk jest zajęty"; exit 1; }
mkdir -p $W/shots $W/server $OUT
hdiutil create -quiet -size 40g -type SPARSE -fs APFS -volname Dysk $W/demo.sparseimage
hdiutil attach -quiet -nobrowse $W/demo.sparseimage
python3 $REPO/Tools/screenshots/make-demo.py /Volumes/Dysk $W/server || { hdiutil detach -quiet /Volumes/Dysk; exit 1; }
cd $REPO
OC_SERVE_SECONDS=400 OC_SERVE_ROOT=$W/server swift test --scratch-path /tmp/oc-spm --filter SFTPIntegrationTests/testServeForManualUI > $W/serve.log 2>&1 &
SPID=$!
for i in {1..180}; do [ -f $W/server/.READY ] && break; sleep 1; done
rm -f "$W/server/raport #1 (100%).txt" "$W/server/zażółć gęślą.txt" $W/server/Projekty/notatka.txt; rmdir $W/server/Projekty
ditto $SRC $W/OCTest.app
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" $W/OCTest.app/Contents/Info.plist
codesign --force --deep --sign - $W/OCTest.app 2>/dev/null
defaults export $ID $W/settings.plist 2>/dev/null; defaults delete $ID 2>/dev/null
HOSTS="$HOME/Library/Application Support/$ID/trusted_hosts.json"; rm -f $HOSTS
OC_UI_SELFTEST=screens OC_DEMO_DIR=/Volumes/Dysk OC_SFTP_PORT=2222 $W/OCTest.app/Contents/MacOS/OpenCommander > $W/run.log 2>&1 &
PID=$!
(tail -n +1 -f $W/run.log & T=$!; while kill -0 $PID 2>/dev/null; do sleep 1; done; kill $T) 2>/dev/null | while read -r a n name x y w h; do
  [ "$a" = OKNO ] && screencapture -x -o -l$n $W/shots/$name.png && print -- $name $x $y $w $h >> $W/rects.txt
done
wait $PID; CODE=$?
defaults delete $ID 2>/dev/null; [ -f $W/settings.plist ] && defaults import $ID $W/settings.plist
X=$(lsof -nP -t -iTCP:2222 -sTCP:LISTEN -c xctest 2>/dev/null); [ -n "$X" ] && kill $=X; kill $SPID 2>/dev/null
hdiutil detach -quiet /Volumes/Dysk || hdiutil detach -quiet -force /Volumes/Dysk
python3 $REPO/Tools/screenshots/finish.py $W $OUT
grep -E "KONIEC|BRAK" $W/run.log; ls $W/shots; exit $CODE
