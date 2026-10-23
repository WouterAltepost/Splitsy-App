import { assertAlmostEquals, assertEquals, assertStringIncludes } from "@std/assert";
import { buildAddress, estimatedCost, overpassQuery, parseOverpass, parseVerdict, researchPrompt } from "./import.ts";

const overpass = {
  elements: [
    { type: "node", id: 1, lat: 52.37, lon: 4.89, tags: { amenity: "pub", name: "The  Tara ", "addr:street": "Rusland", "addr:housenumber": "2", "addr:city": "Amsterdam", brewery: "Guinness;Heineken", phone: "+31" } },
    { type: "way", id: 2, center: { lat: 52.36, lon: 4.9 }, tags: { amenity: "bar", name: "Corner Bar" } },
    { type: "node", id: 3, lat: 52.35, lon: 4.88, tags: { amenity: "bar" } },
    { type: "node", id: 1, lat: 52.37, lon: 4.89, tags: { amenity: "pub", name: "The Tara" } },
    { type: "area", id: 4, tags: { name: "Amsterdam" } },
    { type: "way", id: 5, tags: { amenity: "pub", name: "No Position" } },
  ],
};

Deno.test("parses named, positioned pubs and bars once each", () => {
  const candidates = parseOverpass(overpass, "amsterdam");
  assertEquals(candidates.map((c) => c.osm_ref), ["node/1", "way/2"]);
  assertEquals(candidates[0], {
    osm_ref: "node/1",
    area: "amsterdam",
    name: "The Tara",
    address: "Rusland 2, Amsterdam",
    lat: 52.37,
    lng: 4.89,
    tags: { amenity: "pub", brewery: "Guinness;Heineken" },
  });
  assertEquals(candidates[1].lat, 52.36, "ways use their center");
});

Deno.test("parseOverpass tolerates junk", () => {
  assertEquals(parseOverpass(null, "x"), []);
  assertEquals(parseOverpass({ elements: "nope" }, "x").length, 0);
});

Deno.test("address from the parts that exist", () => {
  assertEquals(buildAddress({ "addr:street": "Kade", "addr:housenumber": "7" }), "Kade 7");
  assertEquals(buildAddress({ "addr:city": "Amsterdam" }), "Amsterdam");
  assertEquals(buildAddress({}), null);
});

Deno.test("the query asks for named pubs, bars and beer gardens with centers", () => {
  const query = overpassQuery('area["name"="X"]');
  assertStringIncludes(query, 'area["name"="X"]->.a;');
  assertStringIncludes(query, '["amenity"~"^(pub|bar|biergarten)$"]["name"]');
  assertStringIncludes(query, "out tags center;");
});

Deno.test("the prompt carries the bar and its useful tags", () => {
  const [candidate] = parseOverpass(overpass, "amsterdam");
  const prompt = researchPrompt(candidate, "Amsterdam");
  assertStringIncludes(prompt, "Bar: The Tara");
  assertStringIncludes(prompt, "Address: Rusland 2, Amsterdam, Amsterdam");
  assertStringIncludes(prompt, "OSM brewery: Guinness;Heineken");
});

Deno.test("verdicts are checked", () => {
  assertEquals(parseVerdict({ verdict: "yes", evidence_url: "https://bar.example/menu", note: "On tap" }), {
    verdict: "yes",
    evidence_url: "https://bar.example/menu",
    note: "On tap",
  });
  assertEquals(parseVerdict({ verdict: "likely", evidence_url: "javascript:alert(1)", note: "Irish pub" })?.evidence_url, null);
  assertEquals(parseVerdict({ verdict: "maybe", evidence_url: null, note: "" }), null);
  assertEquals(parseVerdict({ verdict: "no", evidence_url: null }), null);
  assertEquals(parseVerdict("yes"), null);
});

Deno.test("cost estimate at list prices", () => {
  assertAlmostEquals(estimatedCost({ input_tokens: 20_000, output_tokens: 1_000, web_search_requests: 2 }), 0.12);
});
