'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const webRoot = require('node:path').join(__dirname, '../Sources/Frame/Web');
const source = fs.readFileSync(require('node:path').join(webRoot, 'YouTubeShell.js'), 'utf8')
    .replace('__FRAME_STYLES__', JSON.stringify(fs.readFileSync(require('node:path').join(webRoot, 'Theme.css'), 'utf8')));
let checks = 0;
function check(value, message) { assert.ok(value, message); checks++; }
function page(href) {
    const location = new URL(href);
    const classes = new Set();
    const nodes = new Map();
    const events = new Map();
    const clickEvents = [];
    const timers = [];
    const reports = [];
    const attributes = new Map();
    const root = { classList: { toggle(name, enabled) { enabled ? classes.add(name) : classes.delete(name); } },
        setAttribute(name,value) { attributes.set(name,value); }, getAttribute(name) { return attributes.get(name); },
        style: {}, toggleAttribute() {}, appendChild(node) { nodes.set(node.id, node); } };
    const document = {
        documentElement: root, head: root,
        createElement() { return {}; },
        getElementById(id) { return nodes.get(id); },
        querySelector(selector) { return document.elements?.[selector] || null; },
        querySelectorAll(selector) {
            if (selector.includes('ytd-guide-entry')) return document.links || [];
            if (selector.includes('ytd-rich-section-renderer')) return document.shelves || [];
            return document.chips || [];
        },
        addEventListener(name, fn) { events.set(name, fn); }
    };
    const window = { matchMedia: () => ({matches:true,addEventListener(){}}),
        webkit:{messageHandlers:{frameBridge:{postMessage(value){reports.push(value);}}}} };
    window.top = window;
    const context = vm.createContext({ window, location, document, URL, Date, CustomEvent: class {},
        getComputedStyle: node => node.style || {display:'block',visibility:'visible'},
        requestAnimationFrame(fn) { fn(); },
        MutationObserver: class { constructor(fn) { document.mutate = fn; } observe(_, options) { document.observerOptions = options; } }, setInterval(fn) { document.tick = fn; }, setTimeout(fn) { timers.push(fn); } });
    vm.runInContext(source,context);
    return {window, document, location, classes, events, reports, clickEvents, timers, nodes};
}
for (const href of ['https://accounts.google.com/v3/signin/identifier','https://consent.google.com/','https://www.youtube.com/signin',
    'https://www.youtube.com/embed/M7lc1UVf-VE','https://evil.test/','http://www.youtube.com/']) {
    const p=page(href);
    check(!p.window.__frameShell && p.reports.length===0, 'authentication and untrusted docs untouched');
}
const p = page('https://www.youtube.com/');
const api = p.window.__frameShell;
check(!!api, 'homepage adapter ready');
for(const [levels, preference, expected] of [
    [['hd1080','hd720','medium'],'highest','hd1080'],
    [['hd2160','hd720','medium'],'hd1080','hd720'],
    [['hd720','medium'],'hd2160','hd720'],
    [['hd1080','hd720'],'auto','auto'],
    [[], 'highest','auto'],
    [['medium'],'hd720','medium']
]) check(api.chooseQuality(levels,preference)===expected,'quality selection/fallback');
api.setPreferences({theme:'light',enhancedLayout:false,theater:true,quality:'auto'});
check(!p.classes.has('frame-shell'),'original layout fallback works');
api.setPreferences({theme:'dark',enhancedLayout:true,theater:true,quality:'auto'});
check(p.classes.has('frame-shell'),'native navigation layout enabled');
check(api.getState().theme === 'dark', 'website palette follows native theme');
api.setPreferences({theme:'light',enhancedLayout:true,theater:true,quality:'auto',density:'compact',cleanFeed:false});
check(api.getState().density === 'compact' && !p.classes.has('frame-clean-feed'), 'density and clean-feed controls update without navigation');
check(api.getState().theme === 'light', 'light palette updates');
check(api.getState().ready === true, 'presentation settles after rendering');
check(api.setFocusMode(true)===false,'focus disabled outside watch');
for (const target of ['https://evil.test/','http://www.youtube.com/','https://www.youtube.com/account','https://www.youtube.com:444/']) {
    check(api.navigate(target)===false,'no cross-origin or account route via adapter');
}
let clicked = 0;
p.document.links = [{href:'https://www.youtube.com/feed/subscriptions', click(){clicked++;}}];
check(api.navigate('https://www.youtube.com/feed/subscriptions')===true && clicked===1,'use original SPA link');
check(api.getState().ready === false,'SPA transition hides content until finish');
check(api.navigate('https://www.youtube.com/feed/subscriptions')===true && clicked===1,'deduplicate pending click');
p.events.get('yt-navigate-finish')();
check(api.navigate('https://www.youtube.com/feed/subscriptions')===true && clicked===2,'new request after completion');
const watch = page('https://www.youtube.com/watch?v=M7lc1UVf-VE');
check(watch.window.__frameShell.setFocusMode(true)===true && watch.classes.has('frame-focus'),'watch focus');
check(watch.window.__frameShell.getState().focus===true,'state is readable without native messaging bridge');
watch.events.get('keydown')({key:'Escape',preventDefault(){}});
check(!watch.classes.has('frame-focus'),'Escape exits focus');
check(watch.window.__frameShell.getState().focus===false,'focus state updates after Escape');

