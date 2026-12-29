(function () {
  'use strict';
  var nav = document.getElementById('nav');
  var menuBtn = document.getElementById('nav-menu');
  var mobileMenu = document.getElementById('mobile-menu');
  var heroVisual = document.getElementById('hero-visual');
  var reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  function onScroll() {
    var y = window.scrollY || window.pageYOffset;
    /* Nav switches to light glass once past the dark hero */
    if (nav) nav.classList.toggle('light', y > window.innerHeight * 0.82);
    if (!reduce && heroVisual && y < window.innerHeight * 1.2) {
      heroVisual.style.transform = 'translateY(' + (y * 0.08).toFixed(1) + 'px)';
    }
  }
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();

  if (menuBtn && mobileMenu) {
    menuBtn.addEventListener('click', function () {
      var open = mobileMenu.hidden;
      mobileMenu.hidden = !open;
      menuBtn.setAttribute('aria-expanded', String(open));
    });
    mobileMenu.querySelectorAll('a').forEach(function (a) {
      a.addEventListener('click', function () {
        mobileMenu.hidden = true;
        menuBtn.setAttribute('aria-expanded', 'false');
      });
    });
  }

  /* 控制台位于设备局域网，公网站点通过输入设备 IP 跳转 */
  var dialog = document.getElementById('ip-dialog');
  var ipForm = document.getElementById('ip-form');
  var ipInput = document.getElementById('ip-input');
  var lastFocus = null;

  function showConsoleDialog(e) {
    if (e) e.preventDefault();
    if (!dialog) return;
    lastFocus = document.activeElement;
    dialog.hidden = false;
    document.body.classList.add('dialog-open');
    if (ipInput) {
      ipInput.focus();
      ipInput.select();
    }
  }
  function closeConsoleDialog() {
    if (!dialog) return;
    dialog.hidden = true;
    document.body.classList.remove('dialog-open');
    if (lastFocus && lastFocus.focus) lastFocus.focus();
  }
  if (dialog) {
    dialog.querySelectorAll('[data-close-dialog]').forEach(function (el) {
      el.addEventListener('click', closeConsoleDialog);
    });
    document.addEventListener('keydown', function (e) {
      if (!dialog.hidden && e.key === 'Escape') closeConsoleDialog();
    });
  }
  if (ipForm && ipInput) {
    ipForm.addEventListener('submit', function (e) {
      e.preventDefault();
      var host = ipInput.value.trim();
      if (!/^[A-Za-z0-9.-]+(?::\d+)?$/.test(host)) {
        ipInput.classList.add('invalid');
        ipInput.focus();
        return;
      }
      ipInput.classList.remove('invalid');
      window.location.href = 'http://' + host + '/';
    });
    ipInput.addEventListener('input', function () { ipInput.classList.remove('invalid'); });
  }
  var openConsole = document.getElementById('open-console');
  if (openConsole) openConsole.addEventListener('click', showConsoleDialog);
  document.querySelectorAll('.js-open-console').forEach(function (el) {
    el.addEventListener('click', showConsoleDialog);
    el.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' || e.key === ' ') showConsoleDialog(e);
    });
  });

  /* 配网分步指南：tablist 切换设备/手机双侧演示画面 */
  var tabs = Array.prototype.slice.call(document.querySelectorAll('.setup-tab'));
  var scenes = Array.prototype.slice.call(document.querySelectorAll('.setup-scene'));
  var panel = document.getElementById('setup-panel');
  function selectSetup(index, focus) {
    tabs.forEach(function (tab, i) {
      var active = i === index;
      tab.classList.toggle('is-active', active);
      tab.setAttribute('aria-selected', String(active));
      tab.tabIndex = active ? 0 : -1;
    });
    scenes.forEach(function (scene, i) {
      var active = i === index;
      scene.hidden = !active;
      scene.classList.toggle('is-active', active);
    });
    if (panel && tabs[index]) panel.setAttribute('aria-labelledby', tabs[index].id);
    if (focus && tabs[index]) tabs[index].focus();
  }
  tabs.forEach(function (tab, i) {
    tab.addEventListener('click', function () { selectSetup(i, false); });
    tab.addEventListener('keydown', function (e) {
      var next = -1;
      if (e.key === 'ArrowDown' || e.key === 'ArrowRight') next = (i + 1) % tabs.length;
      else if (e.key === 'ArrowUp' || e.key === 'ArrowLeft') next = (i - 1 + tabs.length) % tabs.length;
      else if (e.key === 'Home') next = 0;
      else if (e.key === 'End') next = tabs.length - 1;
      if (next >= 0) { e.preventDefault(); selectSetup(next, true); }
    });
  });

  if (!reduce && 'IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) {
          e.target.classList.add('in');
          io.unobserve(e.target);
        }
      });
    }, { threshold: 0.12, rootMargin: '0px 0px -40px 0px' });
    document.querySelectorAll('.reveal').forEach(function (el) { io.observe(el); });
    /* 直接带锚点进入（如 #setup-steps）时，先点亮目标章节，避免首屏留白 */
    if (window.location.hash) {
      var target = document.getElementById(window.location.hash.slice(1));
      if (target) target.querySelectorAll('.reveal').forEach(function (el) { el.classList.add('in'); });
    }
  } else {
    document.querySelectorAll('.reveal').forEach(function (el) { el.classList.add('in'); });
  }
})();
