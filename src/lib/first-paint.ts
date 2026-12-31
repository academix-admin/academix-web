/**
 * Public pages arrive with their words already in them, so a search engine can read them and a slow phone shows them before
 * any code has run. Every other page still waits for the browser: it was never drawn on the server and reads browser storage.
 */
const PUBLIC = /^\/(?:index|about|help|instructions|rules|rates|payout|rewards|privacy|terms|play(?:\/[\w-]+)?|tonight|practise(?:\/[\w-]+)?|try\/(?:quiz|group)|story(?:\/[\w-]+)?|games(?:\/[\w-]+)?|q\/[\w-]+)?$/;
// `/index` is what the live server calls the front page while it draws it; it was drawn empty there.
export const drawnOnServer = (pathname: string | null) => PUBLIC.test(pathname ?? '');

/**
 * What the address itself asks for: the app's web view opens a page in its own colours and language (`?col=dark&lan=fr`). Followed for that
 * visit and never saved, so a link someone sends does not change what the visitor chose.
 */
export const askedFor = (key: 'col' | 'lan'): string | null => (typeof window === 'undefined' ? null : new URLSearchParams(window.location.search).get(key));

/**
 * Runs before the first paint, as the first thing in <body>. The server draws light and English, so someone who chose dark or another language is held for a
 * moment (`data-wait`, globals.css) instead of seeing the wrong one flash by. LanguageProvider lifts it.
 */
export const FIRST_PAINT = `(function(){var e=document.documentElement;try{var q=new URLSearchParams(location.search),t=q.get('col')||localStorage.getItem('theme'),d=t==='dark'||(t!=='light'&&matchMedia('(prefers-color-scheme: dark)').matches);e.classList.add(d?'dark':'light');document.body.classList.add(d?'dark':'light');if(d||(q.get('lan')||localStorage.getItem('language')||'en')!=='en')e.setAttribute('data-wait','');if((localStorage.getItem('ax:feed-answered')||'[]')!=='[]')e.setAttribute('data-been','')}catch(_){}})()`;
