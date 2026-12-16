// A procedural studio: large softboxes and restrained colored strips rendered
// into a prefiltered environment map for reflections on steel and rubber.
import * as THREE from "three"

export function studio(renderer: THREE.WebGLRenderer) {
  const scene = new THREE.Scene()
  scene.background = new THREE.Color("#05080b")
  const geometry = new THREE.PlaneGeometry(1, 1)
  const box = (w: number, h: number, color: string, power: number, at: [number, number, number]) => {
    const material = new THREE.MeshBasicMaterial({ color: new THREE.Color(color).multiplyScalar(power), side: THREE.DoubleSide })
    const mesh = new THREE.Mesh(geometry, material)
    mesh.scale.set(w, h, 1)
    mesh.position.set(...at)
    mesh.lookAt(0, 0, 0)
    scene.add(mesh)
  }
  // Broad overhead key, slightly in front.
  box(5, 3, "#ffffff", 5.5, [0.4, 3.0, 1.4])
  // Large panel behind the camera so steel facing the viewer reads bright.
  box(4.5, 3.2, "#eef3f7", 2.6, [1.7, 1.1, 2.9])
  // Tall strips that draw long highlights down the cylinders.
  box(0.5, 4, "#ffffff", 3.6, [1.2, 0.4, 3.2])
  // Mirror reflections on the bar sample directions behind it along the
  // axis, so these strips sit back-left to light the sleeve from any view.
  box(0.5, 3.4, "#f4f8fb", 2.1, [-2.2, 0.7, 2.0])
  box(0.5, 3.4, "#eef4f9", 1.4, [-2.6, 0.5, 0.9])
  box(0.4, 3.4, "#dbe9f6", 3.2, [-2.8, 0.9, -1.8])
  // Restrained brand color: a thin low mint strip and a distant blue panel.
  box(2.4, 0.12, "#5bf0be", 1.4, [1.9, -1.0, 2.1])
  box(2.2, 1.2, "#64c9ff", 0.6, [0.3, 1.2, -3.2])
  // Broad dim panel the plate faces mirror, giving them a soft falloff.
  box(4.5, 3, "#d4dde4", 0.9, [1.7, 1.4, -2.6])
  // Soft graded surroundings so reflections are never pure black.
  box(9, 9, "#20272e", 0.9, [0, -3.4, 0.4])
  box(9, 5, "#151b21", 1, [0, 0.5, -4])
  box(9, 5, "#151b21", 1, [-4, 0.5, 0])
  const pmrem = new THREE.PMREMGenerator(renderer)
  const target = pmrem.fromScene(scene, 0.03)
  pmrem.dispose()
  geometry.dispose()
  scene.traverse(o => { if (o instanceof THREE.Mesh) (o.material as THREE.Material).dispose() })
  return target
}
