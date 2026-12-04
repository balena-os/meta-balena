# kernel-extension-image.bbclass
#
# Packages the extension kernel and its modules as a hostapp overlay. Inherit
# it from an image recipe and append whatever userspace the extension exists to
# deliver.

inherit balena-hostapp-extension

# Skip, because every device type parses this recipe.
python () {
    name = d.getVar('KERNEL_EXTENSION_NAME')
    if name not in (d.getVar('KERNEL_EXTENSION_NAMES') or '').split():
        raise bb.parse.SkipRecipe('KERNEL_EXTENSION_NAME "%s" is not in KERNEL_EXTENSION_NAMES' % name)
}

# :append for the reason balena-hostapp-extension.bbclass gives. Here the
# silent result is an extension imported with no kernel content at all.
IMAGE_INSTALL:append = " ${KERNEL_EXTENSION_PN}-modules kernel-image-initramfs-extension-${KERNEL_EXTENSION_NAME}"

# x86 device types have no devicetree to package.
IMAGE_INSTALL:append = " ${@'${KERNEL_EXTENSION_PN}-devicetree' if d.getVar('KERNEL_DEVICETREE') else ''}"

# Mounts left of the hostapp in mobynit's overlay stack. 100 leaves headroom
# both directions for overlays that shadow or are shadowed by this one.
HOSTAPP_EXTENSION_LABEL_OVERRIDE = "100"

# rootfs.py indexes against the base kernel on kirkstone and against every
# kernel in the shared pkgdata after it. Only the extension kernel belongs here.
USE_DEPMOD = "0"

# No userspace here, so /bin and /sbin would only shadow the hostapp's.
HOSTAPP_EXTENSION_REMOVE_PATHS:append = " bin sbin"

DEPENDS += "${@bb.utils.contains('BALENA_DISABLE_KERNEL_HEADERS', '1', '', 'kernel-headers-test-extension-${KERNEL_EXTENSION_NAME}', d)}"

do_image[depends] += " \
    kmod-native:do_populate_sysroot \
    virtual/kernel:do_packagedata \
    virtual/${KERNEL_EXTENSION_PN}:do_deploy \
    virtual/${KERNEL_EXTENSION_PN}:do_packagedata \
"

KERNEL_EXTENSION_DEPMOD_DIR = "${PKGDATA_DIR}/${KERNEL_EXTENSION_PN}-depmod"

# :append so it runs after remove_unnecessary_files.
IMAGE_PREPROCESS_COMMAND:append = " finish_kernel_extension_modules;"

finish_kernel_extension_modules() {
    ABIFILE="${KERNEL_EXTENSION_DEPMOD_DIR}/${KERNEL_EXTENSION_PN}-abiversion"
    [ -r "${ABIFILE}" ] || bbfatal "extension kernel release not found at ${ABIFILE}"
    KVER=$(cat "${ABIFILE}")
    BASE_ABIFILE="${PKGDATA_DIR}/kernel-depmod/kernel-abiversion"
    [ -r "${BASE_ABIFILE}" ] || bbfatal "base kernel release not found at ${BASE_ABIFILE}"
    BASE_KVER=$(cat "${BASE_ABIFILE}")
    [ "${KVER}" = "${BASE_KVER}" ] || bbfatal "extension kernel release ${KVER} differs from base kernel release ${BASE_KVER}. mobynit would mount this block on a kernel it does not carry."
    SYSMAP="${KERNEL_EXTENSION_DEPMOD_DIR}/System.map-${KVER}"
    [ -r "${SYSMAP}" ] || bbfatal "extension kernel System.map not found at ${SYSMAP}"
    KVER_DIR="${IMAGE_ROOTFS}${nonarch_base_libdir}/modules/${KVER}"
    [ -d "${KVER_DIR}" ] || bbfatal "no ${nonarch_base_libdir}/modules/${KVER} in rootfs for the extension kernel"

    # Module.symvers is in no runtime package, but the ABI detection needs it.
    # A -dev package may already have laid it down.
    if [ ! -f "${KVER_DIR}/Module.symvers" ]; then
        SYMVERS="${KERNEL_EXTENSION_DEPLOY_DIR}/Module.symvers"
        [ -f "${SYMVERS}" ] || bbfatal "extension kernel Module.symvers not found at ${SYMVERS}"
        install -m 0644 "${SYMVERS}" "${KVER_DIR}/Module.symvers"
    fi

    # Keep the build host depmod.d out of the index.
    CONF="${WORKDIR}/depmod-extension.d"
    mkdir -p "${CONF}"

    bbnote "depmod against ${SYSMAP}"
    depmod -e -C "${CONF}" -b "${IMAGE_ROOTFS}" -F "${SYSMAP}" "${KVER}"

    # Runs after the rootfs mtime pass, so redo it.
    reproducible_final_image_task
}
