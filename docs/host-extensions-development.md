# Building hostapp extensions

## Overview

This document covers how a hostapp extension that ships with balenaOS is built: the classes in meta-balena and how an extension reaches a device type's release.

It assumes the runtime contract described in [Hostapp extensions support](host-extensions.md): the labels an extension image carries, how mobynit layers it, and what happens to it across a HUP. Read that first if the terms `io.balena.image.class`, `io.balena.image.override` or kernel override are new.

Two kinds of extension have examples in-tree:

* A userspace extension, which adds files to the root filesystem: `balena-tracing-extension`.
* A kernel override extension, which additionally replaces the running kernel: `balena-ebpf-extension` and `balena-rt-extension`.

Extensions built outside a balenaOS release are plain container images and need none of this. They only have to carry the labels described in the runtime document.

## Build infrastructure

Extensions that ship with balenaOS are Yocto image recipes. The build infrastructure is split so that a recipe only states what its extension is for, and the classes handle packaging, labelling and, for kernel overrides, the second kernel.

| Class | Inherited by | Role |
| --- | --- | --- |
| `balena-hostapp-extension` | image recipe | Turns an image into an extension: rootfs tarball, labels, OCI import |
| `kernel-extension-image` | image recipe | The above plus the extension kernel, its modules, device trees and initramfs |
| `kernel-extension` | kernel recipe | Brands a kernel recipe as the extension kernel (`virtual/kernel-extension-<name>`) |
| `kernel-balena-override` | kernel recipe | Late kernel config fragment merge, with verification |
| `kernel-ebpf` | kernel recipe | BTF, BPF LSM and the tracing surface |
| `kernel-rt` | kernel recipe | Sets the PREEMPT_RT preemption model |
| `balena-tracing` | image recipe | The userspace tracing payload |

All of them live in `meta-balena-common/classes/`. Capability classes carry the "why" of an extension and nothing else, so the same payload can be attached to more than one device type or recipe without duplication.

## The extension image class

`balena-hostapp-extension.bbclass` is the only class a userspace-only extension needs. It inherits `image`, so the recipe declares its payload through `IMAGE_INSTALL` and nothing else.

The class then:

* Forces a `tar.gz` rootfs with no init manager, no locales and no initramfs. An extension is a rootfs tarball, not a bootable image.
* Removes `HOSTAPP_EXTENSION_REMOVE_PATHS` (`etc run var` by default) from the assembled rootfs. An overlay contributes its own content only; state directories come from the hostapp underneath it.
* Imports the tarball with `docker import --change`, adding the labels below, and saves the result as a `.docker` archive in the deploy directory.

Labels are set from variables, so a recipe overrides only what it needs:

| Variable | Label | Default |
| --- | --- | --- |
| `HOSTAPP_EXTENSION_LABEL_STORE` | `io.balena.image.store` | `data` |
| `HOSTAPP_EXTENSION_LABEL_CLASS` | `io.balena.image.class` | `overlay` |
| `HOSTAPP_EXTENSION_LABEL_REQUIRES_REBOOT` | `io.balena.update.requires-reboot` | `1` |
| `HOSTAPP_EXTENSION_LABEL_OVERRIDE` | `io.balena.image.override` | unset, meaning extend-only |
| not configurable | `io.balena.image.os-version` | the version of the OS being built |

Two escape hatches cover anything else the image needs: `HOSTAPP_EXTENSION_LABELS` for extra `LABEL` changes and `HOSTAPP_EXTENSION_CHANGES` for other `docker import` changes such as `ENV` or `WORKDIR`.

Contribute to `HOSTAPP_EXTENSION_REMOVE_PATHS` with `:append`, as the kernel extension image class does for `bin` and `sbin`. An entry that escapes the rootfs fails the build rather than deleting outside the image.

