FILESEXTRAPATHS:append := ":${BALENA_COREBASE}/recipes-bsp/u-boot/files"
FILESEXTRAPATHS:append := ":${BALENA_COREBASE}/recipes-bsp/u-boot/patches"

INTEGRATION_NON_KCONFIG_PATCH = "file://resin-specific-env-integration-non-kconfig.patch"

# We require these uboot config options to be enabled for env_resin.h
SRC_URI += "file://balenaos_uboot.cfg"

SRC_URI += "${@bb.utils.contains('DISTRO_FEATURES', 'osdev-image', '', 'file://balenaos_uboot_prod.cfg', d)}"
SRC_URI += "${@bb.utils.contains('DISTRO_FEATURES', 'osdev-image', 'file://balenaos_uboot_delay.cfg', 'file://balenaos_uboot_nodelay.cfg', d)}"

# Machine independent patches
SRC_URI:append = " \
    file://env_resin.h \
    ${@bb.utils.contains('UBOOT_KCONFIG_SUPPORT', '1', '', '${INTEGRATION_NON_KCONFIG_PATCH}', d)} \
    file://balena_check_crc32.c \
    "

python __anonymous() {
    # Use different integration patch based on u-boot Kconfig support
    kconfig_support = d.getVar('UBOOT_KCONFIG_SUPPORT', True)

    # Let's default to 1 if the device repo does not specify it
    if not kconfig_support:
        d.setVar('UBOOT_KCONFIG_SUPPORT', '1')
    elif (kconfig_support != '0' and kconfig_support != '1'):
        bb.error("Wrong value for UBOOT_KCONFIG_SUPPORT. Should be 0 or 1.")
}

# A static patch won't apply to all u-boot versions, therefore
# we edit the sources to silent the console in production builds.
# This runs once the patches are applied, and not in do_configure, which runs
# again on the same sources when UBOOT_VARS change. Each edit is skipped if it
# is already there, in case do_patch runs again on the same sources too.
balena_uboot_edit_sources() {
    if ${@bb.utils.contains('DISTRO_FEATURES', 'osdev-image', 'false', 'true', d)}; then
        if grep -qP "void puts\(const char \*s\)" ${S}/common/console.c ; then
            line=$(grep -nP "void puts\(const char \*s\)" ${S}/common/console.c | cut -f1 -d:)
            increment=0
            for iter in ${line}; do
                target=$(expr ${iter} \+ 2 \+ ${increment})
                if [ "$(sed -n "${target}p" ${S}/common/console.c)" != "return;" ]; then
                    sed -i "${target} i return;" ${S}/common/console.c
                    increment=`expr $increment + 1`
                fi
            done
        else
            bbfatal "Failed to patch u-boot for silencing console in production!"
        fi;
    fi;

    # we use the following sed to replace the static patch resin-specific-env-integration-kconfig.patch
    if ${@bb.utils.contains('UBOOT_KCONFIG_SUPPORT', '1', 'true', 'false', d)}; then
        if grep -qP "const u*char default_environment\[] = {" ${S}/include/env_default.h; then
            if ! grep -qx "#include <env_resin.h>" ${S}/include/env_default.h; then
                sed -i "/^const u*char default_environment\[] = {/a #include <env_resin.h>\n\tBALENA_ENV" ${S}/include/env_default.h
            fi
        else
            bbfatal "Failed to patch u-boot for including the balena env"
        fi
    fi
}
do_patch[postfuncs] += "balena_uboot_edit_sources"


BALENA_BOOT_PART = "1"
BALENA_DEFAULT_ROOT_PART = "2"
BALENA_ENV_FILE = "resinOS_uEnv.txt"
BALENA_EXTRA_ENV_FILE = "extra_uEnv.txt"
BALENA_UBOOT_DEVICES ?= "0 1 2"
BALENA_UBOOT_DEVICE_TYPES ?= "mmc"
BALENA_DEVICE_KERNEL_ADDR_VAR ?= "loadaddr"
BALENA_DEVICE_FDT_ADDR_VAR ?= "fdt_addr"

# OS_KERNEL_CMDLINE is a distro wide variable intended to be used in all the
# supported bootloaders
BASE_OS_CMDLINE ?= "${OS_KERNEL_CMDLINE} ${@oe.utils.conditional('SIGN_API','','',"${OS_KERNEL_SECUREBOOT_CMDLINE}",d)}"
OS_BOOTCOUNT_FILE ?= "bootcount.env"
OS_BOOTCOUNT_SKIP ?= "0"
OS_BOOTCOUNT_LIMIT ?= "3"
OS_OVERLAP_FILE ?= "overlap_detected"

# Some older u-boot versions may
# not support these checks
OS_OVERLAP_CHECK_ENABLED ?= "1"

# These options go into the device headerfile via config_resin.h
CONFIG_RESET_TO_RETRY ?= "1"
CONFIG_BOOT_RETRY_TIME ?= "${@bb.utils.contains('DISTRO_FEATURES', 'osdev-image', '-1', '15', d)}"

