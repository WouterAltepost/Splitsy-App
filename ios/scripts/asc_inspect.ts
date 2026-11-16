// Prints the App Store Connect state of Splitsy: deno run -A ios/scripts/asc_inspect.ts
import { all, asc } from "./asc_client.ts";

const apps = await asc("GET", "/v1/apps?filter[bundleId]=com.altepost.GSPOT");
const app = apps.data[0];
console.log("app", app.id, JSON.stringify(app.attributes));
for (const v of await all(`/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS`)) {
  console.log("version", v.id, v.attributes.versionString, v.attributes.appStoreState ?? v.attributes.appVersionState);
}
for (const info of await all(`/v1/apps/${app.id}/appInfos`)) {
  console.log("appInfo", info.id, info.attributes.state ?? info.attributes.appStoreState);
  for (const l of await all(`/v1/appInfos/${info.id}/appInfoLocalizations`)) {
    console.log("  appInfoLocalization", l.id, JSON.stringify(l.attributes));
  }
  try {
    const age = await asc("GET", `/v1/appInfos/${info.id}/ageRatingDeclaration`);
    console.log("  ageRating", age.data.id, JSON.stringify(age.data.attributes));
  } catch (e) {
    console.log("  ageRating error", (e as Error).message.slice(0, 300));
  }
}
try {
  const availability = await asc("GET", `/v1/apps/${app.id}/appAvailabilityV2`);
  console.log("availability", JSON.stringify(availability.data));
} catch (e) {
  console.log("availability error", (e as Error).message.slice(0, 300));
}
try {
  const prices = await asc("GET", `/v1/apps/${app.id}/appPriceSchedule`);
  console.log("priceSchedule", JSON.stringify(prices.data));
} catch (e) {
  console.log("priceSchedule error", (e as Error).message.slice(0, 300));
}
for (const b of await all(`/v1/builds?filter[app]=${app.id}&sort=-uploadedDate&limit=5&fields[builds]=version,processingState,uploadedDate`).then((x) => x.slice(0, 5))) {
  console.log("build", b.id, JSON.stringify(b.attributes));
}
