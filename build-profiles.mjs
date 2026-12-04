#!/usr/bin/env node
/**
 * 从用户本机的 product.json 生成两份区域配置档。
 *
 * 这份脚本不携带任何原始配置：它读你机器上 WorkBuddy 的那份 product.json，
 * 按 region-delta.mjs 里的字段表做 patch，产出 profile.ai.json / profile.cn.json。
 *
 * 用法：
 *   node build-profiles.mjs                 # 自动探测安装位置
 *   node build-profiles.mjs --app-dir "D:\WorkBuddyAI"
 *   node build-profiles.mjs --models-from "C:\path\to\cn-product.json"   # 可选：合并国内模型清单
 *   node build-profiles.mjs --check         # 只报告当前是哪个区域，不写文件
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { REGION_DELTA, detectRegion } from './region-delta.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REL = path.join('app.asar.unpacked', 'cli', 'product.json');

// ── 参数 ──────────────────────────────────────────────────────────────────
const argv = process.argv.slice(2);
const flag = (name) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 && i + 1 < argv.length && !argv[i + 1].startsWith('--') ? argv[i + 1] : null;
};
const has = (name) => argv.includes(`--${name}`);
if (has('help') || has('h')) {
  console.log('用法: node build-profiles.mjs [--app-dir DIR] [--out-dir DIR] [--models-from FILE] [--check]');
  process.exit(0);
}

// ── 定位安装目录 ──────────────────────────────────────────────────────────
// WorkBuddy 5.12.x 把 resources/ 挪进了 versions/<ver>/，产品身份也从
// WorkBuddyAI 换成了 WorkBuddy。两种布局都要认，目录名也不能写死。
function candidateRoots() {
  const list = [];
  const push = (p) => { if (p && !list.includes(p)) list.push(p); };

  if (process.env.WORKBUDDY_HOME) push(process.env.WORKBUDDY_HOME);

  if (process.platform === 'win32') {
    const drives = ['C:', 'D:', 'E:', 'F:'];
    for (const drive of drives) {
      const d = `${drive}${path.sep}`;
      for (const name of ['WorkBuddyAI', 'WorkBuddy']) {
        push(path.join(d, name));
        push(path.join(d, 'Program Files', name));
        push(path.join(d, 'Program Files (x86)', name));
      }
    }
    const lad = process.env.LOCALAPPDATA;
    if (lad) for (const n of ['WorkBuddyAI', 'WorkBuddy']) push(path.join(lad, 'Programs', n));
    // 通配：各盘根与两个 Program Files 下凡是以 WorkBuddy 开头的目录
    const scan = (dir) => {
      let ents;
      try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
      for (const e of ents) {
        if (e.isDirectory() && /^WorkBuddy/i.test(e.name)) push(path.join(dir, e.name));
      }
    };
    for (const drive of drives) {
      const d = `${drive}${path.sep}`;
      scan(d);
      scan(path.join(d, 'Program Files'));
      scan(path.join(d, 'Program Files (x86)'));
    }
    if (lad) scan(path.join(lad, 'Programs'));
  } else if (process.platform === 'darwin') {
    push('/Applications/WorkBuddy.app');
    push('/Applications/WorkBuddyAI.app');
  } else {
    push(path.join(process.env.HOME ?? '', '.local', 'share', 'WorkBuddy'));
    push('/opt/WorkBuddy');
  }
  return list;
}

/** 某个根目录下所有可能的 product.json（扁平布局 + versions/<ver> 布局） */
function candidatesUnder(root) {
  const out = [
    path.join(root, 'resources', REL),
    path.join(root, 'Contents', 'Resources', REL),
  ];
  for (const vdir of [path.join(root, 'versions'), path.join(root, 'Contents', 'versions')]) {
    let names;
    try { names = fs.readdirSync(vdir); } catch { continue; }
    for (const name of names) {
      out.push(path.join(vdir, name, 'resources', REL));
      out.push(path.join(vdir, name, 'Resources', REL));
    }
  }
  return out;
}