const automatic = page('https://www.youtube.com/');
automatic.window.__frameShell.setPreferences({theme:'dark',enhancedLayout:true,theater:true,focusByDefault:true,quality:'auto'});
automatic.location.href='https://www.youtube.com/watch?v=M7lc1UVf-VE';
const panel = {hidden:false,style:{display:'none',visibility:'visible'}};
automatic.document.elements={'ytd-watch-flexy':{hasAttribute(){return false;}},'.html5-video-info-panel':panel};
automatic.nodes.set('movie_player', {querySelector(){return null;},showVideoInfo(){panel.style.display='block';},hideVideoInfo(){panel.style.display='none';}});
automatic.document.tick();
check(automatic.classes.has('frame-focus'),'default focus applied when new video becomes ready');
automatic.events.get('keydown')({key:'Escape',preventDefault(){}});
automatic.events.get('yt-navigate-finish')(); automatic.document.tick();
check(!automatic.classes.has('frame-focus'),'manual focus exit survives same-video navigation events and polling');
automatic.location.href='https://www.youtube.com/watch?v=JhDRDa6193A'; automatic.document.tick();
check(automatic.classes.has('frame-focus'),'next video applies default focus again');
check(automatic.window.__frameShell.toggleStatistics()===true && panel.style.display==='block','show actual player statistics');
check(automatic.window.__frameShell.toggleStatistics()===false && panel.style.display==='none','hide actual player statistics');
check(api.toggleStatistics()===null,'statistics unavailable outside watch');
const chipAttributes = new Map([['aria-selected','true']]);
const chip={classList:{contains(){return false;}},closest(){return null;},hasAttribute(name){return chipAttributes.has(name);},getAttribute(name){return chipAttributes.get(name);},setAttribute(name,value){chipAttributes.set(name,value);},querySelector(){return null;}};
p.document.chips=[chip]; p.document.tick();
check(chipAttributes.get('data-frame-selected')==='true','library active chip is normalized');
chipAttributes.set('aria-selected','false'); p.document.tick();
check(chipAttributes.get('data-frame-selected')==='false','library chip responds to selection changes');
function layoutNode(parent, card=false) {
    const attributes = new Map();
    const node = {parentElement:parent,children:[],card,attributes,
        contains(other){return other===this || this.children.some(child=>child.contains(other));},
        closest(){return this.card ? this : this.parentElement?.closest();},
        setAttribute(key,value){attributes.set(key,value);}};
    parent?.children.push(node); return node;
}
const subscription=page('https://www.youtube.com/feed/subscriptions');
const section=layoutNode(null), shelf=layoutNode(section), grid=layoutNode(shelf);
const wrapper1=layoutNode(grid), wrapper2=layoutNode(grid), first=layoutNode(wrapper1,true), second=layoutNode(wrapper2,true);
const nested=layoutNode(first,true), heading=layoutNode(grid);
shelf.querySelectorAll=()=>[first,nested,second]; subscription.document.shelves=[shelf]; subscription.document.tick();
check(grid.attributes.has('data-frame-shelf-grid'),'featured subscription group gets a real multi-column grid');
check(wrapper1.attributes.has('data-frame-grid-bridge') && wrapper2.attributes.has('data-frame-grid-bridge'),'intermediate shelf wrappers do not create full-width cells');
check(first.attributes.has('data-frame-shelf-card') && second.attributes.has('data-frame-shelf-card') && !nested.attributes.has('data-frame-shelf-card'),'only outer video cards become grid cells');
check(heading.attributes.has('data-frame-grid-heading'),'shelf heading remains full width');

