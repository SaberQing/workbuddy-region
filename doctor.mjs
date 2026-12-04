#!/usr/bin/env node
/**
 * 体检：报告当前安装的区域状态、更新链与「手机远程连接」门控。
 *
 * 只读，不改任何文件。切换前后各跑一次，用来确认真的切过去了。
 *
 * 用法：
 *   node doctor.mjs
 *   node doctor.mjs --app-dir "D:\WorkBuddyAI"
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { REGION_DELTA, detectRegion } from './region-delta.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REL = path.join('app.asar.unpacked', 'cli', 'product.json');

const argv = process.argv.slice(2);
const flag = (n) => {
  const i = argv.indexOf(`--${n}`);
  return i >= 0 && i + 1 < argv.length && !argv[i + 1].startsWith('--') ? argv[i + 1] : null;
};

function candidateRoots() {
  const list = [];
  const push = (p) => { if (p && !list.includes(p)) list.push(p); };
  if (process.env.WORKBUDDY_HOME) push(process.env.WORKBUDDY_HOME);
  if (process.platform === 'win32') {
    const drives = ['C:', 'D:', 'E:', 'F:'];
    for (const drv of drives) {
      const base = `${drv}${path.sep}`;
      for (const name of ['WorkBuddyAI', 'WorkBuddy']) {
        push(path.join(base, name));
        push(path.join(base, 'Program Files', name));
        push(path.join(base, 'Program Files (x86)', name));
      }
    }
    const lad = process.env.LOCALAPPDATA;
    if (lad) for (const name of ['WorkBuddyAI', 'WorkBuddy']) push(path.join(lad, 'Programs', name));
    const scan = (dir) => {
      let ents;
      try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
      for (const e of ents) if (e.isDirectory() && /^WorkBuddy/i.test(e.name)) push(path.join(dir, e.name));
    };
    for (const drv of drives) {
      const base = `${drv}${path.sep}`;
      scan(base); scan(path.join(base, 'Program Files')); scan(path.join(base, 'Program Files (x86)'));
    }
    if (lad) scan(path.join(lad, 'Programs'));
  } else if (process.platform === 'darwin') {
    push('/Applications/WorkBuddy.app'); push('/Applications/WorkBuddyAI.app');
  } else {
    push(path.join(process.env.HOME ?? '', '.local', 'share', 'WorkBuddy')); push('/opt/WorkBuddy');
  }
  return list;
}

function candidatesUnder(root) {
  const out = [path.join(root, 'resources', REL), path.join(root, 'Contents', 'Resources', REL)];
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

function resolveLive(hint) {
  if (hint && /product\.json$/i.test(hint)) {
    try { if (fs.statSync(hint).isFile()) return { root: path.dirname(path.dirname(path.dirname(path.dirname(hint)))), live: hint }; } catch { /* 往下走 */ }
  }
  const hits = [];
  const roots = hint ? [hint] : candidateRoots();
  for (const root of roots) {
    for (const p of candidatesUnder(root)) {
      try { if (fs.statSync(p).isFile()) hits.push({ root, live: p }); } catch { /* next */ }
    }
  }
  if (!hits.length) return null;
  hits.sort((x, y) => versionOf(y.live).localeCompare(versionOf(x.live), undefined, { numeric: true }));
  return hits[0];
}

const found = resolveLive(flag('app-dir'));
if (!found) {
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
  console.error('    node doctor.mjs --app-dir "C:\\Users\\你的名字\\AppData\\Local\\Programs\\WorkBuddy"');
  console.error('  也可以设环境变量 WORKBUDDY_HOME 指向该目录。');
  console.error('  安装目录的特征：里面有 WorkBuddyAI.exe（或 WorkBuddy.exe）和 resources 文件夹。\n');
  process.exit(2);
}
const { root, live } = found;
const cfg = JSON.parse(fs.readFileSync(live, 'utf8'));
const region = detectRegion(cfg);
const isOversea = cfg.isOversea === true;

const pass = [];
const warn = [];
const fail = [];
const ok = (m) => pass.push(m);
const wn = (m) => warn.push(m);
const no = (m) => fail.push(m);

