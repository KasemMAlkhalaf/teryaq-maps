<x-filament-panels::page>
    <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css"
          integrity="sha256-p4NxAoJBhIIN+hmNHrzRCf9tD/miZyoHS5obTRR9BMY=" crossorigin="">
    <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"
            integrity="sha256-20nQCchB9co0qIjJZRGuk2/Z9VM+kNiyxNV1lvTlZBo=" crossorigin=""></script>

    {{-- Inline styles: Filament ships precompiled CSS, so custom utility classes wouldn't exist. --}}
    <style>
        .tq-legend { display: flex; flex-wrap: wrap; align-items: center; gap: 20px; font-size: 14px; margin-bottom: 12px; }
        .tq-legend span.item { display: inline-flex; align-items: center; gap: 6px; }
        .tq-dot { display: inline-block; width: 12px; height: 12px; border-radius: 50%; }
        .tq-updated { margin-inline-start: auto; opacity: .6; }
        .tq-map { width: 100%; height: 70vh; border-radius: 12px; overflow: hidden; z-index: 0;
                  box-shadow: 0 0 0 1px rgba(0,0,0,.08); }
    </style>

    <div wire:ignore x-data="teryaqLiveMap(@js($this->mapData()))">
        <div class="tq-legend">
            <span class="item"><span class="tq-dot" style="background:#16a34a"></span>
                سائق متاح (<span x-text="counts.free"></span>)</span>
            <span class="item"><span class="tq-dot" style="background:#2563eb"></span>
                سائق برحلة (<span x-text="counts.busy"></span>)</span>
            <span class="item"><span class="tq-dot" style="background:#f59e0b"></span>
                طلب بانتظار سائق (<span x-text="counts.requests"></span>)</span>
            <span class="item"><span class="tq-dot" style="background:#fff;border:3px solid #7c3aed;border-radius:4px"></span>
                نقل عام (<span x-text="counts.buses"></span>)</span>
            <span class="tq-updated">آخر تحديث: <span x-text="updated"></span></span>
        </div>

        <div wire:ignore x-ref="map" class="tq-map"></div>
    </div>

    <script>
        function teryaqLiveMap(initial) {
            return {
                map: null,
                layer: null,
                fitted: false,
                counts: { free: 0, busy: 0, requests: 0, buses: 0 },
                updated: '',

                init() {
                    if (this.$refs.map._leaflet_id) return; // already set up
                    this.map = L.map(this.$refs.map).setView([33.5138, 36.2765], 12);
                    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
                        maxZoom: 19,
                        attribution: '© OpenStreetMap',
                    }).addTo(this.map);
                    this.layer = L.layerGroup().addTo(this.map);

                    // The panel lays out after Alpine starts; measure again once it has.
                    new ResizeObserver(() => this.map.invalidateSize()).observe(this.$refs.map);

                    this.render(initial);
                    this.timer = setInterval(async () => this.render(await this.$wire.mapData()), 10000);
                },

                destroy() {
                    clearInterval(this.timer);
                },

                dot(color, size) {
                    return L.divIcon({
                        className: '',
                        iconSize: [size, size],
                        html: `<div style="width:${size}px;height:${size}px;border-radius:50%;background:${color};border:3px solid #fff;box-shadow:0 1px 4px rgba(0,0,0,.4)"></div>`,
                    });
                },

                esc(text) {
                    const div = document.createElement('div');
                    div.textContent = text ?? '';
                    return div.innerHTML;
                },

                render(data) {
                    this.layer.clearLayers();
                    const points = [];

                    for (const d of data.drivers) {
                        const color = d.busy ? '#2563eb' : '#16a34a';
                        L.marker([d.lat, d.lng], { icon: this.dot(color, 20) })
                            .bindPopup(`<b>${this.esc(d.name)}</b><br>${this.esc(d.car)} · ${this.esc(d.plate)}<br>${d.busy ? this.esc(d.ride) : 'متاح'}`)
                            .addTo(this.layer);
                        points.push([d.lat, d.lng]);
                    }
                    for (const r of data.requests) {
                        L.marker([r.lat, r.lng], { icon: this.dot('#f59e0b', 18) })
                            .bindPopup(`<b>طلب #${r.id}</b> · ${this.esc(r.fare)}<br>${this.esc(r.rider)}<br>${this.esc(r.from)} ← ${this.esc(r.to)}<br><small>من ${this.esc(r.waiting)}</small>`)
                            .addTo(this.layer);
                        points.push([r.lat, r.lng]);
                    }

                    for (const b of data.buses ?? []) {
                        // Square, in the line's color, so buses stand apart from taxis.
                        L.marker([b.lat, b.lng], {
                            icon: L.divIcon({
                                className: '',
                                iconSize: [18, 18],
                                html: `<div style="width:18px;height:18px;border-radius:4px;background:#fff;border:4px solid ${this.esc(b.color)};box-shadow:0 1px 4px rgba(0,0,0,.4)"></div>`,
                            }),
                        }).bindPopup(`<b>${this.esc(b.line)}</b><br>${this.esc(b.plate)}`).addTo(this.layer);
                        points.push([b.lat, b.lng]);
                    }

                    this.counts = {
                        free: data.drivers.filter(d => !d.busy).length,
                        busy: data.drivers.filter(d => d.busy).length,
                        requests: data.requests.length,
                        buses: (data.buses ?? []).length,
                    };
                    this.updated = data.updated;

                    // Frame everything once; after that leave the view to the user.
                    if (!this.fitted && points.length) {
                        this.map.fitBounds(points, { padding: [40, 40], maxZoom: 15 });
                        this.fitted = true;
                    }
                },
            };
        }
    </script>
</x-filament-panels::page>
