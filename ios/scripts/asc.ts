// Sets up Splitsy's App Store listing through the App Store Connect API and submits it for review (phase 09).
//
//   deno run -A ios/scripts/asc.ts version       creates the next version (VERSION) if there's no editable one
//   deno run -A ios/scripts/asc.ts metadata      text, categories, age rating, content rights, review details
//   deno run -A ios/scripts/asc.ts pricing       free, available in Europe only
//   deno run -A ios/scripts/asc.ts screenshots   uploads build/appstore/screenshots/*.png (6.9")
//   deno run -A ios/scripts/asc.ts build 11      attaches build 11 to the version once it's processed
//   deno run -A ios/scripts/asc.ts submit        adds the version to a review submission and submits it
//
// The API key lives in ~/.appstoreconnect/private_keys (see asc_client.ts). App Privacy and the EU trader status
// can't be set through the API: docs/phases/09-app-store-launch.md has the clicks.

import { all, asc, AscError } from "./asc_client.ts";

const BUNDLE_ID = "com.altepost.GSPOT";
const VERSION = "1.2.0";
/** Released automatically once Apple approves it (Wouter, 20 Nov 2026). */
const RELEASE_TYPE = "AFTER_APPROVAL";
const SITE = "https://wouteraltepost.github.io/splitsy";

const LISTING = {
  subtitle: "Splitsy Group",
  promotionalText:
    "Photograph your pint after the first sip and see how close you split the G. Play your crew in rounds, hold the crown at your local and plan the next night out.",
  description: `Splitsy is a game about the perfect split. After the first sip of a stout, the line between the dark body and the creamy head should sit right in the middle of the G on the glass. Take a photo, and Splitsy measures how close you got and scores it from 0 to 100.

PLAY WITH YOUR CREW
• Start a private crew and invite friends with a code.
• Every crew has a live leaderboard, played in rounds. Agree on a prize between you, or play for bragging rights.
• Hold the crown at a bar with the best split in your crew.

FIND A GOOD POUR
• A map of bars that pour stout across Europe.
• Rate the pour, see your crew's best splits at each bar, and save your favourites.
• Plan a night: pick a bar and a time, and your crew answers Going or Can't.

TRACK YOUR TECHNIQUE
• Your splits on a chart, how your splits land, your bars and your badges.
• Badges reward the quality of a split, never the number of pints.

FAIR AND FRIENDLY
• One scan per pint, a 20-minute pause after each scored split and at most 30 attempts a night.
• Your scan photos are seen only by your crews and the people you let follow you.
• Report or block anyone, any time.

Splitsy is for adults of legal drinking age (18+). Enjoy responsibly, and never drink and drive. Splitsy isn't affiliated with or endorsed by any brewery.`,
  keywords: "stout,pint,split,pour,pub,bar,crew,leaderboard,friends,game,irish pub,score,challenge,crown",
  copyright: "2026 Wouter Altepost",
};

/** 1.2.0 (feedback round 7). Submitted for review 24 Nov 2026 (Wouter: "go ahead and submit"). */
const WHATS_NEW = `• The Splitsy leaderboard: everyone on Splitsy, ranked by this month's points. Rather not be on it? Switch it off in Settings.
• Line up the G: the scanner shows where the G on your glass goes.
• After a scored split, the camera shows how long the pause still lasts.
• A round only counts splits made after you joined the crew, and the crew page shows this round's splits.
• Follow back with one tap, right after you accept a request.
• Your profile shows three badges; tap them to see all.
• Move and zoom your profile photo before you set it.
• Updates: when a version is too old, Splitsy asks you to update.`;

