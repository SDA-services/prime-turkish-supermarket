// Invoices. After delivery the server issues a simplified tax invoice for what
// was really packed and charged; a refund by the store gets a credit note.
// A simplified tax invoice (sale to a consumer) needs no name or address of
// the customer, so invoices hold no personal data and are kept when personal
// data is deleted. Seller details come from "invoice" in shop.json.
//
// Prices in the shop include VAT. The VAT part of an amount is
// amount * rate / (100 + rate), rounded to the smallest unit (fils).

const all = async (statement) => (await statement.all()).results;

/** Quantity that is really billed for an order line (packed amount if less than ordered). */
export const billedQuantity = (item) => (item.packed_quantity == null ? item.quantity : item.packed_quantity);

/**
 * The lines the customer pays for: removed items are left out, a replacement
 * never costs more than what was ordered, a short amount (1.3 of 2 kg) is
 * billed as packed.
 */
export function billedLines(items) {
  return items
    .filter((item) => item.state !== 'removed')
    .map((item) => {
      const replaced = item.state === 'replaced';
      const unitPrice = replaced ? Math.min(item.price, item.replacement_price) : item.price;
      const quantity = billedQuantity(item);
      return {
        productId: replaced ? item.replacement_id : item.product_id,
        name: replaced ? item.replacement_name : item.name,
        unit: replaced ? item.replacement_unit : item.unit,
        quantity,
        ordered: item.quantity,
        unitPrice,
        amount: Math.round(unitPrice * quantity),
      };
    });
}

/** VAT rate of the shop: shop.json invoice.vatRate (default 5) once a TRN is set, otherwise 0. */
export function vatRate(shop) {
  const invoice = shop.invoice || {};
  if (!invoice.trn) return 0;
  return typeof invoice.vatRate === 'number' ? invoice.vatRate : 5;
}

export const vatPart = (amount, rate) => (rate > 0 ? Math.round((amount * rate) / (100 + rate)) : 0);

export function sellerOf(shop) {
  const invoice = shop.invoice || {};
  return {
    name: invoice.legalName || shop.name,
    address: invoice.address || shop.store?.address || '',
    trn: invoice.trn || '',
    phone: shop.store?.phone || '',
    email: invoice.email || '',
  };
}

/** Year of a time stamp in the shop's time zone (numbers restart every year). */
const localYear = (shop, iso) => new Date(Date.parse(iso) + (shop.utcOffsetHours ?? 4) * 3_600_000).getUTCFullYear();

async function insert(db, shop, { kind, orderId, invoiceId = null, time, lines, subtotal, fee, total, reason = null }) {
  const rate = vatRate(shop);
  const prefix = kind === 'credit' ? (shop.invoice?.creditPrefix || 'CN') : (shop.invoice?.prefix || 'INV');
  const year = String(localYear(shop, time));
  // The number is counted inside the same statement, so two invoices at the
  // same moment cannot get the same number.
  await db
    .prepare(
      `INSERT INTO invoices (number, kind, order_id, invoice_id, issued_at, lines, subtotal, delivery_fee, total, vat_rate, vat, seller, reason)
       SELECT ?1 || '-' || ?2 || '-' || printf('%06d', COUNT(*) + 1), ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14
       FROM invoices WHERE kind = ?3 AND number LIKE ?1 || '-' || ?2 || '-%'`,
    )
    .bind(prefix, year, kind, orderId, invoiceId, time, JSON.stringify(lines), subtotal, fee, total, rate, vatPart(total, rate),
      JSON.stringify(sellerOf(shop)), reason)
    .run();
}

/** Issues the invoice of a delivered order (once; a second call does nothing). */
export async function issueInvoice(db, shop, order, items, time) {
  const existing = await db.prepare(`SELECT id FROM invoices WHERE order_id = ? AND kind = 'invoice'`).bind(order.id).first();
  if (existing || order.total <= 0) return;
  const lines = billedLines(items).map(({ productId, ...line }) => line);
  try {
    await insert(db, shop, { kind: 'invoice', orderId: order.id, time, lines, subtotal: order.subtotal, fee: order.delivery_fee, total: order.total });
  } catch (error) {
    // Issued at the same moment by another request.
    if (!String(error?.message || error).includes('UNIQUE')) throw error;
  }
}

/** Credit note for money the store gave back after the invoice was issued. */
export async function issueCreditNote(db, shop, order, amount, reason, time) {
  const invoice = await db.prepare(`SELECT id FROM invoices WHERE order_id = ? AND kind = 'invoice'`).bind(order.id).first();
  if (!invoice || amount <= 0) return;
  const lines = [{ name: reason ? `Refund: ${reason}` : 'Refund', unit: '', quantity: 1, ordered: 1, unitPrice: amount, amount }];
  await insert(db, shop, { kind: 'credit', orderId: order.id, invoiceId: invoice.id, time, lines, subtotal: amount, fee: 0, total: amount, reason });
}

export function shapeInvoice(row, shop) {
  const seller = JSON.parse(row.seller);
  const registered = Boolean(seller.trn);
  return {
    id: row.id,
    number: row.number,
    kind: row.kind,
    // "Tax Invoice" must appear on a tax invoice; a shop without VAT
    // registration issues a receipt.
    title: row.kind === 'credit' ? (registered ? 'Tax Credit Note' : 'Credit Note') : registered ? 'Tax Invoice' : 'Receipt',
    orderId: row.order_id,
    orderCode: row.order_code ?? null,
    issuedAt: row.issued_at,
    lines: JSON.parse(row.lines),
    subtotal: row.subtotal,
    deliveryFee: row.delivery_fee,
    total: row.total,
    vatRate: row.vat_rate,
    vat: row.vat,
    net: row.total - row.vat,
    currency: shop.currency?.code || 'AED',
    decimals: shop.currency?.decimals ?? 2,
    seller,
    reason: row.reason,
  };
}

export const orderInvoices = async (db, shop, orderId) =>
  (await all(
    db.prepare('SELECT invoices.*, orders.code AS order_code FROM invoices JOIN orders ON orders.id = invoices.order_id WHERE order_id = ? ORDER BY invoices.id').bind(orderId),
  )).map((row) => shapeInvoice(row, shop));