// ── 基本信息 ──────────────────────────────────────────────────────────────
console.log('WorkBuddy region doctor');
console.log('─'.repeat(56));
console.log(`安装目录   ${root}`);
console.log(`配置文件   ${live}  (${(fs.statSync(live).size / 1024).toFixed(0)} KB)`);
console.log(`区域       ${region === 'unknown' ? '无法判定' : `${REGION_DELTA[region].label} (${region})`}`);
console.log(`endpoint   ${cfg.endpoint}`);
console.log(`版本       ${cfg.genieVersion ?? '(未记录)'}`);
console.log(`数据目录   ${cfg.config?.customUserDataDir ?? cfg.dataFolderName ?? '(默认)'}`);

// ── 1. 区域自洽性 ─────────────────────────────────────────────────────────
if (region === 'unknown') {
  no('endpoint 既不是 .cn 也不是 .ai，文件可能被改坏');
} else {
  const wantsOversea = region === 'ai';
  if (isOversea === wantsOversea) ok(`isOversea=${isOversea} 与区域一致`);
  else no(`isOversea=${isOversea} 与区域 ${region} 矛盾，界面皮肤会错`);
}

// ── 2. 更新链 ─────────────────────────────────────────────────────────────
const expectedEp = region === 'unknown' ? null : REGION_DELTA[region].endpoint;
if (cfg.updates?.startupForceAutoUpdate) {
  no('updates.startupForceAutoUpdate 仍存在 —— 启动后会被 feed 强制更新，可能整体替换安装');
} else {
  ok('未启用强制自动更新');
}

// dataFolderName 不等于运行时的实际落点：5.12.3 写的是 .workbuddy，
// 但 binaries/plugins/cache 仍在 .workbuddy-ai（历史遗留）。两个都查。
const home = process.env.USERPROFILE ?? process.env.HOME ?? '';
const cfgCandidates = [...new Set([
  cfg.config?.customUserDataDir,
  cfg.dataFolderName,
  '.workbuddy-ai',
  '.workbuddy',
].filter(Boolean).map((n) => path.join(home, n)))];
const existingCfg = cfgCandidates.filter((p) => { try { return fs.statSync(p).isDirectory(); } catch { return false; } });
if (existingCfg.length > 1) {
  console.log(`实际目录   ${existingCfg.map((p) => path.basename(p)).join(' + ')}  ← dataFolderName 不决定运行时落点`);
}
const cfgDir = existingCfg.find((p) => { try { return fs.statSync(path.join(p, 'cache')).isDirectory(); } catch { return false; } })
  ?? existingCfg[0] ?? path.join(home, '.workbuddy');

// 更新端点缓存：任一目录里有就算数
let cachedEp = null;
for (const cd0 of existingCfg) {
  try {
    cachedEp = JSON.parse(fs.readFileSync(path.join(cd0, 'cache', 'update-endpoint.json'), 'utf8')).endpoint;
    break;
  } catch { /* 下一个 */ }
}
if (cachedEp) {
  if (cachedEp === expectedEp) ok(`update-endpoint.json 已同步 (${cachedEp})`);
  else wn(`update-endpoint.json 还是 ${cachedEp}，应为 ${expectedEp} —— 下次切换时会纠正`);
} else {
  wn('update-endpoint.json 尚未生成（首次运行后出现）');
}

// 服务端下发的产品配置缓存：切区后应清掉，否则首屏会显示对方区域内容
let spillCount = 0;
for (const cd0 of existingCfg) {
  try {
    spillCount += fs.readdirSync(path.join(cd0, 'cache')).filter((f) => /^acc-product-config-v3-.*\.json$/.test(f)).length;
  } catch { /* 没有 cache */ }
}
if (spillCount) wn(`cache 里有 ${spillCount} 个 acc-product-config 缓存，切区后应清理`);
else ok('无残留的服务端配置缓存');

// ── 3. 手机连接相关开关（本地 vs 云端下发）──────────────────────────────
// 权威在服务端：客户端会从 <endpoint>/v3/config 拉完整 productFeatures 覆盖本地，
// 缓存在 cache/acc-product-config-v3-*.json。这里只并排显示，不判定为问题。
console.log('\n手机连接相关开关（本地 vs 云端下发）：');
const pf = cfg.productFeatures ?? {};

