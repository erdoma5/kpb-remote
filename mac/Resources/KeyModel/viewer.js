(() => {
    "use strict";

    const T = window.KPBThree;
    const stage = document.getElementById("stage");
    const send = (message) => window.webkit?.messageHandlers.keyModel?.postMessage(message);
    const keys = new Map();
    const markers = new Map();
    const held = new Set();
    const accent = new T.Color(0x248d80);
    const markerPoint = new T.Vector3();
    const picker = new T.Raycaster();
    const pointer = new T.Vector2();
    const swing = new T.Quaternion();
    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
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
        renderer.toneMapping = T.ACESFilmicToneMapping;
        renderer.toneMappingExposure = 1.04;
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
        scene.add(new T.HemisphereLight(0xffffff, 0x8e887a, 1.82));
        addLight(0xfff4e3, 2.02, -.14, .19, .19);
        addLight(0xe7f1ff, 1.2, .19, .15, -.15);
        addLight(0xffffff, .75, .14, .15, .16);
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

    function load(base64) {
        return new Promise((resolve, reject) => {
            const binary = Uint8Array.from(atob(base64), byte => byte.charCodeAt(0));
            new T.GLTFLoader().parse(binary.buffer, "", ({ scene: root }) => {
                model = root;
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
                resolve(keys.size);
            }, reject);
        });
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
                key.paint = [];
                node.traverse(mesh => {
                    if (!mesh.isMesh) return;
                    const clone = material => {
                        const copy = material.clone();
                        if (copy.color) key.paint.push({ copy, color: copy.color.clone(), emission: copy.emissive?.clone() });
                        return copy;
                    };
                    mesh.material = Array.isArray(mesh.material) ? mesh.material.map(clone) : clone(mesh.material);
                });
            }
            keys.set(id, key);
        });
        if (rocker) rocker.userData.restRotation = rocker.quaternion.clone();
    }

    function select(id) {
        if (!model || id === activeID || !keys.has(id)) return;
        paint(keys.get(activeID), false);
        activeID = id;
        paint(keys.get(id), true);
        const marker = markers.get(id);
        indicator.visible = Boolean(marker);
        if (marker) {
            marker.getWorldPosition(indicator.position);
            indicator.position.z += .00035;
        }
        scheduleFrame();
    }

    function paint(key, selected) {
        for (const { copy, color, emission } of key?.paint || []) {
            copy.color.copy(color);
            if (selected) copy.color.lerp(accent, .52);
            if (emission) {
                copy.emissive.copy(emission);
                if (selected) copy.emissive.lerp(accent, .10);
            }
        }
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
        const theta = { front: .24, rear: Math.PI - .28, left: -Math.PI / 2, right: Math.PI / 2 }[name];
        if (theta === undefined) return;
        const from = new T.Spherical().setFromVector3(camera.position.clone().sub(orbit.target));
        const shortest = T.MathUtils.euclideanModulo(theta - from.theta + Math.PI, 2 * Math.PI) - Math.PI;
        const to = new T.Spherical(1, name === "left" || name === "right" ? 1.49 : 1.35, from.theta + shortest);
        to.radius = fitDistance(to);
        cameraMove = immediate || reducedMotion.matches ? null : { from, to, started: performance.now() };
        if (!cameraMove) setCamera(to);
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

    function pulse(id) {
        const key = keys.get(id);
        if (!key) return;
        key.pulseUntil = performance.now() + 115;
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
            const t = Math.min(1, (now - cameraMove.started) / 320);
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
        window.kpbViewer = { load, select, setView, setHeld, pulse };
    } catch (error) {
        send({ type: "error", message: "3D 视图无法启动，可切换到简图。" });
    }
})();
