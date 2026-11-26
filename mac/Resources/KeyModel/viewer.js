(() => {
    "use strict";

    const T = window.KPBThree;
    const stage = document.getElementById("stage");
    const send = (message) => window.webkit?.messageHandlers.keyModel?.postMessage(message);
    const variantExtension = "KHR_materials_variants";
    const finishMaterials = [];
    const painted = new Map();
    const keys = new Map();
    const markers = new Map();
    const held = new Set();
    const accent = new T.Color(0x0a84ff);
    const markerPoint = new T.Vector3();
    const picker = new T.Raycaster();
    const pointer = new T.Vector2();
    const swing = new T.Quaternion();
    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
    const cameraDuration = 320;
    const pulseDuration = 115;
    let scene, renderer, camera, orbit, model, rocker, indicator;
    let activeID = null;
    let cameraMove = null;
    let pointerDown = null;
    let boundsCorners = [];
    let framePending = false;

    function setup() {
        renderer = new T.WebGLRenderer({ antialias: true, alpha: true });
        renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
        renderer.outputColorSpace = T.SRGBColorSpace;
        renderer.toneMapping = T.NeutralToneMapping;
        renderer.domElement.setAttribute("aria-label", "拖动旋转，点击选中按键");
        stage.appendChild(renderer.domElement);
        scene = new T.Scene();
        camera = new T.PerspectiveCamera(32, 1, .004, 2);
        camera.position.set(0, .065, .28);
        orbit = new T.OrbitControls(camera, renderer.domElement);
        orbit.enablePan = false;
        orbit.minPolarAngle = .12;
        orbit.maxPolarAngle = Math.PI - .12;
        orbit.rotateSpeed = .72;
        orbit.zoomSpeed = .82;
        orbit.addEventListener("start", () => { cameraMove = null; });
        orbit.addEventListener("change", scheduleFrame);
        scene.add(new T.HemisphereLight(0xffffff, 0xa3a5ad, 1.6));
        addLight(0xffffff, 1.65, -.14, .19, .19);
        addLight(0xf3f6ff, 1.2, .19, .15, -.15);
        addLight(0xffffff, .8, .20, -.15, .08);
        addLight(0xffffff, .42, .0, .015, .18);
        addLight(0xffffff, 1.25, -.06, -.24, -.025);
        indicator = new T.Mesh(
            new T.RingGeometry(.0025, .00325, 36),
            new T.MeshBasicMaterial({ color: accent, transparent: true, opacity: .92, depthWrite: false })
        );
        indicator.visible = false;
        scene.add(indicator);
        new ResizeObserver(resize).observe(stage);
        renderer.domElement.addEventListener("pointerdown", event => {
            if (event.isPrimary && event.button === 0) pointerDown = [event.clientX, event.clientY];
        });
        renderer.domElement.addEventListener("pointerup", pickKey);
        renderer.domElement.addEventListener("pointercancel", () => { pointerDown = null; });
        renderer.domElement.addEventListener("webglcontextlost", event => {
            event.preventDefault();
            send({ type: "error", message: "3D 图形上下文已中断，可切换到简图。" });
        });
        resize();
        scheduleFrame();
    }

    function resize() {
        const w = stage.clientWidth, h = stage.clientHeight;
        if (!renderer || !w || !h) return;
        renderer.setSize(w, h, false);
        camera.aspect = w / h;
        camera.updateProjectionMatrix();
        scheduleFrame();
    }

    function addLight(color, strength, x, y, z) {
        const light = new T.DirectionalLight(color, strength);
        light.position.set(x, y, z);
        scene.add(light);
    }

    async function load(base64, finish) {
        const binary = Uint8Array.from(atob(base64), byte => byte.charCodeAt(0));
        const gltf = await new Promise((resolve, reject) => {
            new T.GLTFLoader().parse(binary.buffer, "", resolve, reject);
        });
        model = gltf.scene;
        await prepareFinishes(gltf.parser);
        setFinish(finish);
        scene.add(model);
        registerKeys();
        const bounds = new T.Box3().setFromObject(model);
        const size = bounds.getSize(new T.Vector3());
        bounds.getCenter(orbit.target);
        for (const x of [bounds.min.x, bounds.max.x]) {
            for (const y of [bounds.min.y, bounds.max.y]) {
                for (const z of [bounds.min.z, bounds.max.z]) {
                    boundsCorners.push(new T.Vector3(x, y, z).sub(orbit.target));
                }
            }
        }
        orbit.minDistance = size.y * .73;
        orbit.maxDistance = size.y * 4;
        setView("front", true);
        return keys.size;
    }

    async function prepareFinishes(parser) {
        const { variants } = parser.json.extensions[variantExtension];
        const pending = [];
        model.traverse(mesh => {
            if (!mesh.isMesh) return;
            const association = parser.associations.get(mesh);
            const primitive = parser.json.meshes[association?.meshes]?.primitives[association.primitives];
            const mappings = primitive?.extensions?.[variantExtension]?.mappings;
            if (!mappings) return;
            pending.push((async () => {
                const original = mesh.material;
                const choices = new Map();
                for (const mapping of mappings) {
                    mesh.material = await parser.getDependency("material", mapping.material);
                    parser.assignFinalMaterial(mesh);
                    for (const index of mapping.variants) choices.set(variants[index].name, mesh.material);
                }
                mesh.material = original;
                finishMaterials.push({ mesh, original, choices });
            })());
        });
        await Promise.all(pending);
    }

    function setFinish(name) {
        clearPaint();
        for (const { mesh, original, choices } of finishMaterials) {
            mesh.material = choices.get(name) ?? original;
        }
        paintSelection();
        scheduleFrame();
    }

    function registerKeys() {
        rocker = model.getObjectByName("KEY_DPAD_ROCKER");
        model.traverse(node => {
            const id = node.userData.wire_id;
            if (!Number.isInteger(id)) return;
            const key = { node, value: 0, target: 0, started: 0, from: 0, pulseUntil: 0 };
            if (node.userData.target === rocker?.name) {
                const [x, y, z] = node.userData.rocker_axis_blender;
                key.axis = new T.Vector3(x, z, -y);
                key.angle = T.MathUtils.degToRad(node.userData.rocker_tilt_degrees) * node.userData.rocker_sign;
                markers.set(id, node);
            } else {
                key.rest = node.position.clone();
                key.travel = new T.Vector3(...node.userData.press_axis_gltf)
                    .multiplyScalar(node.userData.press_travel_mm / 1000);
            }
            keys.set(id, key);
        });
        if (rocker) rocker.userData.restRotation = rocker.quaternion.clone();
    }

    function select(id) {
        if (!model || id === activeID || !keys.has(id)) return;
        clearPaint();
        activeID = id;
        paintSelection();
        const marker = markers.get(id);
        indicator.visible = Boolean(marker);
        if (marker) {
            marker.getWorldPosition(indicator.position);
            indicator.position.z += .00035;
        }
        scheduleFrame();
    }

    function clearPaint() {
        for (const [mesh, original] of painted) {
            mesh.material.dispose();
            mesh.material = original;
        }
        painted.clear();
    }

    function paintSelection() {
        keys.get(activeID)?.node.traverse(mesh => {
            if (!mesh.isMesh || !mesh.userData.selection_surface) return;
            const original = mesh.material;
            const copy = original.clone();
            copy.color.lerp(accent, .42);
            copy.emissive?.lerp(accent, .08);
            painted.set(mesh, original);
            mesh.material = copy;
        });
    }

    function setAccent(hex) {
        accent.set(`#${hex}`);
        indicator.material.color.copy(accent);
        clearPaint();
        paintSelection();
        scheduleFrame();
    }

    function pickKey(event) {
        if (!pointerDown || !model) return;
        const [startX, startY] = pointerDown;
        pointerDown = null;
        if (Math.hypot(event.clientX - startX, event.clientY - startY) > 5) return;
        const rect = renderer.domElement.getBoundingClientRect();
        pointer.set((event.clientX - rect.x) / rect.width * 2 - 1, 1 - (event.clientY - rect.y) / rect.height * 2);
        picker.setFromCamera(pointer, camera);
        const front = picker.intersectObject(model, true)[0];
        if (!front) return;
        for (let node = front.object; node; node = node.parent) {
            let id = node.userData.wire_id;
            if (node.name === "KEY_DPAD_ROCKER") {
                let nearest = Infinity;
                for (const [candidate, marker] of markers) {
                    const length = marker.getWorldPosition(markerPoint).distanceToSquared(front.point);
                    if (length < nearest) { nearest = length; id = candidate; }
                }
            }
            if (keys.has(id)) {
                select(id);
                send({ type: "select", id });
                return;
            }
            if (node === model) return;
        }
    }

    function setView(name, immediate = false) {
        if (!model) return;
        const view = {
            front: [.24, 1.35], rear: [Math.PI - .28, 1.35],
            left: [-1.52, 1.52], right: [1.52, 1.52],
            top: [Math.PI - .23, .64], bottom: [.24, 2.86]
        }[name];
        if (!view) return;
        const [theta, phi] = view;
        const from = new T.Spherical().setFromVector3(camera.position.clone().sub(orbit.target));
        const shortest = T.MathUtils.euclideanModulo(theta - from.theta + Math.PI, 2 * Math.PI) - Math.PI;
        const to = new T.Spherical(1, phi, from.theta + shortest);
        to.radius = fitDistance(to);
        cameraMove = immediate || reducedMotion.matches ? null : { from, to, started: performance.now() };
        if (cameraMove) {
            // A short press should still be visible when its side of the model comes into view.
            const end = cameraMove.started + cameraDuration + pulseDuration;
            for (const key of keys.values()) {
                if (key.pulseUntil > cameraMove.started) key.pulseUntil = Math.max(key.pulseUntil, end);
            }
        } else {
            setCamera(to);
        }
        scheduleFrame();
    }

    function fitDistance(pose) {
        const normal = new T.Vector3().setFromSpherical(pose);
        const horizontal = new T.Vector3().crossVectors(camera.up, normal).normalize();
        const vertical = new T.Vector3().crossVectors(normal, horizontal);
        const halfFov = Math.tan(T.MathUtils.degToRad(camera.fov / 2)) * .88;
        return Math.max(...boundsCorners.map(corner => corner.dot(normal) + Math.max(
            Math.abs(corner.dot(horizontal)) / (halfFov * camera.aspect),
            Math.abs(corner.dot(vertical)) / halfFov
        )));
    }

    function setCamera(pose) {
        camera.position.setFromSpherical(pose).add(orbit.target);
        orbit.update();
    }

    function setHeld(ids) {
        held.clear();
        for (const id of ids) held.add(id);
        scheduleFrame();
    }

    function resetKeys() {
        held.clear();
        for (const key of keys.values()) key.pulseUntil = 0;
        scheduleFrame();
    }

    function pulse(id) {
        const key = keys.get(id);
        if (!key) return;
        const now = performance.now();
        const cameraEnd = cameraMove ? cameraMove.started + cameraDuration : now;
        key.pulseUntil = Math.max(now, cameraEnd) + pulseDuration;
        scheduleFrame();
    }

    function animateKeys(now) {
        let animating = false;
        if (rocker?.userData.restRotation) rocker.quaternion.copy(rocker.userData.restRotation);
        for (const [id, key] of keys) {
            const pulsing = now < key.pulseUntil;
            const target = held.has(id) || pulsing ? 1 : 0;
            if (target !== key.target) {
                key.target = target;
                key.from = key.value;
                key.started = now;
            }
            const t = reducedMotion.matches ? 1 : Math.min(1, (now - key.started) / (target ? 83 : 225));
            key.value = t === 1 ? target : target
                ? 1 + (key.from - 1) * (1 - t) ** 3
                : key.from * Math.exp(-5.6 * t) * Math.cos(9 * t);
            animating ||= pulsing || (t < 1 && key.from !== target);
            if (key.rest) key.node.position.copy(key.rest).addScaledVector(key.travel, key.value);
            else if (rocker && key.angle) rocker.quaternion.multiply(swing.setFromAxisAngle(key.axis, key.angle * key.value));
        }
        return animating;
    }

    function scheduleFrame() {
        if (framePending) return;
        framePending = true;
        requestAnimationFrame(frame);
    }

    function frame(now) {
        framePending = false;
        if (cameraMove) {
            const t = T.MathUtils.clamp((now - cameraMove.started) / cameraDuration, 0, 1);
            const f = t * t * (3 - 2 * t);
            const { from, to } = cameraMove;
            setCamera(new T.Spherical(T.MathUtils.lerp(from.radius, to.radius, f),
                T.MathUtils.lerp(from.phi, to.phi, f), T.MathUtils.lerp(from.theta, to.theta, f)));
            if (t === 1) cameraMove = null;
        }
        const animating = animateKeys(now);
        renderer.render(scene, camera);
        if (cameraMove || animating) scheduleFrame();
    }

    try {
        setup();
        window.kpbViewer = { load, setFinish, select, setView, setHeld, resetKeys, pulse, setAccent };
    } catch (error) {
        send({ type: "error", message: "3D 视图无法启动，可切换到简图。" });
    }
})();