const floating = page('https://www.youtube.com/');
let active = true, buttonReady = true, closes = 0;
const close = {click(){closes++; active = false;}}; // The website's close action owns playback cleanup.
floating.document.elements = {};
Object.defineProperty(floating.document.elements, '#movie_player.ytp-player-minimized .ytp-miniplayer-close-button', {
    get(){return active && buttonReady ? close : null;}
});
floating.nodes.set('movie_player', {pauseVideo(){throw new Error('Do not replace the website close action with a separate pause');}});
floating.events.get('yt-navigate-finish')();
check(closes === 1 && !active, 'finishing homepage navigation invokes the website close action');
floating.document.mutate();
check(closes === 1, 'inactive or absent miniplayer needs no action');
active = true; buttonReady = false; floating.document.mutate();
check(closes === 1, 'delayed close button is tolerated');
buttonReady = true; floating.document.mutate();
check(closes === 2, 'DOM insertion closes a delayed miniplayer');
active = true; floating.document.mutate();
check(closes === 3 && floating.document.observerOptions.attributes && floating.document.observerOptions.attributeFilter.join() === 'class', 'existing observer also handles later miniplayer class changes');
floating.location.href = 'https://www.youtube.com/watch?v=M7lc1UVf-VE';
floating.window.__frameShell.setFocusMode(true); active = true; floating.document.mutate();
check(closes === 3 && floating.classes.has('frame-focus'), 'watch page retains its player and focus mode');
floating.location.href = 'https://www.youtube.com/'; floating.document.tick();
check(closes === 3, 'playback preference polling does not add miniplayer navigation work');
floating.events.get('yt-navigate-finish')();
check(closes === 4, 'a later navigation closes the next active miniplayer');
floating.window.__frameShell.setPreferences({theme:'dark',enhancedLayout:false,theater:true,quality:'auto'});
active = true; floating.document.mutate(); floating.events.get('yt-navigate-finish')();
check(closes === 4 && active, 'original website fallback retains its own miniplayer behavior');
floating.window.__frameShell.setPreferences({theme:'dark',enhancedLayout:true,theater:true,quality:'auto'});
floating.document.mutate();
check(closes === 5, 're-enabled enhancement resumes the same website close action');

// Hidden-document pause, visibility resume, and converged watch short-circuit.
floating.document.hidden = true;
active = true; floating.document.mutate();
check(closes === 5 && active, 'hidden document skips mutation work');
floating.document.hidden = false;
floating.events.get('visibilitychange')();
floating.document.mutate();
check(closes === 6 && !active, 'visible document resumes mutation work');

let playerReads = 0;
const idleWatch = page('https://www.youtube.com/watch?v=M7lc1UVf-VE');
idleWatch.window.__frameShell.setPreferences({theme:'dark',enhancedLayout:true,theater:false,focusByDefault:false,quality:'auto'});
idleWatch.document.elements = { 'ytd-watch-flexy': { hasAttribute(){ return false; } } };
const origGetById = idleWatch.document.getElementById;
idleWatch.document.getElementById = id => {
    if (id === 'movie_player') { playerReads++; return { querySelector(){ return null; } }; }
    return origGetById(id);
};
idleWatch.document.tick();
const readsAfterConverge = playerReads;
idleWatch.document.tick();
idleWatch.document.tick();
check(readsAfterConverge > 0 && playerReads === readsAfterConverge, 'converged watch session skips redundant player polling');

