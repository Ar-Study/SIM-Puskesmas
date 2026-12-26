import test from 'node:test';
import assert from 'node:assert/strict';
import {
	FEATURES,
	isBridgingEnabled,
	isBpjsEnabled,
	isUkmEnabled,
	filterVisiblePayors,
	filterVisiblePaymentMethods
} from '../src/lib/config/features.js';

test('feature flags default to disabled for bridging, BPJS, and UKM', () => {
	assert.equal(FEATURES.ENABLE_BRIDGING, false);
	assert.equal(FEATURES.ENABLE_BPJS, false);
	assert.equal(FEATURES.ENABLE_UKM, false);
	assert.equal(isBridgingEnabled(), false);
	assert.equal(isBpjsEnabled(), false);
	assert.equal(isUkmEnabled(), false);
});

test('filterVisiblePayors hides BPJS payors by default and keeps all when enabled override is true', () => {
	const payors = [
		{ payor_id: 'PAY-UMUM', name: 'Umum' },
		{ payor_id: 'PAY-BPJS', name: 'BPJS Kesehatan' },
		{ payor_id: 'PAY-ASURANSI', name: 'Asuransi Swasta' }
	];

	const defaultVisible = filterVisiblePayors(payors);
	assert.deepEqual(defaultVisible, [
		{ payor_id: 'PAY-UMUM', name: 'Umum' },
		{ payor_id: 'PAY-ASURANSI', name: 'Asuransi Swasta' }
	]);

	const allVisible = filterVisiblePayors(payors, { enabled: true });
	assert.deepEqual(allVisible, payors);
});

test('filterVisiblePaymentMethods hides bpjs by default and keeps all when enabled override is true', () => {
	const methods = {
		cash: 'Tunai',
		card: 'Kartu',
		transfer: 'Transfer',
		bpjs: 'BPJS'
	};

	const defaultVisible = filterVisiblePaymentMethods(methods);
	assert.deepEqual(defaultVisible, {
		cash: 'Tunai',
		card: 'Kartu',
		transfer: 'Transfer'
	});

	const allVisible = filterVisiblePaymentMethods(methods, { enabled: true });
	assert.deepEqual(allVisible, methods);
});
