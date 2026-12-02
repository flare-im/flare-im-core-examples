import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { test } from 'node:test';
import { NativeCallMap } from '../../../../flare-im-core-sdk/packages/flare-core-typescript-sdk/src/generated/contract/bridge_contract';

const appRoot = join(import.meta.dirname, '..');
const swiftBridge = 'ios/FlareCoreRnApp/FlareImCoreSdk.swift';

function read(path: string): string {
  return readFileSync(join(appRoot, path), 'utf8');
}

test('React Native app exposes FlareImCoreSdk native module on Android and iOS', () => {
  const androidModulePath = 'android/app/src/main/java/com/flarecorernapp/FlareImCoreSdkModule.kt';
  const androidPackagePath = 'android/app/src/main/java/com/flarecorernapp/FlareImCoreSdkPackage.kt';
  const iosBridgePath = 'ios/FlareCoreRnApp/FlareImCoreSdkBridge.m';

  assert.equal(existsSync(join(appRoot, androidModulePath)), true);
  assert.equal(existsSync(join(appRoot, androidPackagePath)), true);
  assert.equal(existsSync(join(appRoot, swiftBridge)), true);
  assert.equal(existsSync(join(appRoot, iosBridgePath)), true);

  const androidModule = read(androidModulePath);
  assert.match(androidModule, /class FlareImCoreSdkModule/);
  assert.match(androidModule, /override fun getName\(\): String = "FlareImCoreSdk"/);
  assert.match(androidModule, /@ReactMethod\s+fun invoke\(/);
  assert.match(androidModule, /JniNativeBridge\(\)/);

  const androidPackage = read(androidPackagePath);
  assert.match(androidPackage, /class FlareImCoreSdkPackage/);
  assert.match(androidPackage, /FlareImCoreSdkModule\(reactContext\)/);

  const mainApplication = read('android/app/src/main/java/com/flarecorernapp/MainApplication.kt');
  assert.match(mainApplication, /add\(FlareImCoreSdkPackage\(\)\)/);

  const settings = read('android/settings.gradle');
  assert.match(settings, /include ':flare-core-android-sdk'/);
  assert.match(settings, /include ':flare-core-android-lifecycle'/);

  const androidBuild = read('android/app/build.gradle');
  assert.match(androidBuild, /implementation\(project\(":flare-core-android-sdk"\)\)/);

  const androidSdkBuild = read('../../../flare-im-core-sdk/packages/flare-core-android-sdk/build.gradle.kts');
  assert.match(androidSdkBuild, /FLARE_SDK_PRODUCT_DIST/);
  assert.match(androidSdkBuild, /resolve\("android"\)/);
  assert.doesNotMatch(androidSdkBuild, /abiFilters \+= "arm64-v8a"/);

  const iosModule = read(swiftBridge);
  assert.match(iosModule, /@objc\(FlareImCoreSdk\)/);
  assert.match(iosModule, /func invoke\([\s\S]*_ operation: String,[\s\S]*requestJson: String/);
  assert.match(iosModule, /diagnostics\.ffi_contract_version/);
  assert.doesNotMatch(iosModule, /flare_sdk_state|connection\.get_state/);

  const iosBridge = read(iosBridgePath);
  assert.match(iosBridge, /RCT_EXTERN_MODULE\(FlareImCoreSdk, NSObject\)/);
  assert.match(iosBridge, /RCT_EXTERN_METHOD\(invoke:/);
});

const ffiLibrary = process.env.FLARE_CORE_FFI_DYLIB;
test('iOS Swift bridge loads v3 and returns the complete async connection status', {
  skip: process.platform !== 'darwin' || !ffiLibrary ? 'Requires macOS and FLARE_CORE_FFI_DYLIB' : false,
}, () => {
  const root = mkdtempSync(join(tmpdir(), 'flare-rn-abi-'));
  try {
    const react = join(root, 'React');
    mkdirSync(react);
    // The macOS harness only needs React Native's promise block declarations.
    writeFileSync(join(react, 'RCTBridgeModule.h'), `#import <Foundation/Foundation.h>
typedef void (^RCTPromiseResolveBlock)(id result);
typedef void (^RCTPromiseRejectBlock)(NSString *code, NSString *message, NSError *error);
`);
    writeFileSync(join(react, 'module.modulemap'), 'module React { header "RCTBridgeModule.h" export * }\n');
    const executable = join(root, 'bridge-smoke');
    execFileSync('xcrun', [
      'swiftc', '-I', root, '-I', react, '-I', join(appRoot, '../../../flare-im-core-sdk/native/abi'),
      '-module-cache-path', join(root, 'modules'), '-import-objc-header',
      join(appRoot, 'ios/FlareCoreRnApp/FlareCoreRnApp-Bridging-Header.h'),
      join(appRoot, swiftBridge), join(appRoot, 'tests/NativeBridgeSmoke.swift'), '-o', executable,
    ], { timeout: 60_000 });

    const config = {
      environment: 'development',
      sdkConfig: {
        tenantId: 'rn-abi-test', deviceId: 'rn-abi-test', dataUrl: join(root, 'data'),
        endpoints: { baseUrl: 'http://127.0.0.1:9', websocketUrl: 'ws://127.0.0.1:9' },
      },
    };
    const calls = ([
      [NativeCallMap.diagnosticsFfiContractVersion, {}],
      [NativeCallMap.sdkCreate, {}],
      [NativeCallMap.sdkInit, config],
      [NativeCallMap.connectionGetStatus, {}],
      [NativeCallMap.sdkDispose, {}],
    ] as const).map(([descriptor, request]) => ({
      operation: descriptor.operation,
      descriptorJson: JSON.stringify(descriptor),
      requestJson: JSON.stringify(request),
    }));
    const replies = execFileSync(executable, [resolve(ffiLibrary!)], {
      encoding: 'utf8', input: JSON.stringify(calls), timeout: 15_000,
    }).trim().split('\n').map(line => JSON.parse(line));
    const [version, created, initialized, status, disposed] = replies;
    assert.equal(replies.length, calls.length);
    assert.deepEqual(version, { version: 'flare-im-core-ffi/v8' });
    assert.ok(Number.isSafeInteger(created.handle) && created.handle > 0, 'created a native handle');
    assert.equal(initialized, null);
    assert.deepEqual(status, {
      attempt: 0, developmentMode: true, endpointRevision: 1, nextRetryAt: null, phase: 'idle',
      protocol: null, quality: null, reason: null, rttMs: null,
    });
    assert.equal(disposed, null);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('TypeScript native host passes the generated descriptor to React Native modules', () => {
  const sdkBridge = read('../../../flare-im-core-sdk/packages/flare-core-typescript-sdk/src/generated/bridge/ffiNativeBridge.ts');
  const sdkBridgeTemplate = read('../../../flare-im-core-engine/xtask/templates/bridge/typescript/bridge/ffiNativeBridge.ts');

  for (const source of [sdkBridge, sdkBridgeTemplate]) {
    assert.match(source, /invoke\(operation: string, requestJson: string, descriptorJson\?: string\)/);
    assert.match(source, /JSON\.stringify\(descriptor\)/);
    assert.match(source, /host\.invoke\(descriptor\.operation, payload, descriptorJson\)/);
  }
});

test('React Native initializes with bundled endpoints and keeps sign-in focused on credentials', () => {
  const service = read('src/application/sdk/rnWorkbenchSdkService.ts');
  const loginScreen = read('src/components/auth/LoginScreen.tsx');
  const types = read('src/types.ts');
  const packageJson = read('package.json');
  const indexJs = read('index.js');

  assert.match(service, /userId:\s*'11'/);
  assert.match(service, /endpoints:\s*buildCoreEndpoints\(\)/);
  assert.match(service, /client\.connection\.getStatus\(\)/);
  // The forbidden names are spelled from parts, so this test does not trip the repository grep gate it mirrors.
  const addressField = new RegExp(`\\b(${['ws', 'quic', 'http', 'gateway'].map((prefix) => `${prefix}Url`).join('|')})\\b`);
  for (const source of [service, loginScreen, types]) {
    assert.doesNotMatch(source, addressField);
    assert.doesNotMatch(source, /transportMode|transportPolicy|protocolRaceOrder|tlsCaCertPath/);
  }
  assert.doesNotMatch(service, new RegExp(['notify' + 'NetworkChange', 'setHeartbeat' + 'AppState', 'getConnection' + 'State'].join('|')));
  assert.match(loginScreen, /Token 将根据用户 ID 自动生成/);
  assert.doesNotMatch(loginScreen, /粘贴 dev token|Token\s*</);
  assert.match(packageJson, /sync:dev-token-secret/);
  assert.match(packageJson, /scripts\/sync-dev-token-secret\.js/);
  assert.match(packageJson, /"sync:endpoints-config":\s*"node scripts\/sync-endpoints-config\.js"/);
  assert.match(indexJs, /__FLARE_CORE_ENDPOINTS_JSON__ = require\('\.\/\.generated\/flare-endpoints\.json'\)\.json/);
});