const REVIEW = {
  contactFirstName: "Wouter",
  contactLastName: "Altepost",
  contactPhone: "+31 628283985",
  contactEmail: "wjaltepost@gmail.com",
  demoAccountRequired: false,
  notes: `Splitsy scores how well a pint of stout is "split": after the first sip, the line between the stout and its head should sit at the middle of the letter G printed on many stout glasses. Our server measures the photo with an AI model; the score itself is computed in code.

SIGN IN: tap "Continue with Apple". No demo account is needed. (Email sign-in sends a 6-digit code.)

SCANNING (changed in 1.1.0): a score needs a fresh photo of a real pint of stout. Against cheating, the library picker now only accepts photos taken in the last 12 hours, and screenshots or photos of a screen or a print are rejected. Without a pint, take a camera photo of any glass: the app shows its rejection screen with the reason, the normal flow for a photo it can't score. A split away from a bar is scored and counts for crew rounds, but not for bar crowns.

NEW IN 1.2.0: a monthly Splitsy leaderboard of all users (Crews tab, top card), ranked by the points of their scored splits. It shows usernames and profile photos only; tap a row for the profile, where its ⋯ menu reports or blocks (blocks hide people both ways). Anyone can leave it in Settings > "Show me on the Splitsy leaderboard". The app can also ask users to update when a version is no longer supported.

BARS: the map covers Europe only. Elsewhere, pan the map to Amsterdam or Dublin.

ALCOHOL (1.4.3): the app is 18+, with an age gate at sign-up. Scores reward the quality of the pour, never quantity or speed. Limits: one scan per pint (house rule), a 20-minute pause after each scored split and at most 30 attempts per night. No copy urges users to drink more, and the About screen covers responsible drinking.

PRIZES (5.3): a crew's "prize" is optional free text, a private agreement between friends. The app doesn't run contests and doesn't hold or pay out any prize.

USER-GENERATED CONTENT (1.2): terms of use accepted at sign-up (and once by existing users); a word filter on names and text; report any split, profile, profile photo, crew or plan from its ⋯ menu; block users (this also hides their content in shared crews; Settings > Blocked people). Founders get an email for every report and act within 24 hours from an in-app moderation queue (remove, warn, suspend).

ACCOUNT DELETION: Profile > Settings > Delete account. This also revokes Sign in with Apple.`,
};

/** EU, UK, Norway, Switzerland and Iceland (Wouter, 16 Nov 2026): where the bar data is. */
const TERRITORIES = [
  "AUT", "BEL", "BGR", "HRV", "CYP", "CZE", "DNK", "EST", "FIN", "FRA", "DEU", "GRC", "HUN", "IRL", "ITA", "LVA",
  "LTU", "LUX", "MLT", "NLD", "POL", "PRT", "ROU", "SVK", "SVN", "ESP", "SWE", "GBR", "NOR", "CHE", "ISL",
];

/** The questionnaire, answered honestly: alcohol references are frequent, everything else is absent. */
const AGE_RATING = {
  alcoholTobaccoOrDrugUseOrReferences: "FREQUENT_OR_INTENSE",
  contests: "NONE",
  gamblingSimulated: "NONE",
  gunsOrOtherWeapons: "NONE",
  horrorOrFearThemes: "NONE",
  matureOrSuggestiveThemes: "NONE",
  medicalOrTreatmentInformation: "NONE",
  profanityOrCrudeHumor: "NONE",
  sexualContentGraphicAndNudity: "NONE",
  sexualContentOrNudity: "NONE",
  violenceCartoonOrFantasy: "NONE",
  violenceRealistic: "NONE",
  violenceRealisticProlongedGraphicOrSadistic: "NONE",
  gambling: false,
  lootBox: false,
  unrestrictedWebAccess: false,
  advertising: false,
  ageAssurance: false,
  healthOrWellnessTopics: false,
  messagingAndChat: false,
  parentalControls: false,
  userGeneratedContent: true,
  socialMedia: true,
  ageRatingOverrideV2: "EIGHTEEN_PLUS",
};

async function app() {
  const apps = await asc("GET", `/v1/apps?filter[bundleId]=${BUNDLE_ID}`);
  return apps.data[0];
}

async function editableVersion(appId: string) {
  const versions = await all(`/v1/apps/${appId}/appStoreVersions?filter[platform]=IOS`);
  const version = versions.find((v) =>
    ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"].includes(v.attributes.appStoreState)
  );
  if (!version) throw new Error("No editable iOS version");
  return version;
}

