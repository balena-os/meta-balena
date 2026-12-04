# extension-scripts.bbclass
#
# make-mod-scripts variant that prepares the extension kernel build dir.

# BBCLASSEXTEND leaves PN unchanged for this class.
PN = "make-mod-scripts-extension-${KERNEL_EXTENSION_NAME}"
KERNEL_EXTENSION_NAME = "${BBEXTENDVARIANT}"

STAGING_KERNEL_DIR = "${STAGING_KERNEL_EXTENSION_DIR}"
STAGING_KERNEL_BUILDDIR = "${STAGING_KERNEL_EXTENSION_BUILDDIR}"

# get_kernellocalversion_file() reads kernel-localversion only. A wrong
# LOCALVERSION makes prepare regenerate kernel.release, and the vermagic.
KERNEL_LOCALVERSION = "${@oe.utils.read_file('${STAGING_KERNEL_BUILDDIR}/${KERNEL_EXTENSION_PN}-localversion')}"

# Replaces the virtual/kernel entries from make-mod-scripts.
do_configure[depends] = "virtual/${KERNEL_EXTENSION_PN}:do_shared_workdir openssl-native:do_populate_sysroot"
do_compile[depends] = "virtual/${KERNEL_EXTENSION_PN}:do_compile_kernelmodules"
