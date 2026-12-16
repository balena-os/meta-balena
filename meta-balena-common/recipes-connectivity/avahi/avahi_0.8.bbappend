FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# Fixed upstream in 0.9
SRC_URI += " \
    file://0001-Do-not-disable-timeout-cleanup-on-watch-cleanup.patch \
    file://0002-core-no-longer-supply-bogus-services-to-callbacks.patch \
"
