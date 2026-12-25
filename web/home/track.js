// Sales funnel for the static sales pages (23 Dec 2026): who saw the fees and which plan they tapped. It uses the event
// names the server already accepts; read it in the admin sales funnel. Counting never blocks a click.
(function () {
  var page = (location.pathname.replace(/\/+$/, '').split('/')[1] || 'home').slice(0, 20);
  function send(ev, detail) {
    if (!/(^|\.)altrobytelab\.com$/.test(location.hostname)) return;      // never count local previews
    try {
      var v = localStorage.getItem('altro_visitor');
      if (!v) { v = Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 8); localStorage.setItem('altro_visitor', v); }
      fetch('https://edu.altrobytelab.com/funnel/event', { method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ event: ev, visitor_id: v, detail: String(detail || '').slice(0, 80) }), keepalive: true }).catch(function () {});
    } catch (e) {}
  }
  if (/^(pricing|plans|unlock)$/.test(page)) send('unlock_view', page);
  document.addEventListener('click', function (e) {
    var a = e.target.closest && e.target.closest('a'); if (!a) return;
    var h = a.getAttribute('href') || '', plan = a.getAttribute('data-join');
    if (!plan && /plan=token/.test(h)) plan = 'seat';
    if (!plan && /wa\.me\//.test(h)) plan = 'whatsapp';
    if (!plan && /^\/live-sessions/.test(h)) plan = 'demo';
    if (plan) send('plan_click', plan + ' @' + page);
  }, true);
})();
