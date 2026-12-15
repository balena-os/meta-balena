module.exports = {
	deviceType: {
		type: 'object',
		required: ['slug'],
		properties: {
			slug: {
				type: 'string',
				const: 'beaglebone-black',
			},
		},
	},
	title: 'BeagleBone Black dtb overlay test: deactivate HDMI audio',
	run: async function(test) {
		test.comment('Checking that no dtb overlays are applied ...');
		const resp_init = await this.context
			.get()
			.worker.executeCommandInHostOS(
				'ls -al /proc/device-tree/chosen/',
				this.context.get().link,
			);

		test.is(
			resp_init.includes('overlays'),
			false,
			'No dtb overlay is applied (overlay directory is not present in /proc/device-tree/chosen/)',
		);

		test.comment('Applying dtb overlay that disables HDMI audio ...');
		await this.worker.executeCommandInHostOS(
				`echo "overlay_files=BB-NHDMI-TDA998x-00A0.dtbo" >> /mnt/boot/extra_uEnv.txt`,
				this.link,
			);

		// Reboot the DUT to pick up the changes
		await this.worker.rebootDut(this.link);

		const resp_before = await this.context
			.get()
			.worker.executeCommandInHostOS(
				'ls -al /proc/device-tree/chosen/overlays/',
				this.link,
			);

		test.is(
			resp_before.includes('BB-NHDMI-TDA998x-00A0'),
			true,
			'HDMI audio disabled (overlay present in /proc/device-tree/chosen/overlays/)',
		);

		// Revert the extra_uEnv.txt changes and reboot the DUT so when we finish the test we have the initial setup
		test.comment('Revert changes to extra_uEnv.txt and reboot ...');
		await this.context
			.get()
			.worker.executeCommandInHostOS(
				`head -n -1 /mnt/boot/extra_uEnv.txt > /mnt/boot/temp_extra_uEnv.txt && mv /mnt/boot/temp_extra_uEnv.txt /mnt/boot/extra_uEnv.txt`,
				this.context.get().link,
			);
		await this.context.get().worker.rebootDut(this.context.get().link);

		const resp_final = await this.context
			.get()
			.worker.executeCommandInHostOS(
				'ls -al /proc/device-tree/chosen/',
				this.context.get().link,
			);

		test.is(
			resp_final.includes('overlays'),
			false,
			'The dtb overlay is not applied anymore (overlay directory is not present in /proc/device-tree/chosen/)',
		);
	},
};
