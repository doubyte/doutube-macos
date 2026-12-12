(() => {
    'use strict';
    // This is a presentation adapter, not an authentication or data extraction layer.
    if (window.top !== window || location.protocol !== 'https:' ||
        !['www.youtube.com', 'youtube.com'].includes(location.hostname) ||
        /^\/(signin|ServiceLogin|embed\/|s\/)/.test(location.pathname)) return;
    if (window.__frameShell) return;

    let preferences = { theme: 'system', enhancedLayout: true, theater: true, focusByDefault: false, quality: 'auto', density: 'comfortable', cleanFeed: true, sponsorBlock: true, autoDisableCcOnHardSub: true };
    let focusMode = false;
    let lastState = { focus: false, quality: "自动", theater: false };
    let session;
    let navigationPending;
    let ready = false;
    let renderGeneration = 0;
    const sbState = { videoId: '', segments: [], skipped: new Set(), lastSkipped: null, toastTimer: null, boundVideo: null };
    const sbColors = { sponsor: '#00d400', selfpromo: '#ffff00', intro: '#00ffff', outro: '#0202ed', interaction: '#cc00ff' };
    const autoDisabledCcKey = 'frame:autoDisabledCc';
    let autoDisabledCcFallback = false;
    function getAutoDisabledCc() {
        try { return typeof localStorage !== 'undefined' ? localStorage.getItem(autoDisabledCcKey) === '1' : autoDisabledCcFallback; }
        catch (_) { return autoDisabledCcFallback; }
    }
    function setAutoDisabledCc(value) {
        autoDisabledCcFallback = !!value;
        try {
            if (typeof localStorage !== 'undefined') {
                if (value) localStorage.setItem(autoDisabledCcKey, '1');
                else localStorage.removeItem(autoDisabledCcKey);
            }
        } catch (_) {}
    }
    const hardSubState = { videoId: '', samples: 0, disabled: false, userOverridden: false, lastSampleTime: -10, toastTimer: null, restoreTimer: null, canvas: null };
    const colors = window.matchMedia('(prefers-color-scheme: dark)');
    const styleId = 'frame-presentation';
    const css = __FRAME_STYLES__;
    const SELECTORS = Object.freeze({
        app: ['ytd-app'],
        player: ['#movie_player', '.html5-video-player'],
        watchHost: ['ytd-watch-flexy'],
        theaterButton: ['.ytp-size-button'],
        statsPanel: ['.html5-video-info-panel'],
        miniPlayerClose: ['#movie_player.ytp-player-minimized .ytp-miniplayer-close-button'],
        chips: 'yt-chip-cloud-chip-renderer, yt-chip-shape, [role="tab"]',
        shelves: 'ytd-rich-section-renderer, ytd-rich-shelf-renderer, ytd-shelf-renderer',
        shelfCards: 'ytd-rich-item-renderer, ytd-grid-video-renderer, ytd-video-renderer, yt-lockup-view-model',
        navLinks: 'ytd-guide-entry-renderer a[href], ytd-mini-guide-entry-renderer a[href], ytd-masthead a#logo[href]',
        feedContent: ['ytd-rich-grid-renderer', 'ytd-browse', 'ytd-search', 'ytd-two-column-browse-results-renderer']
    });
    const qualityOrder = ['highres', 'hd2880', 'hd2160', 'hd1440', 'hd1080', 'hd720', 'large', 'medium', 'small', 'tiny'];
    function queryFirst(selectors, root = document) {
        for (const selector of selectors) {
            const node = root.querySelector(selector);
            if (node) return node;
        }
        return null;
    }
    function chooseQuality(levels, preferred) {
        if (preferred === 'auto') return 'auto';
        const ordered = qualityOrder.filter(item => levels.includes(item));
        if (preferred === 'highest') return ordered[0] || 'auto';
        const ceiling = qualityOrder.indexOf(preferred);
        return ordered.find(item => qualityOrder.indexOf(item) >= ceiling) || ordered[ordered.length - 1] || 'auto';
    }
    function player() { return document.getElementById('movie_player') || queryFirst(SELECTORS.player); }
    function statisticsVisible() {
        const panel = queryFirst(SELECTORS.statsPanel);
        return !!panel && !panel.hidden && getComputedStyle(panel).display !== 'none' && getComputedStyle(panel).visibility !== 'hidden';
    }
    function toggleStatistics() {
        const p = player();
        if (!videoId() || !p) return null;
        const visible = statisticsVisible();
        const action = visible ? p.hideVideoInfo : p.showVideoInfo;
        if (typeof action !== 'function') return null;
        action.call(p); report(); return !visible;
    }
    function videoId() {
        return location.pathname === '/watch' ? new URL(location.href).searchParams.get('v') : null;
    }
    function checkHealth() {
        if (!preferences.enhancedLayout) return { ok: true, reason: 'disabled' };
        if (!document.getElementById(styleId)) return { ok: false, reason: 'missing-style' };
        if (videoId()) {
            return player() && queryFirst(SELECTORS.watchHost) ? { ok: true, reason: 'ok' } : { ok: false, reason: 'missing-watch-host' };
        }
        if (['/', '/results', '/feed/subscriptions', '/feed/history', '/feed/playlists', '/playlist'].includes(location.pathname)) {
            return queryFirst(SELECTORS.feedContent) ? { ok: true, reason: 'ok' } : { ok: false, reason: 'missing-feed-host' };
        }
        return { ok: true, reason: 'ok' };
    }
    function report() {
        const p = player();
        const health = checkHealth();
        lastState = {
            type: 'state', focus: focusMode, statistics: statisticsVisible(), ready: ready && !navigationPending, url: location.href,
            theme: document.documentElement?.getAttribute?.('data-frame-theme'),
            density: preferences.density, cleanFeed: preferences.cleanFeed,
            quality: p?.getPlaybackQuality?.() || '自动',
            theater: queryFirst(SELECTORS.watchHost)?.hasAttribute('theater') || false,
            healthy: health.ok, healthReason: health.reason
        };
    }
    function normalizeChips() {
        for (const chip of document.querySelectorAll(SELECTORS.chips)) {
            if (chip.closest?.('#movie_player')) continue;
            if (chip.parentElement?.closest(SELECTORS.chips)) continue;
            chip.setAttribute('data-frame-chip', '');
            const selected = chip.hasAttribute('selected') || chip.getAttribute('aria-selected') === 'true' ||
                chip.getAttribute('aria-pressed') === 'true' || chip.classList.contains('ytChipShapeActive') ||
                !!chip.querySelector?.('[aria-selected="true"], .ytChipShapeActive');
            chip.setAttribute('data-frame-selected', selected ? 'true' : 'false');
        }
    }
    function normalizeSubscriptionShelves() {
        if (location.pathname !== '/feed/subscriptions') return;
        const cardSelector = SELECTORS.shelfCards;
        for (const shelf of document.querySelectorAll(SELECTORS.shelves)) {
            const cards = Array.from(shelf.querySelectorAll(cardSelector)).filter(card => {
                const outerCard = card.parentElement?.closest(cardSelector);
                return !outerCard || !shelf.contains(outerCard);
            });
            if (cards.length < 2) continue;
            let grid = cards[0].parentElement;
            while (grid && grid !== shelf.parentElement && !cards.every(card => grid.contains(card))) grid = grid.parentElement;
            if (!grid || !shelf.contains(grid)) continue;
            grid.setAttribute('data-frame-shelf-grid', '');
            for (const card of cards) {
                card.setAttribute('data-frame-shelf-card', '');
                for (let wrapper = card.parentElement; wrapper && wrapper !== grid; wrapper = wrapper.parentElement) {
                    wrapper.setAttribute('data-frame-grid-bridge', '');
                }
            }
            for (const child of grid.children) {
                if (!cards.some(card => child === card || child.contains(card))) child.setAttribute('data-frame-grid-heading', '');
            }
        }
    }
    let domDirty = true;
    let mutationScheduled = false;
    function applyShellAttributes() {
        if (!document.documentElement) return;
        if (!document.getElementById(styleId)) {
            const style = document.createElement('style'); style.id = styleId; style.textContent = css;
            (document.head || document.documentElement).appendChild(style);
        }
        document.documentElement.classList.toggle('frame-shell', preferences.enhancedLayout);
        document.documentElement.classList.toggle('frame-focus', focusMode);
        document.documentElement.classList.toggle('frame-clean-feed', preferences.cleanFeed);
        document.documentElement.setAttribute('data-frame-density', preferences.density);
        document.documentElement.setAttribute('data-frame-page', location.pathname === '/feed/subscriptions' ? 'subscriptions' : location.pathname.split('/').filter(Boolean).pop() || 'home');
        const dark = preferences.theme === 'dark' || (preferences.theme === 'system' && colors.matches);
        document.documentElement.setAttribute('data-frame-theme', dark ? 'dark' : 'light');
        document.documentElement.style.colorScheme = dark ? 'dark' : 'light';
        document.documentElement.toggleAttribute('dark', dark);
        queryFirst(SELECTORS.app)?.toggleAttribute('dark', dark);
    }
    function install() {
        applyShellAttributes();
        normalizeChips();
        normalizeSubscriptionShelves();
        domDirty = false;
    }
    function settlePresentation() {
        ready = false;
        const generation = ++renderGeneration;
        return new Promise(resolve => {
            let settled = false;
            const finish = () => {
                if (settled) return;
                settled = true;
                if (generation === renderGeneration) { install(); ready = !navigationPending; report(); }
                resolve(ready);
            };
            requestAnimationFrame(() => requestAnimationFrame(finish));
            setTimeout(finish, 180); // Background windows may throttle animation frames.
        });
    }
    async function whenReady() {
        return await settlePresentation();
    }
    function setFocusMode(enabled) {
        focusMode = !!enabled && !!videoId();
        document.documentElement?.classList.toggle('frame-focus', focusMode);
        report(); return focusMode;
    }
    function dismissMiniPlayer() {
        if (!preferences.enhancedLayout || location.pathname === '/watch') return;
        queryFirst(SELECTORS.miniPlayerClose)?.click();
    }
    function hideToast(selector, timerKey, stateObj) {
        if (stateObj[timerKey]) { clearTimeout(stateObj[timerKey]); stateObj[timerKey] = null; }
        document.querySelectorAll?.(selector)?.forEach?.(el => el.remove?.());
    }
    function clearSponsorBar() {
        document.querySelectorAll?.('.frame-sb-bar')?.forEach?.(el => el.remove?.());
    }
    function resetSponsorState(id = '') {
        sbState.videoId = id;
        sbState.segments = [];
        sbState.skipped = new Set();
        sbState.lastSkipped = null;
        clearSponsorBar();
        hideToast('.frame-sb-toast', 'toastTimer', sbState);
    }
    function renderSponsorBar() {
        clearSponsorBar();
        if (!preferences.sponsorBlock || !sbState.segments.length || sbState.videoId !== videoId()) return;
        const progress = document.querySelector('#movie_player .ytp-progress-list');
        const video = document.querySelector('#movie_player video.html5-main-video');
        const duration = video?.duration || 0;
        if (!progress || !Number.isFinite(duration) || duration <= 0) return;
        const bar = document.createElement('div');
        bar.className = 'frame-sb-bar';
        for (const seg of sbState.segments) {
            const left = Math.max(0, Math.min(100, (seg.start / duration) * 100));
            const right = Math.max(left, Math.min(100, (seg.end / duration) * 100));
            const mark = document.createElement('div');
            mark.className = 'frame-sb-segment';
            mark.style.left = left + '%';
            mark.style.width = Math.max(0.3, right - left) + '%';
            mark.style.backgroundColor = sbColors[seg.category] || '#00d400';
            bar.appendChild(mark);
        }
        progress.appendChild(bar);
    }
    function undoLastSponsorSkip() {
        const seg = sbState.lastSkipped;
        if (!seg || sbState.videoId !== videoId()) return false;
        const video = document.querySelector('#movie_player video.html5-main-video');
        if (!video) return false;
        video.currentTime = seg.start;
        sbState.lastSkipped = null;
        hideToast('.frame-sb-toast', 'toastTimer', sbState);
        return true;
    }
    function showSponsorToast(seg) {
        hideToast('.frame-sb-toast', 'toastTimer', sbState);
        const p = player();
        if (!p || typeof p.appendChild !== 'function') return;
        const toast = document.createElement('div');
        toast.className = 'frame-player-toast frame-sb-toast';
        const label = document.createElement('span');
        label.textContent = '已跳过 ' + (seg.label || '片段');
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.textContent = '撤销 (Backspace)';
        btn.addEventListener?.('click', e => { e?.stopPropagation?.(); undoLastSponsorSkip(); });
        toast.appendChild?.(label);
        toast.appendChild?.(btn);
        p.appendChild(toast);
        sbState.toastTimer = setTimeout(() => hideToast('.frame-sb-toast', 'toastTimer', sbState), 6000);
    }
    function checkSponsorSkip() {
        if (!preferences.sponsorBlock || !sbState.segments.length || sbState.videoId !== videoId()) return;
        const video = document.querySelector('#movie_player video.html5-main-video');
        if (!video || video.paused || video.ended) return;
        const t = video.currentTime;
        if (!Number.isFinite(t)) return;
        for (const seg of sbState.segments) {
            if (sbState.skipped.has(seg.uuid)) continue;
            if (t >= seg.start && t < seg.end - 0.4) {
                sbState.skipped.add(seg.uuid);
                sbState.lastSkipped = seg;
                video.currentTime = seg.end;
                showSponsorToast(seg);
                break;
            }
        }
    }
    function bindSponsorVideoEvents() {
        const video = document.querySelector('#movie_player video.html5-main-video');
        if (!video || sbState.boundVideo === video || typeof video.addEventListener !== 'function') return;
        sbState.boundVideo = video;
        video.addEventListener('timeupdate', checkSponsorSkip);
        video.addEventListener('loadedmetadata', renderSponsorBar);
        video.addEventListener('durationchange', renderSponsorBar);
    }
    function setSponsorSegments(id, segments) {
        if (!id || id !== videoId()) return;
        sbState.videoId = id;
        sbState.segments = Array.isArray(segments) ? segments : [];
        sbState.skipped = new Set();
        sbState.lastSkipped = null;
        bindSponsorVideoEvents();
        renderSponsorBar();
        checkSponsorSkip();
    }
    function resetHardSubState(id = '') {
        if (hardSubState.restoreTimer) { clearTimeout(hardSubState.restoreTimer); hardSubState.restoreTimer = null; }
        hardSubState.videoId = id;
        hardSubState.samples = 0;
        hardSubState.disabled = false;
        hardSubState.userOverridden = false;
        hardSubState.lastSampleTime = -10;
        hideToast('.frame-hardsub-toast', 'toastTimer', hardSubState);
    }
    function getCaptionsButton() {
        const btn = document.querySelector('#movie_player .ytp-subtitles-button');
        if (!btn || btn.disabled) return null;
        const style = typeof getComputedStyle === 'function' ? getComputedStyle(btn) : null;
        if (style && (style.display === 'none' || style.visibility === 'hidden')) return null;
        return btn;
    }
    function isCaptionsOn() {
        const btn = getCaptionsButton();
        return btn?.getAttribute?.('aria-pressed') === 'true';
    }
    function setCaptionsEnabled(enabled) {
        const btn = getCaptionsButton();
        if (!btn) return false;
        const currentlyOn = btn.getAttribute?.('aria-pressed') === 'true';
        if (currentlyOn !== !!enabled) btn.click?.();
        return btn.getAttribute?.('aria-pressed') === (enabled ? 'true' : 'false');
    }
    function scheduleAutoRestoreCc(id, attempt = 0) {
        if (hardSubState.restoreTimer) { clearTimeout(hardSubState.restoreTimer); hardSubState.restoreTimer = null; }
        if (!preferences.autoDisableCcOnHardSub || !getAutoDisabledCc()) return;
        if (!id || videoId() !== id || hardSubState.userOverridden || hardSubState.disabled) return;
        const btn = getCaptionsButton();
        if (btn) {
            if (btn.getAttribute?.('aria-pressed') === 'true') { setAutoDisabledCc(false); return; }
            if (setCaptionsEnabled(true)) { setAutoDisabledCc(false); return; }
        }
        if (attempt < 10) {
            hardSubState.restoreTimer = setTimeout(() => scheduleAutoRestoreCc(id, attempt + 1), 500);
        }
    }
    function showHardSubToast() {
        hideToast('.frame-hardsub-toast', 'toastTimer', hardSubState);
        const p = player();
        if (!p || typeof p.appendChild !== 'function') return;
        const toast = document.createElement('div');
        toast.className = 'frame-player-toast frame-hardsub-toast';
        const text = document.createElement('span');
        text.textContent = '检测到硬字幕，已关闭 CC';
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.textContent = '恢复 CC';
        btn.addEventListener?.('click', e => {
            e?.stopPropagation?.();
            hardSubState.userOverridden = true;
            setAutoDisabledCc(false);
            setCaptionsEnabled(true);
            hideToast('.frame-hardsub-toast', 'toastTimer', hardSubState);
        });
        toast.appendChild?.(text);
        toast.appendChild?.(btn);
        p.appendChild(toast);
        hardSubState.toastTimer = setTimeout(() => hideToast('.frame-hardsub-toast', 'toastTimer', hardSubState), 6000);
    }
    function sampleHardSubtitleFrame() {
        if (!preferences.autoDisableCcOnHardSub) return null;
        const id = videoId();
        if (!id) return null;
        if (hardSubState.videoId !== id) resetHardSubState(id);
        if (hardSubState.disabled || hardSubState.userOverridden || hardSubState.samples >= 24) return null;
        if (!isCaptionsOn()) return null;
        const video = document.querySelector('#movie_player video.html5-main-video');
        if (!video || video.paused || video.ended || (video.readyState || 0) < 2) return null;
        const vw = video.videoWidth || 0;
        const vh = video.videoHeight || 0;
        if (vw < 320 || vh < 180) return null;
        if (Math.abs((video.currentTime || 0) - hardSubState.lastSampleTime) < 2.2) return null;
        try {
            const sx = Math.round(vw * 0.10);
            const sw = Math.round(vw * 0.80);
            const sy = Math.round(vh * 0.72);
            const sh = Math.round(vh * 0.25);
            const outW = Math.min(640, sw);
            const outH = Math.max(32, Math.round(sh * (outW / sw)));
            if (!hardSubState.canvas) hardSubState.canvas = document.createElement('canvas');
            const canvas = hardSubState.canvas;
            if (canvas.width !== outW || canvas.height !== outH) { canvas.width = outW; canvas.height = outH; }
            const ctx = canvas.getContext?.('2d', { willReadFrequently: true });
            if (!ctx) return null;
            ctx.drawImage(video, sx, sy, sw, sh, 0, 0, outW, outH);
            // Detect blank/black hardware-decoded WebKit canvas frames and fall back to native WKWebView snapshot.
            let hasPixels = true;
            try {
                const probe = ctx.getImageData(0, 0, outW, outH).data;
                hasPixels = false;
                for (let i = 0; i < probe.length; i += 64) {
                    if (probe[i] > 8 || probe[i + 1] > 8 || probe[i + 2] > 8) { hasPixels = true; break; }
                }
            } catch (_) { hasPixels = false; }
            hardSubState.samples++;
            hardSubState.lastSampleTime = video.currentTime || 0;
            if (hasPixels) {
                const dataUrl = canvas.toDataURL('image/jpeg', 0.78);
                const prefix = 'data:image/jpeg;base64,';
                if (dataUrl && dataUrl.startsWith(prefix)) return { videoId: id, image: dataUrl.slice(prefix.length) };
            }
        } catch (_) {
            hardSubState.samples++;
            hardSubState.lastSampleTime = video.currentTime || 0;
        }
        // Fallback: return viewport rect of the video's bottom subtitle band for native WKWebView.takeSnapshot.
        const r = video.getBoundingClientRect?.();
        if (!r || r.width < 160 || r.height < 90) return null;
        return {
            videoId: id,
            fallbackRect: {
                x: Math.max(0, r.left + r.width * 0.10),
                y: Math.max(0, r.top + r.height * 0.72),
                width: r.width * 0.80,
                height: r.height * 0.25
            }
        };
    }
    function onHardSubDetected(id) {
        if (!preferences.autoDisableCcOnHardSub || !id || id !== videoId()) return false;
        if (hardSubState.userOverridden || hardSubState.disabled) return false;
        hardSubState.disabled = true;
        if (isCaptionsOn() && setCaptionsEnabled(false)) {
            setAutoDisabledCc(true);
            showHardSubToast();
            return true;
        }
        return false;
    }
    function tick() {
        if (document.hidden) return;
        const id = videoId();
        if (!id) {
            install();
            session = undefined;
            if (sbState.videoId) resetSponsorState();
            if (hardSubState.videoId) resetHardSubState();
            if (focusMode) setFocusMode(false);
            return;
        }
        if (!session || session.id !== id) {
            session = { id, attempts: 0, qualityDone: preferences.quality === 'auto', theaterDone: !preferences.theater, focusApplied: false, lastClick: 0 };
            if (sbState.videoId !== id) resetSponsorState(id);
            if (hardSubState.videoId !== id) {
                resetHardSubState(id);
                if (preferences.autoDisableCcOnHardSub && getAutoDisabledCc()) {
                    scheduleAutoRestoreCc(id);
                }
            }
            domDirty = true;
        }
        bindSponsorVideoEvents();
        const converged = session.focusApplied && (session.attempts > 60 || (session.theaterDone && session.qualityDone));
        if (converged) {
            if (domDirty) { applyShellAttributes(); domDirty = false; }
            return;
        }
        if (domDirty) install();
        else applyShellAttributes();
        const p = player();
        const watch = queryFirst(SELECTORS.watchHost);
        if (!p || !watch) return;
        if (!session.focusApplied) {
            session.focusApplied = true;
            if (preferences.focusByDefault) setFocusMode(true);
        }
        if (++session.attempts > 60) { report(); return; }
        if (!session.theaterDone && !document.fullscreenElement && !focusMode) {
            if (watch.hasAttribute('theater')) session.theaterDone = true;
            else if (Date.now() - session.lastClick > 2000) {
                const button = queryFirst(SELECTORS.theaterButton, p);
                if (button) { button.click(); session.lastClick = Date.now(); }
            }
        }
        if (!session.qualityDone) {
            try {
                const levels = p.getAvailableQualityLevels?.() || [];
                if (levels.length) {
                    const target = chooseQuality(levels, preferences.quality);
                    if (typeof p.setPlaybackQualityRange === 'function') p.setPlaybackQualityRange(target, target);
                    p.setPlaybackQuality?.(target);
                    session.qualityDone = p.getPlaybackQuality?.() === target;
                }
            } catch (_) { session.qualityDone = true; }
        }
        report();
    }
    function setPreferences(value) {
        if (!value || !['system', 'dark', 'light'].includes(value.theme) ||
            typeof value.enhancedLayout !== 'boolean' || typeof value.theater !== 'boolean' ||
            !['auto', 'highest', 'hd2160', 'hd1440', 'hd1080', 'hd720'].includes(value.quality)) return;
        const changedPlayback = preferences.quality !== value.quality || preferences.theater !== value.theater;
        preferences = { ...preferences, ...value,
            density: ['comfortable','compact'].includes(value.density) ? value.density : 'comfortable',
            cleanFeed: value.cleanFeed !== false, focusByDefault: value.focusByDefault === true,
            sponsorBlock: value.sponsorBlock !== false, autoDisableCcOnHardSub: value.autoDisableCcOnHardSub !== false };
        if (!preferences.sponsorBlock) { clearSponsorBar(); hideToast('.frame-sb-toast', 'toastTimer', sbState); }
        else if (sbState.segments.length) { renderSponsorBar(); }
        if (!preferences.autoDisableCcOnHardSub) { setAutoDisabledCc(false); hideToast('.frame-hardsub-toast', 'toastTimer', hardSubState); }
        if (changedPlayback && session) session = { ...session, attempts: 0, qualityDone: preferences.quality === 'auto', theaterDone: !preferences.theater, lastClick: 0 };
        domDirty = true;
        install(); tick(); report();
    }
    function navigate(value) {
        let target;
        try { target = new URL(value, location.href); } catch (_) { return false; }
        if (target.origin !== location.origin || target.username || target.password ||
            !['/', '/feed/subscriptions', '/feed/history', '/feed/playlists', '/playlist'].includes(target.pathname)) return false;
        if (navigationPending === target.href) return true;
        const links = document.querySelectorAll(SELECTORS.navLinks);
        const link = Array.from(links).find(item => {
            try { const url = new URL(item.href, location.href); return url.origin === target.origin && url.pathname === target.pathname && url.search === target.search; }
            catch (_) { return false; }
        });
        if (!link) return false;
        navigationPending = target.href;
        ready = false; report();
        try { link.click(); } catch (_) { navigationPending = undefined; return false; }
        setTimeout(() => { navigationPending = undefined; }, 15000);
        return true;
    }
    function refreshVideoSurface() {
        const video = document.querySelector('#movie_player video.html5-main-video');
        if (video?.style) {
            video.style.transform = 'translateZ(0)';
            requestAnimationFrame(() => {
                video.style.transform = '';
                if (typeof window.dispatchEvent === 'function' && typeof Event === 'function') {
                    window.dispatchEvent(new Event('resize'));
                }
            });
        }
    }
    function syncFullscreenClass() {
        const fs = !!(document.fullscreenElement || document.webkitFullscreenElement);
        document.documentElement?.classList?.toggle('frame-native-fullscreen', fs);
        if (!fs) refreshVideoSurface();
        if (typeof window.dispatchEvent === 'function' && typeof Event === 'function') {
            window.dispatchEvent(new Event('resize'));
            setTimeout(() => window.dispatchEvent(new Event('resize')), 120);
        }
        report();
    }
    document.addEventListener('yt-navigate-start', () => { ready = false; domDirty = true; report(); });
    document.addEventListener('yt-navigate-finish', () => { navigationPending = undefined; domDirty = true; dismissMiniPlayer(); tick(); settlePresentation(); });
    document.addEventListener('fullscreenchange', syncFullscreenClass);
    document.addEventListener('webkitfullscreenchange', syncFullscreenClass);
    document.addEventListener('visibilitychange', () => { if (!document.hidden) { domDirty = true; tick(); } });
    document.addEventListener('click', event => {
        if (!event?.isTrusted) return;
        const btn = event.target?.closest?.('#movie_player .ytp-subtitles-button');
        if (!btn) return;
        setAutoDisabledCc(false);
        if (hardSubState.disabled) hardSubState.userOverridden = true;
    }, true);
    document.addEventListener('keydown', event => {
        const tag = event.target?.tagName;
        const typing = tag === 'INPUT' || tag === 'TEXTAREA' || !!event.target?.isContentEditable;
        if (event.isTrusted && !typing && !event.ctrlKey && !event.altKey && !event.metaKey && event.key?.toLowerCase?.() === 'c' && videoId()) {
            setAutoDisabledCc(false);
            if (hardSubState.disabled) hardSubState.userOverridden = true;
        }
        if (event.key === 'Escape' && focusMode && !document.fullscreenElement) { setFocusMode(false); event.preventDefault(); }
        else if (event.key === 'Backspace' && sbState.lastSkipped) {
            if (!typing) {
                if (undoLastSponsorSkip()) event.preventDefault();
            }
        }
    });
    colors.addEventListener('change', () => { domDirty = true; applyShellAttributes(); report(); });
    function handleMutations() {
        mutationScheduled = false;
        if (document.hidden) return;
        if (!document.getElementById(styleId)) applyShellAttributes();
        dismissMiniPlayer();
    }
    const observer = new MutationObserver(() => {
        if (mutationScheduled) return;
        mutationScheduled = true;
        requestAnimationFrame(handleMutations);
    });
    if (document.documentElement) observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['class'] });
    document.addEventListener('DOMContentLoaded', () => { domDirty = true; install(); dismissMiniPlayer(); tick(); report(); }, { once: true });
    window.__frameShell = Object.freeze({ setPreferences, navigate, setFocusMode, toggleStatistics, setSponsorSegments, sampleHardSubtitleFrame, onHardSubDetected, refreshVideoSurface, whenReady, chooseQuality, getState: () => ({ ...lastState }) });
    dismissMiniPlayer();
    install(); settlePresentation(); setInterval(tick, 1000);
})();
