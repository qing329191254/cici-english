<template>
  <section
    class="hero"
    :class="{ tilt: tilt }"
    :style="tiltStyle"
    @pointermove="onMove"
    @pointerleave="onLeave"
  >
    <img class="photo" :src="photoUrl" alt="" />
    <canvas ref="canvasRef" class="shader" aria-hidden="true"></canvas>
    <div class="glass"></div>
    <div class="copy">
      <slot />
    </div>
  </section>
</template>

<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'

withDefaults(
  defineProps<{
    tilt?: boolean
  }>(),
  { tilt: true },
)

const photoUrl = `${import.meta.env.BASE_URL}admin-hero-atmosphere.jpg`
const canvasRef = ref<HTMLCanvasElement | null>(null)
const tiltX = ref(0)
const tiltY = ref(0)
const tiltStyle = computed(() => ({
  transform: `rotateX(${tiltX.value}deg) rotateY(${tiltY.value}deg)`,
}))

let raf = 0
let resizeObserver: ResizeObserver | null = null
let gl: WebGLRenderingContext | null = null
let program: WebGLProgram | null = null
let uRes: WebGLUniformLocation | null = null
let uT: WebGLUniformLocation | null = null
let start = 0

function compile(glCtx: WebGLRenderingContext, type: number, src: string) {
  const shader = glCtx.createShader(type)
  if (!shader) return null
  glCtx.shaderSource(shader, src)
  glCtx.compileShader(shader)
  return shader
}

function setupGl() {
  const canvas = canvasRef.value
  if (!canvas) return
  gl = canvas.getContext('webgl', { alpha: true, premultipliedAlpha: true })
  if (!gl) return

  const vs = `
    attribute vec2 a;
    void main(){ gl_Position = vec4(a,0.0,1.0); }
  `
  const fs = `
    precision mediump float;
    uniform vec2 u_res;
    uniform float u_t;
    void main(){
      vec2 uv = gl_FragCoord.xy / u_res.xy;
      vec2 p = uv * 2.0 - 1.0;
      p.x *= u_res.x / u_res.y;
      float t = u_t * 0.35;
      float n =
        sin(p.x * 3.2 + t) * cos(p.y * 2.7 - t * 0.8) +
        sin(length(p) * 4.5 - t * 1.2);
      float band = smoothstep(0.2, 0.75, 0.55 + 0.45 * n);
      vec3 warm = vec3(1.0, 0.92, 0.82);
      vec3 cool = vec3(0.72, 0.84, 1.0);
      vec3 col = mix(warm, cool, band);
      float vignette = smoothstep(1.35, 0.2, length(p));
      float a = 0.22 + 0.28 * band * vignette;
      gl_FragColor = vec4(col, a);
    }
  `

  const vShader = compile(gl, gl.VERTEX_SHADER, vs)
  const fShader = compile(gl, gl.FRAGMENT_SHADER, fs)
  if (!vShader || !fShader) return

  program = gl.createProgram()
  if (!program) return
  gl.attachShader(program, vShader)
  gl.attachShader(program, fShader)
  gl.linkProgram(program)
  gl.useProgram(program)

  const buf = gl.createBuffer()
  gl.bindBuffer(gl.ARRAY_BUFFER, buf)
  gl.bufferData(
    gl.ARRAY_BUFFER,
    new Float32Array([-1, -1, 1, -1, -1, 1, -1, 1, 1, -1, 1, 1]),
    gl.STATIC_DRAW,
  )
  const loc = gl.getAttribLocation(program, 'a')
  gl.enableVertexAttribArray(loc)
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0)

  uRes = gl.getUniformLocation(program, 'u_res')
  uT = gl.getUniformLocation(program, 'u_t')
  gl.enable(gl.BLEND)
  gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)

  resize()
  start = performance.now()
  const loop = (now: number) => {
    if (!gl || !program) return
    gl.uniform1f(uT, (now - start) / 1000)
    gl.drawArrays(gl.TRIANGLES, 0, 6)
    raf = requestAnimationFrame(loop)
  }
  raf = requestAnimationFrame(loop)
}

function resize() {
  const canvas = canvasRef.value
  if (!canvas || !gl) return
  const dpr = Math.min(window.devicePixelRatio || 1, 2)
  const rect = canvas.getBoundingClientRect()
  canvas.width = Math.max(2, Math.floor(rect.width * dpr))
  canvas.height = Math.max(2, Math.floor(rect.height * dpr))
  gl.viewport(0, 0, canvas.width, canvas.height)
  gl.uniform2f(uRes, canvas.width, canvas.height)
}

function onMove(e: PointerEvent) {
  const el = e.currentTarget as HTMLElement
  const r = el.getBoundingClientRect()
  const x = (e.clientX - r.left) / r.width - 0.5
  const y = (e.clientY - r.top) / r.height - 0.5
  tiltX.value = -y * 6
  tiltY.value = x * 8
}

function onLeave() {
  tiltX.value = 0
  tiltY.value = 0
}

onMounted(() => {
  setupGl()
  const canvas = canvasRef.value
  if (canvas) {
    resizeObserver = new ResizeObserver(() => resize())
    resizeObserver.observe(canvas)
  }
})

onUnmounted(() => {
  cancelAnimationFrame(raf)
  resizeObserver?.disconnect()
  gl = null
  program = null
})
</script>

<style scoped>
.hero {
  position: relative;
  height: 220px;
  border-radius: 18px;
  overflow: hidden;
  isolation: isolate;
  transform-style: preserve-3d;
  perspective: 1200px;
  transition: transform 0.2s ease-out;
  box-shadow:
    0 1px 0 rgba(255, 255, 255, 0.55) inset,
    0 24px 60px rgba(40, 30, 10, 0.12);
}
.photo {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  object-position: 70% center;
}
.shader {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  mix-blend-mode: soft-light;
  opacity: 0.35;
  pointer-events: none;
}
.glass {
  position: absolute;
  inset: 0;
  background:
    linear-gradient(100deg, rgba(20, 16, 12, 0.42) 0%, rgba(20, 16, 12, 0.12) 38%, transparent 58%),
    linear-gradient(to top, rgba(15, 14, 12, 0.2), transparent 45%);
  pointer-events: none;
}
.copy {
  position: absolute;
  left: 28px;
  bottom: 24px;
  right: 28px;
  color: #fff;
  text-shadow: 0 1px 12px rgba(0, 0, 0, 0.35);
  transform: translateZ(40px);
}
@media (max-width: 900px) {
  .hero {
    height: 180px;
  }
}
</style>
