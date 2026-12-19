// Shared with the website: keep in sync with /lib/audio-boost.ts.
// Built apps make their own Web Audio sound effects, and models tend to
// pick very quiet volumes. Rather than hoping every build gets it right,
// this tiny script runs first inside every built app (preview and download)
// and routes anything sent to the speakers through a loudness maximizer
// (big boost, hard compressor, soft clipper capped just under full scale),
// so sounds are as loud as speakers allow without harsh crackling. Mute buttons keep
// working: zero times any boost is still zero.

const BOOST = 12;

const BOOST_SCRIPT = `<script>(function(){try{
var AC=window.AudioContext||window.webkitAudioContext;if(!AC||!window.AudioNode)return;
var connect=AudioNode.prototype.connect;var chains=new WeakMap();
function chainFor(ctx){var b=chains.get(ctx);if(b)return b;
b=ctx.createGain();b.gain.value=${BOOST};
var l=ctx.createDynamicsCompressor();l.threshold.value=-24;l.knee.value=0;l.ratio.value=20;l.attack.value=0.001;l.release.value=0.12;
var w=ctx.createWaveShaper();var n=2048,c=new Float32Array(n);for(var i=0;i<n;i++){var x=i*2/(n-1)-1;c[i]=Math.tanh(2.5*x)/Math.tanh(2.5)*0.98;}w.curve=c;w.oversample="2x";
connect.call(b,l);connect.call(l,w);connect.call(w,ctx.destination);chains.set(ctx,b);return b;}
AudioNode.prototype.connect=function(dest){
if(dest&&this.context&&dest===this.context.destination){arguments[0]=chainFor(this.context);}
return connect.apply(this,arguments);};
}catch(e){}})();</script>`.replace(/\n/g, ""); // one line, so error line numbers in the app stay the same

const MARKER = "data-buildbrief-audio-boost";

/**
 * Inserts a snippet at the very start of the document's <head> (or right
 * after <html> / the doctype), on the same line, so the app's own line
 * numbers don't shift.
 */
export function injectIntoHead(html: string, snippet: string): string {
  for (const re of [/<head\b[^>]*>/i, /<html\b[^>]*>/i, /<!doctype[^>]*>/i]) {
    const match = re.exec(html);
    if (match) {
      const at = match.index + match[0].length;
      return html.slice(0, at) + snippet + html.slice(at);
    }
  }
  return snippet + html;
}

/** Adds the volume booster to a built app's HTML (once). */
export function withAudioBoost(html: string): string {
  if (html.includes(MARKER)) return html;
  return injectIntoHead(html, BOOST_SCRIPT.replace("<script>", `<script ${MARKER}>`));
}
