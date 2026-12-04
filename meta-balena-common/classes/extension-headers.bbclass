# extension-headers.bbclass
#
# kernel-devsrc variant for the extension kernel headers.
# Assignments here win: the class parses after the bbappends.

# BBCLASSEXTEND leaves PN unchanged for this class.
PN = "kernel-devsrc-extension-headers-${KERNEL_EXTENSION_NAME}"
KERNEL_EXTENSION_NAME = "${BBEXTENDVARIANT}"

# Drops kernel-modules-headers, which the base recipe provides.
PROVIDES = ""

STAGING_KERNEL_DIR = "${STAGING_KERNEL_EXTENSION_DIR}"
STAGING_KERNEL_BUILDDIR = "${STAGING_KERNEL_EXTENSION_BUILDDIR}"
KERNEL_VERSION = "${@oe.utils.read_file('${STAGING_KERNEL_BUILDDIR}/${KERNEL_EXTENSION_PN}-abiversion')}"
KERNEL_HEADERS_DEPLOY_DIR = "${DEPLOYDIR}/${KERNEL_EXTENSION_PN}"

# Replaces the virtual/kernel entries from kernelsrc and kernel-devsrc.
do_patch[depends] = "virtual/${KERNEL_EXTENSION_PN}:do_shared_workdir"
do_install[depends] = "virtual/${KERNEL_EXTENSION_PN}:do_shared_workdir virtual/${KERNEL_EXTENSION_PN}:do_install"
do_package[depends] = "virtual/${KERNEL_EXTENSION_PN}:do_populate_sysroot"

# Replaces module-base's make-mod-scripts, which prepares the base kernel.
do_configure[depends] = "make-mod-scripts-extension-${KERNEL_EXTENSION_NAME}:do_compile"
