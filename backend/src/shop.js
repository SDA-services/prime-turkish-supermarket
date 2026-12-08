// The shop this server belongs to. One server runs one shop (white label):
// name, currency, time zone, delivery area and order numbers come from the
// shop's settings file shops/<id>/shop.json, handed in as SHOP_CONFIG.
// Without SHOP_CONFIG the demo shop is used.
import DEMO_SHOP from '../../shops/demo/shop.json' with { type: 'json' };

let cache = { raw: undefined, shop: DEMO_SHOP };

export function shopOf(env) {
  const raw = env.SHOP_CONFIG;
  if (raw === cache.raw) return cache.shop;
  let shop = DEMO_SHOP;
  if (raw) {
    try {
      shop = typeof raw === 'string' ? JSON.parse(raw) : raw;
    } catch {
      console.error('SHOP_CONFIG is not valid JSON; using the demo shop.');
    }
  }
  cache = { raw, shop };
  return shop;
}

/** "AED 12.50" from an amount in the smallest unit (fils, cents). */
export function money(shop, amount) {
  const decimals = shop.currency?.decimals ?? 2;
  return `${shop.currency?.code || 'AED'} ${(amount / 10 ** decimals).toFixed(decimals)}`;
}

/** Midnight of today in the shop's time zone, as a UTC time stamp. */
export function dayStart(shop, daysBack = 0) {
  const offset = (shop.utcOffsetHours ?? 4) * 3_600_000;
  return new Date(Math.floor((Date.now() + offset) / 86_400_000) * 86_400_000 - offset - daysBack * 86_400_000).toISOString();
}

/** SQLite modifier that turns a UTC time into shop time, e.g. "+4 hours". */
export function localModifier(shop) {
  const minutes = Math.round((shop.utcOffsetHours ?? 4) * 60);
  return `${minutes >= 0 ? '+' : '-'}${Math.abs(minutes)} minutes`;
}

/** Straight-line distance in km between two points. */
export function distanceKm(a, b) {
  const rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad;
  const dLng = (b.lng - a.lng) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLng / 2) ** 2;
  return 12_742 * Math.asin(Math.sqrt(h));
}

/** What every app and the dashboard may know about the shop. No secrets in here. */
export function publicShop(shop, env, store) {
  return {
    id: shop.id,
    name: store?.name || shop.name,
    shortName: shop.shortName,
    currency: shop.currency,
    utcOffsetHours: shop.utcOffsetHours,
    store: { address: shop.store?.address || '', phone: shop.store?.phone || '', location: { lat: shop.store.lat, lng: shop.store.lng } },
    delivery: {
      radiusKm: shop.delivery?.radiusKm ?? 0,
      minutes: shop.delivery?.minutes ?? 30,
      fee: store ? store.delivery_fee : shop.delivery?.fee,
      freeFrom: store ? store.free_delivery_from : shop.delivery?.freeFrom,
    },
    open: store ? Boolean(store.is_open) : true,
    brand: shop.brand,
    maps: {
      // Browser key for the dashboard map (restricted to the dashboard address in Google Cloud).
      browserKey: env.GOOGLE_MAPS_BROWSER_KEY || '',
      // Address search through this server works only with a server key.
      search: Boolean(env.GOOGLE_MAPS_SERVER_KEY),
    },
    payments: env.PAYMENTS === 'stripe' ? 'stripe' : 'off',
    // What this server has switched on (the dashboard hides what is missing).
    features: { images: Boolean(env.IMAGES), push: Boolean(env.FCM_SERVICE_ACCOUNT), invoices: true },
    invoice: { vatRegistered: Boolean(shop.invoice?.trn) },
  };
}
