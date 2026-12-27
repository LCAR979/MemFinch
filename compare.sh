set -eu
bin=MemFinch.app/Contents/MacOS/MemFinch
for mode in flat glass glass flat flat glass; do
 "$bin" --smoke --benchmark "--$mode"
done
