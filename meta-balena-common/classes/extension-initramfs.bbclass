# extension-initramfs.bbclass
#
# Packages the image of one extension kernel.

# BBCLASSEXTEND leaves PN unchanged for this class.
PN = "kernel-image-initramfs-extension-${KERNEL_EXTENSION_NAME}"
KERNEL_EXTENSION_NAME = "${BBEXTENDVARIANT}"

KERNEL_INITRAMFS_PROVIDER = "virtual/${KERNEL_EXTENSION_PN}"
KERNEL_INITRAMFS_DEPLOY_DIR = "${KERNEL_EXTENSION_DEPLOY_DIR}"
