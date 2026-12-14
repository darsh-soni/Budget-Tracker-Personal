/**
 * Pocket Ledger — bank alert capture for Gmail.
 *
 * Runs every 5 minutes inside your own Google account (Google Apps Script). It reads bank alert
 * emails, turns them into purchases and sends them to your Pocket Ledger `wallet` endpoint.
 * Nothing leaves Google except the amount, merchant, card name and time of each purchase.
 *
 * Setup (once):
 *   1. script.google.com → New project → paste this file.
 *   2. Project Settings (gear) → Script Properties → Add:
 *        LEDGER_API_KEY   your key from Ledger → Settings → Apple Wallet → Copy Key
 *        SELF_NAMES       (optional) your own names as they appear on e-Transfers, comma-separated,
 *                         e.g. "JANE DOE, JANE A DOE". Transfers to/from these are skipped.
 *        RBC_CARD_NAME    (optional) the RBC debit card's name in Ledger. Default "RBC Debit".
 *   3. Select `setup` in the toolbar and press Run. Allow Gmail access when asked.
 * After that it runs by itself. Select `syncNow` and Run to process right away.
 */

const LEDGER_ENDPOINT = 'https://vysztgubotvftrzrwqnw.supabase.co/functions/v1/wallet';
const LOOKBACK = '4d';          // how far back each run looks
const MIN_AGE_MINUTES = 15;     // wait this long so matching e-Transfer / payment emails can arrive first
const DONE_LABEL = 'Ledger';    // threads that produced a purchase get this label (for your reference)

// ───────────────────────── entry points ─────────────────────────

