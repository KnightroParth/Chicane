// Reproducibly restyles OpenFreeMap's Liberty style (111 layers, OpenMapTiles schema)
// into Chicane's dark (Asphalt) and daylight (Paper) MapLibre styles.
// Usage: node scripts/build_map_styles.mjs <path-to-liberty.json>

import fs from "node:fs";
import path from "node:path";

const inputPath = process.argv[2];
if (!inputPath) {
  console.error("Usage: node scripts/build_map_styles.mjs <path-to-liberty.json>");
  process.exit(1);
}

const baseStyle = JSON.parse(fs.readFileSync(inputPath, "utf8"));

const palettes = {
  dark: {
    name: "Chicane Asphalt (Dark)",
    theme: "dark",
    background: "#0B0D0F",
    park: "#101915",
    parkOutline: "#1A2922",
    residential: "#101318",
    wood: "#0F1713",
    grass: "#111915",
    ice: "#1C242E",
    wetland: "#101B1B",
    pitch: "#131D18",
    trackArea: "#13171C",
    cemetery: "#111518",
    hospital: "#16181E",
    school: "#14171D",
    sand: "#1A1814",
    water: "#0E1A26",
    waterway: "#162A3D",
    aerowayFill: "#13171C",
    aerowayRunway: "#242B35",
    aerowayTaxiway: "#1C222A",
    hillshadeShadow: "#020304",
    hillshadeHighlight: "#313B48",
    hillshadeAccent: "#141A22",
    hillshadeExaggeration: 0.72,
    naturalEarthOpacity: 0.22,
    roadAreaPattern: "#181C22",
    casingBase: "#050709",
    tunnelCasing: "#1A1F27",
    roadPath: "#2B323C",
    roadServiceTrack: "#212730",
    roadMinor: "#2D3540",
    roadLink: "#46505E",
    // Curvy mountain roads (secondary/tertiary) deliberately pop in warm sand-gold.
    roadCurvyCore: "#DCC99E",
    roadCurvyCasing: "#050709",
    roadPrimaryCore: "#E4E0D5",
    roadPrimaryCasing: "#050709",
    // Motorways stay calm cool-slate so twisty secondary passes draw the eye first.
    roadMotorwayCore: "#7A8594",
    roadMotorwayCasing: "#050709",
    roadMotorwayLink: "#5F6978",
    rail: "#2B323B",
    railHatch: "#171B21",
    building2d: "#141920",
    building2dOutline: "#1E252F",
    building3d: "#1D242E",
    building3dOpacity: 0.82,
    boundary3: "#2E3540",
    boundary2: "#4C5664",
    boundaryDisputed: "#434A54",
    waterText: "#5D7A96",
    roadText: "#B7BEC8",
    roadTextMinor: "#7E8590",
    poiText: "#7C838E",
    placeMuted: "#9BA1AB",
    placeTown: "#D2D6DC",
    placeCity: "#F2F0EB",
    halo: "#0B0D0F",
    shieldText: "#111315",
    hideDarkCircleIcons: true,
    poiIconOpacity: 0.45,
  },
  daylight: {
    name: "Chicane Paper (Daylight)",
    theme: "daylight",
    background: "#F4F2ED",
    park: "#D2DEC9",
    parkOutline: "#B8C7AE",
    residential: "#EAE6DD",
    wood: "#CBD7C3",
    grass: "#DCE3D3",
    ice: "#E6EEF2",
    wetland: "#CEDAD4",
    pitch: "#D2DEC9",
    trackArea: "#E2DDD2",
    cemetery: "#DDE0D6",
    hospital: "#EBE5DE",
    school: "#E6E2D8",
    sand: "#EAE2CE",
    water: "#B8CDD9",
    waterway: "#96B3C4",
    aerowayFill: "#E2DDD2",
    aerowayRunway: "#A9A396",
    aerowayTaxiway: "#C4BEB2",
    hillshadeShadow: "#8C867B",
    hillshadeHighlight: "#FFFFFF",
    hillshadeAccent: "#C8C1B4",
    hillshadeExaggeration: 0.5,
    naturalEarthOpacity: 0.3,
    roadAreaPattern: "#E3DFD6",
    casingBase: "#C7C0B3",
    tunnelCasing: "#8E887D",
    roadPath: "#9C968A",
    roadServiceTrack: "#FFFFFF",
    roadMinor: "#FFFFFF",
    roadLink: "#EDE8DD",
    // Warm sunlit cream core with bold dark casing makes ghat curves pop on handlebars.
    roadCurvyCore: "#F7EDD4",
    roadCurvyCasing: "#2B2721",
    roadPrimaryCore: "#FFFFFF",
    roadPrimaryCasing: "#111315",
    // Motorways stay restrained steel-grey relative to twisty routes.
    roadMotorwayCore: "#D4DAE0",
    roadMotorwayCasing: "#424952",
    roadMotorwayLink: "#DFE3E7",
    rail: "#8F8A80",
    railHatch: "#F4F2ED",
    building2d: "#E1DCD1",
    building2dOutline: "#CCC5B8",
    building3d: "#D8D2C6",
    building3dOpacity: 0.88,
    boundary3: "#9D968A",
    boundary2: "#5F5950",
    boundaryDisputed: "#7E786E",
    waterText: "#47657A",
    roadText: "#2F2C27",
    roadTextMinor: "#5B564D",
    poiText: "#5B564D",
    placeMuted: "#4E4941",
    placeTown: "#22201C",
    placeCity: "#111315",
    halo: "#F4F2ED",
    shieldText: "#111315",
    hideDarkCircleIcons: false,
    poiIconOpacity: 0.72,
  },
};

