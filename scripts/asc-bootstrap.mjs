#!/usr/bin/env node
import { createHash } from "node:crypto";
import {
  AppStoreConnectError,
  createAppStoreConnectClient,
  loadAscAuth
} from "/Users/arimendelow/Projects/apple-distribution-kit/dist/index.js";

const configPath = "/Users/arimendelow/Library/Application Support/AppleDistributionKit/app-store-connect/config.json";
const auth = await loadAscAuth(configPath);
const client = createAppStoreConnectClient({ auth });

function resources(response) {
  return Array.isArray(response?.data) ? response.data : [];
}

function receipt(resource, attributes = []) {
  const selected = {};
  for (const key of attributes) selected[key] = resource?.attributes?.[key] ?? null;
  return { type: resource?.type ?? null, id: resource?.id ?? null, attributes: selected };
}

async function exactGet(path, query, predicate, label) {
  const matches = resources(await client.get(path, query)).filter(predicate);
  if (matches.length > 1) throw new Error(`Duplicate ${label} natural key`);
  return matches[0] ?? null;
}

async function createBundle(identifier, name) {
  const query = { "filter[identifier]": identifier, "filter[platform]": "IOS", limit: "2" };
  const isExpected = item => item.attributes?.identifier === identifier && ["IOS", "UNIVERSAL"].includes(item.attributes?.platform);
  let bundle = await exactGet("/v1/bundleIds", query, isExpected, "bundle ID");
  if (!bundle) {
    try {
      await client.request({
        method: "POST",
        path: "/v1/bundleIds",
        body: { data: { type: "bundleIds", attributes: { identifier, name, platform: "IOS" } } }
      });
    } catch (error) {
      if (!(error instanceof AppStoreConnectError) || error.status !== 409) throw error;
    }
    bundle = await exactGet("/v1/bundleIds", query, isExpected, "bundle ID");
  }
  if (!bundle) throw new Error("Bundle ID read-back failed");
  console.log(JSON.stringify({ operation: "bundle-id-ready", resource: receipt(bundle, ["identifier", "name", "platform"]) }));
}

async function createGroup(appId, name) {
  const find = async () => exactGet(`/v1/apps/${appId}/betaGroups`, { limit: "200" }, item => item.attributes?.name === name, "beta group");
  let group = await find();
  if (!group) {
    try {
      await client.request({
        method: "POST",
        path: "/v1/betaGroups",
        body: {
          data: {
            type: "betaGroups",
            attributes: { name, isInternalGroup: true, hasAccessToAllBuilds: false },
            relationships: { app: { data: { type: "apps", id: appId } } }
          }
        }
      });
    } catch (error) {
      if (!(error instanceof AppStoreConnectError) || error.status !== 409) throw error;
    }
    group = await find();
  }
  if (!group) throw new Error("Beta group read-back failed");
  const relatedApp = await client.get(`/v1/betaGroups/${group.id}/app`);
  if (relatedApp?.data?.id !== appId) throw new Error("Beta group app relationship mismatch");
  console.log(JSON.stringify({ operation: "beta-group-ready", resource: receipt(group, ["name", "isInternalGroup", "hasAccessToAllBuilds"]), appId }));
}

async function attachTester(appId, groupId, email) {
  const testers = resources(await client.get("/v1/betaTesters", { "filter[email]": email, limit: "2" }));
  if (testers.length !== 1) throw new Error(`Expected exactly one existing beta tester; found ${testers.length}`);
  const tester = testers[0];
  const state = tester.attributes?.inviteType ?? tester.attributes?.state ?? "existing";
  if (["NOT_INVITED", "REVOKED"].includes(state)) throw new Error(`Tester is not attachable: ${state}`);

  const current = resources(await client.get(`/v1/betaGroups/${groupId}/betaTesters`, { limit: "200" }));
  if (!current.some(item => item.id === tester.id)) {
    await client.request({
      method: "POST",
      path: `/v1/betaGroups/${groupId}/relationships/betaTesters`,
      body: { data: [{ type: "betaTesters", id: tester.id }] }
    });
  }
  const groupSide = resources(await client.get(`/v1/betaGroups/${groupId}/betaTesters`, { limit: "200" }));
  const testerSide = resources(await client.get(`/v1/betaTesters/${tester.id}/betaGroups`, { limit: "200" }));
  if (!groupSide.some(item => item.id === tester.id) || !testerSide.some(item => item.id === groupId)) {
    throw new Error("Tester/group relationship read-back failed");
  }
  console.log(JSON.stringify({
    operation: "tester-attached",
    appId,
    groupId,
    testerHash: createHash("sha256").update(tester.id).digest("hex"),
    emailHash: createHash("sha256").update(email.toLowerCase()).digest("hex"),
    state
  }));
}

const [command, ...args] = process.argv.slice(2);
switch (command) {
case "create-bundle":
  if (args.length !== 2) throw new Error("Usage: create-bundle <identifier> <name>");
  await createBundle(args[0], args[1]);
  break;
case "create-group":
  if (args.length !== 2) throw new Error("Usage: create-group <app-id> <name>");
  await createGroup(args[0], args[1]);
  break;
case "attach-tester":
  if (args.length !== 3) throw new Error("Usage: attach-tester <app-id> <group-id> <email>");
  await attachTester(args[0], args[1], args[2]);
  break;
default:
  throw new Error("Unknown command");
}
