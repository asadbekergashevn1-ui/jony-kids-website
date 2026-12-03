// Jony Kids — lead -> Telegram bot notification + XN-CRM web-lead.
// Secrets (TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID, CRM_WEB_LEAD_URL) live only in
// Vercel env vars, never in the client (repo is public).
export default async function handler(req, res) {
  if (req.method !== 'POST') {
    res.status(405).json({ ok: false, error: 'method' });
    return;
  }
  try {
    let b = req.body;
    if (!b || typeof b === 'string') { try { b = JSON.parse(b || '{}'); } catch (_) { b = {}; } }

    const name = (b.name || '').toString().slice(0, 200);
    const phone = (b.phone || '').toString().slice(0, 60);
    const course = (b.course || '').toString().slice(0, 120);
    const source = (b.source || '').toString().slice(0, 120);
    const inTermiz = (b.in_termiz || '').toString().slice(0, 60);
    const pageUrl = (b.page_url || '').toString().slice(0, 500);

    // Reklama belgilari (brauzerdan keladi, bo'lmasligi ham mumkin) — qaysi
    // kampaniya lid keltirganini menejer darhol ko'rishi uchun.
    const at = (b.attrib && typeof b.attrib === 'object' && !Array.isArray(b.attrib)) ? b.attrib : {};
    const pick = (v) => (v == null ? '' : String(v).slice(0, 80));
    const adBits = [pick(at.utm_source), pick(at.utm_campaign), pick(at.utm_content)].filter(Boolean).join(' / ');
    const adText = adBits + (at.fbc ? (adBits ? ' · ' : '') + 'Meta klik' : '');

    // minimal guard: need at least a phone or a name
    if (!phone && !name) { res.status(400).json({ ok: false, error: 'empty' }); return; }

    const esc = (s) => String(s == null || s === '' ? '—' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
    const now = new Date().toLocaleString('uz-UZ', {
      timeZone: 'Asia/Tashkent', year: 'numeric', month: '2-digit',
      day: '2-digit', hour: '2-digit', minute: '2-digit'
    });

    // ---------- Telegram ----------
    const token = process.env.TELEGRAM_BOT_TOKEN;
    // TELEGRAM_CHAT_ID may hold several comma-separated chat ids → every one gets the lead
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
    // Maydon nomlari CRM'ning forma o'qigichiga mos: phone / name / course /
    // page / utm_* tanib olinadi, qolgani lidning izohiga yozib qo'yiladi.
    // DIQQAT: "website", "honeypot", "hp", "gotcha" nomli maydon YUBORILMASIN —
    // CRM ularni bot tuzog'i deb biladi va lidni spam sifatida tashlab yuboradi.
    const crmUrl = (process.env.CRM_WEB_LEAD_URL || '').trim();
    const crmBody = {
      phone: phone,
      name: name,
      course: course,
      page: pageUrl,
      'Termizda yashaydi': inTermiz,
      'Forma': source
    };
    if (at.fbc) crmBody['Meta klik'] = 'ha';
    ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'utm_term'].forEach(function (k) {
      const v = pick(at[k]);
      if (v) crmBody[k] = v;
    });
    Object.keys(crmBody).forEach(function (k) { if (!crmBody[k]) delete crmBody[k]; });

    async function pushCrm() {
      if (!crmUrl) return { skipped: 'noconfig' };
      if (!phone) return { skipped: 'nophone' };
      let last = 'network';
      // Uy serveri bir lahzaga yetib kelmasa — bir marta qayta urinamiz.
      for (let attempt = 0; attempt < 2; attempt++) {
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
          // 4xx — kalit/sozlama xatosi, qayta urinish foyda bermaydi
          if (r.status >= 400 && r.status < 500) {
            return { ok: false, error: (j && (j.code || j.message)) || ('HTTP ' + r.status) };
          }
          last = 'HTTP ' + r.status;
        } catch (_) {
          last = 'ulanmadi';
        }
      }
      return { ok: false, error: last };
    }

    // Ikkisi parallel ketadi: CRM sekinlashsa ham Telegram xabari kechikmaydi.
    const [tgResults, crm] = await Promise.all([tg(text), pushCrm()]);

    // CRM qabul qilmasa — menejer qo'lda kiritib qo'yishi uchun ogohlantiramiz.
    if (crm && crm.ok === false) {
      await tg(
        "⚠️ <b>Lid CRM'ga tushmadi</b> (" + esc(crm.error) + ")\n" +
        '👤 ' + esc(name) + ' · 📞 ' + esc(phone) + '\n' +
        "Iltimos, CRM'ga qo'lda kiritib qo'ying."
      ).catch(function () { });
    }

    res.status(200).json({
      ok: tgResults.some(function (r) { return r && r.ok; }),
      crm: crm && crm.ok === true ? (crm.status || 'ok') : (crm && (crm.error || crm.skipped)) || 'off'
    });
  } catch (e) {
    res.status(200).json({ ok: false, error: 'exception' });
  }
}
