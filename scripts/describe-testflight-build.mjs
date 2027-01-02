// Write what is new in a build on TestFlight, under "What to Test", where testers read it.
//
// Usage: describe-testflight-build.mjs <bundle ID> <build number> <file with the text>
//
// The key comes from the environment: KEY, KEY_ID and ISSUER_ID, as in testflight.yml.
//
// Apple lists a build some minutes after its upload, so this waits for it. It doesn't wait until
// the build is ready, so that the text is there before testers are told about it.

import { createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";
import { setTimeout as sleep } from "node:timers/promises";

const API = "https://api.appstoreconnect.apple.com/v1";
const WAIT = 30_000;
const DEADLINE = Date.now() + 40 * 60_000;

// Apple takes no more than this, and refuses "<" and emoji.
const LONGEST = 4000;

const { KEY, KEY_ID, ISSUER_ID } = process.env;
const [bundleID, buildNumber, file] = process.argv.slice(2);

/** Make a token, which Apple accepts for 20 minutes at most. */
function token() {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = encode({ alg: "ES256", kid: KEY_ID, typ: "JWT" });
  const body = encode({ iss: ISSUER_ID, iat: now, exp: now + 600, aud: "appstoreconnect-v1" });
  const signature = sign("sha256", Buffer.from(`${head}.${body}`), {
    key: createPrivateKey(KEY),
    dsaEncoding: "ieee-p1363",
  });
  return `${head}.${body}.${signature.toString("base64url")}`;
}

/** Ask Apple, and return the data of the answer. */
async function request(method, path, data) {
  const response = await fetch(API + path, {
    method,
    headers: { Authorization: `Bearer ${token()}`, "Content-Type": "application/json" },
    body: data && JSON.stringify({ data }),
  });
  const answer = await response.json();
  if (!response.ok) {
    const reasons = (answer.errors ?? []).map((error) => error.detail ?? error.title);
    throw new Error(`${method} ${path.split("?")[0]}: ${response.status} ${reasons.join(" ")}`);
  }
  return answer.data;
}

/** Leave out what Apple refuses, and the last lines if there are too many. */
function accepted(text) {
  const lines = text.replace(/<|\p{Extended_Pictographic}|\u{FE0F}/gu, "").trim().split("\n");
  while (Buffer.byteLength(lines.join("\n")) > LONGEST) lines.pop();
  return lines.join("\n");
}

const whatsNew = accepted(readFileSync(file, "utf8"));

const apps = await request("GET", `/apps?filter[bundleId]=${encodeURIComponent(bundleID)}`);
// The filter also finds IDs that only begin with this one.
const app = apps.find((found) => found.attributes.bundleId === bundleID);
if (!app) throw new Error(`App Store Connect has no app ${bundleID}.`);

let build;
while (true) {
  const query = `filter[app]=${app.id}&filter[version]=${encodeURIComponent(buildNumber)}`;
  [build] = await request("GET", `/builds?${query}`);
  if (build) break;
  if (Date.now() > DEADLINE) throw new Error(`Build ${buildNumber} didn't appear in time.`);
  console.log(`Build ${buildNumber} isn't listed yet.`);
  await sleep(WAIT);
}

const texts = await request("GET", `/builds/${build.id}/betaBuildLocalizations`);
for (const { type, id } of texts) {
  await request("PATCH", `/betaBuildLocalizations/${id}`, { type, id, attributes: { whatsNew } });
}
if (texts.length === 0) {
  await request("POST", "/betaBuildLocalizations", {
    type: "betaBuildLocalizations",
    attributes: { locale: app.attributes.primaryLocale, whatsNew },
    relationships: { build: { data: { type: "builds", id: build.id } } },
  });
}
console.log(`Build ${buildNumber} now says:\n${whatsNew}`);
