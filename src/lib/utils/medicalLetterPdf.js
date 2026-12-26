import { jsPDF } from 'jspdf';

const LETTER_PREFIXES = {
  sehat: 'SKD',
  sakit: 'SKS',
  kematian: 'SKM',
  rujukan: 'RUJ'
};

export const LETTER_TITLES = {
  sehat: 'SURAT KETERANGAN SEHAT',
  sakit: 'SURAT KETERANGAN SAKIT',
  kematian: 'SURAT KETERANGAN KEMATIAN',
  rujukan: 'SURAT RUJUKAN MEDIS'
};

/**
 * Generate a standardized medical letter number.
 * Example: SKD/2026/12/001
 * @param {'sehat'|'sakit'|'kematian'|'rujukan'} type
 * @param {number} seq
 * @param {Date|string} [date]
 * @returns {string}
 */
export function generateLetterNumber(type, seq = 1, date = new Date()) {
  const prefix = LETTER_PREFIXES[type] || 'SKM';
  const d = date instanceof Date ? date : new Date(date);
  const year = d.getUTCFullYear();
  const month = String(d.getUTCMonth() + 1).padStart(2, '0');
  const seqStr = String(Math.max(1, Number(seq) || 1)).padStart(3, '0');
  return `${prefix}/${year}/${month}/${seqStr}`;
}

function formatIndoDate(value) {
  if (!value) return '-';
  const d = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(d.getTime())) return String(value);
  return d.toLocaleDateString('id-ID', {
    day: '2-digit',
    month: 'long',
    year: 'numeric'
  });
}

function formatIndoDateTime(value) {
  if (!value) return '-';
  const d = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(d.getTime())) return String(value);
  return d.toLocaleString('id-ID', {
    day: '2-digit',
    month: 'long',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit'
  });
}

/**
 * Generate and download an A4 PDF for a medical letter or referral.
 * @param {Record<string, any>} letter
 * @param {Record<string, any>} patient
 * @param {Record<string, any>} doctor
 * @param {Record<string, any>} puskesmas
 * @returns {jsPDF}
 */
