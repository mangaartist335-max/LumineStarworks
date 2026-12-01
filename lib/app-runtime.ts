// Shared with the mobile app: keep in sync with apps/mobile/src/shared/appRuntime.ts.
//
// Previews of built apps run with a tiny helper script in front of the app:
// - Storage: sandboxed previews have no real localStorage, and touching it
//   throws. If it's unavailable, an in-memory stand-in takes its place so
//   the app keeps working (it just forgets on restart).
// - Navigation: a form without an action, or a link to another page, would
//   replace the app with a blank page. Those are kept on the app instead.
// - Errors: anything that breaks while someone plays is reported to
//   BuildBrief (just the error message) so it can offer an automatic fix.
// Downloads don't get this helper: they run as normal pages.
import { injectIntoHead, withAudioBoost } from "./audio-boost";

export const APP_ERROR_MESSAGE_TYPE = "buildbrief:app-error";

const MARKER = "data-buildbrief-guard";

// Kept on one line (joined without newlines) so the app's own line numbers,
// which error reports refer to, stay the same.
const GUARD_JS = [
  "(function(){",
  "function mem(){var d=Object.create(null);return{",
  "getItem:function(k){k=String(k);return k in d?d[k]:null;},",
  "setItem:function(k,v){d[String(k)]=String(v);},",
  "removeItem:function(k){delete d[String(k)];},",
  "clear:function(){d=Object.create(null);},",
  "key:function(i){var ks=Object.keys(d);return i<ks.length?ks[i]:null;},",
  "get length(){return Object.keys(d).length;}};}",
  "['localStorage','sessionStorage'].forEach(function(n){",
  "try{var s=window[n];s.setItem('__bb__','1');s.removeItem('__bb__');}",
  "catch(e){try{Object.defineProperty(window,n,{configurable:true,enumerable:true,writable:true,value:mem()});}catch(e2){}}",
  "});",
  "var native=!!(window.ReactNativeWebView&&window.ReactNativeWebView.postMessage);",
  "var sent=0,seen=Object.create(null);",
  "function report(m){try{m=String(m||'').slice(0,400);",
  "if(!m||seen[m]||sent>=8||/^(Uncaught )?Script error\\.?$/i.test(m)||/ResizeObserver loop/i.test(m))return;",
  "seen[m]=1;sent++;var p={type:'" + APP_ERROR_MESSAGE_TYPE + "',message:m};",
  "if(native)window.ReactNativeWebView.postMessage(JSON.stringify(p));",
  "else if(window.parent&&window.parent!==window)window.parent.postMessage(p,'*');",
  "}catch(e){}}",
  "window.addEventListener('error',function(e){",
  "if(e&&e.target&&e.target!==window&&e.target.nodeType===1)return;",
  "var m=(e&&e.message)||(e&&e.error&&e.error.message)||'';",
  "if(m&&e.lineno)m+=' (line '+e.lineno+')';report(m);},true);",
  "window.addEventListener('unhandledrejection',function(e){var r=e&&e.reason;var n=r&&r.name;",
  "if(n==='NotAllowedError'||n==='AbortError')return;",
  "report('Unhandled promise rejection: '+(r&&r.message?r.message:String(r)));});",
  "document.addEventListener('submit',function(e){var f=e.target;var b=e.submitter;",
  "if(!f||f.getAttribute('action'))return;",
  "if((f.getAttribute('method')||'').toLowerCase()==='dialog')return;",
  "if(b&&(b.getAttribute('formmethod')||'').toLowerCase()==='dialog')return;",
  "e.preventDefault();},true);",
  "document.addEventListener('click',function(e){var t=e.target;",
  "var a=t&&t.closest?t.closest('a[href]'):null;if(!a)return;",
  "var h=(a.getAttribute('href')||'').trim();",
  "if(!h||h.charAt(0)==='#'||/^javascript:/i.test(h))return;",
  "if(native&&/^https?:/i.test(h))return;",
  "e.preventDefault();},true);",
  "})();",
].join("");

const GUARD_SCRIPT = `<script ${MARKER}>${GUARD_JS}</script>`;

/** The HTML to show in a live preview: the app plus its helper scripts. */
export function prepareAppPreview(html: string): string {
  const boosted = withAudioBoost(html);
  return boosted.includes(MARKER) ? boosted : injectIntoHead(boosted, GUARD_SCRIPT);
}
