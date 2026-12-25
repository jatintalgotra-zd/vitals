import * as THREE from "three";
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js";
import { REACH } from "./size";
import { foundry, type Lettering } from "./weights";

const FOV = 20;

export type Cast = { id: string; r: number; color: string; text?: Lettering };
/** A weight as it hangs now: the top of its rope at x and y, in px from the top left. */
export type Hung = { id: string; x: number; y: number; z?: number; line: number; r: number; swing: number; twist: number; gone: boolean; color?: THREE.Color };
export type Rod = { x: number; y: number; top: number; half: number; tilt: number };
/** Between two paints. */
export const mix = (a: string, b: string, t: number) => new THREE.Color(a).lerp(new THREE.Color(b), t);

/** Draws the hanging weights. One unit is one CSS pixel at the depth of the ropes, so the
 *  picture lines up with the menu bar, which is ordinary HTML and SVG. */
export class WeightScene {
  private renderer: THREE.WebGLRenderer;
  private scene = new THREE.Scene();
  private camera = new THREE.PerspectiveCamera(FOV, 1, 10, 10000);
  private key = new THREE.DirectionalLight(0xfff6ea, 2.0);
  private wall: THREE.Mesh;
  private weights = new Map<string, { group: THREE.Group; rope: THREE.Mesh; iron: THREE.MeshPhysicalMaterial }>();
  private rods: { bar: THREE.Mesh; rope: THREE.Mesh }[] = [];
  private cast = foundry();
  private rope = new THREE.CylinderGeometry(1, 1, 1, 10);
  private ropeMat = new THREE.MeshStandardMaterial({ color: "#131a20", roughness: 0.8 });
  private w = 1;
  private h = 1;

  constructor(canvas: HTMLCanvasElement) {
    this.renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: "low-power" });
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.VSMShadowMap;
    const env = new THREE.PMREMGenerator(this.renderer);
    this.scene.environment = env.fromScene(new RoomEnvironment(), 0.04).texture;
    this.scene.environmentIntensity = 0.3;
    env.dispose();
    this.key.castShadow = true;
    this.key.shadow.mapSize.set(2048, 2048);
    this.key.shadow.radius = 11;
    this.key.shadow.blurSamples = 20;
    this.key.shadow.bias = -0.0012;     // less than this and the wall shades itself in faint stripes
    this.wall = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.ShadowMaterial({ color: 0x14283a, opacity: 0.3 }));
    this.wall.receiveShadow = true;
    this.scene.add(this.key, this.key.target, this.wall);
  }

  resize(w: number, h: number, wide: boolean) {
    this.w = w; this.h = h;
    this.renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
    this.renderer.setSize(w, h, false);
    const depth = h / 2 / Math.tan((FOV * Math.PI) / 360);
    this.camera.aspect = w / h;
    this.camera.near = depth * 0.4;
    this.camera.far = depth * 2;
    this.camera.position.z = depth;
    this.camera.updateProjectionMatrix();
    const reach = Math.max(w, h);
    // On narrow screens the text sits under the weight, so the light moves round to shorten the shadow.
    if (wide) this.key.position.set(-reach * 0.42, reach * 0.62, reach * 0.8);
    else this.key.position.set(-reach * 0.3, reach * 0.3, reach);
    Object.assign(this.key.shadow.camera, { left: -w * 0.62, right: w * 0.62, top: h * 0.8, bottom: -h * 0.8, near: 1, far: reach * 3 });
    this.key.shadow.camera.updateProjectionMatrix();
    this.wall.scale.set(w * 1.6, h * 1.6, 1);
  }

  setWeights(list: Cast[]) {
    for (const { group, rope } of this.weights.values()) this.scene.remove(group, rope);
    this.weights.clear();
    for (const c of list) {
      const group = this.cast(c.color, c.text);
      group.scale.setScalar(c.r);
      const rope = this.cord();
      this.weights.set(c.id, { group, rope, iron: (group.children[0] as THREE.Mesh).material as THREE.MeshPhysicalMaterial });
      this.scene.add(group, rope);
    }
    this.wall.position.z = -Math.max(...list.map((c) => c.r)) * 1.25;
  }

  private cord() {
    const rope = new THREE.Mesh(this.rope, this.ropeMat);
    rope.castShadow = true;
    return rope;
  }

  /** The bars that carry the weights of one project, each on its own rope. */
  private carry(rods: Rod[]) {
    while (this.rods.length < rods.length) {
      const bar = this.cord(), rope = this.cord();
      this.rods.push({ bar, rope });
      this.scene.add(bar, rope);
    }
    this.rods.forEach(({ bar, rope }, i) => {
      const rod = rods[i];
      bar.visible = rope.visible = !!rod;
      if (!rod) return;
      const x = rod.x - this.w / 2, y = this.h / 2 - rod.y, up = Math.max(rod.y - rod.top, 0.01);
      bar.position.set(x, y, 0);
      bar.rotation.z = Math.PI / 2 - rod.tilt;
      bar.scale.set(3.2, rod.half * 2 + 14, 3.2);
      rope.position.set(x, y + up / 2, 0);
      rope.scale.set(1.3, up, 1.3);
    });
  }

  draw(hung: Hung[], rods: Rod[] = []) {
    this.carry(rods);
    for (const b of hung) {
      const w = this.weights.get(b.id);
      if (!w) continue;
      w.group.visible = w.rope.visible = !b.gone;
      if (b.gone) continue;
      const ax = b.x - this.w / 2, ay = this.h / 2 - b.y, z = b.z ?? 0;
      const reach = b.line + b.r * REACH, sin = Math.sin(b.swing), cos = Math.cos(b.swing);
      w.group.position.set(ax + sin * reach, ay - cos * reach, z);
      w.group.rotation.set(0, b.twist, b.swing);
      if (b.color) w.iron.color.copy(b.color);
      const length = Math.max(b.line + b.r * 0.06, 0.01);
      w.rope.visible = b.line > 0;
      w.rope.scale.set(b.r > 60 ? 1.7 : 1.1, length, b.r > 60 ? 1.7 : 1.1);
      w.rope.position.set(ax + (sin * length) / 2, ay - (cos * length) / 2, z);
      w.rope.rotation.z = b.swing;
    }
    this.renderer.render(this.scene, this.camera);
  }

  dispose() { this.renderer.dispose(); }
}