let cloud = null;
try {
  const cd = path.join(cfgDir, 'cache');
  let best = null;
  for (const f of fs.readdirSync(cd)) {
    if (!/^acc-product-config-v3-.*\.json$/.test(f)) continue;
    const p = path.join(cd, f);
    const st = fs.statSync(p);
    if (!best || st.mtimeMs > best.mtimeMs) best = { p, st };
  }
  if (best) cloud = JSON.parse(fs.readFileSync(best.p, 'utf8'));
} catch { /* 没有缓存 */ }
const cpf = cloud?.productFeatures ?? null;

const gateKeys = [
  'MobileConnectAppOnly',
  'DisableWechatMiniProgramIntegration',
  'DisableAutomationWechatMiniProgramPush',
  'DisableWecomBotIntegration',
  'ChannelWechatKf',
  'Claw',
  'EnableClawChannelControl',
  'RemoteDeviceSwitch',
  'RemoteDesktop',
  'EnableWecomAibotCustomWsUrl',
];
const fmt = (o, k) => (o && Object.prototype.hasOwnProperty.call(o, k) ? String(o[k]).padEnd(8) : '(缺省)  ');
// 只显示两侧实际值：本地是兜底，云端才是联网后生效的那份。
for (const key of gateKeys) {
  const mark = cloud && Object.prototype.hasOwnProperty.call(cpf ?? {}, key) && fmt(pf, key) !== fmt(cpf, key) ? '  ← 两侧不一致' : '';
  console.log(`  ${key.padEnd(38)} 本地=${fmt(pf, key)}云端=${fmt(cpf, key)}${mark}`);
}

if (!cloud) {
  wn('还没有服务端配置缓存（未联网启动过）—— 此时本地值就是实际生效值');
} else {
  const inCloud = Object.keys(cpf ?? {});
  const onlyLocal = Object.keys(pf).filter((k) => !inCloud.includes(k));
  const onlyCloud = inCloud.filter((k) => !Object.prototype.hasOwnProperty.call(pf, k));
  console.log(`\n  productFeatures：本地 ${Object.keys(pf).length} 键，云端 ${inCloud.length} 键`);
  if (onlyCloud.length) console.log(`  云端独有 ${onlyCloud.length} 个（本地缺省，联网后由云端补上）`);
  if (onlyLocal.length) console.log(`  本地独有 ${onlyLocal.length} 个（云端未下发，可能是本版新增）`);
}

if (isOversea) wn('当前是国际版：若手机 App 是国内版，可能发现不了这台桌面端');

// ── 4. 登录态 ─────────────────────────────────────────────────────────────
const authDir = path.join(process.env.LOCALAPPDATA ?? path.join(process.env.HOME ?? '', 'AppData', 'Local'),
  'CodeBuddyExtension', 'Data', 'Public', 'auth');
try {
  const infos = fs.readdirSync(authDir).filter((f) => f.endsWith('.info'));
  console.log('\n登录态：');
  for (const f of infos) {
    const st = fs.statSync(path.join(authDir, f));
    console.log(`  ${f.padEnd(34)} ${String(st.size).padStart(7)} B  ${st.mtime.toISOString().slice(0, 16).replace('T', ' ')}`);
  }
  if (!infos.length) wn('auth 目录里没有任何登录态');
} catch {
  wn('auth 目录不存在（可能还没登录过）');
}

// ── 5. 备份卫生 ───────────────────────────────────────────────────────────
const cliDir = path.dirname(live);
const baks = fs.readdirSync(cliDir).filter((f) => /^product\.json\.bak-/.test(f));
if (baks.length > 3) wn(`备份 ${baks.length} 份，建议只留最近 2 份（每份约 380 KB）`);
else ok(`备份 ${baks.length} 份`);

// ── 汇总 ──────────────────────────────────────────────────────────────────
const show = (title, list, color) => {
  if (!list.length) return;
  console.log(`\n${title}`);
  for (const m of list) console.log(`  ${color} ${m}`);
};
show('通过：', pass, '✓');
show('注意：', warn, '!');
show('问题：', fail, '×');

console.log('\n' + '─'.repeat(56));
if (fail.length) {
  console.log('结论：有 ' + fail.length + ' 个问题需要处理。');
  process.exit(1);
}
console.log(warn.length ? '结论：可用，但有 ' + warn.length + ' 项提醒。' : '结论：全部检查通过。');