const versionOf = (p) => (p.match(/[\\/](?:versions|Versions)[\\/]([^\\/]+)[\\/]/)?.[1] ?? '');

/** @returns {string|null} 指向 product.json 的绝对路径 */
function resolveLive(rootHint) {
  if (rootHint && /product\.json$/i.test(rootHint)) {
    try { if (fs.statSync(rootHint).isFile()) return rootHint; } catch { /* 往下走 */ }
  }
  const roots = rootHint ? [rootHint] : candidateRoots();
  const found = [];
  for (const root of roots) {
    for (const p of candidatesUnder(root)) {
      try { if (fs.statSync(p).isFile()) found.push(p); } catch { /* 继续找 */ }
    }
  }
  if (!found.length) return null;
  // 多个版本共存时取版本号最大的一份
  found.sort((x, y) => versionOf(y).localeCompare(versionOf(x), undefined, { numeric: true }));
  return found[0];
}

const live = resolveLive(flag('app-dir'));
if (!live) {
  const hint = flag('app-dir');
  console.error('\n  未检测到 WorkBuddy 安装。\n');
  if (hint) {
    console.error(`  你指定了 --app-dir "${hint}"，但里面没有：`);
    console.error('    resources/app.asar.unpacked/cli/product.json');
  } else {
    console.error('  已查找以下位置：');
    for (const r of candidateRoots()) console.error(`    ${r}`);
  }
  console.error('\n  如果你确认装过 WorkBuddy，用 --app-dir 指定安装目录：');
  console.error('    node build-profiles.mjs --app-dir "C:\\Users\\你的名字\\AppData\\Local\\Programs\\WorkBuddy"');
  console.error('  也可以设环境变量 WORKBUDDY_HOME 指向该目录。');
  console.error('  安装目录的特征：里面有 WorkBuddyAI.exe（或 WorkBuddy.exe）和 resources 文件夹。\n');
  process.exit(2);
}

const base = JSON.parse(fs.readFileSync(live, 'utf8'));
const current = detectRegion(base);

if (has('check')) {
  console.log(`安装路径 : ${live}`);
  console.log(`当前区域 : ${current}${current === 'unknown' ? '（无法判定）' : ` (${REGION_DELTA[current].label})`}`);
  console.log(`endpoint : ${base.endpoint}`);
  console.log(`auth.id  : ${base.authentication?.id}`);
  console.log(`版本     : ${base.genieVersion ?? '(未记录)'}`);
  process.exit(0);
}

// ── 核心：把 base 改造成某个区域 ─────────────────────────────────────────
/**
 * @param {any} src 原始 product.json 对象
 * @param {'ai'|'cn'} region
 * @param {{ models?: any[] }} [opts]
 */
function applyRegion(src, region, opts = {}) {
  const d = REGION_DELTA[region];
  const out = structuredClone(src);

  // 端点：同时决定服务端与更新源
  out.endpoint = d.endpoint;
  out.stagingEndpoint = d.stagingEndpoint;
  out.officialEndpoints = structuredClone(d.officialEndpoints);

  // isOversea 是渲染层与更新源的总开关
  if (d.isOversea === null) delete out.isOversea;
  else out.isOversea = d.isOversea;

  // 认证：换 id 让两套登录态并存（不同 id → 不同 .info 文件）
  out.authentication = {
    ...out.authentication,
    id: d.authentication.id,
    type: d.authentication.type,
    attributes: { ...out.authentication?.attributes, ...structuredClone(d.authentication.attributes) },
  };

  // 风控埋点渠道
  if (out.config?.turingSdk) out.config.turingSdk.channelId = d.turingSdkChannelId;

  // 强制自动更新会让国内 feed（版本更低）把整个安装替换掉，必须去掉
  if (out.updates) delete out.updates.startupForceAutoUpdate;

  // 功能开关不动：权威在服务端（<endpoint>/v3/config 会下发并覆盖）。
  // 本地这份只是首次启动、尚未联网时的兜底，改它没有实际效果，反而制造噪音。

  // 模型清单：默认不动，服务端 /v3/config 会下发覆盖
  if (opts.models) out.models = opts.models;

  return out;
}