async function editableAppInfo(appId: string) {
  const infos = await all(`/v1/apps/${appId}/appInfos`);
  return infos.find((i) => (i.attributes.state ?? i.attributes.appStoreState) !== "READY_FOR_DISTRIBUTION") ?? infos[0];
}

function step(name: string, result: unknown = "ok") {
  console.log(`✓ ${name}${result === "ok" ? "" : `: ${typeof result === "string" ? result : JSON.stringify(result)}`}`);
}

async function metadata() {
  const a = await app();
  const version = await editableVersion(a.id);

  await asc("PATCH", `/v1/appStoreVersions/${version.id}`, {
    data: { type: "appStoreVersions", id: version.id, attributes: { versionString: VERSION, copyright: LISTING.copyright } },
  });
  step("version", VERSION);

  for (const l of await all(`/v1/appStoreVersions/${version.id}/appStoreVersionLocalizations`)) {
    await asc("PATCH", `/v1/appStoreVersionLocalizations/${l.id}`, {
      data: {
        type: "appStoreVersionLocalizations", id: l.id,
        attributes: {
          description: LISTING.description,
          keywords: LISTING.keywords,
          promotionalText: LISTING.promotionalText,
          whatsNew: WHATS_NEW, // not allowed on a first version; fine from 1.1.0 on
          supportUrl: `${SITE}/support.html`,
          marketingUrl: `${SITE}/`,
        },
      },
    });
    step(`version text (${l.attributes.locale})`);
  }

  const info = await editableAppInfo(a.id);
  for (const l of await all(`/v1/appInfos/${info.id}/appInfoLocalizations`)) {
    await asc("PATCH", `/v1/appInfoLocalizations/${l.id}`, {
      data: {
        type: "appInfoLocalizations", id: l.id,
        attributes: { subtitle: LISTING.subtitle, privacyPolicyUrl: `${SITE}/privacy.html` },
      },
    });
    step(`subtitle and privacy policy (${l.attributes.locale})`);
  }

  await asc("PATCH", `/v1/appInfos/${info.id}`, {
    data: {
      type: "appInfos", id: info.id,
      relationships: {
        primaryCategory: { data: { type: "appCategories", id: "FOOD_AND_DRINK" } },
        secondaryCategory: { data: { type: "appCategories", id: "SOCIAL_NETWORKING" } },
      },
    },
  });
  step("categories", "Food & Drink, Social Networking");

  const age = await asc("GET", `/v1/appInfos/${info.id}/ageRatingDeclaration`);
  await asc("PATCH", `/v1/ageRatingDeclarations/${age.data.id}`, {
    data: { type: "ageRatingDeclarations", id: age.data.id, attributes: AGE_RATING },
  });
  step("age rating");

  await asc("PATCH", `/v1/apps/${a.id}`, {
    data: { type: "apps", id: a.id, attributes: { contentRightsDeclaration: "USES_THIRD_PARTY_CONTENT" } },
  });
  step("content rights", "uses third-party content (OpenStreetMap, Google, Apple)");

  let review;
  try {
    review = await asc("GET", `/v1/appStoreVersions/${version.id}/appStoreReviewDetail`);
  } catch (e) {
    if (!(e instanceof AscError) || e.status !== 404) throw e;
  }
  if (review?.data) {
    await asc("PATCH", `/v1/appStoreReviewDetails/${review.data.id}`, {
      data: { type: "appStoreReviewDetails", id: review.data.id, attributes: REVIEW },
    });
  } else {
    await asc("POST", "/v1/appStoreReviewDetails", {
      data: {
        type: "appStoreReviewDetails", attributes: REVIEW,
        relationships: { appStoreVersion: { data: { type: "appStoreVersions", id: version.id } } },
      },
    });
  }
  step("review details");
}

