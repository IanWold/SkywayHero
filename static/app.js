// SkywayHero's browser glue: toasts, the copy-link button, holding a lunch plan's live updates
// while you type, suggestions under a text box and the map. Everything else is htmx.
// Oat (toasts) and Panzoom (the map) load before this file.
(function () {
    "use strict";

    // internal.flash() kinds to Oat's toast variants
    const TOAST_VARIANTS = { warn: "warning", error: "danger" };

    function toast(message, kind) {
        if (!message || !window.ot) return;
        ot.toast(message, "", { variant: TOAST_VARIANTS[kind] || "info", placement: "bottom-center" });
    }

    // internal.flash() sends HX-Trigger: {"flash": {"message": "...", "kind": "..."}}
    document.body.addEventListener("flash", (event) => toast(event.detail?.message, event.detail?.kind));

    // htmx doesn't swap 4xx and 5xx responses. PostgREST sends its errors as JSON, and the
    // database's message is for developers: it shows only on localhost.
    document.body.addEventListener("htmx:responseError", (event) => {
        let message = "Something went wrong. Try again.";
        if (location.hostname === "localhost") {
            const request = event.detail.xhr;
            message = `Something went wrong (${request.status}).`;
            try {
                message = JSON.parse(request.responseText)?.message || message;
            } catch (_) { /* not JSON */ }
        }
        toast(message, "error");
    });

    document.body.addEventListener("htmx:sendError", () => {
        toast("Network error. Check your connection and try again.", "error");
    });

    document.addEventListener("click", (event) => {
        const button = event.target.closest("[data-copy-path]");
        if (!button) return;
        const url = location.origin + button.getAttribute("data-copy-path");
        navigator.clipboard.writeText(url).then(
            () => toast("Link copied: " + url),
            () => toast(url));
    });

    // A lunch plan refetches itself on each live update (api.lunch). Drop the refetch while you're
    // editing the plan's details or typing in the invite box, which it would wipe, including one
    // that was already on its way when you started.
    document.body.addEventListener("htmx:beforeSwap", (event) => {
        if (event.detail.requestConfig?.elt?.id !== "plan") return;  // only the plan's own refetch
        if (document.querySelector("#plan .plan-edit") || document.getElementById("invitee")?.value) {
            event.detail.shouldSwap = false;
        }
    });

    // Suggestions under a text box, like the usernames to invite to lunch: htmx fills the list
    // (class "suggestions", named by the box's aria-controls) as you type. Picking one fills the
    // box. The down arrow goes into the list, up and down move through it, and Escape closes it.
    function suggestionBox(list) {
        return document.querySelector(`[aria-controls="${list.id}"]`);
    }

    document.addEventListener("click", (event) => {
        const option = event.target.closest(".suggestions [data-fill]");
        if (!option) return;
        const list = option.closest(".suggestions");
        const box = suggestionBox(list);
        box.value = option.dataset.fill;
        list.replaceChildren();
        box.focus();
    });

    document.addEventListener("keydown", (event) => {
        const controls = event.target.getAttribute?.("aria-controls");
        const list = event.target.closest?.(".suggestions") || (controls && document.getElementById(controls));
        if (!list?.classList.contains("suggestions")) return;
        const options = [...list.querySelectorAll("[data-fill]")];
        if (!options.length) return;
        const box = suggestionBox(list);
        const at = options.indexOf(document.activeElement);
        if (event.key === "ArrowDown") options[Math.min(at + 1, options.length - 1)].focus();
        else if (event.key === "ArrowUp" && at >= 0) (at > 0 ? options[at - 1] : box).focus();
        else if (event.key === "Escape") { list.replaceChildren(); box.focus(); }
        else return;
        event.preventDefault();
    });

    // The map fills the window and pans and zooms like a street map. The top bar and a panel down
    // the left can cover part of it, so it keeps to the visible area: it pans until the edge of the
    // drawing reaches the middle of that area, and starts with what the page is about in view.
    const SAVED_VIEW_KEY = "map-view";  // sessionStorage: where this tab last left a map
    const MAX_PIXELS_PER_UNIT = 7;
    const LABEL_LAYOUT_DELAY_MS = 100;

    function setUpMap(wrapper) {
        const view = wrapper.querySelector(".map-view");
        const svg = view?.querySelector("svg.map");
        if (!svg || !window.Panzoom || !view.clientWidth) return;  // no map, or hidden behind a panel on a phone
        const viewBox = svg.viewBox.baseVal;
        const layoutLabels = createLabelLayout(svg);

        function wholeMapPixelsPerUnit() {
            return Math.min(view.clientWidth / viewBox.width, view.clientHeight / viewBox.height);
        }

        function maxScale() {
            return Math.max(4, MAX_PIXELS_PER_UNIT / wholeMapPixelsPerUnit());
        }

        function visibleArea() {
            const mapBox = view.getBoundingClientRect();
            const area = { left: mapBox.left, top: mapBox.top, right: mapBox.right, bottom: mapBox.bottom };
            const topBar = document.querySelector("[data-topnav]");
            if (topBar) area.top = Math.max(area.top, topBar.getBoundingClientRect().bottom);
            const panel = document.querySelector("main.panel");
            if (panel) {
                const panelBox = panel.getBoundingClientRect();
                const coversLeftSide = panelBox.width && panelBox.right < mapBox.right && panelBox.left < mapBox.left + mapBox.width / 2
                    && panelBox.top < area.bottom && panelBox.bottom > area.top;
                if (coversLeftSide) area.left = Math.max(area.left, panelBox.right);
            }
            return area;
        }

        function visibleCenterFromMapCenter() {
            const mapBox = view.getBoundingClientRect(), area = visibleArea();
            return { x: (area.left + area.right - mapBox.left - mapBox.right) / 2, y: (area.top + area.bottom - mapBox.top - mapBox.bottom) / 2 };
        }

        // Panzoom draws the map at scale(s) translate(x, y) about its middle, so a point d from the
        // middle is drawn at s * (d + x).
        function clampPan(scale, x, y) {
            const center = visibleCenterFromMapCenter(), pixelsPerUnit = wholeMapPixelsPerUnit();
            const halfWidth = viewBox.width * pixelsPerUnit / 2, halfHeight = viewBox.height * pixelsPerUnit / 2;
            return {
                x: clamp(x, center.x / scale - halfWidth, center.x / scale + halfWidth),
                y: clamp(y, center.y / scale - halfHeight, center.y / scale + halfHeight),
            };
        }

        // site.css draws markers and labels at a constant size on screen using --z.
        let shownPixelsPerUnit = 0, labelLayoutTimer = 0;
        function showZoom(scale, layOutLabelsNow) {
            const pixelsPerUnit = wholeMapPixelsPerUnit() * scale;
            if (pixelsPerUnit === shownPixelsPerUnit && !layOutLabelsNow) return;
            shownPixelsPerUnit = pixelsPerUnit;
            svg.style.setProperty("--z", pixelsPerUnit);
            svg.style.setProperty("--dot", markerScale(pixelsPerUnit));
            clearTimeout(labelLayoutTimer);
            if (layOutLabelsNow) layoutLabels(pixelsPerUnit);
            else labelLayoutTimer = setTimeout(() => layoutLabels(pixelsPerUnit), LABEL_LAYOUT_DELAY_MS);
        }
        showZoom(1, true);

        let panzoom = null;  // assigned after Panzoom returns, but it calls setTransform before that
        panzoom = Panzoom(svg, {
            minScale: 1, maxScale: maxScale(), step: 0.5, cursor: "grab", touchAction: "none", pinchAndPan: true,
            setTransform(element, { scale, x, y }) {
                const pan = clampPan(scale, x, y);
                element.style.transform = `scale(${scale}) translate(${pan.x}px, ${pan.y}px)`;
                showZoom(scale);
                if (!panzoom || (pan.x === x && pan.y === y)) return;
                // Tell Panzoom where the map ended up, unless a newer move is already on its way.
                const current = panzoom.getPan();
                if (current.x === x && current.y === y && panzoom.getScale() === scale) {
                    panzoom.pan(pan.x, pan.y, { animate: false, silent: true, force: true });
                }
            },
        });

        view.addEventListener("wheel", panzoom.zoomWithWheel, { passive: false });
        addEventListener("resize", () => {
            if (!view.clientWidth) return;
            panzoom.setOptions({ maxScale: maxScale() });
            showZoom(panzoom.getScale());
        });
        handlePresses(view);
        showZoomButtons(panzoom);

        // The pan is saved in map units, so it still fits if the window changes size.
        addEventListener("pagehide", () => {
            if (!view.clientWidth) return;
            const pan = panzoom.getPan(), pixelsPerUnit = wholeMapPixelsPerUnit();
            try {
                sessionStorage.setItem(SAVED_VIEW_KEY, JSON.stringify({ scale: panzoom.getScale(), x: pan.x / pixelsPerUnit, y: pan.y / pixelsPerUnit }));
            } catch (_) { /* no storage: every page starts fresh */ }
        });

        // Where this tab last left a map, if that shows everything the page picks out (its building,
        // or a route's start and stops). Otherwise twice the whole-map size on a narrow screen (less,
        // if a route needs it to fit) and the whole map on a wide one, centred on what the page picks
        // out, else your building, else the middle. A wide map only moves if that would be out of sight.
        function startingView() {
            const mapBox = view.getBoundingClientRect(), area = visibleArea();
            const mapCenter = { x: mapBox.left + mapBox.width / 2, y: mapBox.top + mapBox.height / 2 };

            // Where some markers are from the middle of the map, and how far apart, at scale 1.
            function spreadOf(selector) {
                const centers = Array.from(svg.querySelectorAll(`${selector} :is(circle, polygon)`), (marker) => {
                    const box = marker.getBoundingClientRect();
                    return { x: (box.left + box.right) / 2, y: (box.top + box.bottom) / 2 };
                });
                if (!centers.length) return null;
                const left = Math.min(...centers.map((center) => center.x)), right = Math.max(...centers.map((center) => center.x));
                const top = Math.min(...centers.map((center) => center.y)), bottom = Math.max(...centers.map((center) => center.y));
                return { x: (left + right) / 2 - mapCenter.x, y: (top + bottom) / 2 - mapCenter.y, halfWidth: (right - left) / 2, halfHeight: (bottom - top) / 2 };
            }

            // Markers stay the same size on screen, so 16px around each one's middle is enough.
            function shows(candidate, spread) {
                const x = mapCenter.x + candidate.scale * (spread.x + candidate.x);
                const y = mapCenter.y + candidate.scale * (spread.y + candidate.y);
                const halfWidth = candidate.scale * spread.halfWidth + 16, halfHeight = candidate.scale * spread.halfHeight + 16;
                return x - halfWidth >= area.left && x + halfWidth <= area.right && y - halfHeight >= area.top && y + halfHeight <= area.bottom;
            }

            const picked = spreadOf(".bldg:is(.focus, .on)");
            const saved = savedView();
            if (saved) {
                const scale = clamp(saved.scale, 1, maxScale()), pixelsPerUnit = wholeMapPixelsPerUnit();
                const candidate = { scale, ...clampPan(scale, saved.x * pixelsPerUnit, saved.y * pixelsPerUnit) };
                if (!picked || shows(candidate, picked)) return candidate;
            }

            const target = picked || spreadOf(".bldg.home") || { x: 0, y: 0, halfWidth: 0, halfHeight: 0 };
            const visibleWidth = area.right - area.left, visibleHeight = area.bottom - area.top;
            let scale = visibleWidth < 640 ? 2 : 1;
            if (target.halfWidth || target.halfHeight) {
                scale = Math.max(1, Math.min(scale, 0.8 * visibleWidth / (2 * target.halfWidth), 0.8 * visibleHeight / (2 * target.halfHeight)));
            }
            const unmoved = { scale, x: 0, y: 0 };
            if (scale === 1 && shows(unmoved, target)) return unmoved;
            const center = visibleCenterFromMapCenter();
            return { scale, ...clampPan(scale, center.x / scale - target.x, center.y / scale - target.y) };
        }

        // Panzoom moves the map back to where it started on a timer, so this waits a turn.
        setTimeout(() => {
            const start = startingView();
            panzoom.zoom(start.scale, { animate: false });
            panzoom.pan(start.x, start.y, { animate: false });
            showZoom(start.scale, true);
        });
    }

    function savedView() {
        try {
            const saved = JSON.parse(sessionStorage.getItem(SAVED_VIEW_KEY));
            if (saved && isFinite(saved.scale) && isFinite(saved.x) && isFinite(saved.y)) return saved;
        } catch (_) { /* no storage, or not ours */ }
        return null;
    }

    // A drag that ends on a building isn't a click on it. Panzoom keeps a press on the map from
    // taking the focus, so this takes it from the search box instead (closing Discover).
    function handlePresses(view) {
        let pressedAt = null, dragged = false;
        view.addEventListener("pointerdown", (event) => {
            const focused = document.activeElement;
            if (focused && focused !== document.body && !view.contains(focused)) focused.blur();
            pressedAt = { x: event.clientX, y: event.clientY };
            dragged = false;
        }, true);
        view.addEventListener("pointermove", (event) => {
            if (pressedAt && Math.abs(event.clientX - pressedAt.x) + Math.abs(event.clientY - pressedAt.y) > 6) dragged = true;
        }, true);
        view.addEventListener("pointerup", () => { pressedAt = null; }, true);
        view.addEventListener("click", (event) => {
            if (dragged) { event.preventDefault(); event.stopPropagation(); }
        }, true);
    }

    function showZoomButtons(panzoom) {
        for (const button of document.querySelectorAll("[data-map-zoom]")) {
            button.addEventListener("click", () => {
                if (button.getAttribute("data-map-zoom") === "in") panzoom.zoomIn();
                else panzoom.zoomOut();
            });
        }
        const buttons = document.querySelector(".map-zoom");
        if (buttons) buttons.hidden = false;
    }

    // Zoomed far out, as on a phone showing the whole map, markers shrink with the map so they
    // don't all run together.
    const FULL_SIZE_MARKERS_FROM = 1.4;  // screen pixels per map unit

    function markerScale(pixelsPerUnit) {
        return Math.min(1, pixelsPerUnit / FULL_SIZE_MARKERS_FROM);
    }

    // Labels are shown only where they fit at the current zoom. Building labels go first, most
    // important building first, each clear of the other markers and labels. Then the longest
    // streets first get labels along them, one per stretch, as near its middle as fits, clear of
    // the markers, labels, skyways and other streets. Everything is measured in screen pixels
    // across the whole drawing, so panning changes nothing; only zooming does.
    const SVG_NS = "http://www.w3.org/2000/svg";
    const STREET_LABEL_STRETCH = 300;
    const SAME_STREET_LABEL_DISTANCE = 200;
    const STREET_LABEL_NUDGE = 6;
    const STREET_LABEL_HALF_HEIGHT = 4.5;
    const ON_STREET_TOLERANCE = 1.5;
    // A street label keeps this far, plus its half height, from other streets' and skyways' centre lines.
    const STREET_CLEARANCE = 2.5;
    const SKYWAY_CLEARANCE = 1;

    // Labels are measured in the page's font. Measuring them starts loading it if it isn't in yet
    // (the first visit), and then they're measured and laid out again once it is.
    function createLabelLayout(svg) {
        const viewBox = svg.viewBox.baseVal;
        const skyways = Array.from(svg.querySelectorAll("line.sky"), lineSegment);
        const streetLabels = svg.querySelector(".streets")?.appendChild(document.createElementNS(SVG_NS, "g"));
        let buildings = [], streets = [], lastPixelsPerUnit = 0;

        function measure() {
            for (const label of svg.querySelectorAll(".mk > text.off")) label.classList.remove("off");  // hidden, it measures as nothing
            buildings = measureBuildings(svg);
            streets = streetLabels ? measureStreets(svg, streetLabels) : [];
        }

        function layoutLabels(pixelsPerUnit) {
            lastPixelsPerUnit = pixelsPerUnit;
            const drawing = { width: viewBox.width * pixelsPerUnit, height: viewBox.height * pixelsPerUnit };
            const grid = new CollisionGrid(64);
            placeBuildingLabels(buildings, grid, pixelsPerUnit, drawing);
            if (!streetLabels) return;
            const placed = placeStreetLabels(streets, skyways, grid, pixelsPerUnit, drawing);
            streetLabels.replaceChildren(...placed.map((label) => streetLabelElement(label, pixelsPerUnit)));
        }

        measure();
        if (document.fonts?.status === "loading") {
            document.fonts.ready.then(() => {
                measure();
                if (lastPixelsPerUnit) layoutLabels(lastPixelsPerUnit);
            });
        }
        return layoutLabels;
    }

    // Positions are in map units; markers and labels are drawn in screen pixels around them. The SQL
    // draws the most important buildings last.
    function measureBuildings(svg) {
        return Array.from(svg.querySelectorAll(".bldg"), (group) => {
            const position = group.transform.baseVal.consolidate().matrix;
            const marker = group.querySelector(".mk > :is(circle, polygon)");
            const label = group.querySelector(".mk > text");
            const markerBox = marker.getBBox(), labelBox = label.getBBox();
            const strokeWidth = parseFloat(getComputedStyle(marker).strokeWidth) || 0;
            return {
                x: position.e,
                y: position.f,
                markerRadius: Math.max(markerBox.width, markerBox.height) / 2 + strokeWidth / 2,
                label,
                labelOffsetX: labelBox.x + labelBox.width / 2,
                labelOffsetY: labelBox.y + labelBox.height / 2,
                labelHalfWidth: labelBox.width / 2,
                labelHalfHeight: labelBox.height / 2,
            };
        }).reverse();
    }

    // Longest first. The labels are measured together so the browser lays out text only once.
    function measureStreets(svg, labelGroup) {
        const streets = Array.from(svg.querySelectorAll(".streets > [data-name]"), (group) => {
            const segments = Array.from(group.querySelectorAll("line"), lineSegment);
            const length = segments.reduce((total, segment) => total + segmentLength(segment), 0);
            return { name: group.getAttribute("data-name"), segments, length };
        });
        const texts = streets.map((street) => labelGroup.appendChild(textElement(street.name)));
        streets.forEach((street, index) => { street.labelHalfLength = texts[index].getComputedTextLength() / 2; });
        labelGroup.replaceChildren();
        return streets.sort((a, b) => b.length - a.length);
    }

    function placeBuildingLabels(buildings, grid, pixelsPerUnit, drawing) {
        const markerSize = markerScale(pixelsPerUnit);
        for (const building of buildings) {
            const x = building.x * pixelsPerUnit, y = building.y * pixelsPerUnit;
            grid.add({ x1: x, y1: y, x2: x, y2: y, radius: building.markerRadius * markerSize, kind: "marker", building });
        }
        for (const building of buildings) {
            const centerX = building.x * pixelsPerUnit + building.labelOffsetX;
            const centerY = building.y * pixelsPerUnit + building.labelOffsetY;
            const halfLength = Math.max(0, building.labelHalfWidth - building.labelHalfHeight);
            const label = { x1: centerX - halfLength, y1: centerY, x2: centerX + halfLength, y2: centerY, radius: building.labelHalfHeight, kind: "label" };
            const fits = isInside(label, drawing)
                && !grid.collides(label, (other) => other.kind === "label" || (other.kind === "marker" && other.building !== building));
            if (fits) grid.add(label);
            building.label.classList.toggle("off", !fits);
        }
    }

    function placeStreetLabels(streets, skyways, grid, pixelsPerUnit, drawing) {
        for (const skyway of skyways) {
            grid.add({ ...scaleSegment(skyway, pixelsPerUnit), radius: SKYWAY_CLEARANCE, kind: "skyway" });
        }
        for (const street of streets) {
            street.scaledSegments = street.segments.map((segment) => scaleSegment(segment, pixelsPerUnit));
            for (const segment of street.scaledSegments) grid.add({ ...segment, radius: STREET_CLEARANCE, kind: "street", street });
        }

        const placed = [];
        for (const street of streets) {
            const placedOnStreet = [];
            const fits = (label) => isInside(label, drawing)
                && placedOnStreet.every((other) => Math.hypot(other.centerX - label.centerX, other.centerY - label.centerY) >= SAME_STREET_LABEL_DISTANCE)
                && (label.withinSegment || liesAlong(label, street.scaledSegments))
                && !grid.collides(label, (other) => other.kind !== "street" || other.street !== street);
            for (const segment of street.scaledSegments) {
                for (const candidates of streetLabelCandidates(street, segment)) {
                    const label = candidates.find(fits);
                    if (!label) continue;
                    grid.add(label);
                    placedOnStreet.push(label);
                    placed.push(label);
                }
            }
        }
        return placed;
    }

    // For each stretch of the segment, the places to try a label, best first: the middle of the
    // stretch, then a nudge either side, two nudges, and so on out to a quarter of the stretch.
    function streetLabelCandidates(street, segment) {
        const length = segmentLength(segment);
        if (!length) return [];
        const direction = { x: (segment.x2 - segment.x1) / length, y: (segment.y2 - segment.y1) / length };
        const stretchCount = Math.max(1, Math.round(length / STREET_LABEL_STRETCH));
        const stretchLength = length / stretchCount;
        const offsets = [0];
        for (let offset = STREET_LABEL_NUDGE; offset <= stretchLength / 4; offset += STREET_LABEL_NUDGE) offsets.push(offset, -offset);
        const halfLength = street.labelHalfLength;

        return Array.from({ length: stretchCount }, (_, stretch) => offsets.map((offset) => {
            const distance = (stretch + 0.5) * stretchLength + offset;
            const centerX = segment.x1 + direction.x * distance, centerY = segment.y1 + direction.y * distance;
            return {
                x1: centerX - direction.x * halfLength, y1: centerY - direction.y * halfLength,
                x2: centerX + direction.x * halfLength, y2: centerY + direction.y * halfLength,
                radius: STREET_LABEL_HALF_HEIGHT, kind: "label",
                text: street.name, centerX, centerY, direction,
                withinSegment: distance >= halfLength && distance <= length - halfLength,
            };
        }));
    }

    // A label can run on from one segment of its street to the next, so this checks that its ends
    // and quarter points are all on the street.
    function liesAlong(label, segments) {
        for (let quarter = 0; quarter <= 4; quarter++) {
            const x = label.x1 + (label.x2 - label.x1) * quarter / 4, y = label.y1 + (label.y2 - label.y1) * quarter / 4;
            if (!segments.some((segment) => distanceToSegment(x, y, segment) < ON_STREET_TOLERANCE)) return false;
        }
        return true;
    }

    // Placed in map units and turned to read left to right; site.css scales the text to screen pixels.
    function streetLabelElement(label, pixelsPerUnit) {
        let angle = Math.atan2(label.direction.y, label.direction.x) * 180 / Math.PI;
        if (angle > 90) angle -= 180;
        else if (angle <= -90) angle += 180;
        const x = (label.centerX / pixelsPerUnit).toFixed(1), y = (label.centerY / pixelsPerUnit).toFixed(1);
        const group = document.createElementNS(SVG_NS, "g");
        group.setAttribute("transform", `translate(${x} ${y}) rotate(${angle.toFixed(1)})`);
        const text = group.appendChild(textElement(label.text));
        text.setAttribute("dy", ".35em");
        return group;
    }

    function textElement(text) {
        const element = document.createElementNS(SVG_NS, "text");
        element.textContent = text;
        return element;
    }

    function isInside(shape, drawing) {
        return Math.min(shape.x1, shape.x2) - shape.radius >= 0 && Math.max(shape.x1, shape.x2) + shape.radius <= drawing.width
            && Math.min(shape.y1, shape.y2) - shape.radius >= 0 && Math.max(shape.y1, shape.y2) + shape.radius <= drawing.height;
    }

    // A shape is a segment with a radius around it: a marker is a segment of no length, a label
    // the segment through its middle. Each shape is filed under the grid cells it reaches, so a
    // check only looks at shapes nearby.
    class CollisionGrid {
        constructor(cellSize) {
            this.cellSize = cellSize;
            this.cells = new Map();
            this.largestRadius = 0;
        }

        add(shape) {
            this.largestRadius = Math.max(this.largestRadius, shape.radius);
            // In cell-sized pieces, so a long street isn't filed under every cell of its bounding box.
            const pieces = Math.max(1, Math.ceil(segmentLength(shape) / this.cellSize));
            for (let piece = 0; piece < pieces; piece++) {
                for (const key of this.cellKeys(partOfSegment(shape, piece / pieces, (piece + 1) / pieces), shape.radius)) {
                    const shapes = this.cells.get(key);
                    if (shapes) shapes.push(shape);
                    else this.cells.set(key, [shape]);
                }
            }
        }

        collides(shape, mustAvoid) {
            const checked = new Set();
            for (const key of this.cellKeys(shape, shape.radius + this.largestRadius)) {
                for (const other of this.cells.get(key) || []) {
                    if (checked.has(other)) continue;
                    checked.add(other);
                    if (mustAvoid(other) && distanceBetweenSegments(shape, other) < shape.radius + other.radius) return true;
                }
            }
            return false;
        }

        cellKeys(segment, margin) {
            const firstCell = (value) => Math.floor((value - margin) / this.cellSize);
            const lastCell = (value) => Math.floor((value + margin) / this.cellSize);
            const keys = [];
            for (let column = firstCell(Math.min(segment.x1, segment.x2)); column <= lastCell(Math.max(segment.x1, segment.x2)); column++) {
                for (let row = firstCell(Math.min(segment.y1, segment.y2)); row <= lastCell(Math.max(segment.y1, segment.y2)); row++) {
                    keys.push(column * 65536 + row);
                }
            }
            return keys;
        }
    }

    function clamp(value, min, max) {
        return Math.max(min, Math.min(max, value));
    }

    function lineSegment(line) {
        return { x1: line.x1.baseVal.value, y1: line.y1.baseVal.value, x2: line.x2.baseVal.value, y2: line.y2.baseVal.value };
    }

    function scaleSegment(segment, factor) {
        return { x1: segment.x1 * factor, y1: segment.y1 * factor, x2: segment.x2 * factor, y2: segment.y2 * factor };
    }

    function partOfSegment(segment, fromFraction, toFraction) {
        const deltaX = segment.x2 - segment.x1, deltaY = segment.y2 - segment.y1;
        return {
            x1: segment.x1 + deltaX * fromFraction, y1: segment.y1 + deltaY * fromFraction,
            x2: segment.x1 + deltaX * toFraction, y2: segment.y1 + deltaY * toFraction,
        };
    }

    function segmentLength(segment) {
        return Math.hypot(segment.x2 - segment.x1, segment.y2 - segment.y1);
    }

    function distanceToSegment(x, y, segment) {
        const deltaX = segment.x2 - segment.x1, deltaY = segment.y2 - segment.y1;
        const lengthSquared = deltaX * deltaX + deltaY * deltaY;
        const fraction = lengthSquared ? clamp(((x - segment.x1) * deltaX + (y - segment.y1) * deltaY) / lengthSquared, 0, 1) : 0;
        return Math.hypot(x - segment.x1 - fraction * deltaX, y - segment.y1 - fraction * deltaY);
    }

    function distanceBetweenSegments(a, b) {
        if (segmentsCross(a, b)) return 0;
        return Math.min(distanceToSegment(a.x1, a.y1, b), distanceToSegment(a.x2, a.y2, b),
            distanceToSegment(b.x1, b.y1, a), distanceToSegment(b.x2, b.y2, a));
    }

    function segmentsCross(a, b) {
        return sideOf(b, a.x1, a.y1) * sideOf(b, a.x2, a.y2) < 0 && sideOf(a, b.x1, b.y1) * sideOf(a, b.x2, b.y2) < 0;
    }

    // Positive on one side of the segment's line, negative on the other.
    function sideOf(segment, x, y) {
        return (segment.x2 - segment.x1) * (y - segment.y1) - (segment.y2 - segment.y1) * (x - segment.x1);
    }

    document.querySelectorAll(".map-full .mapwrap").forEach(setUpMap);
})();
