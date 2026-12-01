import json
import urllib.request
import urllib.error
import time

def fetch_osrm_route(coords):
    """
    coords: list of (lat, lon)
    Returns: list of {"latitude": lat, "longitude": lon} following real road
    """
    # OSRM expects lon,lat;lon,lat;...
    coord_str = ";".join([f"{lon:.5f},{lat:.5f}" for lat, lon in coords])
    url = f"http://router.project-osrm.org/route/v1/driving/{coord_str}?overview=full&geometries=geojson"
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "WBBusGoTransitApp/1.0 (wbsmartbus@wb.gov.in)"}
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode())
            if data.get("code") == "Ok" and len(data.get("routes", [])) > 0:
                geo_coords = data["routes"][0]["geometry"]["coordinates"]
                # geo_coords are [lon, lat]
                return [{"latitude": round(pt[1], 5), "longitude": round(pt[0], 5)} for pt in geo_coords]
    except Exception as e:
        print(f"OSRM request failed for {coords[0]} -> {coords[-1]}: {e}")
    return None

def main():
    routes_file = "assets/data/routes.json"
    with open(routes_file, "r", encoding="utf-8") as f:
        data = json.load(f)

    # Route-specific known verified waypoint stops
    # All coords are (lat, lon) along official West Bengal highways
    route_waypoints = {
        "route_kolkata_purulia_banerjee": [
            (22.5626, 88.3529), # Esplanade
            (22.6549, 88.3573), # Dakshineswar
            (22.6488, 88.3403), # Bally
            (22.6833, 88.2939), # Dankuni
            (22.8807, 87.7783), # Arambagh
            (23.0064, 87.5348), # Kotulpur
            (23.0731, 87.3199), # Bishnupur
            (23.1667, 87.2333), # Onda
            (23.2324, 87.0708), # Bankura
            (23.3324, 86.3616), # Purulia
        ],
        "route_baghmundi_kolkata_sbstc": [
            (23.1972, 86.0505), # Baghmundi
            (23.1000, 86.2200), # Balarampur
            (23.3324, 86.3616), # Purulia
            (23.2324, 87.0708), # Bankura
            (23.3200, 87.2200), # Beliatore
            (23.4300, 87.2800), # Barjora
            (23.5204, 87.3119), # Durgapur
            (23.4794, 87.4359), # Panagarh
            (23.2324, 87.8615), # Bardhaman
            (22.6833, 88.2939), # Dankuni
            (22.5800, 88.2800), # Santragachi
            (22.5626, 88.3529), # Kolkata Esplanade
        ],
        "route_purulia_kolkata_sbstc_vadu": [
            (23.3324, 86.3616), # Purulia
            (23.2324, 87.0708), # Bankura
            (23.4300, 87.2800), # Barjora
            (23.5204, 87.3119), # Durgapur
            (23.4794, 87.4359), # Panagarh
            (23.2324, 87.8615), # Bardhaman
            (22.6833, 88.2939), # Dankuni
            (22.5626, 88.3529), # Kolkata Esplanade
        ],
        "route_purulia_kolkata_sbstc_jhumur": [
            (23.3324, 86.3616), # Purulia
            (23.2324, 87.0708), # Bankura
            (23.4300, 87.2800), # Barjora
            (23.5204, 87.3119), # Durgapur
            (23.4794, 87.4359), # Panagarh
            (23.2324, 87.8615), # Bardhaman
            (22.6833, 88.2939), # Dankuni
            (22.5626, 88.3529), # Kolkata Esplanade
        ],
        "route_bankura_kolkata_rajdhani": [
            (23.2324, 87.0708), # Bankura
            (23.1667, 87.2333), # Onda
            (23.0731, 87.3199), # Bishnupur
            (23.0064, 87.5348), # Kotulpur
            (22.8807, 87.7783), # Arambagh
            (22.6833, 88.2939), # Dankuni
            (22.6488, 88.3403), # Bally
            (22.6549, 88.3573), # Dakshineswar
            (22.5626, 88.3529), # Kolkata Esplanade
        ],
        "route_jamtoria_kolkata_putul": [
            (22.9500, 86.7500), # Khatra / Jamtoria region
            (23.2324, 87.0708), # Bankura
            (23.5204, 87.3119), # Durgapur
            (23.2324, 87.8615), # Bardhaman
            (22.6833, 88.2939), # Dankuni
            (22.5626, 88.3529), # Kolkata Esplanade
        ],
        "route_barabazar_kolkata_monalisha": [
            (23.0500, 86.3700), # Barabazar / Manbazar
            (23.2324, 87.0708), # Bankura
            (23.5204, 87.3119), # Durgapur
            (23.2324, 87.8615), # Bardhaman
            (22.6833, 88.2939), # Dankuni
            (22.5626, 88.3529), # Kolkata Esplanade
        ],
        "route_haludkanali_kolkata_asr": [
            (22.9800, 86.8500), # Haludkanali / Khatra
            (23.2324, 87.0708), # Bankura
            (23.5204, 87.3119), # Durgapur
            (23.2324, 87.8615), # Bardhaman
            (22.6833, 88.2939), # Dankuni
            (22.5626, 88.3529), # Kolkata Esplanade
        ],
        "route_wbtc_s12": [
            (22.5850, 88.3420), # Howrah Station
            (22.5626, 88.3529), # Esplanade
            (22.5390, 88.3490), # Rabindra Sadan
            (22.5230, 88.3470), # Hazra
            (22.4980, 88.3700), # Jadavpur
            (22.4640, 88.3810), # Garia
        ],
        "route_sbstc_kolkata_asansol": [
            (22.5626, 88.3529), # Kolkata Esplanade
            (22.6833, 88.2939), # Dankuni
            (23.2324, 87.8615), # Bardhaman
            (23.4794, 87.4359), # Panagarh
            (23.5458, 87.2876), # Durgapur City Center
            (23.6889, 86.9661), # Asansol
        ],
        "route_nbstc_kolkata_siliguri": [
            (22.5626, 88.3529), # Kolkata Esplanade
            (22.7230, 88.4820), # Barasat
            (25.0108, 88.1411), # Malda
            (25.6174, 88.1258), # Raiganj
            (26.7271, 88.3953), # Siliguri
        ],
    }

    updated_count = 0
    for r in data["routes"]:
        rid = r["route_id"]
        if rid in route_waypoints:
            print(f"Fetching real road geometry for: {r['route_name']} ({rid})...")
            pts = fetch_osrm_route(route_waypoints[rid])
            if pts:
                r["road_geometry"] = pts
                updated_count += 1
                print(f" -> Success: {len(pts)} road geometry points added.")
            else:
                print(f" -> Failed to fetch OSRM route for {rid}")
            time.sleep(1) # respectful rate limiting

    print(f"\nTotal routes updated: {updated_count}")
    with open(routes_file, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)

    # Also update build/web if it exists
    web_routes_file = "build/web/assets/assets/data/routes.json"
    try:
        with open(web_routes_file, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2)
        print("Updated build/web/assets/assets/data/routes.json successfully!")
    except Exception as e:
        print(f"Could not write to web build directly: {e}")

if __name__ == "__main__":
    main()
