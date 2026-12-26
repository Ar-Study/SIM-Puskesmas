import test from 'node:test';
import assert from 'node:assert/strict';
import { escapeHtml, buildReceiptHtml } from '../src/lib/utils/receiptPrint.js';

test('escapeHtml escapes &, <, >, ", and \' safely', () => {
	const raw = `<script>alert("xss" & 'test')</script>`;
	const escaped = escapeHtml(raw);
	assert.equal(
		escaped,
		'&lt;script&gt;alert(&quot;xss&quot; &amp; &#39;test&#39;)&lt;/script&gt;'
	);
	assert.equal(escapeHtml(null), '');
	assert.equal(escapeHtml(undefined), '');
});

test('buildReceiptHtml includes invoice number, patient, No. RM, itemized charges, totals, and payment method label', () => {
	const invoice = {
		invoice_id: 'INV-2026-0001',
		total_amount: 125000,
		discount: 15000,
		net_amount: 110000,
		paid_amount: 110000,
		payment_method: 'cash',
		paid_at: '2026-12-26T09:00:00Z'
	};
	const visit = {
		visit_id: 'VIS20261226ABC',
		visit_date: '2026-12-26T08:30:00Z',
		patients: {
			full_name: 'Budi Santoso',
			no_rm: 'RM-000123'
		},
		clinics: { name: 'Poli Umum' },
		employees: { full_name: 'dr. Siti Aminah' }
	};
	const items = [
		{ name: 'Pemeriksaan Umum', category: 'Tindakan', quantity: 1, unitPrice: 50000, total: 50000 },
		{ name: 'Cek Gula Darah', category: 'Laboratorium', quantity: 1, unitPrice: 45000, total: 45000 },
		{ name: 'Paracetamol 500mg', category: 'Farmasi', quantity: 2, unitPrice: 15000, total: 30000 }
	];
	const puskesmas = {
		name: 'UPT Puskesmas Sehat Sentosa',
		address: 'Jl. Merdeka No. 10',
		phone: '021-5551234'
	};

	const html = buildReceiptHtml(invoice, visit, items, puskesmas);

	assert.match(html, /INV-2026-0001/);
	assert.match(html, /Budi Santoso/);
	assert.match(html, /RM-000123/);
	assert.match(html, /UPT Puskesmas Sehat Sentosa/);
	assert.match(html, /Pemeriksaan Umum/);
	assert.match(html, /Cek Gula Darah/);
	assert.match(html, /Paracetamol 500mg/);
	assert.match(html, /125\.000/);
	assert.match(html, /15\.000/);
	assert.match(html, /110\.000/);
	assert.match(html, /Tunai/);
});

test('buildReceiptHtml escapes malicious HTML/script payloads in dynamic fields', () => {
	const invoice = {
		invoice_id: 'INV-<script>alert(1)</script>',
		total_amount: 50000,
		discount: 0,
		net_amount: 50000,
		paid_amount: 50000,
		payment_method: 'transfer'
	};
	const visit = {
		visit_id: 'VIS-XSS',
		patients: {
			full_name: '<img src=x onerror=alert("xss")>',
			no_rm: `RM-'123' & "456"`
		},
		clinics: { name: '<b>Poli Gigi</b>' }
	};
	const items = [
		{ name: '<script>evil()</script>', category: 'Tindakan', quantity: 1, unitPrice: 50000, total: 50000 }
	];
	const puskesmas = {
		name: 'Puskesmas <script>bad()</script>',
		address: 'Jl. "Aman" & Damai'
	};

	const html = buildReceiptHtml(invoice, visit, items, puskesmas);

	assert.doesNotMatch(html, /<script>alert\(1\)<\/script>/i);
	assert.doesNotMatch(html, /<script>evil\(\)<\/script>/i);
	assert.doesNotMatch(html, /<script>bad\(\)<\/script>/i);
	assert.doesNotMatch(html, /<img src=x onerror=/i);
	assert.match(html, /&lt;script&gt;evil\(\)&lt;\/script&gt;/);
	assert.match(html, /&lt;img src=x onerror=alert\(&quot;xss&quot;\)&gt;/);
	assert.match(html, /Transfer/);
});
