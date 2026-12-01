// Who enrolled or registered, in the corner of the home page (1 Dec 2026, founder). The old app home had this and the static
// home did not. Real rows only, from /activity-feed (names already masked there), each with its real date; nothing if it fails.
(function () {
  try { if (sessionStorage.getItem('act_closed')) return; } catch (e) {}
  var begun = false;
  function rows(d) {
    var now = Date.now(), seen = {}, list = [];
    var all = (d && d.activity || []).filter(function (x) {
      return x.student_name && x.target && x.timestamp && !/^(someone|unknown|test|demo|pawan|maran|altro)/i.test(x.student_name) &&
        now - new Date(x.timestamp) < 60 * 864e5;
    });
    // A live registration also gives the course, so one person can have two rows on one day: the one they chose is shown.
    var rank = function (x) { return /^(joined|booked)/.test(x.action) ? 0 : x.action === 'registered for' ? 1 : 2; };   // a plan bought says more than the course it opened
    all.sort(function (a, b) { return rank(a) - rank(b); });
    all.forEach(function (x) { var k = x.student_name + x.timestamp.slice(0, 10); if (!seen[k]) { seen[k] = 1; list.push(x); } });
    list.sort(function (a, b) { return a.timestamp < b.timestamp ? 1 : -1; });
    return list.slice(0, 12);
  }
  function show(list) { if (!begun && list.length) { begun = true; start(list); } }
  // Asked for at once (it waited five seconds before, and the founder found it slow); on a later visit of the day the last
  // answer shows without waiting for the server.
  function load() {
    var old = null;
    try { old = JSON.parse(localStorage.getItem('act_feed') || 'null'); } catch (e) {}
    if (old && Date.now() - old.at < 864e5) setTimeout(function () { show(rows(old.d)); }, 600);
    fetch('https://edu.altrobytelab.com/activity-feed?limit=30').then(function (r) { return r.ok ? r.json() : null; }).then(function (d) {
      if (!d) return;
      try { localStorage.setItem('act_feed', JSON.stringify({ at: Date.now(), d: d })); } catch (e) {}
      show(rows(d));
    }).catch(function () {});
  }
  function start(list) {
    var st = document.createElement('style');
    st.textContent =
      '#act{position:fixed;z-index:55;left:18px;bottom:18px;max-width:min(330px,calc(100vw - 110px));box-sizing:border-box;display:flex;gap:10px;align-items:center;' +
      'background:#fff;color:#14213a;border-radius:16px;padding:10px 6px 10px 12px;box-shadow:0 12px 30px -8px rgba(0,0,0,.55);font-size:13px;line-height:1.35;' +
      'opacity:0;visibility:hidden;transform:translateY(12px);transition:opacity .35s,transform .35s,visibility .35s}' +
      '#act.on{opacity:1;visibility:visible;transform:none}' +
      '#act i{flex:none;width:28px;height:28px;border-radius:50%;background:#d9f5e5;display:grid;place-items:center}' +
      '#act .tx{min-width:0}#act .l{display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}' +
      '#act small{display:block;color:#5b6880;font-size:11.5px;margin-top:1px}' +
      '#act button{flex:none;width:36px;height:36px;border:0;background:none;color:#5b6880;font-size:18px;line-height:1;cursor:pointer;border-radius:50%;padding:0}' +
      '#act button:focus-visible{outline:2px solid #FF6A1A}' +
      // a phone: slim, so it covers little of the page
      '@media (max-width:560px){#act{left:12px;bottom:14px;padding:5px 2px 5px 10px;gap:8px;font-size:12px;line-height:1.3;border-radius:14px;max-width:calc(100vw - 96px)}#act i{width:22px;height:22px}#act small{font-size:10.5px;margin:0}#act button{width:34px;height:34px}}' +
      '@media (prefers-reduced-motion:reduce){#act{transition:none;transform:none}}';
    document.head.appendChild(st);
    var el = document.createElement('div');
    el.id = 'act';
    el.innerHTML = '<i aria-hidden="true"><svg width="14" height="14" viewBox="0 0 24 24" fill="#12a150"><path d="M13 2 4 14h6l-1 8 9-12h-6z"/></svg></i>' +
      '<div class="tx"><span class="l"><b></b><span></span><b></b></span><small></small></div><button type="button" aria-label="Close">&times;</button>';
    document.body.appendChild(el);
    var b = el.querySelectorAll('b'), mid = el.querySelector('.l span'), small = el.querySelector('small'), i = 0, timer;
    el.querySelector('button').onclick = function () { clearTimeout(timer); el.remove(); try { sessionStorage.setItem('act_closed', '1'); } catch (e) {} };
    // a new person every 3 seconds (founder), each once; then it goes away, so it does not cover the page the whole visit
    (function next() {
      if (i >= list.length) { el.remove(); return; }
      var x = list[i++];
      b[0].textContent = x.student_name; mid.textContent = ' ' + x.action + ' '; b[1].textContent = /live demo/i.test(x.target) ? 'a free live demo' : x.target;
      small.textContent = new Date(x.timestamp).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' });
      el.classList.add('on');
      timer = setTimeout(next, 3000);
    })();
  }
  load();
})();
