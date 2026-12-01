const { onRequest } = require('firebase-functions/v2/https');
const admin = require('firebase-admin');

admin.initializeApp();
const db = admin.firestore();

const CACHE_TTL_MS = 3 * 60 * 1000; // 3-minute shared cache per route
const ROUTE_ID_RE = /^[a-zA-Z0-9_-]{1,80}$/;

function isValidCoord(lat, lon) {
  return (
    Number.isFinite(lat) &&
    Number.isFinite(lon) &&
    lat >= -90 &&
    lat <= 90 &&
    lon >= -180 &&
    lon <= 180
  );
}

function parseValidBbox(raw) {
  if (typeof raw !== 'string') return null;
  const parts = raw.split(',').map(Number);
  if (parts.length !== 4 || parts.some((n) => !Number.isFinite(n))) return null;
  const [minLon, minLat, maxLon, maxLat] = parts;
  if (!isValidCoord(minLat, minLon) || !isValidCoord(maxLat, maxLon)) return null;
  return `${minLon.toFixed(4)},${minLat.toFixed(4)},${maxLon.toFixed(4)},${maxLat.toFixed(4)}`;
}

exports.getRouteTraffic = onRequest(
  { cors: true, secrets: ['TOMTOM_API_KEY'] },
  async (req, res) => {
    try {
      const routeId = String(req.query.routeId || '');
      const origLat = Number(req.query.origLat);
      const origLon = Number(req.query.origLon);
      const destLat = Number(req.query.destLat);
      const destLon = Number(req.query.destLon);

      if (!ROUTE_ID_RE.test(routeId) || !isValidCoord(origLat, origLon) || !isValidCoord(destLat, destLon)) {
        return res.status(400).json({ error: 'Invalid routeId or coordinates' });
      }

      const safeBbox = req.query.bbox ? parseValidBbox(String(req.query.bbox)) : null;

      const cacheRef = db.collection('traffic_cache').doc(routeId);
      const snap = await cacheRef.get();
      if (snap.exists) {
        const cached = snap.data();
        if (cached && Date.now() - cached.cachedAtMs < CACHE_TTL_MS) {
          return res.status(200).json({ ...cached.payload, cached: true });
        }
      }

      const apiKey = process.env.TOMTOM_API_KEY;
      if (!apiKey) {
        return res.status(503).json({ error: 'TOMTOM_API_KEY secret not configured' });
      }

      const routeUrl =
        `https://api.tomtom.com/routing/1/calculateRoute/` +
        `${origLat},${origLon}:${destLat},${destLon}/json` +
        `?traffic=true&computeTravelTimeFor=all&travelMode=bus&key=${apiKey}`;

      const routeResp = await fetch(routeUrl);
      if (!routeResp.ok) {
        return res.status(routeResp.status).json({ error: 'TomTom routing error' });
      }
      const routeJson = await routeResp.json();
      const summary = routeJson?.routes?.[0]?.summary || {};

      let incidents = [];
      if (safeBbox) {
        const incUrl =
          `https://api.tomtom.com/traffic/services/5/incidentDetails` +
          `?bbox=${safeBbox}&fields=${encodeURIComponent('{incidents{type,geometry{type,coordinates},properties{iconCategory,magnitudeOfDelay,events{description},from,to}}}')}` +
          `&language=en-GB&key=${apiKey}`;
        const incResp = await fetch(incUrl);
        if (incResp.ok) {
          const incJson = await incResp.json();
          incidents = (incJson.incidents || []).slice(0, 25);
        }
      }

      const payload = {
        lengthInMeters: summary.lengthInMeters || 0,
        travelTimeInSeconds: summary.liveTrafficIncidentsTravelTimeInSeconds || summary.travelTimeInSeconds || 0,
        noTrafficTravelTimeInSeconds: summary.noTrafficTravelTimeInSeconds || summary.travelTimeInSeconds || 0,
        trafficDelayInSeconds: summary.trafficDelayInSeconds || 0,
        incidents,
      };

      await cacheRef.set({ cachedAtMs: Date.now(), payload });
      return res.status(200).json({ ...payload, cached: false });
    } catch (err) {
      return res.status(500).json({ error: 'Internal server error' });
    }
  }
);
