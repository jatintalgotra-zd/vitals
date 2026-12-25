import * as THREE from "three";
import { TALL } from "./size";

/** How far the sides taper: the top is this much of the base. */
const TOP = 0.74;

/** A square with rounded corners, as unit offsets from the centre. */
function outline(steps: number, radius: number): [number, number][] {
  const out: [number, number][] = [];
  for (let q = 0; q < 4; q++) {
    const cx = [1, -1, -1, 1][q] * (1 - radius), cy = [1, 1, -1, -1][q] * (1 - radius);
    for (let i = 0; i <= steps; i++) {
      const a = (q + i / steps) * (Math.PI / 2);
      out.push([cx + Math.cos(a) * radius, cy + Math.sin(a) * radius]);
    }
  }
  return out;
}

/** The tapered block, swept from the outline so the edges are rounded like a casting. */
function block(): THREE.BufferGeometry {
  const ring = outline(14, 0.24), n = ring.length, half = TALL / 2, edge = 0.075;
  const width = (y: number) => 1 - (1 - TOP) * ((y + half) / TALL);
  const profile: [number, number][] = [[0, -half], [0.6, -half]];
  for (let i = 0; i <= 8; i++) {
    const a = (i / 8) * (Math.PI / 2);
    const y = -half + (1 - Math.cos(a)) * edge;
    profile.push([width(y) - (1 - Math.sin(a)) * edge, y]);
  }
  for (let i = 1; i <= 6; i++) profile.push([width(-half + edge + ((TALL - 2 * edge) * i) / 7), -half + edge + ((TALL - 2 * edge) * i) / 7]);
  for (let i = 0; i <= 10; i++) {
    const a = (i / 10) * (Math.PI / 2);
    const y = half - edge + Math.sin(a) * edge;
    profile.push([width(y) - (1 - Math.cos(a)) * edge, y]);
  }
  profile.push([0.4, half], [0, half]);

  // Distance round the outline, so the surface texture is not stretched on the flat sides.
  const along = [0];
  for (let i = 1; i < n; i++) along.push(along[i - 1] + Math.hypot(ring[i][0] - ring[i - 1][0], ring[i][1] - ring[i - 1][1]));

  const pos: number[] = [], uv: number[] = [], index: number[] = [];
  for (const [k, y] of profile) ring.forEach(([x, z], i) => { pos.push(x * k, y, z * k); uv.push(along[i] * 0.8, y * 0.8); });
  for (let j = 0; j < profile.length - 1; j++) {
    for (let i = 0; i < n; i++) {
      const a = j * n + i, b = j * n + ((i + 1) % n);
      index.push(a, a + n, b, b, a + n, b + n);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute("position", new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute("uv", new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(index);
  g.computeVertexNormals();
  return g;
}

/** The slightly pitted surface of painted cast iron, as a tiling bump map. */
function grain(): THREE.Texture {
  const size = 512, c = document.createElement("canvas");
  c.width = c.height = size;
  const g = c.getContext("2d")!;
  g.fillStyle = "#808080";
  g.fillRect(0, 0, size, size);
  let seed = 7;
  const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  for (let i = 0; i < 5200; i++) {
    const r = 1 + rnd() * 3.2;
    g.fillStyle = rnd() > 0.5 ? `rgba(255,255,255,${0.05 + rnd() * 0.1})` : `rgba(0,0,0,${0.05 + rnd() * 0.12})`;
    g.beginPath();
    g.arc(rnd() * size, rnd() * size, r, 0, 7);
    g.fill();
  }
  const t = new THREE.CanvasTexture(c);
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  return t;
}

export interface Lettering { name: string; value: string }

/** The raised lettering: one texture for the paint, a softened one for the relief. */
function lettering({ name, value }: Lettering): { paint: THREE.Texture; relief: THREE.Texture } {
  const draw = (blur: number) => {
    const c = document.createElement("canvas");
    c.width = 1400; c.height = 1200;
    const g = c.getContext("2d")!;
    g.textAlign = "center";
    g.textBaseline = "alphabetic";
    g.fillStyle = "#fff";
    if (blur) { g.fillStyle = "#000"; g.fillRect(0, 0, 1400, 1200); g.fillStyle = "#fff"; g.filter = `blur(${blur}px)`; }
    const font = (size: number) => { g.font = `${size}px "Special Gothic Expanded One"`; };
    const fit = (text: string, max: number, width: number) => {
      font(max);
      return Math.min(max, (max * width) / g.measureText(text).width);
    };
    // Each line fills the face at its height, as the sides taper, and the pair sits in the middle.
    const a = fit(name, 270, 960), b = fit(value, 420, 1120), cap = 0.72, gap = 120;
    const top = (1200 - (a + b) * cap - gap) / 2;
    font(a);
    g.fillText(name, 700, top + a * cap);
    font(b);
    g.fillText(value, 700, top + a * cap + gap + b * cap);
    const t = new THREE.CanvasTexture(c);
    t.anisotropy = 16;
    return t;
  };
  const paint = draw(0);
  paint.colorSpace = THREE.SRGBColorSpace;
  return { paint, relief: draw(5) };
}

/** Builds weights that share one block, one grain texture and one ring. Unit size: scale to fit. */
export function foundry() {
  const geometry = block(), bump = grain();
  const neck = new THREE.CylinderGeometry(0.2, 0.28, 0.14, 48);
  const ring = new THREE.TorusGeometry(0.21, 0.062, 24, 72);
  const tilt = Math.atan(((1 - TOP) * 1) / TALL);

  return (color: string, text?: Lettering): THREE.Group => {
    const group = new THREE.Group();
    const iron = new THREE.MeshPhysicalMaterial({ color, roughness: 0.58, clearcoat: 0.22, clearcoatRoughness: 0.4, bumpMap: bump, bumpScale: 2.2 });
    const add = (g: THREE.BufferGeometry, y: number) => {
      const m = new THREE.Mesh(g, iron);
      m.position.y = y;
      m.castShadow = true;
      group.add(m);
    };
    add(geometry, 0);
    add(neck, TALL / 2 + 0.05);
    add(ring, TALL / 2 + 0.3);
    if (text) {
      const { paint, relief } = lettering(text);
      const face = new THREE.Mesh(
        new THREE.PlaneGeometry(1.5, (1.5 * 12) / 14),
        new THREE.MeshPhysicalMaterial({
          map: paint, transparent: true, roughness: 0.5, clearcoat: 0.25, bumpMap: relief, bumpScale: 5,
          depthWrite: false, polygonOffset: true, polygonOffsetFactor: -4, polygonOffsetUnits: -4,
        }),
      );
      const y = -0.03;
      face.rotation.x = -tilt;
      face.position.set(0, y, 1 - (1 - TOP) * ((y + TALL / 2) / TALL) + 0.004);
      group.add(face);
    }
    return group;
  };
}
