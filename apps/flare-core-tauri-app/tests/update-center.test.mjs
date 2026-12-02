import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";

const appRoot = join(import.meta.dirname, "..");
const sharedRoot = join(appRoot, "../../shared/vue-reference");
const read = (path) => readFileSync(path, "utf8");

const conf = JSON.parse(read(join(appRoot, "src-tauri/tauri.conf.json")));
const capability = JSON.parse(read(join(appRoot, "src-tauri/capabilities/default.json")));
const rust = read(join(appRoot, "src-tauri/src/main.rs"));
const cargo = read(join(appRoot, "src-tauri/Cargo.toml"));

test("the updater key only exists at build time", () => {
  assert.equal(conf.plugins?.updater, undefined);
  assert.match(rust, /contains_key\("updater"\)/);
});

test("the app turns on no macOS private API", () => {
  assert.equal(conf.app?.macOSPrivateApi, undefined);
  assert.doesNotMatch(cargo, /macos-private-api/);
});

test("the window may use the installer", () => {
  for (const permission of ["updater:default", "process:allow-restart"]) {
    assert.ok(capability.permissions.includes(permission), permission);
  }
});

test("a store build can open its store page", () => {
  const runtime = read(join(appRoot, "src/integration/referenceRuntime.ts"));
  const scoped = capability.permissions.find((permission) => permission.identifier === "opener:allow-open-url");
  assert.match(runtime, /^\s*openUrl,$/m);
  assert.deepEqual(scoped?.allow?.map((entry) => entry.url), ["macappstore://*", "ms-windows-store://*", "itms-apps://*"]);
});

test("a store build says so to the core and leaves the updater alone", () => {
  const runtime = read(join(appRoot, "src/integration/referenceRuntime.ts"));
  assert.match(runtime, /import\.meta\.env\.VITE_FLARE_DISTRIBUTION/);
  assert.match(runtime, /app: \{ build, channel, \.\.\.\(distribution \? \{ distribution \} : \{\}\) \}/);
  assert.match(runtime, /!isStoreDistribution\(distribution\)/);
});

test("the app only wires the update center", () => {
  const app = read(join(sharedRoot, "ReferenceApp.vue"));
  const login = read(join(sharedRoot, "workbench/app/components/FlareLoginScreen.vue"));
  const chat = read(join(sharedRoot, "workbench/app/components/FlareChatWorkspace.vue"));
  const chatActions = read(join(sharedRoot, "workbench/app/message-enhancements/useChatMessageActions.ts"));
  const composer = read(join(sharedRoot, "workbench/app/message-enhancements/useChatComposer.ts"));
  const layout = read(join(sharedRoot, "workbench/app/components/FlareWorkbenchLayout.vue"));
  const settings = read(join(sharedRoot, "workbench/app/components/WorkbenchSettingsSheet.vue"));
  const moreActions = read(join(sharedRoot, "workbench/app/components/WorkbenchMoreActions.vue"));
  const conversations = read(join(sharedRoot, "workbench/app/components/FlareConversationsPanel.vue"));
  assert.match(app, /update: updates\.update/);
  assert.match(login, /updates\.refresh\(\)/);
  assert.match(login, /sdk\.initBeforeSignIn\(\)/);
  assert.match(chat, /:read-only="updates\.readOnly\.value"/);
  assert.match(chat, /useChatComposer\(/);
  assert.match(composer, /composer\.readOnlyUpdate/);
  assert.match(layout, /<WorkbenchSettingsSheet/);
  assert.match(settings, /badge: updates\.badge\.value/);
  assert.match(layout, /<WorkbenchMoreActions/);
  assert.match(moreActions, /class="more-action-dot"/);
  assert.match(conversations, /:more-dot="updates\.badge\.value"/);
  assert.match(chat, /updateBadge: updates\.badge/);
  assert.match(chatActions, /id: 'more',.*dot: updateBadge\.value/);
});