function boostedCurvyWidth() {
  return ["interpolate", ["exponential", 1.2], ["zoom"], 6.5, 0.3, 8, 1.35, 12, 3.8, 16, 8.8, 20, 16];
}

function boostedCurvyCasingWidth() {
  return ["interpolate", ["exponential", 1.2], ["zoom"], 7.5, 0.8, 8, 2.5, 12, 5.8, 16, 12.2, 20, 21];
}

function restyleLayer(raw, p) {
  const layer = structuredClone(raw);
  const id = layer.id || "";
  layer.paint = layer.paint || {};
  layer.layout = layer.layout || {};

  // Clean background and natural earth fade for high-zoom clarity.
  if (id === "background") {
    layer.paint["background-color"] = p.background;
  } else if (id === "natural_earth") {
    layer.maxzoom = 6;
    layer.paint["raster-opacity"] = [
      "interpolate",
      ["linear"],
      ["zoom"],
      0, p.naturalEarthOpacity,
      5, p.naturalEarthOpacity * 0.4,
      6, 0,
    ];
  } else if (id === "park") {
    layer.paint["fill-color"] = p.park;
  } else if (id === "park_outline") {
    layer.paint["line-color"] = p.parkOutline;
  } else if (id === "landuse_residential") {
    layer.paint["fill-color"] = p.residential;
  } else if (id === "landcover_wood") {
    layer.paint["fill-color"] = p.wood;
    layer.paint["fill-opacity"] = 0.78;
  } else if (id === "landcover_grass") {
    layer.paint["fill-color"] = p.grass;
    layer.paint["fill-opacity"] = 0.72;
  } else if (id === "landcover_ice") {
    layer.paint["fill-color"] = p.ice;
  } else if (id === "landcover_wetland") {
    layer.paint["fill-color"] = p.wetland;
  } else if (id === "landuse_pitch") {
    layer.paint["fill-color"] = p.pitch;
  } else if (id === "landuse_track") {
    layer.paint["fill-color"] = p.trackArea;
  } else if (id === "landuse_cemetery") {
    layer.paint["fill-color"] = p.cemetery;
  } else if (id === "landuse_hospital") {
    layer.paint["fill-color"] = p.hospital;
  } else if (id === "landuse_school") {
    layer.paint["fill-color"] = p.school;
  } else if (id === "landcover_sand") {
    layer.paint["fill-color"] = p.sand;
  } else if (id === "water" && layer.type === "fill") {
    layer.paint["fill-color"] = p.water;
  } else if (id.startsWith("waterway_") && layer.type === "line") {
    layer.paint["line-color"] = p.waterway;
  } else if (id === "aeroway_fill") {
    layer.paint["fill-color"] = p.aerowayFill;
  } else if (id === "aeroway_runway") {
    layer.paint["line-color"] = p.aerowayRunway;
  } else if (id === "aeroway_taxiway") {
    layer.paint["line-color"] = p.aerowayTaxiway;
  } else if (id === "road_area_pattern") {
    delete layer.paint["fill-pattern"];
    layer.paint["fill-color"] = p.roadAreaPattern;
  }

  // Rail layers
  if (id.includes("rail_hatching")) {
    layer.paint["line-color"] = p.railHatch;
  } else if (id.includes("rail")) {
    layer.paint["line-color"] = p.rail;
    if (id.startsWith("tunnel_")) layer.paint["line-opacity"] = 0.5;
  }

  // Road casings (road, bridge, tunnel)
  if (id.endsWith("_casing")) {
    if (id.includes("secondary_tertiary")) {
      layer.paint["line-color"] = id.startsWith("tunnel_") ? p.tunnelCasing : p.roadCurvyCasing;
      if (!id.startsWith("tunnel_")) {
        layer.minzoom = 7;
        layer.paint["line-width"] = boostedCurvyCasingWidth();
      }
    } else if (id.includes("trunk_primary")) {
      layer.paint["line-color"] = id.startsWith("tunnel_") ? p.tunnelCasing : p.roadPrimaryCasing;
    } else if (id.includes("motorway") && !id.includes("link")) {
      layer.paint["line-color"] = id.startsWith("tunnel_") ? p.tunnelCasing : p.roadMotorwayCasing;
    } else {
      layer.paint["line-color"] = id.startsWith("tunnel_") ? p.tunnelCasing : p.casingBase;
    }
    if (id.startsWith("tunnel_")) layer.paint["line-opacity"] = 0.7;
  } else if (id.startsWith("road_") || id.startsWith("bridge_") || id.startsWith("tunnel_")) {
    if (id.includes("path_pedestrian")) {
      layer.paint["line-color"] = p.roadPath;
    } else if (id.includes("service_track")) {
      layer.paint["line-color"] = p.roadServiceTrack;
    } else if (id.includes("minor") || id.includes("street")) {
      layer.paint["line-color"] = p.roadMinor;
    } else if (id.includes("motorway_link")) {
      layer.paint["line-color"] = p.roadMotorwayLink;
    } else if (id.includes("link")) {
      layer.paint["line-color"] = p.roadLink;
    } else if (id.includes("secondary_tertiary")) {
      layer.paint["line-color"] = p.roadCurvyCore;
      if (!id.startsWith("tunnel_")) {
        layer.minzoom = 6.5;
        layer.paint["line-width"] = boostedCurvyWidth();
      }
    } else if (id.includes("trunk_primary")) {
      layer.paint["line-color"] = p.roadPrimaryCore;
    } else if (id.includes("motorway")) {
      layer.paint["line-color"] = p.roadMotorwayCore;
    }
    if (id.startsWith("tunnel_") && !id.includes("rail")) {
      layer.paint["line-opacity"] = 0.65;
    }
    if (id.includes("one_way_arrow")) {
      layer.paint["icon-opacity"] = p.theme === "dark" ? 0.35 : 0.55;
    }
  }

  // Buildings
  if (id === "building") {
    layer.paint["fill-color"] = p.building2d;
    layer.paint["fill-outline-color"] = p.building2dOutline;
  } else if (id === "building-3d") {
    layer.paint["fill-extrusion-color"] = p.building3d;
    layer.paint["fill-extrusion-opacity"] = p.building3dOpacity;
  }

  // Boundaries
  if (id === "boundary_3") {
    layer.paint["line-color"] = p.boundary3;
  } else if (id === "boundary_2") {
    layer.paint["line-color"] = p.boundary2;
  } else if (id === "boundary_disputed") {
    layer.paint["line-color"] = p.boundaryDisputed;
  }

  // Labels and symbols
  if (id.includes("water_name") || id === "waterway_line_label") {
    layer.paint["text-color"] = p.waterText;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["text-halo-width"] = 1.4;
  } else if (id === "highway-name-major") {
    layer.paint["text-color"] = p.roadText;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["text-halo-width"] = 1.5;
  } else if (id === "highway-name-minor" || id === "highway-name-path") {
    layer.paint["text-color"] = p.roadTextMinor;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["text-halo-width"] = 1.3;
  } else if (id.includes("shield")) {
    layer.paint["text-color"] = p.shieldText;
  } else if (id.startsWith("poi_")) {
    layer.paint["text-color"] = p.poiText;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["text-halo-width"] = 1.2;
    layer.paint["icon-opacity"] = p.poiIconOpacity;
  } else if (id === "airport") {
    layer.paint["text-color"] = p.placeMuted;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["icon-opacity"] = p.poiIconOpacity;
  } else if (id === "label_other" || id === "label_state" || id.startsWith("label_country")) {
    layer.paint["text-color"] = p.placeMuted;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["text-halo-width"] = 1.5;
  } else if (id === "label_village" || id === "label_town") {
    layer.paint["text-color"] = p.placeTown;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["text-halo-width"] = 1.7;
    if (p.hideDarkCircleIcons) layer.paint["icon-opacity"] = 0;
  } else if (id === "label_city" || id === "label_city_capital") {
    layer.paint["text-color"] = p.placeCity;
    layer.paint["text-halo-color"] = p.halo;
    layer.paint["text-halo-width"] = 2.0;
    if (p.hideDarkCircleIcons) layer.paint["icon-opacity"] = 0;
  }

  return layer;
}

