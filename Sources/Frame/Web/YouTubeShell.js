(() => {
    'use strict';
    // This is a presentation adapter, not an authentication or data extraction layer.
    if (window.top !== window || location.protocol !== 'https:' ||
        !['www.youtube.com', 'youtube.com'].includes(location.hostname) ||
        /^\/(signin|ServiceLogin|embed\/|s\/)/.test(location.pathname)) return;
    if (window.__frameShell) return;

    let preferences = { theme: 'system', enhancedLayout: true, theater: true, focusByDefault: false, quality: 'auto', density: 'comfortable', cleanFeed: true };
    let focusMode = false;
    let lastState = { focus: false, quality: "自动", theater: false };
    let session;
    let navigationPending;
    let ready = false;
    let renderGeneration = 0;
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
    function tick() {
        if (document.hidden) return;
        const id = videoId();
        if (!id) {
            install();
            session = undefined;
            if (focusMode) setFocusMode(false);
            return;
        }
        if (!session || session.id !== id) {
            session = { id, attempts: 0, qualityDone: preferences.quality === 'auto', theaterDone: !preferences.theater, focusApplied: false, lastClick: 0 };
            domDirty = true;
        }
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
            cleanFeed: value.cleanFeed !== false, focusByDefault: value.focusByDefault === true };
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
    document.addEventListener('yt-navigate-start', () => { ready = false; domDirty = true; report(); });
    document.addEventListener('yt-navigate-finish', () => { navigationPending = undefined; domDirty = true; dismissMiniPlayer(); tick(); settlePresentation(); });
    document.addEventListener('fullscreenchange', report);
    document.addEventListener('visibilitychange', () => { if (!document.hidden) { domDirty = true; tick(); } });
    document.addEventListener('keydown', event => {
        if (event.key === 'Escape' && focusMode && !document.fullscreenElement) { setFocusMode(false); event.preventDefault(); }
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
    window.__frameShell = Object.freeze({ setPreferences, navigate, setFocusMode, toggleStatistics, whenReady, chooseQuality, getState: () => ({ ...lastState }) });
    dismissMiniPlayer();
    install(); settlePresentation(); setInterval(tick, 1000);
})();
