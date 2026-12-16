import { dt } from './api';

export function buildMessage({ t, ref, form, items, total, slotLabel }) {
  const lines = [
    t('unit_wa_hello'),
    `${t('wa_order')} (${t('ref')} : ${ref})`,
    '',
    `${t('wa_name')} : ${form.name}`,
    `${t('wa_tel')} : ${form.phone}`,
    '',
    `${t('wa_items')} :`,
    ...items.map((i) => `- ${i.name} (${i.label}) × ${i.qty} — ${dt(i.price * i.qty)}`),
    '',
    `${t('wa_total')} : ${dt(total)}`,
    '',
    `${t('wa_date')} : ${form.deliveryDate} — ${slotLabel}`,
    `${t('wa_mode')} : ${form.mode === 'delivery' ? `${t('delivery_mode')} — ${[form.zone, form.address].filter(Boolean).join(', ')}` : t('pickup')}`,
  ];
  if (form.occasion) lines.push(`${t('wa_occ')} : ${form.occasion}`);
  if (form.allergies) lines.push(`${t('wa_allergy')} : ${form.allergies}`);
  if (form.cakeMsg) lines.push(`${t('wa_note')} : ${form.cakeMsg}`);
  if (form.note) lines.push(`${form.note}`);
  lines.push('', t('wa_thanks'));
  return lines.join('\n');
}

export const waUrl = (number, text) =>
  `https://wa.me/${String(number || '').replace(/\D/g, '')}?text=${encodeURIComponent(text)}`;

export const waChat = (phone, text = '') => {
  let n = String(phone || '').replace(/\D/g, '');
  if (n.length === 8) n = '216' + n;
  return `https://wa.me/${n}${text ? `?text=${encodeURIComponent(text)}` : ''}`;
};
