export const FEATURES = Object.freeze({
	ENABLE_BRIDGING: false,
	ENABLE_BPJS: false,
	ENABLE_UKM: false
});

export function isBridgingEnabled() {
	return Boolean(FEATURES.ENABLE_BRIDGING);
}

export function isBpjsEnabled() {
	return Boolean(FEATURES.ENABLE_BPJS);
}

export function isUkmEnabled() {
	return Boolean(FEATURES.ENABLE_UKM);
}

export function filterVisiblePayors(payors = [], options = {}) {
	const enabled = options.enabled ?? isBpjsEnabled();
	const list = Array.isArray(payors) ? payors : [];
	if (enabled) {
		return [...list];
	}
	return list.filter((payor) => {
		const id = String(payor?.payor_id || '').toUpperCase();
		const name = String(payor?.name || '').toUpperCase();
		const type = String(payor?.type || '').toLowerCase();
		return !id.includes('BPJS') && !name.includes('BPJS') && type !== 'bpjs';
	});
}

export function filterVisiblePaymentMethods(methods = {}, options = {}) {
	const enabled = options.enabled ?? isBpjsEnabled();
	if (!methods || typeof methods !== 'object') {
		return {};
	}
	if (enabled) {
		return { ...methods };
	}
	return Object.fromEntries(
		Object.entries(methods).filter(([key, label]) => {
			return (
				String(key).toLowerCase() !== 'bpjs' &&
				!String(label || '').toUpperCase().includes('BPJS')
			);
		})
	);
}