Because the OS version label is the exact version being built, an in-tree extension image is retained only for that release. See [image retention across HUPs](host-extensions.md#image-retention-across-hups) for what that means on a device.

An override extension must not ship `/usr/libexec/os-helpers-*`. Shadowing them replaces the shell libraries `rollback-health` and the host OS update hooks source, so a bad copy breaks the update and rollback paths rather than the extension. An extend-only extension cannot reach them.

## Kernel override build support

A kernel override extension needs a second kernel: same device, different configuration, delivered as an overlay rather than in the rootfs. Three classes cover it.

The kernel recipe inherits `kernel-extension.bbclass`, which brands the recipe as that second kernel. The class renames the kernel package to `kernel-extension-<name>`. It provides `virtual/kernel-extension-<name>` instead of `virtual/kernel`. It also bundles the initramfs in a single compile pass. The stock `do_bundle_initramfs` builds the whole kernel twice.

Inherit it below the device recipe's `require` chain. `kernel.bbclass` adds `virtual/kernel` to `PROVIDES` unconditionally, so only a plain assignment evaluated afterwards drops it.

`kernel-balena-override.bbclass` merges kernel config fragments after `do_kernel_resin_checkconfig` and before `do_compile`, so an extension fragment wins over the `BALENA_CONFIGS` processing the base kernel shares. Fragments are listed in `KERNEL_BALENA_OVERRIDE_FRAGMENTS` and resolved on `FILESPATH`, never `SRC_URI`, which merges too early. A verification task then asserts every positively-set symbol survived the merge, and re-asserts the secure boot posture when signing is enabled. `KERNEL_LSM_APPEND` then appends its entries to `CONFIG_LSM`, because a fragment can only replace that list, never extend it.

Contribute fragments with `:append`. A plain assignment silently drops another class's fragment, and the class comment explains why the loss is invisible.

`kernel-extension-image.bbclass` is the image side. It inherits `balena-hostapp-extension`, installs the extension kernel's modules, its initramfs-bundled image and any device trees, sets the override priority to 100, and removes the `/bin` and `/sbin` symlinks that would otherwise shadow the hostapp's. It sets `USE_DEPMOD = "0"` and runs depmod itself in `do_image`, against the extension kernel's own `System.map`. `kernel-extension.bbclass` empties the stock `-base` postinst, because that postinst calls `depmodwrapper`, which always reads the base kernel's `System.map`.

`kernel-extension-image.bbclass` also builds the extension kernel headers into `${KERNEL_EXTENSION_DEPLOY_DIR}/kernel_modules_headers.tar.gz`.

### Extension kernel names

A device type can build more than one extension kernel. Each extension kernel has a name, for example `ebpf` or `rt`. meta-balena derives every package name, provider, deploy directory and `work-shared` directory from that name, through `KERNEL_EXTENSION_PN`:

| Item | Value |
| --- | --- |
| Kernel package name and prefix | `kernel-extension-<name>` |
| Provider | `virtual/kernel-extension-<name>` |
| Deploy directory, `KERNEL_EXTENSION_DEPLOY_DIR` | `${DEPLOY_DIR_IMAGE}/kernel-extension-<name>` |
| Staging directories | `${TMPDIR}/work-shared/${MACHINE}/kernel-extension-<name>/` |

Two variables connect the recipes:

* `KERNEL_EXTENSION_NAMES` declares the extension kernels of a device type. The device layer sets it once, in `conf/layer.conf`, for example `KERNEL_EXTENSION_NAMES:<machine> = "ebpf rt"`. meta-balena creates the helper recipes for each name from this list: `kernel-devsrc-extension-headers-<name>`, `make-mod-scripts-extension-<name>`, `kernel-headers-test-extension-<name>` and `kernel-image-initramfs-extension-<name>`.
* `KERNEL_EXTENSION_NAME` selects one extension kernel. The kernel recipe and the image recipe of an extension both set it to the same name.

BitBake skips a recipe whose `KERNEL_EXTENSION_NAME` is not in `KERNEL_EXTENSION_NAMES`. The skip message names the cause.

Each extension kernel must report the same `kernel.release` (`uname -r`) as the base kernel. mobynit identifies a kernel block by its ABI. A block with the base release claims the running kernel. mobynit drops that block when its kernel did not boot. A block with a different release makes no claim, so mobynit mounts it. Its `/boot` kernel image then shadows the running kernel.

`kernel-extension-image.bbclass` compares the two releases and stops the build when they differ. A different `CONFIG_LOCALVERSION`, `LOCALVERSION` or `localversion*` file in one kernel causes this failure.

## Automatic kernel-override detection

Nothing in a recipe declares "this is a kernel override". The class decides from the assembled rootfs, which must contain both:

* a `Module.symvers` under `/lib/modules/<release>/` (or `/usr/lib/modules/<release>/`), and
* a kernel image under `/boot/`.

When both are present, the import adds `io.balena.image.kernel-version` and `io.balena.image.kernel-abi-id` (the sha256 of the kernel image itself). When neither is present the image is imported with the common labels only.

The image declares no volume. The ABI id label is the whole admission rule, and the runtime fabricates the `/boot` volume from it.

Anything in between is a build failure rather than a silently degraded image: one of the two present without the other, an ambiguous second `Module.symvers`, or a kernel image that cannot identify a build. A detected kernel override with an empty `HOSTAPP_EXTENSION_LABEL_OVERRIDE` also fails. mobynit binds the claimed modules tree only for an override extension, so an extend-only extension that carries a kernel keeps the merged tree that the bind exists to remove.

`Module.symvers` is normally in no runtime package, so the class copies it in from the matching kernel build in the deploy directory.

The extension kernel is a separate recipe with its own source revision, so the two kernels can differ: out-of-tree modules destined for a kernel override extension have to be built against the extension's `Module.symvers`, not the hostapp kernel's.

## Preparing a device type's kernel recipes

The extension kernel is a second recipe with its own `PN`.

Shared configuration goes into includes that both recipes require:

| File | Use |
| --- | --- |
| `linux-<bsp>_<ver>.inc` | the source pin and `SRC_URI`, so both kernels build one revision |
| `linux-<bsp>-balena.inc` | balena kernel configuration for every kernel version |
| `linux-<bsp>-balena_<ver>.inc` | balena kernel configuration and patches for one kernel version |

Whatever stays in the bbappends reaches the hostapp kernel only.

The extension recipe is then:

```
require recipes-kernel/linux/linux-<bsp>_<ver>.inc
require recipes-kernel/linux/linux-<bsp>-extension.inc
require linux-<bsp>-balena_<ver>.inc
inherit kernel-ebpf
KERNEL_EXTENSION_NAME = "ebpf"
```

with the device-agnostic part in `linux-<bsp>-extension.inc`:

```
require linux-<bsp>.inc
inherit kernel-extension kernel-balena-override
require recipes-kernel/linux/linux-<bsp>-balena.inc
```

Things to know:

* `inherit kernel-extension` goes after the requires. See [kernel override build support](#kernel-override-build-support).
* `FILESPATH` follows the new `PN`. Add `FILESEXTRAPATHS:prepend := "${THISDIR}/linux-<bsp>:${THISDIR}/${MACHINE}:"` to recover the base recipe's patch and machine directories.
* `PREFERRED_VERSION_linux-<bsp>` does not match the new `PN`. Add `PREFERRED_VERSION_linux-<bsp>-extension` to `conf/layer.conf`. Add one line for each extension kernel recipe.
* Set `KERNEL_EXTENSION_NAME` in each extension kernel recipe and in its image recipe. Add the name to `KERNEL_EXTENSION_NAMES` in `conf/layer.conf`. See [extension kernel names](#extension-kernel-names).
* Give every kernel of the device type the same `kernel.release`. Do not set a `CONFIG_LOCALVERSION` or a `LOCALVERSION` in one kernel only.
* Shared configuration belongs in `SRC_URI` fragments or `BALENA_CONFIGS`, never in `KERNEL_BALENA_OVERRIDE_FRAGMENTS`. That merge runs after `BALENA_CONFIGS` and only on the extension, so the two kernels would resolve a conflict differently.

When comparing the base and extension kernels, only the symbols the extension asks for should differ.

## Wiring an extension into a device type build

The build pipeline reads a Docker Compose composition. The base composition in `layers/meta-balena/hostapp.yml` declares the hostapp service; a device repo adds its extensions in `${MACHINE}.hostapp.yml`, and the two are deep-merged with the device overlay winning.

An extension service declares:

* `image: __BUILD_OUTPUT__` and an `x-build.recipe` naming the bitbake image target.
* `runtime: extension`, which is what routes the container to the extension runtime.
* A `labels` block, which `balena deploy` applies to the image. These repeat what the image class already emits at import, so the two have to agree: a kernel extension carrying `io.balena.image.override` from the class needs the same value here.

A device type opts a service out of the build matrix by nulling its `x-build` block. The service stays in the deployed composition; only its build is skipped.