export function generateMedicalLetterPdf(letter, patient = {}, doctor = {}, puskesmas = {}) {
  const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
  const pageWidth = doc.internal.pageSize.getWidth();
  const marginX = 20;
  const contentWidth = pageWidth - marginX * 2;
  let y = 18;

  // Letterhead / Kop Surat Puskesmas
  const puskName = (puskesmas?.name || puskesmas?.nama_puskesmas || 'UPTD PUSKESMAS').toUpperCase();
  const puskAddress = puskesmas?.address || puskesmas?.alamat || 'Jl. Kesehatan No. 1';
  const puskPhone = puskesmas?.phone || puskesmas?.telepon || '-';

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(11);
  doc.text('PEMERINTAH KABUPATEN / KOTA', pageWidth / 2, y, { align: 'center' });
  y += 5;
  doc.setFontSize(14);
  doc.text(puskName, pageWidth / 2, y, { align: 'center' });
  y += 5;
  doc.setFont('helvetica', 'normal');
  doc.setFontSize(9.5);
  doc.text(`${puskAddress} | Telp: ${puskPhone}`, pageWidth / 2, y, { align: 'center' });
  y += 4;

  // Double divider line
  doc.setLineWidth(0.8);
  doc.line(marginX, y, pageWidth - marginX, y);
  doc.setLineWidth(0.3);
  doc.line(marginX, y + 1.2, pageWidth - marginX, y + 1.2);
  y += 10;

  // Title & Number
  const title = LETTER_TITLES[letter?.letter_type] || 'SURAT KETERANGAN MEDIS';
  const letterNumber = letter?.letter_number || generateLetterNumber(letter?.letter_type || 'sehat', 1);

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(13);
  doc.text(title, pageWidth / 2, y, { align: 'center' });
  const titleWidth = doc.getTextWidth(title);
  doc.setLineWidth(0.4);
  doc.line((pageWidth - titleWidth) / 2, y + 1.5, (pageWidth + titleWidth) / 2, y + 1.5);
  y += 6;

  doc.setFont('helvetica', 'normal');
  doc.setFontSize(10);
  doc.text(`Nomor: ${letterNumber}`, pageWidth / 2, y, { align: 'center' });
  y += 10;

  // Opening paragraph
  doc.setFontSize(10.5);
  const openingText =
    letter?.letter_type === 'rujukan'
      ? `Kepada Yth. ${letter?.referral_destination || 'Rumah Sakit / Faskes Rujukan'}${letter?.referral_department ? ` (${letter.referral_department})` : ''}. Bersama ini kami merujuk pasien dengan identitas sebagai berikut:`
      : 'Yang bertanda tangan di bawah ini, Dokter pada fasilitas pelayanan kesehatan tersebut di atas, menerangkan dengan sesungguhnya bahwa:';

  const openingLines = doc.splitTextToSize(openingText, contentWidth);
  doc.text(openingLines, marginX, y);
  y += openingLines.length * 5.5 + 4;

  // Patient Identity Table
  const genderLabel =
    patient?.gender === 'L' ? 'Laki-laki' : patient?.gender === 'P' ? 'Perempuan' : patient?.gender || '-';
  const patientRows = [
    ['Nama Lengkap', patient?.full_name || '-'],
    ['No. Rekam Medis', patient?.no_rm || '-'],
    ['NIK', patient?.nik || '-'],
    ['Jenis Kelamin', genderLabel],
    ['Tanggal Lahir', formatIndoDate(patient?.date_of_birth)],
    ['Alamat', patient?.address || '-']
  ];

  const labelColWidth = 42;
  for (const [label, value] of patientRows) {
    doc.setFont('helvetica', 'normal');
    doc.text(label, marginX + 4, y);
    doc.text(':', marginX + labelColWidth, y);
    const valLines = doc.splitTextToSize(String(value), contentWidth - labelColWidth - 8);
    doc.setFont('helvetica', 'bold');
    doc.text(valLines, marginX + labelColWidth + 4, y);
    y += Math.max(1, valLines.length) * 5.5;
  }

  y += 5;
  doc.setFont('helvetica', 'normal');

  // Type-specific content
  if (letter?.letter_type === 'sehat') {
    const body = `Berdasarkan hasil pemeriksaan medis yang telah dilakukan pada tanggal ${formatIndoDate(letter?.issued_at || new Date())}, yang bersangkutan dinyatakan dalam keadaan SEHAT JASMANI DAN ROHANI.`;
    const lines = doc.splitTextToSize(body, contentWidth);
    doc.text(lines, marginX, y);
    y += lines.length * 5.5 + 3;

    if (letter?.purpose) {
      const purposeLines = doc.splitTextToSize(`Surat keterangan ini dipergunakan untuk keperluan: ${letter.purpose}.`, contentWidth);
      doc.text(purposeLines, marginX, y);
      y += purposeLines.length * 5.5 + 3;
    }
  } else if (letter?.letter_type === 'sakit') {
    const restDays = letter?.rest_days || 1;
    const period =
      letter?.rest_start_date && letter?.rest_end_date
        ? ` terhitung mulai tanggal ${formatIndoDate(letter.rest_start_date)} sampai dengan ${formatIndoDate(letter.rest_end_date)}`
        : '';
    const body = `Berdasarkan hasil pemeriksaan medis, pasien tersebut di atas dalam keadaan SAKIT sehingga memerlukan istirahat selama ${restDays} (${restDays}) hari${period}.`;
    const lines = doc.splitTextToSize(body, contentWidth);
    doc.text(lines, marginX, y);
    y += lines.length * 5.5 + 3;

    if (letter?.diagnosis) {
      const diagLines = doc.splitTextToSize(`Diagnosis: ${letter.diagnosis}`, contentWidth);
      doc.text(diagLines, marginX, y);
      y += diagLines.length * 5.5 + 3;
    }
  } else if (letter?.letter_type === 'kematian') {
    const deathTime = formatIndoDateTime(letter?.death_datetime || letter?.issued_at);
    const body = `Telah MENINGGAL DUNIA pada tanggal/waktu ${deathTime}.`;
    const lines = doc.splitTextToSize(body, contentWidth);
    doc.text(lines, marginX, y);
    y += lines.length * 5.5 + 3;

    if (letter?.cause_of_death) {
      const causeLines = doc.splitTextToSize(`Penyebab Kematian: ${letter.cause_of_death}`, contentWidth);
      doc.text(causeLines, marginX, y);
      y += causeLines.length * 5.5 + 3;
    }
  } else if (letter?.letter_type === 'rujukan') {
    const refRows = [
      ['Faskes Tujuan', letter?.referral_destination || '-'],
      ['Poli / Bagian', letter?.referral_department || '-'],
      ['Diagnosis Sementara', letter?.diagnosis || '-'],
      ['Alasan Rujukan / Terapi', letter?.referral_reason || '-']
    ];
    for (const [label, value] of refRows) {
      doc.setFont('helvetica', 'normal');
      doc.text(label, marginX + 4, y);
      doc.text(':', marginX + labelColWidth, y);
      const valLines = doc.splitTextToSize(String(value), contentWidth - labelColWidth - 8);
      doc.setFont('helvetica', 'bold');
      doc.text(valLines, marginX + labelColWidth + 4, y);
      y += Math.max(1, valLines.length) * 5.5;
    }
    y += 3;
    doc.setFont('helvetica', 'normal');
  }

  if (letter?.notes) {
    const noteLines = doc.splitTextToSize(`Catatan: ${letter.notes}`, contentWidth);
    doc.text(noteLines, marginX, y);
    y += noteLines.length * 5.5 + 3;
  }

  y += 4;
  const closing = 'Demikian surat ini dibuat dengan sebenarnya untuk dapat dipergunakan sebagaimana mestinya.';
  const closingLines = doc.splitTextToSize(closing, contentWidth);
  doc.text(closingLines, marginX, y);
  y += closingLines.length * 5.5 + 14;

  // Doctor Signature Block
  const sigX = pageWidth - marginX - 68;
  const issuedDateStr = formatIndoDate(letter?.issued_at || new Date());
  const doctorName = doctor?.full_name || doctor?.name || letter?.doctor_name || 'Dokter Pemeriksa';
  const doctorSip = doctor?.sip || letter?.doctor_sip || '';

  doc.setFont('helvetica', 'normal');
  doc.text(`Tanggal: ${issuedDateStr}`, sigX, y);
  y += 5.5;
  doc.text('Dokter Pemeriksa,', sigX, y);
  y += 24;

  doc.setFont('helvetica', 'bold');
  doc.text(doctorName, sigX, y);
  doc.setLineWidth(0.3);
  doc.line(sigX, y + 1.2, sigX + 60, y + 1.2);
  if (doctorSip) {
    y += 5;
    doc.setFont('helvetica', 'normal');
    doc.setFontSize(9.5);
    doc.text(`SIP/NIP: ${doctorSip}`, sigX, y);
  }

  const safeFilename = `${letterNumber.replace(/[^a-zA-Z0-9-_]/g, '-')}.pdf`;
  if (typeof window !== 'undefined') {
    doc.save(safeFilename);
  }

  return doc;
}