async function pricing() {
  const a = await app();
  const manual = await asc("GET", `/v1/appPriceSchedules/${a.id}/manualPrices?include=appPricePoint`).catch(() => null);
  if (!manual?.data?.length) {
    const points = await asc("GET", `/v1/apps/${a.id}/appPricePoints?filter[territory]=USA&limit=200`);
    const free = points.data.find((p: { attributes: { customerPrice: string } }) => Number(p.attributes.customerPrice) === 0);
    await asc("POST", "/v1/appPriceSchedules", {
      data: {
        type: "appPriceSchedules",
        relationships: {
          app: { data: { type: "apps", id: a.id } },
          baseTerritory: { data: { type: "territories", id: "USA" } },
          manualPrices: { data: [{ type: "appPrices", id: "${free}" }] },
        },
      },
      included: [{
        type: "appPrices", id: "${free}", attributes: { startDate: null },
        relationships: { appPricePoint: { data: { type: "appPricePoints", id: free.id } } },
      }],
    });
    step("price", "free");
  } else {
    step("price", "already set");
  }

  try {
    await asc("GET", `/v1/apps/${a.id}/appAvailabilityV2`);
    step("availability", "already set; change it in App Store Connect if needed");
  } catch (e) {
    if (!(e instanceof AscError) || e.status !== 404) throw e;
    // Every territory must be listed: available in Europe, unavailable everywhere else.
    const territories: string[] = (await all("/v1/territories?limit=200")).map((t) => t.id);
    await asc("POST", "/v2/appAvailabilities", {
      data: {
        type: "appAvailabilities",
        attributes: { availableInNewTerritories: false },
        relationships: {
          app: { data: { type: "apps", id: a.id } },
          territoryAvailabilities: { data: territories.map((t) => ({ type: "territoryAvailabilities", id: `\${${t}}` })) },
        },
      },
      included: territories.map((t) => ({
        type: "territoryAvailabilities", id: `\${${t}}`,
        attributes: { available: TERRITORIES.includes(t) },
        relationships: { territory: { data: { type: "territories", id: t } } },
      })),
    });
    step("availability", `${TERRITORIES.length} territories in Europe`);
  }
}

