/*
 * Copyright 2021 balena
 *
 * @license Apache-2.0
 */

'use strict';

module.exports = {
	title: 'Smoke tests',
	tests: [
		{
			// HUP from the previous release to the release under test.
			title: 'HUP from previous release',
			run: async function (test) {
				// a check to see if there is a hostapp on the DUT already
				if(!this.hostappPath){
					await this.hup.initDUT(this, test, this.link);
				}
				await runSmokeTest(this, test);
			},
		},
		{
			// A second HUP to make sure the release under test didn't break
			// HUPs. (We are updating from the release under test to itself,
			// which is fine for our purposes.)
			title: 'HUP from this release',
			run: async function (test) {
				await runSmokeTest(this, test, { rollbackHealthActive: true });
			},
		},
	],
};


async function runSmokeTest(that, test, { rollbackHealthActive = false } = {}) {
	// Only UEFI secure boot updates the db
	const secureboot = that.os.configJson.installer.secureboot &&
		(await that.worker.executeCommandInHostOS(
			`test -d /sys/firmware/efi ; echo $?`,
			that.link,
		)) === '0';

	const activePartition = await that.worker.executeCommandInHostOS(
		`findmnt --noheadings --canonicalize --output SOURCE /mnt/sysroot/active`,
		that.link,
	);

	// Check for under-voltage before HUP, in the old OS
	await that.hup.checkUnderVoltage(that, test);

	await test.resolves(
		that.utils.waitUntil(async () => {
			return (
				(await that.worker.executeCommandInHostOS(
					`balena volume create hello-world`,
					that.link
					)) === 'hello-world'
			);
		}, true),
		"Should create hello-world volume"
	)

	// a bug in older engine versions incorrectly identified the architecture when pulling
	// multiarch images on armv6
	let baseImage = "alpine";
	if (["rpi", "armv6"].includes(that.suite.deviceType.data.arch)) {
		baseImage = "arm32v6/alpine"
	}

	test.is(
		await that.worker.executeCommandInHostOS(
			`balena run -v hello-world:/the-volume --entrypoint "/bin/sh" ${baseImage} -c 'echo "Howdy!" > /the-volume/the-file.txt' &&
			balena run -v hello-world:/the-volume --entrypoint "/bin/sh" ${baseImage} -c 'md5sum /the-volume/the-file.txt > /the-volume/MD5.SUM' &&
			echo $?`,
			that.link
			),
		'0',
		"Should create files in the hello-world volume"
	);

	// A HUP with rollback-health active once skipped the db append
	if (secureboot && rollbackHealthActive) {
		test.is(
			await that.worker.executeCommandInHostOS(
				`touch /mnt/state/rollback-health-breadcrumb && systemctl start rollback-health ; echo $?`,
				that.link,
			),
			'0',
			'Should start rollback-health',
		);
		test.is(
			await that.worker.executeCommandInHostOS(
				`systemctl show -p ActiveState --value rollback-health`,
				that.link,
			),
			'active',
			'rollback-health should be active before the HUP',
		);
	}

	const hupLog = await that.hup.doHUP(
		that,
		test,
		'local',
		that.link,
	);

	if (secureboot) {
		test.ok(
			hupLog.includes('Appending db.auth to the UEFI db'),
			'Should append db.auth to the UEFI db',
		);
	}

	test.is(
		await that.worker.executeCommandInHostOS(
			`sed -i -e "s/COUNT=.*/COUNT=3/g" -e "s/TIMEOUT=.*/TIMEOUT=10/g" $(find /mnt/sysroot/inactive/ | grep "bin/rollback-health") ; echo $?`,
			that.link,
		),
		'0',	// does not confirm that sed replaced the values, only that the command did not fail
		'Should reduce rollback-health timeout to 3x10s'
	);

	await that.worker.rebootDut(that.link);

	// 0 means file exists, 1 means file does not exist
	await test.resolves(
		that.utils.waitUntil(async () => {
			return that.worker.executeCommandInHostOS(
				`test -f /mnt/state/rollback-health-breadcrumb ; echo $?`,
				that.link,
			).then(out => {
				return out === '1';
			})
		}, false, 5 * 60, 1000),	// 5 min
		'Should not have rollback-health-breadcrumb in the state partition'
	);

	// 0 means file exists, 1 means file does not exist
	test.is(
		await that.worker.executeCommandInHostOS(
			`test -f /mnt/state/rollback-altboot-breadcrumb ; echo $?`,
			that.link,
		),
		'1',
		'Should not have rollback-altboot-breadcrumb in the state partition',
	);

	// 0 means file exists, 1 means file does not exist
	test.is(
		await that.worker.executeCommandInHostOS(
			`test -f /mnt/state/rollback-altboot-triggered ; echo $?`,
			that.link,
		),
		'1',
		'Should not have rollback-altboot-triggered in the state partition',
	);

	// 0 means file exists, 1 means file does not exist
	test.is(
		await that.worker.executeCommandInHostOS(
			`test -f /mnt/state/rollback-health-triggered ; echo $?`,
			that.link,
		),
		'1',
		'Should not have rollback-health-triggered in the state partition',
	);

	// 0 means file exists, 1 means file does not exist
	test.is(
		await that.worker.executeCommandInHostOS(
			`test -f /mnt/state/rollback-health-failed ; echo $?`,
			that.link,
		),
		'1',
		'Should not have rollback-health-failed in the state partition',
	);

	const newPartition = await that.worker.executeCommandInHostOS(
		`findmnt --noheadings --canonicalize --output SOURCE /mnt/sysroot/active`,
		that.link,
	);
	test.not(
		newPartition,
		activePartition,
		`Should not have rolled back to the original root partition`,
	);
	// The extension tests run only on the build under test
	that.suite.context.set({ dutOnTarget: newPartition !== activePartition });

	test.is(
		await that.worker.executeCommandInHostOS(
			`balena volume inspect hello-world 1>/dev/null 2>&1; echo $?`,
			that.link,
		),
		'0',
		'Volume should not be lost during HUP',
	);

	await test.resolves(
		that.utils.waitUntil(async () => {
			return (
				(await that.worker.executeCommandInHostOS(
					`balena run -v hello-world:/the-volume ${baseImage} md5sum -c /the-volume/MD5.SUM &> /dev/null ; echo $?`,
					that.link
					)) === '0'
			);
		}, true),
		"Volume contents should have been preserved during HUP"
	);

	// Check for under-voltage after HUP, in the new OS
	await that.hup.checkUnderVoltage(that, test);
}
