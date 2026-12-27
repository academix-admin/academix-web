/**
 * Public pages arrive with their words already in them, so a search engine can read them and a slow phone shows them before
 * any code has run. Every other page still waits for the browser: it was never drawn on the server and reads browser storage.
 */
const PUBLIC = /^\/(?:about|help|instructions|rules|rates|payout|rewards|privacy|terms|play|tonight|practise(?:\/[\w-]+)?|try\/(?:quiz|group)|q\/[\w-]+)?$/;
export const drawnOnServer = (pathname: string | null) => PUBLIC.test(pathname ?? '');

/**
 * Runs before the first paint, as the first thing in <body>. The server draws light and English, so someone who chose dark or another language is held for a
 * moment (`data-wait`, globals.css) instead of seeing the wrong one flash by. LanguageProvider lifts it.
 */
export const FIRST_PAINT = `(function(){var e=document.documentElement;try{var t=localStorage.getItem('theme'),d=t==='dark'||(t!=='light'&&matchMedia('(prefers-color-scheme: dark)').matches);e.classList.add(d?'dark':'light');document.body.classList.add(d?'dark':'light');if(d||(localStorage.getItem('language')||'en')!=='en')e.setAttribute('data-wait','')}catch(_){}})()`;
