#!/bin/sh
# Tests of fmz: the functions by themselves, then fzf in a terminal (tmux).
#   tests/run.sh            FMZ=path/to/fmz and SH=shell choose what is tested

cd "$(dirname "$0")" || exit
FMZ=$(realpath "${FMZ:-../fmz}")
SH=${SH:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/fmz-test.XXXXXX") || exit
trap 'tmux -L fmztest kill-server 2>/dev/null; rm -rf -- "${T:?}"' EXIT
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" TMPDIR="$T/tmp" FMZ_MENU=fzf
unset XDG_STATE_HOME XDG_DATA_HOME XDG_CONFIG_HOME TMUX FMZ_SHELL OPENER EDITOR
mkdir -p "$HOME" "$XDG_RUNTIME_DIR/fmz" "$TMPDIR"
V=$HOME/.local/state/fmz TR=$HOME/.local/share/Trash W=$HOME/w
failed=0

ok() {
    if [ "$2" = "$3" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1: expected [$2], got [$3]"
        failed=$((failed + 1))
    fi
}

# runs shell code inside fmz, for the folder we are in
fmz() {
    $SH "$FMZ" --menu fzf --eval eval "kind=files; view_of=\$PWD; view_load .
        FZF_NOTE=$T/note; fzf_rows=24 fzf_cols=80; $1" 2>&1
}
flat() { tr '\n' ' ' | sed 's/ *$//'; }
names() { fmz 'items_files | remove_ansi' | flat; }

mkdir -p "$W/a" "$W/sp ace" "$W/-dash" "$W/\$(touch pwn)" "$W/é \"q\" 'x'" "$W/.view/x" "$W/old"
ln -s a "$W/link"
cd "$W/a" || exit
for i in big:300:1 mid:20:3 small:5:2; do
    s=${i#*:}
    head -c "${s%:*}" /dev/zero > "${i%%:*}"
    touch -d "2026-01-0${i##*:}" "${i%%:*}"
done

# ---- lists

ok names "big mid small" "$(names)"
mkdir zdir; ln -s zdir zlink; touch .hid "$(printf 'bad\nname')" 'back\slash'
ok folders-first 'zdir zlink back\slash big mid small' "$(names)"
fmz tog_hidden; ok hidden 'zdir zlink .hid back\slash big mid small' "$(names)"
fmz tog_hidden; rm zlink .hid bad*name 'back\slash'; rmdir zdir

# ---- the order and the layout of a folder

fmz sort_by_size; ok size "big mid small|size" "$(names)|$(cat "$V/dirs$W/a/.sort-by")"
fmz sort_by_size; ok turned "small mid big|reverse size" "$(names)|$(cat "$V/dirs$W/a/.sort-by")"
fmz sort_by_time; ok time "mid small big" "$(names)"
fmz sort_reverse; ok reverse "big small mid" "$(names)"
fmz 'view_save .sort-by none'; ok none 3 "$(names | wc -w)"
fmz view_reset; ok reset "big mid small|" "$(names)|$(find "$V/dirs" -mindepth 1)"
echo 'reverse size' > .sort-by; ok in-folder "small mid big" "$(names)"
fmz sort_by_time; ok own-first "mid small big|reverse size" "$(names)|$(cat .sort-by)"
fmz view_reset; ok in-folder-again "small mid big" "$(names)"; rm .sort-by
(cd ../link && fmz 'view_save .view table'); ok link table "$(cat "$V/dirs$W/a/.view")"
for d in "sp ace" "-dash" "\$(touch pwn)" "é \"q\" 'x'"; do
    cd -- "$W/$d" || exit
    fmz 'view_save .view list; view_save .sort-by time'
    ok "view of $d" "list time" "$(fmz 'echo $view_layout $view_sort')"
done
ok nothing-run "" "$(find "$HOME" -name pwn)"
cd "$W/a" || exit
echo 'grid; touch pwn' > "$V/dirs$W/a/.view"; echo '--color=x' > "$V/dirs$W/a/.sort-by"
ok bad-words "grid name" "$(fmz 'echo $view_layout $view_sort')"
echo table > "$V/dirs$W/a/.view"
fmz view_default
ok default "table table" "$(fmz 'echo $view_layout') $(cd "$W/old" && fmz 'echo $view_layout')"
: > "$T/note"
ok private "drwx------" "$(stat -c %A "$V")"
mkdir "$W/old/deep" "$W/stale"
(cd "$W/old" && fmz 'view_save .view list'; cd deep && fmz sort_by_size)
(cd "$W/stale" && fmz 'view_save .view grid'); rmdir "$W/stale"
cd "$W" || exit
mv old stale; fmz 'view_moved old stale'
ok moved "list size" "$(cat "$V/dirs$W/stale/.view" "$V/dirs$W/stale/deep/.sort-by" | flat)"
mkdir gone empty empty/usb; for d in gone empty/usb; do (cd $d && fmz 'view_save .view list'); done
rmdir gone empty/usb; fmz view_clean
ok clean "empty/usb stale" "$(for d in gone empty/usb stale; do [ ! -f "$V/dirs$W/$d/.view" ] || echo $d; done | flat)"

# ---- the cursor, the keys

ok places "3 x y|0 |" "$(fmz 'place_save 2 a; place_save 3 "x y"; place_load; printf "%s|" "$place_index $place_name"
                             cd a; place_load; printf "%s|" "$place_index $place_name"')"
ok bind-again "1 abort" "$(fmz 'bind ctrl-c abort; lines "$bindings" | grep ^ctrl-c' | cut -f2 | sed 's/^/1 /' | flat)"
ok free-name "a/x (2).tar.gz a/new" "$(mkdir -p n/a; cd n; touch a/x.tar.gz; fmz 'free_name a x.tar.gz; free_name a new' | flat)"

# ---- jobs

job() { fmz "mkdir -p \"\$JOB_DIR\"; $1"; }
note() { cat "$T/note"; : > "$T/note"; }
mkdir -p src/d dst/d; echo 1 > src/f.txt; echo 2 > src/d/g; echo 3 > 'src/we ird\n'; echo old > dst/f.txt; echo k > dst/d/keep
S="$W/src/f.txt
$W/src/d
$W/src/we ird\\n"
export S W T
job 'job_start copy "$S" "$W/dst" both'
ok copy-both "Copied 3 items|1|2|3|old" "$(note)|$(cat "dst/f (2).txt")|$(cat "dst/d (2)/g")|$(cat 'dst/we ird\n')|$(cat dst/f.txt)"
job 'job_start copy "$S" "$W/dst" replace'
ok copy-replace "Copied 3 items|1 g keep" "$(note)|$(cat dst/f.txt) $(ls dst/d | flat)"
echo old > dst/f.txt; job 'job_start copy "$S" "$W/dst" skip'; note > /dev/null
ok copy-skip old "$(cat dst/f.txt)"
mkdir dst2; job 'job_start move "$S" "$W/dst2"'
ok move "Moved 3 items|0|3" "$(note)|$(ls src | wc -l)|$(ls dst2 | wc -l)"
job 'job_start copy "$W/dst2/f.txt" "$W/dst2"'; note > /dev/null
ok copy-onto-itself "f (2).txt f.txt" "$(ls dst2 | grep ^f | flat)"
job 'job_start move "$W/none" "$W/dst"'; ok error 1 "$(note | grep -c 'No such file')"
job 'job_start trash "$W/dst2/f.txt"'
ok trash "Moved 'f.txt' to the Trash|1" "$(note)|$(cat "$TR/files/f.txt")"
echo again > dst2/f.txt; job 'job_start trash "$W/dst2/f.txt"; undo_last'; note > /dev/null
ok undo again "$(cat dst2/f.txt)"
trash() { fmz "kind=trash; view_of=\$TRASH_MAIN/files; view_load \"\$view_of\"; $1"; }
ok trash-list "$TR/files/f.txt	f.txt	$W/dst2" "$(trash items_trash | cut -f1-3)"
fmz "trash_move 'dst2/we ird\\n'"; head -c 999 /dev/zero > large; fmz 'trash_move large'
ok trash-size 'large' "$(trash 'view_sort=size; items_trash' | cut -f2 | head -n1)"
ok trash-name 'f.txt large we ird\n' "$(trash 'view_sort=name; items_trash' | cut -f2 | flat)"
mv dst2/f.txt dst2/x; trash 'fx=$TRASH_MAIN/files/f.txt; trash_restore_sel'
ok restore "1|2" "$(cat dst2/f.txt)|$(ls "$TR/info" | wc -l)"
mkdir -p "$T/disk/.Trash-0/info" "$T/disk/.Trash-0/files"; touch "$T/disk/.Trash-0/files/evil"
printf '[Trash Info]\nPath=../../etc/x\nDeletionDate=2026-01-01T00:00:00\n' > "$T/disk/.Trash-0/info/evil.trashinfo"
ok restore-outside 1 "$(fmz "trash_restore '$T/disk/.Trash-0/files/evil'" | grep -c 'Not restoring')"
job 'job_start emptytrash ""'; note > /dev/null; ok empty 0 "$(ls "$TR/files" 2>/dev/null | wc -l)"
if command -v zip > /dev/null && command -v unzip > /dev/null; then
    mkdir -p 'pk/a b'; echo hi > 'pk/a b/-c'; cd pk || exit
    job 'job_start archive "$W/pk/a b" "$PWD" "" "x y.zip"; job_start extract "$PWD/x y.zip"'
    ok archive hi "$(cat 'x y.zip-extracted/a b/-c')"
    cd ..
fi
mkdir slow cdst; : > "$T/note"
head -c 900000000 /dev/zero > slow/large
fmz 'menu_job() { :; }; JOB_DIR=$T/jobs; job_start copy "$W/slow/large" "$W/cdst"; echo "$JOB_DIR/j1"' > "$T/job"
$SH "$FMZ" --menu fzf --eval eval "FZF_NOTE=$T/note fzf_rows=9 fzf_cols=80; job_main '$(cat "$T/job")'" > /dev/null 2>&1 &
sleep .2; [ -e cdst/large ] && was=1; kill -TERM $!; wait $! 2>/dev/null
ok cancel "1 Cancelled: Copying 'large' " "$was $(note) $(ls cdst)"
rm slow/large

# ---- devices, with a stand-in for udisksctl

mkdir -p "$T/bin" dev; echo no > dev/no
printf '#!/bin/sh\necho "Error mounting $3: wrong type" >&2\nexit 1\n' > "$T/bin/udisksctl"
chmod +x "$T/bin/udisksctl"; cd dev || exit
job 'op_get() { op_mode=copy op_items=$W/dst2/x; }; PATH=$T/bin:$PATH; device_mount "$UNMOUNTED /dev/zz9 STICK(1G)"' > /dev/null
ok mount-error "Error mounting /dev/zz9: wrong type|no" "$(note | sed 's/ *$//')|$(ls | flat)"
cd ..

# ---- from other programs: there is no session

unset FMZ_NTRM; mkdir -p from to; echo hey > from/one; cd to || exit
f="$W/from/one" fx="$W/from/one" FMZ_MENU=ntrm $SH "$FMZ" --eval copy
out=$(FMZ_MENU=ntrm $SH "$FMZ" --eval paste 2>&1)
ok eval-paste "Copied 'one'|hey" "$out|$(cat one)"
out=$(cd ../from && $SH "$FMZ" --eval trash_move one); ok eval-trash "|1" "$out|$(ls "$TR/files" | grep -c one)"
cd ..

# ---- fzf in a terminal

if command -v tmux > /dev/null && command -v fzf > /dev/null; then
    tm() { tmux -L fmztest "$@"; }
    key() { for k; do tm send-keys -t t "$k"; sleep .2; done; sleep .4; }
    screen() { tm capture-pane -p -t t; }
    start() {
        : > "$T/cd"
        tm new-session -d -s t -x 100 -y 30 "cd '$W/$1'; $SH '$FMZ' --menu fzf --cd '$T/cd'"
        sleep 1
    }
    finish() { sleep .3; tm kill-server 2>/dev/null; sleep .2; }
    leave() { key Escape; finish; }

    W=$HOME/term; mkdir -p "$W/x/sub/deep" "$W/y"; cd "$W/x" || exit
    for i in one two three; do echo $i > $i.txt; done; echo n > sub/deep/needle.txt
    fmz view_default > /dev/null; note > /dev/null

    start x; ok fzf-shows 1 "$(screen | grep -c 'three.txt')"
    key M-s; ok fzf-sort size "$(cat "$V/dirs$W/x/.sort-by")"; key M-n
    leave; ok fzf-quit "$W/x" "$(cat "$T/cd")"
    start x; key Enter; leave; ok fzf-enter "$W/x/sub" "$(cat "$T/cd")"
    start x; key Enter; key Left; leave; ok fzf-up "$W/x" "$(cat "$T/cd")"
    start x; key Enter; key M-Up; key M-Right; leave; ok fzf-into "$W/x/sub" "$(cat "$T/cd")"
    start x; key Enter; key M-Left; key M-Right; leave; ok fzf-back-forward "$W/x/sub" "$(cat "$T/cd")"
    start x; key C-f; key n e e d; key Enter; key C-u; leave; ok fzf-search "$W/x/sub/deep" "$(cat "$T/cd")"
    start x; key C-n; key n e w d Enter; leave; ok fzf-new "$W/x/newd" "$(cat "$T/cd")"; rmdir "$W/x/newd"
    start x; key t w o; key F2; key C-u; key r e n . t x t Enter; leave; ok fzf-rename two "$(cat ren.txt)"
    start x; key r e n; key DC; key Enter
    ok fzf-trash "1|" "$(screen | grep -c "Moved 'ren.txt' to the Trash")|$(ls | grep ren)"
    key C-z; ok fzf-undo "two|1" "$(cat ren.txt)|$(screen | grep -c 'Items restored: 1')"; finish
    start x; key S-Down; key S-Down; key C-c; key C-l; key "$W/y" Enter; key C-v; leave
    ok fzf-copy-paste 2 "$(ls ../y | wc -l)"
    start x; key '$ touch typed' Enter; leave; ok fzf-command yes "$([ -e typed ] && echo yes)"; rm -f typed
    start x; key F1; ok fzf-help 1 "$(screen | grep -c '^Keyboard bindings')"; key q; leave
    start x; key M-x; key r e n a m e Enter; ok fzf-menu 1 "$(screen | grep -c 'Rename>')"; key Escape; leave
    start x; key C-l; key T r a s h Enter; ok fzf-trash-view 1 "$(screen | grep -c '^ *Trash  ')"
    key Escape; leave; ok fzf-trash-back "$W/x" "$(cat "$T/cd")"
    # another fmz unmounts what this one shows
    start x/sub; (cd "$HOME" && fmz "device_free $W/x"); sleep .5
    ok leaves-device 1 "$(screen | grep -c "'x' is being unmounted")"; leave
    ok goes-home "$HOME" "$(cat "$T/cd")"
    start x; key C-n; (cd "$HOME" && fmz "device_free $W/x"); ok not-while-asked 1 "$(screen | grep -c 'New>')"; key Escape; leave
    ok session-clean "" "$(ls "$XDG_RUNTIME_DIR/fmz" | grep session)"
fi

if [ "$failed" = 0 ]; then echo "all tests passed"; else echo "$failed failed"; exit 1; fi
