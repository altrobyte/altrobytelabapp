// The phone menu of the static pages (1 Dec 2026, founder: "why are the other options not shown on mobile"). Their header
// links are hidden on a phone, and nothing stood in for them. One button in the header opens the same list on every page.
(function () {
  var bar = document.querySelector('nav > .wrap, header.top > .wrap');
  if (!bar || document.getElementById('mnavb')) return;
  var t = ''; try { t = JSON.parse(localStorage.getItem('flutter.student_token') || '""'); } catch (e) {}
  var home = location.pathname === '/';
  var items = [
    ['Home', '/'], ['Free course', '/learn'], ['Roadmap', '/#roadmap'], ['Pricing', '/pricing'], ['Live classes', '/live-sessions'],
    ['Lab kits', '/kits'], ['Block coding', '/blocks'], ['Corporate training', '/corporate-training'], ['What we build', '/#build'],
    ['Student work', '/work'], ['Safety course', '/safety'], ['Careers', '/careers'], ['Contact', '/contact']
  ];
  var st = document.createElement('style');
  st.textContent =
    '#mnavb{display:none;flex:none;width:42px;height:42px;padding:0;border-radius:12px;border:1px solid rgba(255,255,255,.18);background:#1b2a44;' +
    'cursor:pointer;align-items:center;justify-content:center}' +
    '#mnavb svg{display:block}' +
    '#mnavb:focus-visible,#mnavp a:focus-visible{outline:2px solid #FF9A3D;outline-offset:2px}' +
    '#mnavp{position:fixed;z-index:200;left:0;right:0;bottom:0;background:rgba(5,10,20,.6)}' +
    '#mnavp[hidden]{display:none}' +
    '#mnavp .in{background:#0F1B2E;border-bottom:1px solid #22344F;max-height:100%;overflow:auto;padding:8px 20px 20px;display:grid;' +
    'grid-template-columns:1fr 1fr;column-gap:16px;overscroll-behavior:contain}' +
    '#mnavp a{display:flex;align-items:center;min-height:48px;color:#E8EEF6;font-weight:600;font-size:15.5px;text-decoration:none;border-bottom:1px solid #1c2b45}' +
    '#mnavp a.cta{grid-column:1/-1;margin-top:14px;justify-content:center;background:#FF6A1A;color:#0A1220;border:0;border-radius:12px}' +
    '@media (max-width:860px){#mnavb{display:flex}#authbtns{margin-left:auto}}' +
    // the smallest phones: Log in is in the menu, so the header keeps one button
    '@media (max-width:430px){#authbtns .btn-ghost,nav > .wrap > .btn-ghost{display:none}}' +
    '@media (max-width:400px){nav > .wrap,header.top > .wrap{gap:8px;padding-left:14px;padding-right:14px}nav > .wrap > .btn-main,header.top > .wrap > .btn-main{padding:8px 10px;font-size:12.5px;line-height:1.15;min-width:0;white-space:normal;text-align:center}}' +
    '@media (min-width:861px){#mnavp{display:none}}';
  document.head.appendChild(st);

  var b = document.createElement('button');
  b.id = 'mnavb'; b.type = 'button';
  b.setAttribute('aria-label', 'Menu'); b.setAttribute('aria-expanded', 'false'); b.setAttribute('aria-controls', 'mnavp');
  b.innerHTML = '<svg width="20" height="16" viewBox="0 0 20 16" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M1 2h18M1 8h18M1 14h18"/></svg>';
  bar.appendChild(b);
  var p = document.createElement('div');
  p.id = 'mnavp'; p.hidden = true;
  p.innerHTML = '<div class="in">' + items.map(function (i) { return '<a href="' + (home && i[1].slice(0, 2) === '/#' ? i[1].slice(1) : i[1]) + '">' + i[0] + '</a>'; }).join('') +
    (t ? '<a class="cta" href="/learn">My learning</a>' : '<a class="cta" href="/signin">Log in</a>') + '</div>';
  document.body.appendChild(p);

  function show(on) {
    var h = (bar.closest('nav, header') || bar).getBoundingClientRect();
    p.style.top = Math.max(0, h.bottom) + 'px';
    p.hidden = !on;
    b.setAttribute('aria-expanded', on ? 'true' : 'false');
    document.documentElement.style.overflow = on ? 'hidden' : '';
  }
  b.onclick = function () { show(p.hidden); };
  p.onclick = function (e) { if (e.target === p || e.target.tagName === 'A') show(false); };
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && !p.hidden) { show(false); b.focus(); } });
  window.addEventListener('resize', function () { if (!p.hidden) show(false); });
  window.addEventListener('pageshow', function () { show(false); });
})();
