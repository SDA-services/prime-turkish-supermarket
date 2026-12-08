// One small map interface for the dashboard, two engines:
//   - Google Maps, when the shop has a browser key (GOOGLE_MAPS_BROWSER_KEY on the server)
//   - OpenStreetMap through Leaflet otherwise, so the dashboard works without any key
//
//   const map = await ShopMap.create(element, { center: {lat, lng}, key });
//   map.show([{ id, lat, lng, label, kind: 'store' | 'order' | 'rider' | 'free', title, onClick }]);
//   map.circle(center, km);  map.fit();  map.destroy();
(function () {
  const loaded = {};
  function loadScript(src) {
    if (!loaded[src]) {
      loaded[src] = new Promise((resolve, reject) => {
        const tag = document.createElement('script');
        tag.src = src;
        tag.async = true;
        tag.onload = resolve;
        tag.onerror = () => {
          delete loaded[src];
          reject(new Error('Map could not be loaded'));
        };
        document.head.appendChild(tag);
      });
    }
    return loaded[src];
  }
  function loadCss(href) {
    if (document.querySelector(`link[href="${href}"]`)) return;
    const tag = document.createElement('link');
    tag.rel = 'stylesheet';
    tag.href = href;
    document.head.appendChild(tag);
  }

  const COLORS = { store: '#0B0F0C', order: '#E8590C', rider: null, free: '#FFFFFF' };
  const pinColor = (kind) => COLORS[kind] || getComputedStyle(document.documentElement).getPropertyValue('--brand').trim() || '#0B6B3A';

  // A round label pin as SVG, the same in both engines.
  function pinSvg(kind, label) {
    const fill = pinColor(kind);
    const text = kind === 'free' ? pinColor('rider') : '#fff';
    const stroke = kind === 'free' ? pinColor('rider') : '#fff';
    const safe = String(label || '').slice(0, 3).replace(/[&<>"]/g, '');
    if (kind === 'store') {
      return `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="28" viewBox="0 0 64 28"><rect x="1" y="1" width="62" height="26" rx="13" fill="${fill}" stroke="#fff" stroke-width="2"/><text x="32" y="18.5" text-anchor="middle" font-family="Arial" font-size="13" font-weight="700" fill="#fff" style="fill:#fff">Store</text></svg>`;
    }
    return `<svg xmlns="http://www.w3.org/2000/svg" width="36" height="36" viewBox="0 0 36 36"><circle cx="18" cy="18" r="15" fill="${fill}" stroke="${stroke}" stroke-width="3"/><text x="18" y="22.5" text-anchor="middle" font-family="Arial" font-size="12" font-weight="700" fill="${text}" style="fill:${text}">${safe}</text></svg>`;
  }

  async function google(element, { center, key, zoom }) {
    if (!window.google?.maps?.Map) {
      await new Promise((resolve, reject) => {
        window.__shopMapReady = resolve;
        loadScript(`https://maps.googleapis.com/maps/api/js?key=${encodeURIComponent(key)}&loading=async&callback=__shopMapReady`).catch(reject);
        setTimeout(() => reject(new Error('Google Maps did not answer')), 15000);
      });
    }
    const g = window.google.maps;
    const map = new g.Map(element, { center, zoom: zoom || 13, streetViewControl: false, mapTypeControl: false, fullscreenControl: false, clickableIcons: false });
    let markers = [];
    let ring = null;
    return {
      engine: 'google',
      show(points) {
        markers.forEach((m) => m.setMap(null));
        markers = points.map((p) => {
          const svg = pinSvg(p.kind, p.label);
          const store = p.kind === 'store';
          const marker = new g.Marker({
            map,
            position: { lat: p.lat, lng: p.lng },
            title: p.title || '',
            zIndex: store ? 1 : p.kind === 'order' ? 2 : 3,
            icon: {
              url: `data:image/svg+xml;charset=UTF-8,${encodeURIComponent(svg)}`,
              scaledSize: store ? new g.Size(64, 28) : new g.Size(36, 36),
              anchor: store ? new g.Point(32, 14) : new g.Point(18, 18),
            },
          });
          if (p.onClick) marker.addListener('click', p.onClick);
          return marker;
        });
      },
      circle(c, km) {
        if (ring) ring.setMap(null);
        ring = new g.Circle({ map, center: c, radius: km * 1000, strokeColor: pinColor('rider'), strokeOpacity: 0.5, strokeWeight: 2, fillColor: pinColor('rider'), fillOpacity: 0.05, clickable: false });
      },
      fit() {
        if (!markers.length) return;
        const bounds = new g.LatLngBounds();
        markers.forEach((m) => bounds.extend(m.getPosition()));
        if (markers.length === 1) map.setCenter(markers[0].getPosition());
        else map.fitBounds(bounds, 48);
      },
      destroy() {
        markers.forEach((m) => m.setMap(null));
        if (ring) ring.setMap(null);
      },
    };
  }

  async function leaflet(element, { center, zoom }) {
    loadCss('vendor/leaflet/leaflet.css');
    await loadScript('vendor/leaflet/leaflet.js');
    const L = window.L;
    const map = L.map(element, { zoomControl: true, attributionControl: true }).setView([center.lat, center.lng], zoom || 13);
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
    }).addTo(map);
    let layer = L.layerGroup().addTo(map);
    let ring = null;
    let points = [];
    // The element may get its size only after it is on the page.
    setTimeout(() => map.invalidateSize(), 50);
    return {
      engine: 'osm',
      show(list) {
        points = list;
        layer.clearLayers();
        list.forEach((p) => {
          const store = p.kind === 'store';
          const icon = L.divIcon({ html: pinSvg(p.kind, p.label), className: '', iconSize: store ? [64, 28] : [36, 36], iconAnchor: store ? [32, 14] : [18, 18] });
          const marker = L.marker([p.lat, p.lng], { icon, title: p.title || '', zIndexOffset: store ? 0 : p.kind === 'order' ? 100 : 200 }).addTo(layer);
          if (p.onClick) marker.on('click', p.onClick);
        });
      },
      circle(c, km) {
        if (ring) ring.remove();
        ring = L.circle([c.lat, c.lng], { radius: km * 1000, color: pinColor('rider'), weight: 2, opacity: 0.5, fillOpacity: 0.05, interactive: false }).addTo(map);
      },
      fit() {
        if (!points.length) return;
        if (points.length === 1) map.setView([points[0].lat, points[0].lng], 15);
        else map.fitBounds(points.map((p) => [p.lat, p.lng]), { padding: [40, 40], maxZoom: 15 });
      },
      destroy() {
        map.remove();
        layer = null;
      },
    };
  }

  window.ShopMap = {
    async create(element, options) {
      try {
        if (options.key) return await google(element, options);
      } catch (error) {
        console.warn('Google Maps failed, using OpenStreetMap instead.', error);
        element.innerHTML = '';
      }
      try {
        return await leaflet(element, options);
      } catch (error) {
        element.innerHTML = '<div class="none">The map could not be loaded. Check the internet connection.</div>';
        return { engine: 'none', show() {}, circle() {}, fit() {}, destroy() {} };
      }
    },
  };
})();