function setup() {
  const key = prop_('LEDGER_API_KEY');
  if (!/^[a-f0-9]{64}$/.test(key)) throw new Error('Add Script Property LEDGER_API_KEY (64 characters) first: Project Settings → Script Properties.');
  ScriptApp.getProjectTriggers().filter((t) => t.getHandlerFunction() === 'syncNow').forEach((t) => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('syncNow').timeBased().everyMinutes(5).create();
  GmailApp.getUserLabelByName(DONE_LABEL) || GmailApp.createLabel(DONE_LABEL);
  const r = syncNow();
  Logger.log('Setup complete. Runs every 5 minutes. First run: %s', JSON.stringify(r));
}

function syncNow() {
  const key = prop_('LEDGER_API_KEY');
  if (!key) throw new Error('Missing Script Property LEDGER_API_KEY.');
  const seen = loadSeen_();
  const context = buildContext_();
  const results = { logged: 0, duplicate: 0, skipped: 0, errors: 0, waiting: 0 };

  for (const source of SOURCES) {
    for (const thread of GmailApp.search(source.query + ' newer_than:' + LOOKBACK, 0, 100)) {
      for (const msg of thread.getMessages()) {
        const id = msg.getId();
        if (seen[id] || !source.match(msg)) continue;
        if (Date.now() - msg.getDate().getTime() < MIN_AGE_MINUTES * 60000) { results.waiting++; continue; }
        const body = msg.getPlainBody() || '';
        let purchase = null;
        try { purchase = source.parse(msg, body, context); } catch (e) { Logger.log('Parse error %s: %s', id, e); }
        if (!purchase) { seen[id] = Date.now(); results.skipped++; continue; }
        if (purchase.skip) { Logger.log('Skipped %s: %s', id, purchase.skip); seen[id] = Date.now(); results.skipped++; continue; }
        const status = send_(key, purchase, msg);
        if (status === 201 || status === 200) { results.logged++; seen[id] = Date.now(); thread.addLabel(GmailApp.getUserLabelByName(DONE_LABEL) || GmailApp.createLabel(DONE_LABEL)); }
        else if (status === 409) { results.duplicate++; seen[id] = Date.now(); }
        else if (status === 422 || status === 400) { results.errors++; seen[id] = Date.now(); }
        else { results.errors++; } // 401 / 5xx / network: try again next run
      }
    }
  }
  saveSeen_(seen);
  Logger.log(JSON.stringify(results));
  return results;
}

// ───────────────────────── sources ─────────────────────────

const SOURCES = [
  {
    // RBC Royal Bank: "A withdrawal of $23.26 was debited from your bank account Chequing."
    name: 'RBC withdrawal',
    query: 'from:alerts.rbc.com subject:"Withdrawal Warning"',
    match: (m) => /alerts\.rbc\.com/i.test(m.getFrom()) && /Withdrawal Warning/i.test(m.getSubject()),
    parse: (m, body, ctx) => {
      const amt = /withdrawal of\s*\$?\s*([\d,]+\.\d{2})/i.exec(body);
      if (!amt) return null;
      const cents = toCents_(amt[1]);
      const account = (/Account:\s*\n?\s*([^\n]+)/i.exec(body) || [])[1] || 'Chequing';
      const when = m.getDate();
      const transfer = findNear_(ctx.transfers, cents, when, 2);
      if (transfer && transfer.self) return { skip: 'transfer between your own accounts' };
      if (findNear_(ctx.cardPayments, cents, when, 4)) return { skip: 'credit card bill payment' };
      if (transfer) return { cents, merchant: 'e-Transfer to ' + titleCase_(transfer.name), card: prop_('RBC_CARD_NAME') || 'RBC Debit', when, note: 'Interac e-Transfer · RBC ' + account.trim() };
      return { cents, merchant: 'RBC Debit purchase', card: prop_('RBC_CARD_NAME') || 'RBC Debit', when, note: 'From RBC alert · ' + account.trim() + ' · rename me' };
    },
  },
  {
    // Card purchase alerts that state an amount AND a merchant (Amex, TD, Scotia, CIBC, BMO, Wealthsimple, Neo, KOHO…).
    name: 'Card purchase alert',
    query: '(from:americanexpress.com OR from:td.com OR from:scotiabank.com OR from:cibc.com OR from:bmo.com OR from:wealthsimple.com OR from:neofinancial.com OR from:koho.ca OR from:tangerine.ca OR from:pcfinancial.ca) subject:(purchase OR transaction OR charge OR spent OR "card was used")',
    match: (m) => !/offer|points|plan|upgrade|bonus|statement|survey|opinion|frozen|declined/i.test(m.getSubject()),
    parse: (m, body) => {
      const text = body.replace(/ /g, ' ');
      let cents = null, merchant = null;
      const fields = { amount: /(?:Amount|Purchase amount|Transaction amount)\s*:?\s*\n?\s*(?:CA)?\$\s*([\d,]+\.\d{2})/i, merchant: /(?:Merchant|Merchant name|Where|Store)\s*:?\s*\n?\s*([^\n]{2,60})/i };
      const a = fields.amount.exec(text), mm = fields.merchant.exec(text);
      if (a && mm) { cents = toCents_(a[1]); merchant = mm[1].trim(); }
      if (!cents) {
        const s = /(?:purchase|charge|transaction|payment|spent)\s+(?:of\s+)?(?:CA)?\$\s*([\d,]+\.\d{2})[^\n]{0,40}?\s+at\s+([A-Za-z0-9][^\n]{1,60}?)(?=\s+on\s|\.\s|\.$|\n|$)/i.exec(text);
        if (s) { cents = toCents_(s[1]); merchant = s[2].trim(); }
      }
      if (!cents || !merchant) return null;
      const card = issuerName_(m.getFrom()) + ((/ending(?: in)?:?\s*(\d{4,6})/i.exec(text) || [])[1] ? ' ' + /ending(?: in)?:?\s*(\d{4,6})/i.exec(text)[1].slice(-4) : '');
      return { cents, merchant, card, when: m.getDate(), note: 'From ' + issuerName_(m.getFrom()) + ' alert' };
    },
  },
];

// ───────────────────────── context: e-Transfers and card payments ─────────────────────────

function buildContext_() {
  const selfNames = (prop_('SELF_NAMES') || '').split(',').map((s) => norm_(s)).filter(Boolean);
  const isSelf = (name) => selfNames.some((s) => s && (norm_(name) === s || norm_(name).includes(s) || s.includes(norm_(name))));
  const transfers = [];
  for (const t of GmailApp.search('from:payments.interac.ca newer_than:7d', 0, 100)) {
    for (const m of t.getMessages()) {
      const subj = m.getSubject();
      let r;
      if ((r = /Your \$([\d,]+\.\d{2}) transfer to (.+?) has been/i.exec(subj))) transfers.push({ cents: toCents_(r[1]), name: r[2], when: m.getDate(), self: isSelf(r[2]) });
      else if ((r = /^Interac e-Transfer: (.+?) has accepted your transfer of \$([\d,]+\.\d{2})/i.exec(subj))) transfers.push({ cents: toCents_(r[2]), name: r[1], when: m.getDate(), self: isSelf(r[1]) });
      else if ((r = /You've received \$([\d,]+\.\d{2}) from (.+?) and/i.exec(subj))) { if (isSelf(r[2])) transfers.push({ cents: toCents_(r[1]), name: r[2], when: m.getDate(), self: true }); }
      else if ((r = /(.+?) sent you \$([\d,]+\.\d{2})/i.exec(subj.replace(/^Interac e-Transfer:\s*/i, '')))) { if (isSelf(r[1])) transfers.push({ cents: toCents_(r[2]), name: r[1], when: m.getDate(), self: true }); }
    }
  }
  const cardPayments = [];
  for (const t of GmailApp.search('newer_than:7d subject:("payment received" OR "received your payment" OR "payment has been received" OR "thank you for your payment")', 0, 50)) {
    for (const m of t.getMessages()) {
      const r = /\$\s*([\d,]+\.\d{2})/.exec(m.getSubject() + ' ' + (m.getPlainBody() || '').slice(0, 2000));
      if (r) cardPayments.push({ cents: toCents_(r[1]), when: m.getDate() });
    }
  }
  return { transfers, cardPayments };
}

// ───────────────────────── helpers ─────────────────────────

function send_(key, p, msg) {
  try {
    const res = UrlFetchApp.fetch(LEDGER_ENDPOINT, {
      method: 'post',
      contentType: 'application/json',
      headers: { 'X-Api-Key': key },
      payload: JSON.stringify({ amount: (p.cents / 100).toFixed(2), merchant: p.merchant, card: p.card, timestamp: p.when.toISOString(), note: p.note, source: 'email' }),
      muteHttpExceptions: true,
    });
    const code = res.getResponseCode();
    if (code >= 300 && code !== 409) Logger.log('Ledger answered %s for "%s": %s', code, msg.getSubject(), res.getContentText().slice(0, 300));
    return code;
  } catch (e) {
    Logger.log('Network error: %s', e);
    return 0;
  }
}

function findNear_(list, cents, when, days) {
  return list.find((x) => x.cents === cents && Math.abs(x.when.getTime() - when.getTime()) <= days * 86400000) || null;
}
function toCents_(s) { return Math.round(parseFloat(String(s).replace(/,/g, '')) * 100); }
function norm_(s) { return String(s || '').toUpperCase().replace(/\(.*?\)/g, ' ').replace(/[^A-Z ]/g, ' ').replace(/\s+/g, ' ').trim(); }
function titleCase_(s) { return String(s).toLowerCase().replace(/\b[a-z]/g, (c) => c.toUpperCase()).replace(/\s*\(.*\)\s*$/, ''); }
function issuerName_(from) {
  const map = { americanexpress: 'Amex', td: 'TD', scotiabank: 'Scotiabank', cibc: 'CIBC', bmo: 'BMO', wealthsimple: 'Wealthsimple', neofinancial: 'Neo', koho: 'KOHO', tangerine: 'Tangerine', pcfinancial: 'PC Financial' };
  const k = Object.keys(map).find((x) => from.toLowerCase().includes(x));
  return k ? map[k] : 'Card';
}
function prop_(k) { return (PropertiesService.getScriptProperties().getProperty(k) || '').trim(); }
function loadSeen_() { try { return JSON.parse(PropertiesService.getScriptProperties().getProperty('SEEN') || '{}'); } catch (e) { return {}; } }
function saveSeen_(seen) {
  const cutoff = Date.now() - 10 * 86400000;   // forget ids older than 10 days (beyond LOOKBACK)
  const kept = {};
  Object.keys(seen).filter((k) => seen[k] > cutoff).slice(-400).forEach((k) => (kept[k] = seen[k]));
  PropertiesService.getScriptProperties().setProperty('SEEN', JSON.stringify(kept));
}
