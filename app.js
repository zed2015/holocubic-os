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
  var IP_STORAGE_KEY = 'holocubic_device_ip';
  var savedIp = '';
  try { savedIp = localStorage.getItem(IP_STORAGE_KEY) || ''; } catch (e) {}

  var dialog = document.getElementById('ip-dialog');
  var ipForm = document.getElementById('ip-form');
  var ipInput = document.getElementById('ip-input');
  var lastFocus = null;
  if (ipInput && savedIp) ipInput.value = savedIp;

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
      try { localStorage.setItem(IP_STORAGE_KEY, host); } catch (err) {}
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

  /* ================= APP STORE ================= */
  var storeIpInput = document.getElementById('store-ip');
  var storeConnectForm = document.getElementById('store-connect-form');
  var storeConnectBtn = document.getElementById('store-connect');
  var storeStatusEl = document.getElementById('store-status');
  var storeMixedHint = document.getElementById('store-mixed-hint');
  var storeOpenDeviceStore = document.getElementById('store-open-device-store');
  var storeGrid = document.getElementById('store-grid');
  var storePills = document.getElementById('store-pills');
  var storeLocalDir = document.getElementById('store-local-dir');
  var storeLocalProgress = document.getElementById('store-local-progress');
  var storeLocalText = document.getElementById('store-local-text');
  var storeLocalPct = document.getElementById('store-local-pct');
  var storeLocalBar = document.getElementById('store-local-bar');

  var uninstallDialog = document.getElementById('uninstall-dialog');
  var uninstallDesc = document.getElementById('uninstall-dialog-desc');
  var uninstallConfirmBtn = document.getElementById('uninstall-confirm');

  if (!storeGrid) return;

  if (storeIpInput && savedIp) storeIpInput.value = savedIp;

  var storeState = {
    catalog: [],
    activeCat: 'all',
    connected: false,
    connecting: false,
    host: (storeIpInput && storeIpInput.value.trim()) || '192.168.1.10',
    info: null,
    installed: {},
    busyApps: {},
    pendingUninstallId: null
  };

  function isValidHost(host) {
    return /^[A-Za-z0-9.-]+(?::\d+)?$/.test(host);
  }

  function saveHost(host) {
    storeState.host = host;
    if (ipInput) ipInput.value = host;
    try { localStorage.setItem(IP_STORAGE_KEY, host); } catch (e) {}
  }

  function formatPsram(bytes) {
    var n = Number(bytes);
    if (!isFinite(n) || n <= 0) return '0 KB';
    if (n >= 1048576) return (n / 1048576).toFixed(1) + ' MB';
    return Math.round(n / 1024) + ' KB';
  }

  function setStatus(mode, text) {
    if (!storeStatusEl) return;
    storeStatusEl.classList.remove('is-connected', 'is-connecting', 'is-error');
    if (mode) storeStatusEl.classList.add('is-' + mode);
    var span = storeStatusEl.querySelector('.store-status-text');
    if (span) span.textContent = text;
  }

  function fetchWithTimeout(url, opts, timeoutMs) {
    var ms = timeoutMs || 6000;
    var controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
    var timer = controller ? setTimeout(function () { controller.abort(); }, ms) : null;
    var reqOpts = Object.assign({}, opts || {});
    if (controller) reqOpts.signal = controller.signal;
    return fetch(url, reqOpts).finally(function () {
      if (timer) clearTimeout(timer);
    });
  }

  function normalizeCategory(app) {
    if (app.kind === 'service' || app.service === true) return 'service';
    var raw = String(app.category || app.cat || '').toLowerCase();
    if (raw === 'service' || raw === 'services' || raw === 'daemon' || raw === '后台服务' || raw === '服务') return 'service';
    if (raw === 'games' || raw === 'game' || raw === 'visual' || raw === 'demo' || raw === '游戏与视觉' || raw === '游戏' || raw === '视觉') return 'games';
    return 'official';
  }

  function categoryLabel(cat) {
    if (cat === 'service') return '后台服务';
    if (cat === 'games') return '游戏与视觉';
    return '官方与工具';
  }

  function getAppFiles(app) {
    if (!Array.isArray(app.files)) return [];
    return app.files.map(function (f) {
      return typeof f === 'string' ? f : (f && (f.path || f.name)) || '';
    }).filter(Boolean);
  }

  function escapeHtml(str) {
    return String(str == null ? '' : str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function refreshDeviceState(host) {
    var base = 'http://' + host;
    return Promise.all([
      fetchWithTimeout(base + '/api/info', { method: 'GET' }, 5000).then(function (r) {
        if (!r.ok) throw new Error('HTTP ' + r.status);
        return r.json();
      }),
      fetchWithTimeout(base + '/api/apps', { method: 'GET' }, 5000).then(function (r) {
        if (!r.ok) throw new Error('HTTP ' + r.status);
        return r.json();
      })
    ]).then(function (res) {
      var info = res[0] || {};
      var apps = Array.isArray(res[1]) ? res[1] : (res[1] && Array.isArray(res[1].apps) ? res[1].apps : []);
      var map = {};
      apps.forEach(function (a) {
        if (a && a.id) map[a.id] = a;
      });
      storeState.connected = true;
      storeState.info = info;
      storeState.installed = map;
      var board = info.board || 'ESP32-S3';
      var count = apps.length;
      var psram = formatPsram(info.heap_psram);
      setStatus('connected', '已连接 · ' + board + ' · ' + count + ' 款已装 · 可用 PSRAM ' + psram);
      renderStoreGrid();
      return info;
    });
  }

  function connectDevice() {
    var host = (storeIpInput && storeIpInput.value.trim()) || storeState.host;
    var ipWrap = storeIpInput && storeIpInput.closest('.store-ip-wrap');
    if (!isValidHost(host)) {
      if (ipWrap) ipWrap.classList.add('invalid');
      if (storeIpInput) storeIpInput.focus();
      setStatus('error', 'IP 格式无效');
      return Promise.reject(new Error('invalid_host'));
    }
    if (ipWrap) ipWrap.classList.remove('invalid');
    saveHost(host);
    storeState.connecting = true;
    if (storeConnectBtn) storeConnectBtn.disabled = true;
    setStatus('connecting', '正在连接 ' + host + '…');
    return refreshDeviceState(host).then(function (info) {
      if (storeMixedHint) storeMixedHint.hidden = true;
      return info;
    }).catch(function (err) {
      storeState.connected = false;
      storeState.info = null;
      storeState.installed = {};
      if (window.location.protocol === 'https:') {
        if (storeMixedHint) storeMixedHint.hidden = false;
        if (storeOpenDeviceStore) storeOpenDeviceStore.href = 'http://' + host + '/#store';
        setStatus('error', '需要从设备端打开或允许不安全内容');
      } else {
        setStatus('error', '未连接 · 无法访问 ' + host);
      }
      renderStoreGrid();
      throw err;
    }).finally(function () {
      storeState.connecting = false;
      if (storeConnectBtn) storeConnectBtn.disabled = false;
    });
  }

  function ensureConnected() {
    if (storeState.connected) return Promise.resolve(storeState.info);
    return connectDevice();
  }

  function uploadFileToDevice(host, remotePath, data) {
    var url = 'http://' + host + '/api/system/fs/upload?path=' + encodeURIComponent(remotePath);
    return fetchWithTimeout(url, {
      method: 'PUT',
      body: data
    }, 15000).then(function (r) {
      if (!r.ok) throw new Error('上传失败 (' + r.status + '): ' + remotePath);
      return r.text().catch(function () { return ''; });
    });
  }

  function rescanDevice(host) {
    return fetchWithTimeout('http://' + host + '/api/rescan', { method: 'POST' }, 8000).then(function (r) {
      if (!r.ok) throw new Error('rescan 失败 (' + r.status + ')');
      return r.json().catch(function () { return {}; });
    });
  }

  function updateCardProgress(appId, label, pct) {
    var card = storeGrid.querySelector('.store-card[data-app-id="' + CSS.escape(appId) + '"]');
    if (!card) return;
    var wrap = card.querySelector('.store-progress-wrap');
    var lbl = card.querySelector('.store-progress-label');
    var bar = card.querySelector('.store-progress > span');
    if (wrap) wrap.hidden = false;
    if (lbl) lbl.textContent = label;
    if (bar) bar.style.width = Math.max(0, Math.min(100, pct)) + '%';
  }

  function setCardMsg(appId, msg, isOk) {
    var card = storeGrid.querySelector('.store-card[data-app-id="' + CSS.escape(appId) + '"]');
    if (!card) return;
    var el = card.querySelector('.store-card-msg');
    if (!el) return;
    el.textContent = msg || '';
    el.classList.toggle('ok', Boolean(isOk));
    el.hidden = !msg;
  }

  function installApp(app) {
    var id = app.id;
    var files = getAppFiles(app);
    if (!files.length) {
      setCardMsg(id, '目录中未列出可安装文件', false);
      return;
    }
    storeState.busyApps[id] = true;
    renderStoreGrid();

    ensureConnected().then(function () {
      var host = storeState.host;
      var total = files.length;
      var chain = Promise.resolve();
      files.forEach(function (rel, idx) {
        chain = chain.then(function () {
          var cleanRel = rel.replace(/^\/+/, '');
          updateCardProgress(id, '正在安装 ' + (idx + 1) + '/' + total + '…', Math.round((idx / total) * 100));
          return fetchWithTimeout('store/apps/' + encodeURIComponent(id) + '/' + cleanRel, { method: 'GET' }, 15000)
            .then(function (r) {
              if (!r.ok) throw new Error('获取文件失败: ' + cleanRel);
              return r.arrayBuffer();
            })
            .then(function (buf) {
              return uploadFileToDevice(host, '/sd/apps/' + id + '/' + cleanRel, buf);
            });
        });
      });
      return chain.then(function () {
        updateCardProgress(id, '正在刷新设备应用列表…', 100);
        return rescanDevice(host);
      }).then(function () {
        return refreshDeviceState(host);
      });
    }).catch(function (err) {
      setCardMsg(id, err && err.message ? err.message : '安装失败', false);
    }).finally(function () {
      delete storeState.busyApps[id];
      renderStoreGrid();
    });
  }

  function launchApp(app) {
    var id = app.id;
    var installedInfo = storeState.installed[id];
    var isService = (installedInfo && installedInfo.kind === 'service') || app.kind === 'service' || normalizeCategory(app) === 'service';
    var url = 'http://' + storeState.host + '/api/launch?id=' + encodeURIComponent(id) + (isService ? '&service=1' : '');
    storeState.busyApps[id] = true;
    renderStoreGrid();
    fetchWithTimeout(url, { method: 'POST' }, 8000)
      .then(function (r) {
        if (!r.ok) throw new Error('启动失败 (' + r.status + ')');
        return refreshDeviceState(storeState.host).catch(function () {});
      })
      .then(function () {
        setCardMsg(id, isService ? '后台服务已启动' : '已切换至前台运行', true);
      })
      .catch(function (err) {
        setCardMsg(id, err && err.message ? err.message : '启动失败', false);
      })
      .finally(function () {
        delete storeState.busyApps[id];
        renderStoreGrid();
      });
  }

  function openUninstallModal(app) {
    if (!uninstallDialog) return;
    storeState.pendingUninstallId = app.id;
    if (uninstallDesc) {
      uninstallDesc.textContent = '确认从设备 TF 卡卸载「' + (app.name || app.id) + '」(' + app.id + ') 吗？此操作将删除应用目录且不可恢复。';
    }
    uninstallDialog.hidden = false;
    document.body.classList.add('dialog-open');
    if (uninstallConfirmBtn) uninstallConfirmBtn.focus();
  }

  function closeUninstallModal() {
    if (!uninstallDialog) return;
    uninstallDialog.hidden = true;
    document.body.classList.remove('dialog-open');
    storeState.pendingUninstallId = null;
  }

  function confirmUninstall() {
    var id = storeState.pendingUninstallId;
    if (!id) return;
    closeUninstallModal();
    storeState.busyApps[id] = true;
    renderStoreGrid();
    var url = 'http://' + storeState.host + '/api/apps/uninstall?id=' + encodeURIComponent(id);
    fetchWithTimeout(url, { method: 'POST' }, 8000)
      .then(function (r) {
        if (!r.ok) throw new Error('卸载失败 (' + r.status + ')');
        return refreshDeviceState(storeState.host);
      })
      .catch(function (err) {
        setCardMsg(id, err && err.message ? err.message : '卸载失败', false);
      })
      .finally(function () {
        delete storeState.busyApps[id];
        renderStoreGrid();
      });
  }

  function renderStoreGrid() {
    var list = storeState.catalog.filter(function (app) {
      if (storeState.activeCat === 'all') return true;
      return normalizeCategory(app) === storeState.activeCat;
    });

    if (!list.length) {
      storeGrid.innerHTML = '<div class="store-empty">' +
        (storeState.catalog.length ? '该分类下暂无应用。' : '未找到应用目录（store/catalog.json），你仍可使用上方「上传本地 App 文件夹」直接部署应用。') +
        '</div>';
      return;
    }

    storeGrid.innerHTML = list.map(function (app) {
      var id = app.id || '';
      var name = app.name || id;
      var ver = app.version ? 'v' + String(app.version).replace(/^v/i, '') : '';
      var cat = normalizeCategory(app);
      var isInstalled = Boolean(storeState.installed[id]);
      var isBusy = Boolean(storeState.busyApps[id]);
      var hasWebui = Boolean(app.allow_webui || app.webui || (storeState.installed[id] && storeState.installed[id].allow_webui));
      var iconSrc = app.icon || app.shot || app.screenshot || '';
      var fallback = (name || '?').slice(0, 1).toUpperCase();

      var iconHtml = iconSrc
        ? '<img src="' + escapeHtml(iconSrc) + '" alt="' + escapeHtml(name) + ' 图标" loading="lazy">'
        : '<span class="store-card-fallback" aria-hidden="true">' + escapeHtml(fallback) + '</span>';

      var tagsHtml = '<span class="store-tag">' + escapeHtml(categoryLabel(cat)) + '</span>';
      if (cat === 'service') tagsHtml += '<span class="store-tag service">常驻后台</span>';
      if (hasWebui) tagsHtml += '<span class="store-tag webui">网页后台</span>';
      if (isInstalled) tagsHtml += '<span class="store-tag installed">已安装</span>';

      var actionsHtml = isInstalled
        ? '<button type="button" class="btn btn-blue" data-action="launch" data-id="' + escapeHtml(id) + '"' + (isBusy ? ' disabled' : '') + '>启动</button>' +
          '<button type="button" class="btn btn-danger" data-action="uninstall" data-id="' + escapeHtml(id) + '"' + (isBusy ? ' disabled' : '') + '>卸载</button>'
        : '<button type="button" class="btn btn-blue" data-action="install" data-id="' + escapeHtml(id) + '"' + (isBusy ? ' disabled' : '') + '>' + (isBusy ? '安装中…' : '安装') + '</button>';

      return '<article class="store-card" data-app-id="' + escapeHtml(id) + '">' +
        '<div class="store-card-head">' +
          '<div class="store-card-icon">' + iconHtml + '</div>' +
          '<div class="store-card-title">' +
            '<h3>' + escapeHtml(name) + '</h3>' +
            '<div class="store-card-sub"><code>' + escapeHtml(id) + '</code>' + (ver ? '<span>' + escapeHtml(ver) + '</span>' : '') + '</div>' +
          '</div>' +
        '</div>' +
        '<p class="store-card-desc">' + escapeHtml(app.description || app.desc || app.summary || '适配 HoloCubic OS 棱镜屏的独立 Lua 应用。') + '</p>' +
        '<div class="store-card-tags">' + tagsHtml + '</div>' +
        '<div class="store-progress-wrap" hidden>' +
          '<span class="store-progress-label">准备中…</span>' +
          '<div class="store-progress"><span></span></div>' +
        '</div>' +
        '<p class="store-card-msg" hidden></p>' +
        '<div class="store-card-actions">' + actionsHtml + '</div>' +
      '</article>';
    }).join('');
  }

  storeGrid.addEventListener('click', function (e) {
    var btn = e.target.closest('button[data-action]');
    if (!btn) return;
    var action = btn.getAttribute('data-action');
    var id = btn.getAttribute('data-id');
    var app = storeState.catalog.find(function (item) { return item.id === id; });
    if (!app) return;
    if (action === 'install') installApp(app);
    else if (action === 'launch') launchApp(app);
    else if (action === 'uninstall') openUninstallModal(app);
  });

  if (storePills) {
    storePills.addEventListener('click', function (e) {
      var pill = e.target.closest('.store-pill');
      if (!pill) return;
      var cat = pill.getAttribute('data-cat') || 'all';
      storeState.activeCat = cat;
      storePills.querySelectorAll('.store-pill').forEach(function (el) {
        var active = el === pill;
        el.classList.toggle('is-active', active);
        el.setAttribute('aria-selected', String(active));
      });
      renderStoreGrid();
    });
  }

  if (storeConnectForm) {
    storeConnectForm.addEventListener('submit', function (e) {
      e.preventDefault();
      connectDevice().catch(function () {});
    });
  }
  if (storeIpInput) {
    storeIpInput.addEventListener('input', function () {
      var wrap = storeIpInput.closest('.store-ip-wrap');
      if (wrap) wrap.classList.remove('invalid');
    });
  }

  if (uninstallDialog) {
    uninstallDialog.querySelectorAll('[data-close-uninstall]').forEach(function (el) {
      el.addEventListener('click', closeUninstallModal);
    });
    document.addEventListener('keydown', function (e) {
      if (!uninstallDialog.hidden && e.key === 'Escape') closeUninstallModal();
    });
  }
  if (uninstallConfirmBtn) {
    uninstallConfirmBtn.addEventListener('click', confirmUninstall);
  }

  if (storeLocalDir) {
    storeLocalDir.addEventListener('change', function () {
      var rawFiles = Array.prototype.slice.call(storeLocalDir.files || []);
      storeLocalDir.value = '';
      if (!rawFiles.length) return;

      var items = [];
      var appId = '';
      rawFiles.forEach(function (file) {
        var rel = file.webkitRelativePath || file.name;
        var parts = rel.split('/').filter(Boolean);
        if (parts.length < 2) return;
        if (!appId) appId = parts[0];
        var subPath = parts.slice(1).join('/');
        var baseName = parts[parts.length - 1];
        if (baseName === '.DS_Store' || baseName.indexOf('._') === 0) return;
        items.push({ file: file, relPath: subPath });
      });

      if (!appId || !items.length) {
        setStatus('error', '请选择包含应用文件的文件夹');
        return;
      }

      if (storeLocalProgress) storeLocalProgress.hidden = false;
      if (storeLocalText) storeLocalText.textContent = '正在连接设备并准备上传 ' + appId + '…';
      if (storeLocalPct) storeLocalPct.textContent = '0%';
      if (storeLocalBar) storeLocalBar.style.width = '0%';

      ensureConnected().then(function () {
        var host = storeState.host;
        var total = items.length;
        var chain = Promise.resolve();
        items.forEach(function (item, idx) {
          chain = chain.then(function () {
            var pct = Math.round((idx / total) * 100);
            if (storeLocalText) storeLocalText.textContent = '正在上传 ' + appId + ' (' + (idx + 1) + '/' + total + ')：' + item.relPath;
            if (storeLocalPct) storeLocalPct.textContent = pct + '%';
            if (storeLocalBar) storeLocalBar.style.width = pct + '%';
            return uploadFileToDevice(host, '/sd/apps/' + appId + '/' + item.relPath, item.file);
          });
        });
        return chain.then(function () {
          if (storeLocalText) storeLocalText.textContent = '正在刷新设备应用列表…';
          if (storeLocalPct) storeLocalPct.textContent = '100%';
          if (storeLocalBar) storeLocalBar.style.width = '100%';
          return rescanDevice(host);
        }).then(function () {
          return refreshDeviceState(host);
        }).then(function () {
          if (storeLocalText) storeLocalText.textContent = '本地应用「' + appId + '」上传并安装完成 (' + total + ' 个文件)';
        });
      }).catch(function (err) {
        if (storeLocalText) storeLocalText.textContent = '上传失败：' + (err && err.message ? err.message : '请检查设备连接');
      });
    });
  }

  fetch('store/catalog.json')
    .then(function (r) {
      if (!r.ok) throw new Error('HTTP ' + r.status);
      return r.json();
    })
    .then(function (data) {
      storeState.catalog = Array.isArray(data) ? data : (data && Array.isArray(data.apps) ? data.apps : []);
      renderStoreGrid();
    })
    .catch(function () {
      storeState.catalog = [];
      renderStoreGrid();
    });
})();
