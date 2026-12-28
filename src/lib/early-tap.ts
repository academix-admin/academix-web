/**
 * A page drawn by the server can be seen, and tapped, before its code has arrived: on a slow phone that first tap was lost. This runs with
 * the first paint and keeps the last button tapped inside `data-early`; it wears `data-tapped` meanwhile. hooks/useEarlyTap presses it.
 */
export const EARLY_TAP = `(function(){var w=window,d=document,k=w.__early={at:null};function on(e){var b=e.target.closest&&e.target.closest('[data-early] button');if(!b)return;if(k.at)k.at.removeAttribute('data-tapped');k.at=b;b.setAttribute('data-tapped','')}k.stop=function(){d.removeEventListener('click',on,true)};d.addEventListener('click',on,true)})();`;