function buildStyle(mode) {
  const p = palettes[mode];
  const style = structuredClone(baseStyle);
  style.name = p.name;
  style.metadata = {
    ...(style.metadata || {}),
    "chicane:theme": p.theme,
    "chicane:base": "OpenFreeMap Liberty (restyled)",
  };

  style.sources = {
    ...style.sources,
    openmaptiles: {
      ...style.sources.openmaptiles,
      attribution: "OpenFreeMap | OpenMapTiles | Data from OpenStreetMap contributors",
    },
    "aws-terrarium": {
      type: "raster-dem",
      tiles: ["https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"],
      tileSize: 256,
      maxzoom: 15,
      encoding: "terrarium",
      attribution: "Terrain data AWS Open Data / Tilezen and contributors",
    },
  };

  const hillshadeLayer = {
    id: "chicane-terrain-hillshade",
    type: "hillshade",
    source: "aws-terrarium",
    paint: {
      "hillshade-illumination-direction": 315,
      "hillshade-illumination-anchor": "viewport",
      "hillshade-exaggeration": p.hillshadeExaggeration,
      "hillshade-shadow-color": p.hillshadeShadow,
      "hillshade-highlight-color": p.hillshadeHighlight,
      "hillshade-accent-color": p.hillshadeAccent,
    },
  };

  const restyled = [];
  let insertedHillshade = false;
  for (const raw of baseStyle.layers) {
    restyled.push(restyleLayer(raw, p));
    if (raw.id === "landuse_school") {
      restyled.push(hillshadeLayer);
      insertedHillshade = true;
    }
  }
  if (!insertedHillshade) {
    restyled.splice(1, 0, hillshadeLayer);
  }
  style.layers = restyled;
  return style;
}

const outDir = path.resolve("assets/map_styles");
fs.mkdirSync(outDir, { recursive: true });

for (const [mode, outFile] of [
  ["dark", "chicane_dark.json"],
  ["daylight", "chicane_daylight.json"],
]) {
  const built = buildStyle(mode);
  const text = JSON.stringify(built, null, 2) + "\n";
  if (/e8452c/i.test(text)) {
    throw new Error(`Forbidden vermilion color found in ${outFile}`);
  }
  fs.writeFileSync(path.join(outDir, outFile), text, "utf8");
  console.log(`Wrote ${outFile}: ${built.layers.length} layers`);
}