CONFIG_CMD_FS_UUID = "1"
CONFIG_CMD_HASH = "1"
UBOOT_VARS = "BALENA_UBOOT_DEVICES \
              BALENA_UBOOT_DEVICE_TYPES \
              BALENA_BOOT_PART BALENA_DEFAULT_ROOT_PART \
              BALENA_DEVICE_KERNEL_ADDR_VAR \
              BALENA_DEVICE_FDT_ADDR_VAR \
              BALENA_IMAGE_FLAG_FILE \
              BALENA_FLASHER_FLAG_FILE \
              BALENA_ENV_FILE \
              BALENA_EXTRA_ENV_FILE \
              BASE_OS_CMDLINE \
              OS_BOOTCOUNT_FILE \
              OS_BOOTCOUNT_SKIP \
              OS_BOOTCOUNT_LIMIT \
              OS_OVERLAP_FILE \
              CONFIG_RESET_TO_RETRY \
              CONFIG_BOOT_RETRY_TIME \
              CONFIG_CMD_FS_UUID \
"

UBOOT_VARS += "${@bb.utils.contains('OS_OVERLAP_CHECK_ENABLED', '1', 'CONFIG_CMD_HASH', '', d)}"

# Edit a copy in the U-Boot tree, so the task can run again on the same file
BALENA_CHECK_CRC32_SRC = "${S}/cmd/balena_check_crc32.c"

do_inject_check_crc32_cmd() {
    if ${@bb.utils.contains('OS_OVERLAP_CHECK_ENABLED', '1', 'true', 'false', d)}; then
        cp ${UNPACKDIR}/balena_check_crc32.c ${BALENA_CHECK_CRC32_SRC}
	# upstream commit 09140113108 removes the cmd_tbl_t typedef
        if ! grep -q -r --exclude=balena_check_crc32.c "cmd_tbl_t" ${S}/cmd/ ; then
            sed -i 's/cmd_tbl_t/struct cmd_tbl/g' ${BALENA_CHECK_CRC32_SRC}
        fi
        # Older u-boot versions do not have env.h
        if [ ! -f ${S}/include/env.h ]; then
            sed -i 's/env.h/common.h/g' ${BALENA_CHECK_CRC32_SRC}
            if ! grep -q env_get "${S}/include/common.h"; then
                sed -i 's/env_get/getenv/g' "${BALENA_CHECK_CRC32_SRC}"
                sed -i 's/env_set/setenv/g' "${BALENA_CHECK_CRC32_SRC}"
            fi
        fi
        # Newer u-boot versions removed common.h and force-include config.h,
        # and string.h is no longer included implicitly
        if [ ! -f ${S}/include/common.h ]; then
            sed -i -e '/^#include <common.h>$/d' -e '/^#include <config.h>$/d' \
                -e 's/^#include <command.h>$/#include <command.h>\n#include <string.h>/' \
                ${BALENA_CHECK_CRC32_SRC}
        fi
        if ! grep -q "balena_check_crc32" ${S}/cmd/Makefile ; then
            cat >> ${S}/cmd/Makefile << EOF
ifndef CONFIG_SPL_BUILD
obj-y += balena_check_crc32.o
endif
EOF
        fi
    fi
}
addtask do_inject_check_crc32_cmd after do_patch before do_configure

python do_generate_resin_uboot_configuration () {
    vars = d.getVar('UBOOT_VARS').split()
    with open(os.path.join(d.getVar('S'), 'include', 'config_resin.h'), 'w') as f:
        for v in vars:
            f.write("#define %s %s\n" % (v, d.getVar(v)))

    src = bb.utils.which(d.getVar('FILESPATH'), 'env_resin.h')
    if not src:
        raise Exception('env_resin.h not found')
    dst = os.path.join(d.getVar('S'), 'include', 'env_resin.h')
    bb.utils.copyfile(src, dst)
}
addtask do_generate_resin_uboot_configuration after do_patch before do_configure

# Regenerate env_resin.h if any of these variables change.
do_generate_resin_uboot_configuration[vardeps] += "${UBOOT_VARS}"

# u-boot has config options in two places. In the devices config header
# and once via the devices defconfig file. We'd like to be able to
# inject config options in both places. We include config_resin in
# config_default to be able to inject config options that aren't
# changeable via Kconfig and config fragments.
#
# This runs again on the same sources after do_configure, so only add the
# include if it is not there yet.
do_inject_config_resin () {
    if [ -f ${S}/include/config_defaults.h ] && \
            ! grep -qx "#include <config_resin.h>" ${S}/include/config_defaults.h; then
        sed -i '/^#endif.*/i #include <config_resin.h>' ${S}/include/config_defaults.h
    fi
}

do_deploy:append() {
    touch ${DEPLOYDIR}/extra_uEnv.txt
}

addtask do_inject_config_resin after do_configure before do_compile
do_inject_config_resin[vardeps] += "${UBOOT_VARS}"
