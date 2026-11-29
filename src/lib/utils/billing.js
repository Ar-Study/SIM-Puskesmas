/**
 * Shared visit billing helpers for Kasir & Rawat Jalan / IGD.
 * Combines Tindakan (treatment_bills), Laboratorium (lab_orders),
 * Radiologi (radiology_orders), and Farmasi (prescriptions).
 */

/**
 * Fetch and summarize all non-cancelled billable items for a visit.
 * @param {import('@supabase/supabase-js').SupabaseClient} supabase
 * @param {string} visitId
 */
export async function fetchVisitCharges(supabase, visitId) {
  const [billsRes, labRes, radRes, rxRes] = await Promise.all([
    supabase
      .from('treatment_bills')
      .select('*, tariffs(name, category, price)')
      .eq('visit_id', visitId)
      .order('created_at', { ascending: false }),
    supabase
      .from('lab_orders')
      .select('*, lab_test_catalog(id, test_name, category, price)')
      .eq('visit_id', visitId)
      .neq('status', 'cancelled')
      .order('order_date', { ascending: false }),
    supabase
      .from('radiology_orders')
      .select('*, radiology_test_catalog(id, test_name, modality, category, price)')
      .eq('visit_id', visitId)
      .neq('status', 'cancelled')
      .order('order_date', { ascending: false }),
    supabase
      .from('prescriptions')
      .select('*, prescription_items(*, drugs(drug_id, name, unit, sell_price))')
      .eq('visit_id', visitId)
      .neq('status', 'cancelled')
      .order('created_at', { ascending: false })
  ]);

  if (billsRes.error) throw billsRes.error;
  if (labRes.error) throw labRes.error;
  if (radRes.error) throw radRes.error;
  if (rxRes.error) throw rxRes.error;

  const treatmentBills = billsRes.data || [];
  const labOrders = labRes.data || [];
  const radiologyOrders = radRes.data || [];
  const prescriptions = rxRes.data || [];

  const treatmentTotal = treatmentBills.reduce((sum, b) => sum + Number(b.amount || 0), 0);
  const labTotal = labOrders.reduce((sum, l) => sum + Number(l.lab_test_catalog?.price || 0), 0);
  const radiologyTotal = radiologyOrders.reduce((sum, r) => sum + Number(r.radiology_test_catalog?.price || 0), 0);
  const drugTotal = prescriptions.reduce(
    (sum, rx) => sum + (rx.prescription_items || []).reduce((s, item) => s + Number(item.total_price || 0), 0),
    0
  );

  return {
    treatmentBills,
    labOrders,
    radiologyOrders,
    prescriptions,
    treatmentTotal,
    labTotal,
    radiologyTotal,
    drugTotal,
    grandTotal: treatmentTotal + labTotal + radiologyTotal + drugTotal
  };
}

/**
 * Fetch the single invoice row for a visit safely (never errors if multiple existed previously).
 * @param {import('@supabase/supabase-js').SupabaseClient} supabase
 * @param {string} visitId
 */
export async function fetchVisitInvoice(supabase, visitId) {
  const { data, error } = await supabase
    .from('billing_invoices')
    .select('*')
    .eq('visit_id', visitId)
    .order('created_at', { ascending: true })
    .limit(1)
    .maybeSingle();

  if (error) throw error;
  return data || null;
}

/**
 * Upsert or update a single unpaid invoice for a visit without ever creating duplicates.
 * @param {import('@supabase/supabase-js').SupabaseClient} supabase
 * @param {string} visitId
 * @param {{ puskesmasId?: string | null, totalAmount?: number, discount?: number }} [options]
 */
export async function upsertVisitInvoice(supabase, visitId, options = {}) {
  const existing = await fetchVisitInvoice(supabase, visitId);
  const totalAmount = Number(options.totalAmount ?? 0);
  const discount = Number(options.discount ?? existing?.discount ?? 0);
  const netAmount = Math.max(0, totalAmount - discount);

  if (existing) {
    if (existing.status === 'paid') {
      return existing;
    }
    const { data, error } = await supabase
      .from('billing_invoices')
      .update({
        total_amount: totalAmount,
        discount,
        net_amount: netAmount
      })
      .eq('invoice_id', existing.invoice_id)
      .select()
      .single();
    if (error) throw error;
    return data;
  }

  const { data, error } = await supabase
    .from('billing_invoices')
    .upsert(
      {
        visit_id: visitId,
        puskesmas_id: options.puskesmasId || null,
        total_amount: totalAmount,
        discount,
        net_amount: netAmount,
        status: 'unpaid'
      },
      { onConflict: 'visit_id' }
    )
    .select()
    .single();

  if (error) throw error;
  return data;
}
