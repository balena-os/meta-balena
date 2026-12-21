FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# CVE-2026-13595: libblkid heap use-after-free in nested partition probing.
# Backported from upstream and adapted to 2.37.4.
SRC_URI += "file://CVE-2026-13595-util-linux-2.37.patch"