async function md5Hex(bytes: Uint8Array): Promise<string> {
  const { crypto: stdCrypto } = await import("jsr:@std/crypto@1.0.4");
  const digest = await stdCrypto.subtle.digest("MD5", bytes);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function screenshots() {
  const a = await app();
  const version = await editableVersion(a.id);
  const dir = new URL("../../build/appstore/screenshots/", import.meta.url);
  const files = [...Deno.readDirSync(dir)].filter((f) => f.name.endsWith(".png")).map((f) => f.name).sort();
  const displayType = Deno.env.get("ASC_DISPLAY_TYPE") ?? "APP_IPHONE_67";

  for (const l of await all(`/v1/appStoreVersions/${version.id}/appStoreVersionLocalizations`)) {
    const sets = await all(`/v1/appStoreVersionLocalizations/${l.id}/appScreenshotSets`);
    let set = sets.find((s) => s.attributes.screenshotDisplayType === displayType);
    if (set) {
      for (const shot of await all(`/v1/appScreenshotSets/${set.id}/appScreenshots`)) {
        await asc("DELETE", `/v1/appScreenshots/${shot.id}`);
      }
    } else {
      set = (await asc("POST", "/v1/appScreenshotSets", {
        data: {
          type: "appScreenshotSets", attributes: { screenshotDisplayType: displayType },
          relationships: { appStoreVersionLocalization: { data: { type: "appStoreVersionLocalizations", id: l.id } } },
        },
      })).data;
    }

    for (const name of files) {
      const bytes = await Deno.readFile(new URL(name, dir));
      const reserved = (await asc("POST", "/v1/appScreenshots", {
        data: {
          type: "appScreenshots", attributes: { fileName: name, fileSize: bytes.length },
          relationships: { appScreenshotSet: { data: { type: "appScreenshotSets", id: set.id } } },
        },
      })).data;
      for (const op of reserved.attributes.uploadOperations) {
        const part = bytes.slice(op.offset, op.offset + op.length);
        const headers: Record<string, string> = {};
        for (const h of op.requestHeaders ?? []) headers[h.name] = h.value;
        const put = await fetch(op.url, { method: op.method, headers, body: part });
        if (!put.ok) throw new Error(`upload of ${name} failed: ${put.status}`);
      }
      await asc("PATCH", `/v1/appScreenshots/${reserved.id}`, {
        data: { type: "appScreenshots", id: reserved.id, attributes: { uploaded: true, sourceFileChecksum: await md5Hex(bytes) } },
      });
      step(`screenshot ${name} (${l.attributes.locale})`);
    }
  }
}

async function createVersion() {
  const a = await app();
  const versions = await all(`/v1/apps/${a.id}/appStoreVersions?filter[platform]=IOS`);
  const existing = versions.find((v) => v.attributes.versionString === VERSION);
  if (existing) {
    step("version already exists", `${VERSION} (${existing.attributes.appStoreState})`);
    return;
  }
  const created = await asc("POST", "/v1/appStoreVersions", {
    data: {
      type: "appStoreVersions",
      attributes: { platform: "IOS", versionString: VERSION, releaseType: RELEASE_TYPE },
      relationships: { app: { data: { type: "apps", id: a.id } } },
    },
  });
  step("version created", `${VERSION} (${created.data.attributes.appStoreState}, ${RELEASE_TYPE})`);
}

async function attachBuild(buildNumber: string) {
  const a = await app();
  const version = await editableVersion(a.id);
  for (let attempt = 0; attempt < 60; attempt++) {
    const builds = await asc(
      "GET",
      `/v1/builds?filter[app]=${a.id}&filter[version]=${buildNumber}&filter[preReleaseVersion.version]=${VERSION}`,
    );
    const build = builds.data[0];
    const state = build?.attributes.processingState;
    if (state === "VALID") {
      await asc("PATCH", `/v1/appStoreVersions/${version.id}/relationships/build`, {
        data: { type: "builds", id: build.id },
      });
      step("build", `${VERSION} (${buildNumber})`);
      return;
    }
    if (state === "INVALID" || state === "FAILED") throw new Error(`Build ${buildNumber} is ${state}`);
    console.log(`  build ${buildNumber}: ${state ?? "not there yet"}, waiting…`);
    await new Promise((r) => setTimeout(r, 30_000));
  }
  throw new Error(`Build ${buildNumber} didn't finish processing in 30 minutes`);
}

async function submit() {
  const a = await app();
  const version = await editableVersion(a.id);
  const open = await asc("GET", `/v1/reviewSubmissions?filter[app]=${a.id}&filter[state]=READY_FOR_REVIEW,UNRESOLVED_ISSUES`);
  const submission = open.data[0] ?? (await asc("POST", "/v1/reviewSubmissions", {
    data: {
      type: "reviewSubmissions", attributes: { platform: "IOS" },
      relationships: { app: { data: { type: "apps", id: a.id } } },
    },
  })).data;
  const items = await all(`/v1/reviewSubmissions/${submission.id}/items`);
  if (!items.some((i) => i.relationships?.appStoreVersion?.data?.id === version.id)) {
    await asc("POST", "/v1/reviewSubmissionItems", {
      data: {
        type: "reviewSubmissionItems",
        relationships: {
          reviewSubmission: { data: { type: "reviewSubmissions", id: submission.id } },
          appStoreVersion: { data: { type: "appStoreVersions", id: version.id } },
        },
      },
    });
  }
  await asc("PATCH", `/v1/reviewSubmissions/${submission.id}`, {
    data: { type: "reviewSubmissions", id: submission.id, attributes: { submitted: true } },
  });
  step("submitted for review", submission.id);
}

const [command, arg] = Deno.args;
try {
  switch (command) {
    case "version": await createVersion(); break;
    case "metadata": await metadata(); break;
    case "pricing": await pricing(); break;
    case "screenshots": await screenshots(); break;
    case "build": await attachBuild(arg ?? "12"); break;
    case "submit": await submit(); break;
    default: console.log("Usage: deno run -A ios/scripts/asc.ts version|metadata|pricing|screenshots|build <n>|submit");
  }
} catch (e) {
  console.error(`✗ ${e instanceof Error ? e.message : e}`);
  Deno.exit(1);
}
