// Volumetric ice sky from braxli.com, rendered locally without a network connection.
(() => {
const fragment = `

precision highp float;
uniform vec2 u_res;      // drawing buffer size in px
uniform float u_time;    // seconds
uniform vec2 u_mouse;    // 0..1, smoothed, (0.5, 0.5) when idle
uniform float u_scale;   // drawing buffer px per CSS px


const vec3 INK    = vec3(0.043, 0.310, 0.486); // #0B4F7C deep crevasse blue
const vec3 COBALT = vec3(0.078, 0.475, 0.690); // #1479B0 glacier blue
const vec3 AZURE  = vec3(0.169, 0.655, 0.859); // #2BA7DB luminous blue ice
const vec3 ICE    = vec3(0.475, 0.831, 0.941); // #79D4F0 bright broken-ice cyan
const vec3 FROST  = vec3(0.831, 0.953, 0.980); // #D4F3FA thin ice, almost white

const vec3 PAPER  = vec3(0.961, 0.945, 0.925); // #F5F1EC, the page background

float hash(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}
vec2 hash2(vec2 p) {
  p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
  return fract(sin(p) * 43758.5453);
}
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash(i), b = hash(i + vec2(1.0, 0.0)), c = hash(i + vec2(0.0, 1.0)), d = hash(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
const mat2 ROT = mat2(1.6, 1.2, -1.2, 1.6);
float fbm(vec2 p) {
  float v = 0.0, a = 0.5;
  for (int i = 0; i < 6; i++) { v += a * noise(p); p = ROT * p; a *= 0.5; }
  return v;
}

// Vertical sky: frosted ice at the horizon, ink navy at the top.
vec3 skyGradient(float y) {
  vec3 c = mix(FROST, ICE, smoothstep(0.0, 0.38, y));
  c = mix(c, AZURE, smoothstep(0.3, 0.66, y));
  c = mix(c, COBALT, smoothstep(0.62, 0.92, y));
  return mix(c, INK, smoothstep(0.88, 1.2, y));
}

// Domain-warped fbm (Inigo Quilez, "warp"): soft, billowing cloud density in 0..1.
float cloudDensity(vec2 p, float t) {
  vec2 q = vec2(fbm(p + vec2(0.0, t * 0.02)), fbm(p + vec2(5.2, 1.3) - t * 0.015));
  return fbm(p + 1.7 * q + vec2(t * 0.03, 0.0));
}

// Puffy cumulus: a low-frequency warp, then ridged noise times body noise (the structure of the
// well-known "2D Clouds" shader by drift on Shadertoy). Returns coverage 0..1.
float sn(vec2 p) { return noise(p) * 2.0 - 1.0; }
float cumulus(vec2 uv, float t, float cover) {
  vec2 p = uv * 1.1;
  float q = 0.0, w = 0.5;
  vec2 pp = p * 0.5;
  for (int i = 0; i < 5; i++) { q += sn(pp) * w; pp = ROT * pp; w *= 0.5; }
  vec2 drift = vec2(t * 0.035, 0.0);
  float r = 0.0; w = 0.8; pp = p - q - drift;
  for (int i = 0; i < 6; i++) { r += abs(w * sn(pp)); pp = ROT * pp + t * 0.012; w *= 0.7; }
  float f = 0.0; w = 0.7; pp = p - q - drift;
  for (int i = 0; i < 6; i++) { f += w * sn(pp); pp = ROT * pp + t * 0.012; w *= 0.6; }
  f *= r + f;
  return clamp(cover + 5.5 * f * r, 0.0, 1.0);
}

// Rounded box with a noisy outline, the same idea as the pond edge on baothiento.com.
float paperEdge(vec2 px) {
  vec2 hs = 0.5 * u_res;
  float margin = 0.034 * min(u_res.x, u_res.y);
  vec2 b = hs - margin;
  float r = 0.26 * min(b.x, b.y);
  vec2 q = abs(px - hs) - b + r;
  float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
  d += (fbm(px / (170.0 * u_scale)) - 0.5) * 0.028 * min(u_res.x, u_res.y);
  float fade = 0.064 * min(u_res.x, u_res.y);
  return 1.0 - smoothstep(-fade, 0.0, d); // 1 inside, 0 outside
}

vec3 finish(vec3 col, vec2 px) {
  float inside = paperEdge(px);
  // Paper grain: fixed in place (it does not change between frames, so it never flickers like TV
  // static) and light, so it reads as texture rather than noise.
  float g = hash(floor(px)) - 0.5;
  col += g * 0.060 * inside;
  col = mix(col, col * vec3(1.02, 1.0, 0.97), 0.5); // a touch of warmth so it sits on paper
  return mix(PAPER, col, inside);
}

float hash3(vec3 p) {
  p = fract(p * 0.3183099 + 0.1);
  p *= 17.0;
  return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float noise3(vec3 x) {
  vec3 i = floor(x), f = fract(x);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(mix(hash3(i + vec3(0, 0, 0)), hash3(i + vec3(1, 0, 0)), f.x),
                 mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
             mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
                 mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
// Press-and-drag trail, newest first. A = (x, y, vx, vy): position in canvas units (0..1, y up) and
// velocity in canvas units per second; B = (time recorded, strength 0..1, 0 = unused slot).
// Neighbouring points from the same stroke (recorded less than 0.25s apart) are joined into line
// segments, so a drag clears one continuous band instead of a row of separate dots.
uniform vec4 u_trailA[24];
uniform vec2 u_trailB[24];

// How the drag has disturbed the clouds at this pixel: xy = how far to shift the cloud lookup,
// z = how much cloud to take away. Distance is measured to the nearest point on the stroke, so the
// band has the same width all along. Clouds are pushed straight out from the stroke, dragged a
// little along it, and spun a little (opposite ways on each side, like the wake behind a hand moved
// through smoke). Coming back: the thinning fades within about 2 seconds while the push eases off
// over about 4.5 seconds (smoothstep, so it starts and ends gently), so the clouds visibly slide
// back in from the sides rather than fading back in place.
vec3 g_scatter = vec3(0.0);

vec3 scatterAt(vec2 cuv, float aspect) {
  vec2 asp = vec2(aspect, 1.0);
  vec2 pos = cuv * asp;
  vec2 dirSum = vec2(0.0);
  float wSum = 0.0, wMax = 0.0;
  for (int i = 0; i < 23; i++) {
    vec4 a = u_trailA[i];
    vec2 ab = u_trailB[i];
    if (ab.y <= 0.0) continue;
    vec4 b = u_trailA[i + 1];
    vec2 bb = u_trailB[i + 1];
    bool joined = bb.y > 0.0 && abs(ab.x - bb.x) < 0.25;
    if (!joined) { b = a; bb = ab; }
    vec2 pa = a.xy * asp, pb = b.xy * asp;
    vec2 seg = pb - pa;
    float h = clamp(dot(pos - pa, seg) / max(dot(seg, seg), 1e-6), 0.0, 1.0);
    vec2 d = pos - (pa + seg * h);
    float age = u_time - mix(ab.x, bb.x, h);
    if (age < 0.0 || age > 5.0) continue;
    float strength = mix(ab.y, bb.y, h);
    vec2 vel = mix(a.zw, b.zw, h) * asp;
    float radius = 0.042 + 0.01 * age;
    float fall = exp(-dot(d, d) / (radius * radius));
    float w = fall * (1.0 - smoothstep(0.2, 4.5, age)) * strength;
    vec2 out_ = d / (length(d) + 0.01);
    float side = sign(d.x * vel.y - d.y * vel.x);
    vec2 spin = vec2(-out_.y, out_.x) * side * min(length(vel), 3.0) * 0.03;
    dirSum += (out_ * 0.072 + vel * 0.03 + spin) * w;
    wSum += w;
    wMax = max(wMax, fall * (1.0 - smoothstep(0.0, 2.2, age)) * strength * 0.7);
  }
  // Average the push over overlapping segments, scaled by the strongest one, so joints between
  // segments are not pushed twice.
  vec2 disp = wSum > 0.0 ? dirSum / wSum * min(wSum, 1.0) : vec2(0.0);
  return vec3(disp, clamp(wMax, 0.0, 0.75));
}

float density(vec3 p, float t) {
  p.xy -= g_scatter.xy * 2.2;
  vec3 q = p + vec3(t * 0.12, 0.0, t * 0.05);
  float f = 0.5 * noise3(q) + 0.25 * noise3(q * 2.03) + 0.125 * noise3(q * 4.01) + 0.0625 * noise3(q * 8.05);
  float slab = smoothstep(0.0, 0.6, p.y) * (1.0 - smoothstep(1.2, 2.2, p.y));
  return clamp((f - 0.42) * 2.6 * slab, 0.0, 1.0) * (1.0 - g_scatter.z);
}
void main() {
  vec2 px = gl_FragCoord.xy;
  vec2 uv = (px - 0.5 * u_res) / u_res.y;
  float y = px.y / u_res.y;
  float t = u_time;
  g_scatter = scatterAt(px / u_res, u_res.x / u_res.y);

  vec3 ro = vec3(0.0, 0.9, -2.0); // fixed camera: the cursor scatters clouds instead of moving the view
  vec3 rd = normalize(vec3(uv.x, uv.y + 0.18, 1.2));
  vec3 sunDir = normalize(vec3(0.6, 0.55, 0.6));

  vec3 sky = skyGradient(y);
  sky += vec3(1.0, 0.96, 0.88) * 0.3 * pow(max(dot(rd, sunDir), 0.0), 24.0);

  vec4 acc = vec4(0.0);
  float s = 0.0;
  for (int i = 0; i < 16; i++) {
    vec3 p = ro + rd * (1.5 + s);
    float d = density(p, t);
    if (d > 0.01) {
      float dl = clamp((d - density(p + sunDir * 0.35, t)) * 2.5 + 0.55, 0.0, 1.0);
      vec3 c = mix(mix(AZURE, ICE, 0.5) * 0.85, vec3(1.0, 0.98, 0.95), dl);
      float a = d * 0.42;
      acc.rgb += (1.0 - acc.a) * a * c;
      acc.a += (1.0 - acc.a) * a;
      if (acc.a > 0.97) break;
    }
    s += 0.32;
  }
  vec3 col = mix(sky, acc.rgb / max(acc.a, 0.001), acc.a);
  gl_FragColor = vec4(finish(col, px), 1.0);
}
`
const canvas = document.querySelector('.sky')
if (!canvas) return
const gl = canvas.getContext('webgl',{antialias:false,alpha:true,depth:false,powerPreference:'low-power'})
if (!gl) return
const program = gl.createProgram()
function attach(type, source) {
  const shader = gl.createShader(type)
  gl.shaderSource(shader,source)
  gl.compileShader(shader)
  gl.attachShader(program,shader)
  gl.deleteShader(shader)
}
attach(gl.VERTEX_SHADER,'attribute vec2 p; void main(){gl_Position=vec4(p,0.,1.);}')
attach(gl.FRAGMENT_SHADER,fragment)
gl.bindAttribLocation(program,0,'p')
gl.linkProgram(program)
if(!gl.getProgramParameter(program,gl.LINK_STATUS))return
gl.useProgram(program)
gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer())
gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,3,-1,-1,3]),gl.STATIC_DRAW)
gl.enableVertexAttribArray(0)
gl.vertexAttribPointer(0,2,gl.FLOAT,false,0,0)
const loc = key => gl.getUniformLocation(program,'u_'+key)
const res=loc('res'), time=loc('time'), scale=loc('scale'), a=loc('trailA'), b=loc('trailB')
const stroke=new Float32Array(96), age=new Float32Array(48)
const reduced=matchMedia('(prefers-reduced-motion: reduce)')
let visible=false, timer, t=0, prev, last=0
function draw(){
  clearTimeout(timer)
  const moving=visible&&!document.hidden&&!reduced.matches&&canvas.hasAttribute('data-drift')
  const now=performance.now()
  if (moving && last) t+=Math.min(.15,(now-last)/1000)
  last=moving?now:0
  gl.uniform1f(time,t)
  gl.uniform4fv(a,stroke)
  gl.uniform2fv(b,age)
  gl.drawArrays(gl.TRIANGLES,0,3)
  if(moving)timer=setTimeout(draw,prev||t-age[0]<4.5&&age[1]?40:100)
}
function resize(){
  const box=canvas.getBoundingClientRect()
  if (!box.width||!box.height) return
  const s=Math.min(devicePixelRatio*.65,1)
  canvas.width=Math.round(box.width*s)
  canvas.height=Math.round(box.height*s)
  gl.viewport(0,0,canvas.width,canvas.height)
  gl.uniform2f(res,canvas.width,canvas.height)
  gl.uniform1f(scale,s)
  draw()
}
new ResizeObserver(resize).observe(canvas)
new IntersectionObserver(([entry])=>{visible=entry.isIntersecting;draw()}).observe(canvas)
document.addEventListener('visibilitychange',draw)
reduced.addEventListener('change',()=>{age.fill(0);draw()})
if(canvas.hasAttribute('data-drift')){
  function paint(e){
    if(reduced.matches)return
    const r=canvas.getBoundingClientRect(), x=(e.clientX-r.left)/r.width, y=1-(e.clientY-r.top)/r.height
    const dx=prev?x-prev.x:0,dy=prev?y-prev.y:0
    if(prev&&Math.hypot(dx,dy)<.015)return
    stroke.copyWithin(4,0); age.copyWithin(2,0)
    stroke.set([x,y,dx*32,dy*32]);age.set([t,.62])
    prev={x,y}
  }
  canvas.onpointerdown=e=>{canvas.setPointerCapture(e.pointerId);paint(e)}
  canvas.onpointermove=e=>{if(prev)paint(e)}
  canvas.onlostpointercapture=()=>{prev=null}
}
resize()
})()
