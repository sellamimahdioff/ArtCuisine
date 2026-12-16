import { createContext, useContext, useEffect, useState } from 'react';

const dict = {
  fr: {
    brand: 'Arts Cuisine',
    nav_catalogue: 'Catalogue', nav_order: 'Commander', nav_reviews: 'Avis',
    hero_title: 'Le fait-maison qui sublime vos occasions',
    hero_sub: 'Salé • Gâteaux • Hlou arbi • Chocolat • Brunch',
    cta_order: 'Commander maintenant', cta_catalogue: 'Voir le catalogue',
    categories: 'Nos catégories', favorites: 'Les coups de cœur',
    how: 'Comment commander ?', how1: 'Choisissez vos produits', how2: 'Remplissez le formulaire', how3: 'Confirmez sur WhatsApp',
    reviews: 'Avis clients', homemade: '100 % fait maison, sans conservateurs',
    all: 'Tout', search: 'Rechercher un produit', from: 'dès', add: 'Ajouter', add_to_order: 'Ajouter à ma commande',
    ask_wa: 'Demander sur WhatsApp', size: 'Taille', qty: 'Quantité', lead: (h) => `Commandez ${h} h à l'avance`,
    my_order: 'Ma commande', empty_cart: 'Votre commande est vide.', subtotal: 'Sous-total',
    delivery: 'Livraison', to_confirm: 'à confirmer', total_est: 'Total estimé', continue: 'Continuer',
    no_payment: 'Le prix final est confirmé par WhatsApp. Aucun paiement en ligne.',
    step1: 'Vos informations', step2: 'Votre commande', step3: 'Livraison ou retrait',
    name: 'Nom et prénom', phone: 'Téléphone', wa_same: 'Mon numéro WhatsApp est le même', wa_phone: 'Numéro WhatsApp', email: 'Email (facultatif)',
    occasion: 'Occasion', people: 'Nombre de personnes', date: 'Date souhaitée', slot: 'Créneau', cake_msg: 'Message / personnalisation',
    allergies: 'Allergies / régime', mode: 'Mode', pickup: 'Retrait à Sfax', delivery_mode: 'Livraison', address: 'Adresse (quartier, rue, repère)',
    zone: 'Zone', comment: 'Commentaire', consent: "J'accepte d'être contacté(e) sur WhatsApp pour confirmer ma commande",
    back: 'Retour', next: 'Suivant', send: 'Envoyer la commande', sending: 'Envoi…',
    done_title: 'Votre commande est prête', ref: 'Réf', last_step: "Dernière étape : envoyez-la à Ameni sur WhatsApp pour confirmation.",
    send_wa: 'Envoyer sur WhatsApp', copy: 'Copier le message', copied: 'Copié', home: "Retour à l'accueil",
    err_name: 'Au moins 3 caractères', err_phone: 'Numéro tunisien à 8 chiffres', err_email: 'Email invalide', err_date: 'Choisissez une date', err_addr: 'Adresse requise',
    err_DATE_UNAVAILABLE: "Cette date n'est plus disponible.", err_TOO_SOON: 'Date trop proche : respectez le délai minimum.',
    err_ORDERS_CLOSED: 'Les commandes sont fermées.', err_generic: 'Une erreur est survenue, réessayez.',
    closed: 'Commandes fermées', pickup_info: 'Retrait à Sfax', loading: 'Chargement…', none: 'Aucun résultat.',
    occasions: ['Anniversaire', 'Mariage', 'Eid', 'Brunch', 'Baby shower', 'Autre'],
    diet: ['Sans gluten', 'Sans lactose', 'Sans fruits secs'],
    footer: 'Sfax • Livraison / Retrait', new_tag: 'Nouveau', eid_tag: 'Eid', best_tag: 'Best-seller',
    cart: 'Panier', lang: 'العربية', unit_wa_hello: 'Bonjour Arts Cuisine', wa_order: 'Je souhaite passer commande', wa_name: 'Nom', wa_tel: 'Tél',
    wa_items: 'Commande', wa_total: 'Total estimé', wa_date: 'Date', wa_mode: 'Mode', wa_occ: 'Occasion', wa_allergy: 'Allergies', wa_note: 'Note', wa_thanks: 'Merci !',
  },
  ar: {
    brand: 'آرتس كوزين',
    nav_catalogue: 'الكتالوغ', nav_order: 'اطلب', nav_reviews: 'آراء الزبائن',
    hero_title: 'نوفر كل الأذواق لضيافاتكم ومناسباتكم',
    hero_sub: 'مالح • حلويات • حلو عربي • شوكولا • برانش',
    cta_order: 'اطلب الآن', cta_catalogue: 'تصفح الكتالوغ',
    categories: 'أصنافنا', favorites: 'المفضلة', how: 'كيف تطلب؟', how1: 'اختر منتجاتك', how2: 'عمّر الاستمارة', how3: 'أكّد عبر واتساب',
    reviews: 'آراء الزبائن', homemade: 'صنع منزلي 100% بدون مواد حافظة',
    all: 'الكل', search: 'ابحث عن منتج', from: 'من', add: 'أضف', add_to_order: 'أضف إلى طلبي',
    ask_wa: 'اسأل عبر واتساب', size: 'الحجم', qty: 'الكمية', lead: (h) => `اطلب قبل ${h} ساعة`,
    my_order: 'طلبي', empty_cart: 'طلبك فارغ.', subtotal: 'المجموع الفرعي', delivery: 'التوصيل', to_confirm: 'يؤكد لاحقا', total_est: 'المجموع التقديري', continue: 'متابعة',
    no_payment: 'لا يوجد دفع إلكتروني: سنؤكد معك الطلب عبر واتساب.',
    step1: 'معلوماتك', step2: 'طلبك', step3: 'التوصيل أو الاستلام',
    name: 'الاسم واللقب', phone: 'الهاتف', wa_same: 'رقم واتساب هو نفسه', wa_phone: 'رقم واتساب', email: 'البريد الإلكتروني (اختياري)',
    occasion: 'المناسبة', people: 'عدد الأشخاص', date: 'التاريخ المطلوب', slot: 'الفترة', cake_msg: 'رسالة / تخصيص',
    allergies: 'حساسية / نظام غذائي', mode: 'الطريقة', pickup: 'الاستلام من صفاقس', delivery_mode: 'التوصيل', address: 'العنوان (الحي، الشارع، معلم)',
    zone: 'المنطقة', comment: 'ملاحظة', consent: 'أوافق على التواصل معي عبر واتساب لتأكيد طلبي',
    back: 'رجوع', next: 'التالي', send: 'إرسال الطلب', sending: 'جاري الإرسال…',
    done_title: 'طلبك جاهز', ref: 'المرجع', last_step: 'الخطوة الأخيرة: أرسله إلى أميمة عبر واتساب للتأكيد.',
    send_wa: 'أرسل عبر واتساب', copy: 'نسخ الرسالة', copied: 'تم النسخ', home: 'العودة للرئيسية',
    err_name: '3 أحرف على الأقل', err_phone: 'رقم تونسي من 8 أرقام', err_email: 'بريد غير صالح', err_date: 'اختر تاريخا', err_addr: 'العنوان مطلوب',
    err_DATE_UNAVAILABLE: 'هذا التاريخ لم يعد متاحا.', err_TOO_SOON: 'التاريخ قريب جدا: احترم الأجل الأدنى.',
    err_ORDERS_CLOSED: 'الطلبات مغلقة.', err_generic: 'حدث خطأ، أعد المحاولة.',
    closed: 'الطلبات مغلقة', pickup_info: 'الاستلام من صفاقس', loading: 'جاري التحميل…', none: 'لا نتائج.',
    occasions: ['عيد ميلاد', 'زفاف', 'عيد', 'برانش', 'استقبال مولود', 'أخرى'],
    diet: ['بدون غلوتين', 'بدون لاكتوز', 'بدون غلال جافة'],
    footer: 'صفاقس • توصيل / استلام', new_tag: 'جديد', eid_tag: 'العيد', best_tag: 'الأكثر طلبا',
    cart: 'السلة', lang: 'Français', unit_wa_hello: 'مرحبا آرتس كوزين', wa_order: 'أرغب في تقديم طلب', wa_name: 'الاسم', wa_tel: 'الهاتف',
    wa_items: 'الطلب', wa_total: 'المجموع التقديري', wa_date: 'التاريخ', wa_mode: 'الطريقة', wa_occ: 'المناسبة', wa_allergy: 'الحساسية', wa_note: 'ملاحظة', wa_thanks: 'شكرا!',
  },
};

const Ctx = createContext(null);

export function I18nProvider({ children }) {
  const [lang, setLang] = useState(() => {
    try { return localStorage.getItem('ac-lang') || 'fr'; } catch { return 'fr'; }
  });
  useEffect(() => {
    document.documentElement.lang = lang;
    document.documentElement.dir = lang === 'ar' ? 'rtl' : 'ltr';
    try { localStorage.setItem('ac-lang', lang); } catch { /* ignore */ }
  }, [lang]);
  const t = (k, ...a) => {
    const v = dict[lang][k] ?? dict.fr[k] ?? k;
    return typeof v === 'function' ? v(...a) : v;
  };
  const pick = (o, field) => (lang === 'ar' && o[`${field}_ar`]) || o[`${field}_fr`];
  return <Ctx.Provider value={{ lang, setLang, t, pick }}>{children}</Ctx.Provider>;
}

export const useI18n = () => useContext(Ctx);
