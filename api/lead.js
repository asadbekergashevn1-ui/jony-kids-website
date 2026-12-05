// Jony Kids — ariza (lid) qabul qiluvchi server funksiyasi.
//   1) Telegram'ga xabar beradi (avvalgidek),
//   2) arizani XN-CRM'ga Meta belgilari bilan birga uzatadi.
// Maxfiy qiymatlar (TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID, CRM_LEAD_URL) faqat
// Vercel muhit o'zgaruvchilarida turadi — repo ochiq, kodda hech qachon emas.
// Brauzerdan CRM'ga to'g'ridan-to'g'ri yuborilmaydi: manzildagi kalit = parol.
export default async function handler(req, res) {
  if (req.method !== 'POST') {
    res.status(405).json({ ok: false, error: 'method' });
    return;
  }
  try {
    let b = req.body;
    if (!b || typeof b === 'string') { try { b = JSON.parse(b || '{}'); } catch (_) { b = {}; } }

    const str = (v, n) => (v == null ? '' : String(v).slice(0, n));
    const name = str(b.name, 200);
    const phone = str(b.phone, 60);
    const course = str(b.course, 120);
    const source = str(b.source, 120);
    const inTermiz = str(b.in_termiz, 60);
    const pageUrl = str(b.page_url || b.page, 500);
    const eventId = str(b.event_id, 80);
    const honeypot = str(b.website, 200);   // yashirin maydon: faqat bot to'ldiradi
    const eventTime = Number(b.event_time) > 0 ? Math.floor(Number(b.event_time)) : Math.floor(Date.now() / 1000);

    // Reklama belgilari (brauzerdan keladi, bo'lmasligi ham mumkin) — qaysi
    // kampaniya lid keltirganini menejer darhol ko'rishi uchun.
    const at = (b.attrib && typeof b.attrib === 'object' && !Array.isArray(b.attrib)) ? b.attrib : {};
    const pick = (k) => str(at[k] != null ? at[k] : b[k], 300);
    const adBits = [pick('utm_source'), pick('utm_campaign'), pick('utm_content')].filter(Boolean).join(' / ');
    const adText = adBits + (pick('fbc') ? (adBits ? ' · ' : '') + 'Meta klik' : '');

    // minimal guard: need at least a phone or a name
    if (!phone && !name) { res.status(400).json({ ok: false, error: 'empty' }); return; }

    // ---------- So'rovning o'zidan olinadigan Meta belgilari ----------
    // Forma o'z domenimizdagi /api/lead'ga ketgani uchun Pixel qo'ygan
    // _fbc / _fbp cookie'lari so'rov bilan birga keladi.
    const cookies = (() => {
      const out = {};
      str(req.headers && req.headers.cookie, 4000).split(';').forEach(function (part) {
        const i = part.indexOf('=');
        if (i > 0) out[part.slice(0, i).trim()] = decodeURIComponent(part.slice(i + 1).trim());
      });
      return out;
    })();
    const h = (n) => str(req.headers && req.headers[n], 500);
    // Foydalanuvchining IP'si — Vercel serverining emas: x-forwarded-for dagi birinchisi.
    const clientIp = (h('x-forwarded-for').split(',')[0] || '').trim() || h('x-real-ip');
    const userAgent = str(b.user_agent || h('user-agent'), 400);
    const fbc = cookies._fbc || pick('fbc');
    const fbp = cookies._fbp || pick('fbp');

    const esc = (s) => String(s == null || s === '' ? '—' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
    const now = new Date().toLocaleString('uz-UZ', {
      timeZone: 'Asia/Tashkent', year: 'numeric', month: '2-digit',
      day: '2-digit', hour: '2-digit', minute: '2-digit'
    });

    // ---------- Telegram ----------
    const token = process.env.TELEGRAM_BOT_TOKEN;
    // TELEGRAM_CHAT_ID bir nechta chat id ni vergul bilan saqlashi mumkin → har biriga ketadi
    const chats = (process.env.TELEGRAM_CHAT_ID || '').split(',').map(function (s) { return s.trim(); }).filter(Boolean);

    function tg(text) {
      if (!token || !chats.length) return Promise.resolve([]);
      return Promise.all(chats.map(function (cid) {
        return fetch('https://api.telegram.org/bot' + token + '/sendMessage', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ chat_id: cid, parse_mode: 'HTML', disable_web_page_preview: true, text })
        }).then(function (r) { return r.json(); }).catch(function () { return { ok: false }; });
      }));
    }

    const text =
      '🆕 <b>Yangi lid — Jony Kids</b>\n\n' +
      '👤 <b>Ism:</b> ' + esc(name) + '\n' +
      '📞 <b>Telefon:</b> ' + esc(phone) + '\n' +
      '📚 <b>Guruh / kurs:</b> ' + esc(course) + '\n' +
      '📍 <b>Termizda yashaydimi:</b> ' + esc(inTermiz) + '\n' +
      '🔗 <b>Manba:</b> ' + esc(source) + '\n' +
      (adText ? '📣 <b>Reklama:</b> ' + esc(adText) + '\n' : '') +
      '🕒 ' + now;

    // ---------- XN-CRM (crm.jonykids.uz) ----------
    // Maydon nomlari TZ bo'yicha. Bo'sh qiymat umuman yuborilmaydi.
    // DIQQAT: "website" nomi faqat spam tuzog'i uchun — boshqa maqsadda ishlatilmasin.
    const crmUrl = (process.env.CRM_LEAD_URL || process.env.CRM_WEB_LEAD_URL || '').trim();
    const crmBody = {
      phone: phone,
      parent: name,
      course: course,
      page: pageUrl,
      event_source_url: pageUrl,   // CAPI shu nom bilan kutadi
      utm_source: pick('utm_source'),
      utm_medium: pick('utm_medium'),
      utm_campaign: pick('utm_campaign'),
      utm_content: pick('utm_content'),
      utm_term: pick('utm_term'),
      utm_id: pick('utm_id'),
      fbc: fbc,
      fbp: fbp,
      fbclid: pick('fbclid'),
      client_ip: clientIp,
      user_agent: userAgent,
      event_id: eventId,
      event_time: eventTime,
      website: honeypot,
      // Formadagi qolgan savollar — CRM ularni lid izohiga yozib qo'yadi.
      'Termizda yashaydi': inTermiz,
      'Forma': source
    };
    Object.keys(crmBody).forEach(function (k) {
      const v = crmBody[k];
      if (v === '' || v === null || v === undefined) delete crmBody[k];
    });

    // Telefon bo'lmasa CRM 400 qaytaradi — bekorga urinmaymiz.
    // 5xx yoki javobsizlikda 1 va 3 soniyadan keyin qayta urinamiz; CRM bir xil
    // telefonni 10 daqiqa ichida ikkinchi marta lid qilmaydi, ya'ni xavfsiz.
    async function pushCrm() {
      if (!crmUrl) return { skipped: 'noconfig' };
      if (!phone) return { skipped: 'nophone' };
      let last = 'unreachable';
      for (const wait of [0, 1000, 3000]) {
        if (wait) await new Promise(function (r) { setTimeout(r, wait); });
        try {
          const r = await fetch(crmUrl, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(crmBody),
            signal: AbortSignal.timeout(5000)
          });
          const j = await r.json().catch(function () { return null; });
          if (r.ok && j && j.success) {
            return { ok: true, status: (j.data && j.data.status) || 'CREATED' };
          }
          if (r.status < 500) {
            // Sozlama xatosi (kalit, o'chirilgan sayt) — qayta urinish foyda bermaydi.
            // Log'ga faqat kod yoziladi: telefon, ism va IP hech qachon emas.
            const code = (j && (j.code || j.message)) || ('HTTP ' + r.status);
            console.error('CRM rejected lead', r.status, code);
            return { ok: false, error: code };
          }
          last = 'HTTP ' + r.status;
        } catch (_) {
          last = 'unreachable';
        }
      }
      console.error('CRM lead failed:', last);
      return { ok: false, error: last };
    }

    // Ikkisi parallel ketadi: biri ikkinchisini to'xtatmaydi.
    const [tgResults, crm] = await Promise.all([tg(text), pushCrm()]);

    // CRM qabul qilmasa — ariza yo'qolmasligi uchun menejerga aytamiz.
    if (crm && crm.ok === false) {
      await tg(
        "⚠️ <b>Lid CRM'ga tushmadi</b> (" + esc(crm.error) + ")\n" +
        '👤 ' + esc(name) + ' · 📞 ' + esc(phone) + '\n' +
        "Iltimos, CRM'ga qo'lda kiritib qo'ying."
      ).catch(function () { });
    }

    // Foydalanuvchiga CRM holati ko'rsatilmaydi — forma har doim rahmat deydi.
    res.status(200).json({
      ok: tgResults.some(function (r) { return r && r.ok; }),
      crm: crm && crm.ok === true ? (crm.status || 'ok') : (crm && (crm.error || crm.skipped)) || 'off'
    });
  } catch (e) {
    res.status(200).json({ ok: false, error: 'exception' });
  }
}
