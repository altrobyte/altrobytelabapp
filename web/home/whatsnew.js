// What's new, on top of the home page (2 Dec 2026, founder: "open it and see the latest programmes and offers"). The same
// items as the old app home's strip, edited in the admin under Home strip: a link opens, an update is a line of news.
// Drawn at once from the last visit, then refreshed; nothing is shown if there is nothing to show.
(function () {
  var box = document.getElementById('whatsnew'); if (!box) return;
  var ICON = { whatsapp: '💬', youtube: '▶️', scholarship: '🎓', safety: '🦺', linkedin: '💼', instagram: '📷', workshop: '🛠️', internship: '🎯', offer: '🏷️' };
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  function href(u) { u = String(u || '').trim(); return /^(https?:\/\/|\/)/.test(u) ? u : ''; }
  function draw(items) {
    items = (items || []).filter(function (i) { return i && i.label; });
    if (!items.length) { box.hidden = true; return; }
    var fresh = Date.now() - 14 * 864e5;
    box.innerHTML = '<div class="wrap"><span class="wn-h">What\'s new</span><div class="wn-row">' + items.map(function (i) {
      var u = href(i.url), out = /^https?:/.test(u) && u.indexOf(location.host) < 0;
      var isNew = i.created_at && new Date(i.created_at).getTime() > fresh;
      var inner = '<span class="wn-ic">' + (ICON[i.icon] || (i.item_type === 'update' ? '📣' : '✨')) + '</span>' + (isNew ? '<b class="wn-new">NEW</b>' : '') + '<span class="wn-t">' + esc(isNew ? String(i.label).replace(/^new\s*[:!-]\s*/i, '') : i.label) + '</span>' + (u ? '<span class="wn-go">→</span>' : '');
      return u ? '<a class="wn-i" href="' + esc(u) + '"' + (out ? ' target="_blank" rel="noopener"' : '') + '>' + inner + '</a>' : '<span class="wn-i">' + inner + '</span>';
    }).join('') + '</div></div>';
    box.hidden = false;
    rotate();
  }
  // A phone shows one item at a time, the next every 4 seconds (a row to swipe was not found), with dots to pick one.
  var timer = null, at = 0;
  function rotate() {
    clearInterval(timer);
    var all = box.querySelectorAll('.wn-i'), row = box.querySelector('.wn-row'); if (!row) return;
    var dots = document.createElement('span'); dots.className = 'wn-dots';
    dots.innerHTML = Array.prototype.map.call(all, function (_, k) { return '<button type="button" aria-label="Item ' + (k + 1) + '"></button>'; }).join('');
    row.parentNode.appendChild(dots);
    var show = function (k) { at = (k + all.length) % all.length; Array.prototype.forEach.call(all, function (el, j) { el.classList.toggle('on', j === at); });
      Array.prototype.forEach.call(dots.children, function (d, j) { d.classList.toggle('on', j === at); }); };
    Array.prototype.forEach.call(dots.children, function (d, j) { d.onclick = function () { show(j); clearInterval(timer); }; });
    show(at);
    if (all.length > 1 && !(window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches)) timer = setInterval(function () { if (!document.hidden) show(at + 1); }, 4000);
  }
  var old = null; try { old = JSON.parse(localStorage.getItem('home_strip') || 'null'); } catch (e) {}
  if (old) draw(old);
  fetch('https://edu.altrobytelab.com/home-strip').then(function (r) { return r.ok ? r.json() : null; }).then(function (d) {
    if (!d) return;
    try { localStorage.setItem('home_strip', JSON.stringify(d.items || [])); } catch (e) {}
    draw(d.items);
  }).catch(function () {});
})();
