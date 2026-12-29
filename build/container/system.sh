#!/bin/sh
# system.sh <target>: the system of the container image: the C library that the code was compiled with, BusyBox for the usual commands, and the folders and names that programs expect.
set -e
to=$1; mkdir -p "$to/usr/bin" "$to/usr/local/bin" "$to/etc" "$to/tmp" "$to/data" "$to/work" "$to/root"
for d in bin sbin lib lib64; do [ ! -L "/$d" ] || { mkdir -p "$to/usr/${d#s}"; ln -s "usr/${d#s}" "$to/$d"; }; done
{ dpkg -L libc6 | grep -E '/ld-linux[^/]*$|/lib[^/]*\.so[^/]*$' | grep -v /gconv/; ldd "$(command -v busybox)" | grep -o '/[^ ]*'; } | sort -u | while read -r f; do
    f=$(readlink -f "$(dirname "$f")")/$(basename "$f"); [ -e "$to$f" ] || { mkdir -p "$to$(dirname "$f")"; cp -aL "$f" "$to$f"; }
done
cp "$(command -v busybox)" "$to/usr/bin/busybox"
for c in $(busybox --list); do [ "$c" = busybox ] || ln -s busybox "$to/usr/bin/$c"; done
mkdir -p "$to/usr/lib/locale"; cp -a /usr/lib/locale/C.utf8 "$to/usr/lib/locale/"        # letters beyond ASCII
: > "$to/etc/hostname"; : > "$to/etc/hosts"; : > "$to/etc/resolv.conf"                  # filled in when a container starts
cp /etc/nsswitch.conf "$to/etc/"; cp -L /etc/os-release "$to/etc/"
printf 'root:x:0:0:root:/root:/bin/sh\nfvsjl:x:1000:1000::/data:/bin/sh\n' > "$to/etc/passwd"; printf 'root:x:0:\nfvsjl:x:1000:\n' > "$to/etc/group"
ln -s /opt/FVSjl/bin/fvsjl "$to/usr/local/bin/fvsjl"; chmod 1777 "$to/tmp" "$to/data" "$to/work"
chroot "$to" /bin/sh -c 'echo "system: $(ls /usr/bin | wc -l) commands, $(du -sk /usr | cut -f1) KB"'