let cnModels = null;
if (flag('models-from')) {
  const mf = flag('models-from');
  let src;
  try {
    src = JSON.parse(fs.readFileSync(mf, 'utf8'));
  } catch (e) {
    console.error(`\n  --models-from 读不出来：${mf}`);
    console.error(`  原因：${e.code === 'ENOENT' ? '文件不存在' : e instanceof SyntaxError ? '不是合法的 JSON' : e.message}\n`);
    process.exit(2);
  }
  const arr = Array.isArray(src) ? src : src.models;
  if (!Array.isArray(arr)) {
    console.error(`\n  --models-from 指向的 JSON 里没有 models 数组：${mf}`);
    console.error('  可以直接传一份 product.json，或传形如 ["model-a","model-b"] 的数组。\n');
    process.exit(2);
  }
  cnModels = arr;
  console.log(`合并模型清单：${arr.length} 条（来自 ${mf}）`);
}

const outDir = path.resolve(flag('out-dir') ?? HERE);
fs.mkdirSync(outDir, { recursive: true });
const ai = applyRegion(base, 'ai');
const cn = applyRegion(base, 'cn', { models: cnModels });

const write = (name, obj) => {
  const p = path.join(outDir, name);
  fs.writeFileSync(p, JSON.stringify(obj, null, 2), 'utf8');
  console.log(`  ${name.padEnd(20)} ${(fs.statSync(p).size / 1024).toFixed(0)} KB`);
};

console.log(`基准文件 : ${live}`);
console.log(`当前区域 : ${current}`);
console.log('生成配置档：');
write('product.ai.json', ai);
write('product.cn.json', cn);

// ── 自检 ──────────────────────────────────────────────────────────────────
const rows = [
  ['ai  endpoint', ai.endpoint],
  ['ai  isOversea', ai.isOversea],
  ['ai  auth.id', ai.authentication.id],
  ['ai  officialEndpoints', ai.officialEndpoints.length],
  ['cn  endpoint', cn.endpoint],
  ['cn  isOversea', cn.isOversea],
  ['cn  auth.id', cn.authentication.id],
  ['cn  officialEndpoints', cn.officialEndpoints.length],
  ['cn  productFeatures 键数', Object.keys(cn.productFeatures ?? {}).length],
  ['cn  startupForceAutoUpdate', cn.updates?.startupForceAutoUpdate],
];
console.log('\n自检：');
for (const [k, v] of rows) console.log(`  ${k.padEnd(30)} = ${JSON.stringify(v)}`);

// 断言：安装期身份与数据目录必须两版一致，否则会变成「第二个产品」
const mustSame = [
  'productName', 'applicationName', 'dataFolderName',
  'win32x64AppId', 'win32MutexName', 'deepLinkSchemes', 'genieVersion',
];
const drifted = mustSame.filter((k) => JSON.stringify(ai[k]) !== JSON.stringify(cn[k]));
const problems = [];

if (drifted.length) problems.push(`应保持一致却被改动：${drifted.join(', ')}`);
if (ai.endpoint === cn.endpoint) problems.push('两版 endpoint 相同，区域没有真正切开');
if (cn.isOversea === true) problems.push('国内版仍带 isOversea=true，会被判为国际版');
if (cn.authentication.id === ai.authentication.id) problems.push('两版 auth.id 相同，切换会覆盖登录态');

if (problems.length) {
  console.error('\n✗ 自检失败：');
  for (const p of problems) console.error(`  - ${p}`);
  process.exit(1);
}
console.log('\n✓ 安装期身份一致、两版区域已切开、登录态互不覆盖');
