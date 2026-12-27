set -e
bash build.sh
bin=MemFinch.app/Contents/MacOS/MemFinch
"$bin" --test
"$bin" --smoke --snapshot
for mode in 0 dev small compactHistory dark quick idle android icons 1 2; do
 "$bin" --preview --snapshot "$mode"
 sips -Z 820 preview.png --out "view$mode.png" >/dev/null
done