// Runtime health self-check reports missing or healthy hosts accurately.
const healthFeed = page('https://www.youtube.com/');
check(healthFeed.window.__frameShell.getState().healthy === false && healthFeed.window.__frameShell.getState().healthReason === 'missing-feed-host', 'missing feed container is flagged unhealthy');
healthFeed.document.elements = { 'ytd-rich-grid-renderer': {} };
healthFeed.window.__frameShell.setPreferences({theme:'dark',enhancedLayout:true,theater:true,quality:'auto'});
check(healthFeed.window.__frameShell.getState().healthy === true && healthFeed.window.__frameShell.getState().healthReason === 'ok', 'present feed container reports healthy');
healthFeed.document.elements = {};
healthFeed.window.__frameShell.setPreferences({theme:'dark',enhancedLayout:false,theater:true,quality:'auto'});
check(healthFeed.window.__frameShell.getState().healthy === true && healthFeed.window.__frameShell.getState().healthReason === 'disabled', 'disabled enhancement reports healthy');
const healthWatch = page('https://www.youtube.com/watch?v=M7lc1UVf-VE');
check(healthWatch.window.__frameShell.getState().healthy === false && healthWatch.window.__frameShell.getState().healthReason === 'missing-watch-host', 'missing watch host is flagged unhealthy');
healthWatch.document.elements = { 'ytd-watch-flexy': { hasAttribute(){ return false; } } };
healthWatch.nodes.set('movie_player', { querySelector(){ return null; } });
healthWatch.document.tick();
check(healthWatch.window.__frameShell.getState().healthy === true && healthWatch.window.__frameShell.getState().healthReason === 'ok', 'present watch host and player report healthy');

// SponsorBlock skip + Backspace undo & hard-subtitle CC disable
const sbWatch = page('https://www.youtube.com/watch?v=M7lc1UVf-VE');
let videoListeners = new Map();
const mockVideo = { paused: false, ended: false, currentTime: 35, duration: 120, readyState: 4, videoWidth: 1280, videoHeight: 720,
    addEventListener(name, fn) { videoListeners.set(name, fn); } };
let ccPressed = 'true', ccClicks = 0;
const ccBtn = { getAttribute(k){ return k === 'aria-pressed' ? ccPressed : null; }, click(){ ccClicks++; ccPressed = ccPressed === 'true' ? 'false' : 'true'; } };
sbWatch.document.elements = {
    'ytd-watch-flexy': { hasAttribute(){ return false; } },
    '#movie_player video.html5-main-video': mockVideo,
    '#movie_player .ytp-subtitles-button': ccBtn
};
sbWatch.nodes.set('movie_player', { querySelector(){ return null; }, appendChild(){} });
sbWatch.window.__frameShell.setSponsorSegments('M7lc1UVf-VE', [{ uuid: 's1', category: 'sponsor', start: 30, end: 60, label: '赞助商广告' }]);
check(mockVideo.currentTime === 60, 'SponsorBlock skips active segment');
sbWatch.events.get('keydown')({ key: 'Backspace', target: { tagName: 'BODY' }, preventDefault(){} });
check(mockVideo.currentTime === 30, 'Backspace undoes last SponsorBlock skip');
check(sbWatch.window.__frameShell.onHardSubDetected('M7lc1UVf-VE') === true && ccPressed === 'false' && ccClicks === 1, 'hard subtitle detection disables active CC once');
check(sbWatch.window.__frameShell.onHardSubDetected('M7lc1UVf-VE') === false && ccClicks === 1, 'hard subtitle detection does not re-trigger for same video');
// Next video auto-restores CC after auto-disable
sbWatch.location.href = 'https://www.youtube.com/watch?v=JhDRDa6193A';
sbWatch.document.tick();
check(ccPressed === 'true' && ccClicks === 2, 'next video auto-restores CC after previous hard-subtitle auto-disable');
// Manual C shortcut cancels pending auto-restore
check(sbWatch.window.__frameShell.onHardSubDetected('JhDRDa6193A') === true && ccPressed === 'false', 'second video can auto-disable CC again');
sbWatch.events.get('keydown')({ key: 'c', isTrusted: true, target: { tagName: 'BODY' }, preventDefault(){} });
sbWatch.location.href = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
sbWatch.document.tick();
check(ccPressed === 'false', 'manual C toggle cancels next-video CC auto-restore');

console.log('PASS: '+checks+' checks — authentication guards, layout fallback, SPA navigation, quality selection, focus controls and miniplayer lifecycle');
