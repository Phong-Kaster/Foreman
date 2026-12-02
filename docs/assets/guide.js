/* The Foreman guide: one script for every page. BOOK is the table of contents; a page or a
   section added to README goes here too (.claude/guide-parity.md). */
(function(){
  'use strict';
  var BOOK = [
    {
      "file": "index.html",
      "vi": "1. Nó là gì?",
      "en": "1. What is it?",
      "sections": [
        [
          "eli5",
          "Giải thích như cho trẻ 5 tuổi",
          "Explain it like I'm five"
        ],
        [
          "grownup",
          "Phiên bản người lớn",
          "The grown-up version"
        ]
      ]
    },
    {
      "file": "how-to-use.html",
      "vi": "2. Cách dùng",
      "en": "2. How to use it",
      "sections": [
        [
          "before-you-start",
          "Trước khi bắt đầu",
          "Before you start"
        ],
        [
          "install",
          "Cài đặt một lần",
          "Install once per repo"
        ],
        [
          "start-a-run",
          "Bắt đầu một lần chạy",
          "Then start a run"
        ],
        [
          "choose-a-mode",
          "Chọn chế độ chạy",
          "Choosing a mode"
        ],
        [
          "what-happens-next",
          "Điều gì xảy ra tiếp theo",
          "What happens next"
        ],
        [
          "watching",
          "Theo dõi khi nó chạy",
          "Watching it work"
        ],
        [
          "when-it-stops",
          "Khi nó dừng lại",
          "When it stops"
        ],
        [
          "reviewing",
          "Review và merge",
          "Reviewing and merging"
        ],
        [
          "real-run",
          "Một lần chạy thật",
          "A real run"
        ],
        [
          "when-not",
          "Khi nào KHÔNG nên dùng",
          "When not to use it"
        ]
      ]
    },
    {
      "file": "loop-engineering.html",
      "vi": "3. Loop engineering",
      "en": "3. Loop engineering",
      "sections": [
        [
          "forgetful-builder",
          "Người thợ hay quên",
          "The forgetful builder"
        ],
        [
          "five-words",
          "Chiếc đồng hồ biết 5 từ",
          "A timer that knows five words"
        ],
        [
          "the-exam",
          "Bài thi bạn tự viết",
          "The exam you write"
        ],
        [
          "three-minds",
          "Ba bộ óc khác nhau",
          "Three different minds"
        ],
        [
          "keyring",
          "Chùm chìa khoá có ghi chú",
          "A keyring with notes"
        ],
        [
          "paper-trail",
          "Dấu vết trên giấy",
          "Paper trail"
        ],
        [
          "word-swaps",
          "Đổi từ",
          "Word swaps"
        ]
      ]
    },
    {
      "file": "how-it-works.html",
      "vi": "4. Cách Foreman hoạt động",
      "en": "4. How Foreman works",
      "sections": [
        [
          "how-processes",
          "Hai tiến trình",
          "Two processes"
        ],
        [
          "how-lifecycle",
          "Vòng đời một lần chạy",
          "The life of a run"
        ],
        [
          "how-iteration",
          "Một Iteration, từng bước",
          "One Iteration, step by step"
        ],
        [
          "how-roles",
          "Các vai",
          "The roles"
        ],
        [
          "how-models",
          "Model nào, khi nào, vì sao",
          "Which model, when, why"
        ],
        [
          "how-enforced",
          "Ép bằng code",
          "Enforced by code"
        ],
        [
          "how-tokens",
          "Token đi đâu",
          "Where the tokens go"
        ],
        [
          "how-files",
          "Các file một lần chạy ghi",
          "The files a run writes"
        ]
      ]
    },
    {
      "file": "repository.html",
      "vi": "Nội dung repo",
      "en": "What's in this repo",
      "sections": [
        [
          "repo-structure",
          "Cấu trúc repo Foreman",
          "Foreman's own structure"
        ],
        [
          "your-repo",
          "Trong repo của bạn",
          "In your repo"
        ]
      ]
    },
    {
      "file": "dependencies.html",
      "vi": "Foreman dùng những gì",
      "en": "What Foreman depends on",
      "sections": [
        [
          "deps-tools",
          "Công cụ của Foreman",
          "Foreman's own tools"
        ],
        [
          "deps-libraries",
          "Thư viện thêm vào repo",
          "Libraries for your repo"
        ],
        [
          "deps-skills",
          "Skill cài vào repo",
          "Skills for your repo"
        ]
      ]
    },
    {
      "file": "status.html",
      "vi": "Trạng thái",
      "en": "Status",
      "sections": []
    }
  ];

  var root = document.documentElement;
  var here = location.pathname.split('/').pop() || 'index.html';
  if (here.indexOf('.html') < 0) here = 'index.html';
  var at = BOOK.findIndex(function(p){ return p.file === here; });
  if (at < 0) at = 0;

  /* A link written before the guide was split (index.html#how-iteration) still lands. */
  var wanted = decodeURIComponent(location.hash.slice(1));
  if (wanted && !document.getElementById(wanted)) {
    for (var i = 0; i < BOOK.length; i++) {
      var owns = BOOK[i].sections.some(function(s){ return s[0] === wanted; }) ||
                 BOOK[i].file.replace('.html', '') === wanted;
      if (owns && BOOK[i].file !== here) { location.replace(BOOK[i].file + '#' + wanted); return; }
    }
  }

  function L(vi, en){ return '<span data-lang="vi">' + vi + '</span><span data-lang="en">' + en + '</span>'; }
  var CHEVRON = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6l4 4 4-4"/></svg>';
  var LEFT = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 3.5L5.5 8l4.5 4.5"/></svg>';
  var RIGHT = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 3.5L10.5 8 6 12.5"/></svg>';

  /* ---------- left rail: the whole book ---------- */
  var nav = document.getElementById('booknav');
  /* Clicking a part's title opens or closes it, as on a platform doc; its first entry,
     "Overview", opens the page itself. A part with no sections is a plain link. Which parts
     are open is remembered while moving between pages. */
  var OPEN_KEY = 'foreman-guide-open', opened = {};
  try { opened = JSON.parse(sessionStorage.getItem(OPEN_KEY) || '{}') || {}; } catch (e) { opened = {}; }
  nav.innerHTML = '<p class="book-title">' + L('Hướng dẫn Foreman', 'Foreman guide') + '</p>' + BOOK.map(function(p, i){
    var cur = i === at;
    if (!p.sections.length) {
      return '<div class="bk-page' + (cur ? ' current' : '') + '"><a class="bk-head" href="' + p.file + '"' +
        (cur ? ' aria-current="page"' : '') + '>' + L(p.vi, p.en) + '</a></div>';
    }
    var open = cur || opened[p.file] === true;
    var secs = '<li><a href="' + p.file + '" data-sec=""' + (cur ? ' aria-current="page"' : '') + '>' + L('Tổng quan', 'Overview') + '</a></li>' +
      p.sections.map(function(s){
        return '<li><a href="' + (cur ? '' : p.file) + '#' + s[0] + '" data-sec="' + s[0] + '">' + L(s[1], s[2]) + '</a></li>';
      }).join('');
    return '<div class="bk-page' + (cur ? ' current' : '') + (open ? ' open' : '') + '" data-file="' + p.file + '">' +
      '<button class="bk-head" type="button" aria-expanded="' + open + '"><span class="bk-label">' + L(p.vi, p.en) + '</span>' + CHEVRON + '</button>' +
      '<ul class="bk-secs">' + secs + '</ul></div>';
  }).join('');
  nav.addEventListener('click', function(e){
    var b = e.target.closest('button.bk-head');
    if (!b) return;
    var pg = b.closest('.bk-page');
    var open = pg.classList.toggle('open');
    b.setAttribute('aria-expanded', open);
    opened[pg.getAttribute('data-file')] = open;
    try { sessionStorage.setItem(OPEN_KEY, JSON.stringify(opened)); } catch (e2) {}
  });

  /* ---------- previous / next ---------- */
  var pager = document.getElementById('pager');
  function card(p, dir){
    var k = dir === 'prev' ? L('Trước', 'Previous') : L('Tiếp theo', 'Next');
    var t = dir === 'prev' ? LEFT + L(p.vi, p.en) : L(p.vi, p.en) + RIGHT;
    return '<a class="pg ' + dir + '" href="' + p.file + '"><span class="pg-k">' + k + '</span><span class="pg-t">' + t + '</span></a>';
  }
  pager.innerHTML = (at > 0 ? card(BOOK[at - 1], 'prev') : '') + (at < BOOK.length - 1 ? card(BOOK[at + 1], 'next') : '');

  /* ---------- right rail: this page's headings ---------- */
  var content = document.getElementById('content');
  var toc = document.getElementById('toc');
  var used = {};
  function slug(t){
    return t.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd')
      .replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 60) || 'h';
  }
  var heads = Array.prototype.slice.call(content.querySelectorAll('h2, h3')).filter(function(h){
    return !h.closest('.hero, figure, .pager');
  });
  var items = heads.map(function(h){
    var lang = h.getAttribute('data-lang');
    var box = h.parentElement.closest('[id]');
    var sel = 'h2' + (lang ? '[data-lang="' + lang + '"]' : '') + ', h3' + (lang ? '[data-lang="' + lang + '"]' : '');
    var id = h.id;
    if (!id && box && box !== content && box.querySelector(sel) === h) id = box.id;
    if (!id) {
      id = 'h-' + slug(h.textContent) + (lang === 'vi' ? '-vi' : '');
      while (used[id] || document.getElementById(id)) id += '-';
      h.id = id;
    }
    used[id] = true;
    return { h: h, id: id, lang: lang, lv: h.tagName === 'H2' ? 2 : 3 };
  });
  function esc(t){ return t.replace(/&/g, '&amp;').replace(/</g, '&lt;'); }
  if (items.length) {
    toc.innerHTML = '<p class="toc-h">' + L('Trên trang này', 'On this page') + '</p><ul>' + items.map(function(it){
      return '<li class="lv' + it.lv + '"' + (it.lang ? ' data-lang="' + it.lang + '"' : '') + '><a href="#' + it.id + '">' + esc(it.h.textContent.trim()) + '</a></li>';
    }).join('') + '</ul>';
  } else {
    toc.hidden = true;
  }
  var tocLinks = Array.prototype.slice.call(toc.querySelectorAll('a'));
  var secLinks = Array.prototype.slice.call(nav.querySelectorAll('.bk-page.current .bk-secs a'));
  var topLink = secLinks.length && secLinks[0].getAttribute('data-sec') === '' ? secLinks.shift() : null;

  /* ---------- which heading is being read ---------- */
  var LINE = 140;
  function spy(){
    var bottom = window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4;
    var shown = items.filter(function(it){ return it.h.offsetParent !== null; });
    var cur = null;
    shown.forEach(function(it){ if (it.h.getBoundingClientRect().top <= LINE) cur = it; });
    if (bottom && shown.length) cur = shown[shown.length - 1];
    if (!cur && shown.length) cur = shown[0];
    tocLinks.forEach(function(a){ a.classList.toggle('active', !!cur && a.getAttribute('href') === '#' + cur.id); });
    var sec = null;
    secLinks.forEach(function(a){
      var el = document.getElementById(a.getAttribute('data-sec'));
      if (!el) return;
      var mark = Array.prototype.find.call(el.querySelectorAll('h2'), function(h){ return h.offsetParent !== null; });
      if ((mark || el).getBoundingClientRect().top <= LINE) sec = a;
    });
    if (bottom && secLinks.length) sec = secLinks[secLinks.length - 1];
    secLinks.forEach(function(a){ a.classList.toggle('active', a === sec); });
    if (topLink) topLink.classList.toggle('active', !sec);
  }
  var ticking = false;
  window.addEventListener('scroll', function(){
    if (ticking) return;
    ticking = true;
    requestAnimationFrame(function(){ ticking = false; spy(); });
  }, { passive: true });
  window.addEventListener('resize', spy);

  /* ---------- language: the head set it before the first paint ---------- */
  var sel = document.getElementById('lang-select'), KEY = 'foreman-guide-lang';
  sel.value = root.getAttribute('data-ui-lang') === 'en' ? 'en' : 'vi';
  sel.addEventListener('change', function(){
    root.setAttribute('data-ui-lang', sel.value);
    root.setAttribute('lang', sel.value);
    try { localStorage.setItem(KEY, sel.value); } catch (e) {}
    spy();
  });

  /* ---------- phone: the left rail slides in from the menu button ---------- */
  var toggle = document.getElementById('menu-toggle'), sidebar = document.getElementById('sidebar'), backdrop = document.getElementById('backdrop');
  function close(){ sidebar.classList.remove('open'); backdrop.classList.remove('open'); }
  toggle.addEventListener('click', function(){ sidebar.classList.toggle('open'); backdrop.classList.toggle('open'); });
  backdrop.addEventListener('click', close);
  sidebar.addEventListener('click', function(e){ if (e.target.closest('a')) close(); });

  (function(){
    var buttons=document.querySelectorAll('[data-copy-target]');
    function copy(text, btn){
      var done=function(){ var svg=btn.innerHTML; btn.setAttribute('data-copied','1'); setTimeout(function(){btn.removeAttribute('data-copied')},1400) };
      if(navigator.clipboard){ navigator.clipboard.writeText(text).then(done, done) } else { done() }
    }
    buttons.forEach(function(b){
      b.addEventListener('click',function(){
        var target=document.getElementById(b.dataset.copyTarget);
        if(target) copy(target.textContent, b);
      });
    });
    var installBtn=document.getElementById('copy-install');
    if(installBtn){ installBtn.addEventListener('click',function(){ copy(document.getElementById('install-cmd').textContent, installBtn) }) }
  })();

  spy();
})();
