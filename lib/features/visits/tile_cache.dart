// Map tiles that survive going offline: every tile the employee has looked at is kept
// on the phone, and the area around the visit is fetched ahead of time. In a browser
// (debug only) the normal network client is used.
export 'tile_cache_io.dart' if (dart.library.js_interop) 'tile_cache_web.dart';

/// Base map tiles. OSM needs no key; for heavy production use swap this for a licensed
/// provider (MapTiler, Stadia, own server) - only this constant and [tileAttribution] change.
const tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const tileAttribution = '© OpenStreetMap contributors';
