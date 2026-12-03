# kernel-rt.bbclass
#
# Turns a kernel into a PREEMPT_RT build.
inherit kernel-balena-override

# PREEMPT_RT landed in mainline for these arches at 6.12.
COMPATIBLE_HOST = "(x86_64|aarch64).*-linux"

FILESEXTRAPATHS:append := ":${BALENA_COREBASE}/recipes-kernel/linux/files"

KERNEL_BALENA_OVERRIDE_FRAGMENTS:append = " balena-rt.cfg"
