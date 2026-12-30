#!/usr/bin/env bash
# Rebuilds assets/map: the map style, fonts (glyphs) and icons (sprites) that
# match the Protomaps v4 tiles. Only needed to change the look of the map or to
# move to a newer Protomaps version. Needs node, npm, curl and tar.
set -euo pipefail

STYLE_VERSION=5.7.2
out="$(cd "$(dirname "$0")/.." && pwd)/assets/map"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

curl -fsSL https://codeload.github.com/protomaps/basemaps-assets/tar.gz/refs/heads/main |
  tar xz -C "$work"
assets="$work/basemaps-assets-main"

rm -rf "$out"
mkdir -p "$out/fonts" "$out/sprites"
# Some fonts share files through links, which -L copies. Flutter percent-encodes
# spaces in asset names, so the folders have none.
cp -rL "$assets/fonts/Noto Sans Regular" "$out/fonts/noto-regular"
cp -rL "$assets/fonts/Noto Sans Medium" "$out/fonts/noto-medium"
cp -rL "$assets/fonts/Noto Sans Italic" "$out/fonts/noto-italic"
cp -rL "$assets/fonts/Noto Sans Devanagari Regular v1" "$out/fonts/noto-devanagari"
cp "$assets/fonts/OFL.txt" "$out/fonts/"
cp "$assets"/sprites/v4/light{,@2x}.{json,png} "$out/sprites/"

cd "$work"
npm init -y >/dev/null
npm install --ignore-scripts --silent \
  "@protomaps/basemaps@$STYLE_VERSION" @maplibre/maplibre-gl-style-spec
cat >style.mjs <<'JS'
import { validateStyleMin } from "@maplibre/maplibre-gl-style-spec";
import { layers, namedFlavor } from "@protomaps/basemaps";

const fonts = {
  "Noto Sans Regular": "noto-regular",
  "Noto Sans Medium": "noto-medium",
  "Noto Sans Italic": "noto-italic",
  "Noto Sans Devanagari Regular v1": "noto-devanagari",
};
const root = "asset://flutter_assets/assets/map";
const style = {
  version: 8,
  glyphs: `${root}/fonts/{fontstack}/{range}.pbf`,
  sprite: `${root}/sprites/light`,
  // The app fills in the path of the selected map file.
  sources: { protomaps: { type: "vector", url: "" } },
  layers: layers("protomaps", namedFlavor("light"), { lang: "id" }),
};
const json = JSON.stringify(style, (_, value) =>
  // An array with one name would also match, but has to stay an array.
  typeof value === "string" ? (fonts[value] ?? value) : value,
);
if (json.includes("Noto Sans")) throw new Error("unknown font in the style");
if (json.includes("https://")) throw new Error("the style has an online URL");
const errors = validateStyleMin(JSON.parse(json));
if (errors.length > 0) throw new Error(errors.map((e) => e.message).join("\n"));
console.log(json);
JS
node style.mjs >"$out/style.json"
