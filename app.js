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
  var openConsole = document.getElementById('open-console');
  if (openConsole) {
    openConsole.addEventListener('click', function (e) {
      e.preventDefault();
      var host = window.prompt(
        '输入设备 IP 以打开控制台\n（STA：192.168.1.16；SoftAP：192.168.4.1）',
        '192.168.1.16'
      );
      if (!host) return;
      host = host.trim();
      if (!/^[A-Za-z0-9.-]+(?::\d+)?$/.test(host)) {
        window.alert('设备地址格式不正确');
        return;
      }
      window.location.href = 'http://' + host + '/';
    });
  }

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
  } else {
    document.querySelectorAll('.reveal').forEach(function (el) { el.classList.add('in'); });
  }
})();
