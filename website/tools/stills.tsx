"use client";
import { useEffect } from "react";
import * as THREE from "three";
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js";
import { TALL } from "@/components/hero/size";
import { foundry } from "@/components/hero/weights";

// Renders the still pictures in /public (weight, iron, floor) from the hero's own models.
// Not part of the site. To use it, copy it to app/studio/page.tsx, open /studio, and save
// the pictures it draws.
function studio(w: number, h: number) {
  const r = new THREE.WebGLRenderer({ alpha: true, antialias: true, preserveDrawingBuffer: true });
  r.setSize(w, h); r.shadowMap.enabled = true; r.shadowMap.type = THREE.VSMShadowMap;
  const s = new THREE.Scene();
  s.environment = new THREE.PMREMGenerator(r).fromScene(new RoomEnvironment(), 0.04).texture;
  s.environmentIntensity = 0.3;
  const key = new THREE.DirectionalLight(0xfff6ea, 2.0);
  key.position.set(-4.2, 6.2, 8); s.add(key);
  return { r, s, key };
}
const flat = Math.atan(0.26 / TALL);

export default function Studio() {
  useEffect(() => {
    (async () => {
      await document.fonts.load('40px "Special Gothic Expanded One"');
      const cast = foundry(), out: Record<string, string> = {};
      const hot = "#d64604", iron = "#1e2730";
      const single = (color: string, text: { name: string; value: string } | undefined, twist: number, size: number) => {
        const { r, s } = studio(size, size);
        const cam = new THREE.PerspectiveCamera(20, 1, 0.1, 50);
        cam.position.set(0, 0.24, 7.6); cam.lookAt(0, 0.24, 0);
        const g = cast(color, text); g.rotation.y = twist; s.add(g);
        r.render(s, cam);
        return r.domElement.toDataURL("image/webp", 0.92);
      };
      out["weight"] = single(hot, { name: "node", value: "612%" }, -0.34, 1000);
      out["iron"] = single(iron, undefined, 0.3, 400);

      // The floor: everything that was dropped.
      const W = 2400, H = 860, { r, s, key } = studio(W, H);
      s.environmentIntensity = 0.34;
      const cam = new THREE.PerspectiveCamera(16, W / H, 0.1, 100);
      cam.position.set(2.1, 1.7, 11.6); cam.lookAt(2.1, 0.92, 0);
      const floor = new THREE.Mesh(new THREE.PlaneGeometry(60, 30), new THREE.ShadowMaterial({ color: 0x14283a, opacity: 0.42 }));
      floor.rotation.x = -Math.PI / 2; floor.receiveShadow = true; s.add(floor);
      key.position.set(-6, 11, 7); key.castShadow = true; key.shadow.mapSize.set(4096, 4096); key.shadow.radius = 9; key.shadow.blurSamples = 25; key.shadow.bias = -0.0005;
      Object.assign(key.shadow.camera, { left: -11, right: 11, top: 6, bottom: -6, near: 0.5, far: 40 });
      const put = (color: string, text: { name: string; value: string } | undefined, size: number, x: number, z: number, pose: "up" | "left" | "right", yaw: number) => {
        const g = cast(color, text); g.scale.setScalar(size);
        const holder = new THREE.Group(); holder.add(g);
        if (pose === "up") g.position.y = (TALL / 2) * size;
        else {
          const turn = (Math.PI / 2 + flat) * (pose === "left" ? 1 : -1);
          g.rotation.z = turn;
          // Rest the side face on the floor: its distance from the centre is the lift.
          g.position.y = 0.87 * Math.cos(flat) * size;
        }
        holder.position.set(x, 0, z); holder.rotation.y = yaw; s.add(holder);
      };
      put(hot, { name: "node", value: "612%" }, 1.0, 2.55, 0, "right", -0.2);
      put(iron, { name: "server", value: "3000" }, 0.46, 0.35, 0.7, "up", 0.42);
      put(iron, { name: "vite", value: "5173" }, 0.4, 4.75, 0.9, "left", 0.25);
      put(iron, undefined, 0.2, 1.15, 1.7, "right", 0.9);
      put(iron, { name: "api", value: "8080" }, 0.33, -0.75, 0.1, "left", -0.35);
      r.render(s, cam);
      out["floor"] = r.domElement.toDataURL("image/webp", 0.9);
      (window as unknown as { stills: unknown }).stills = out;
      for (const k in out) { const i = new Image(); i.src = out[k]; i.style.cssText = "max-width:100%;display:block"; document.body.append(i); }
    })();
  }, []);
  return null;
}
