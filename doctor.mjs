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
import { REGION_DELTA, FEATURE_DELTA, detectRegion } from './region-delta.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REL = path.join('app.asar.unpacked', 'cli', 'product.json');

const argv = process.argv.slice(2);
const flag = (n) => {
  const i = argv.indexOf(`--${n}`);
  return i >= 0 && i + 1 < argv.length && !argv[i + 1].startsWith('--') ? argv[i + 1] : null;
};

function candidateRoots() {
  const list = [];
  if (process.env.WORKBUDDY_HOME) list.push(process.env.WORKBUDDY_HOME);
  if (process.platform === 'win32') {
    for (const d of ['C:', 'D:', 'E:', 'F:']) {
      for (const n of ['WorkBuddyAI', 'WorkBuddy']) {
        list.push(path.join(`${d}${path.sep}`, n));
        list.push(path.join(`${d}${path.sep}`, 'Program Files', n));
      }
    }
  } else if (process.platform === 'darwin') {
    list.push('/Applications/WorkBuddy.app', '/Applications/WorkBuddyAI.app');
  } else {
    list.push(path.join(process.env.HOME ?? '', '.local', 'share', 'WorkBuddy'), '/opt/WorkBuddy');
  }
  return list;
}

function resolveLive(hint) {
  for (const root of hint ? [hint] : candidateRoots()) {
    for (const p of [
      path.join(root, 'resources', REL),
      path.join(root, 'Contents', 'Resources', REL),
    ]) {
      try { if (fs.statSync(p).isFile()) return { root, live: p }; } catch { /* next */ }
    }
  }
  return null;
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

const cfgDir = path.join(
  process.env.USERPROFILE ?? process.env.HOME ?? '',
  cfg.config?.customUserDataDir ?? cfg.dataFolderName ?? '.workbuddy',
);
const updateFile = path.join(cfgDir, 'cache', 'update-endpoint.json');
let cachedEp = null;
try { cachedEp = JSON.parse(fs.readFileSync(updateFile, 'utf8')).endpoint; } catch { /* 未生成 */ }
if (cachedEp) {
  if (cachedEp === expectedEp) ok(`update-endpoint.json 已同步 (${cachedEp})`);
  else wn(`update-endpoint.json 还是 ${cachedEp}，应为 ${expectedEp} —— 下次切换时会纠正`);
} else {
  wn('update-endpoint.json 尚未生成（首次运行后出现）');
}

// 服务端下发的产品配置缓存（切区后应清掉，否则首屏显示对方区域内容）
try {
  const spill = fs.readdirSync(path.join(cfgDir, 'cache')).filter((f) => /^acc-product-config-v3-.*\.json$/.test(f));
  if (spill.length) wn(`cache 里有 ${spill.length} 个 acc-product-config 缓存，切区后应清理`);
  else ok('无残留的服务端配置缓存');
} catch { /* cache 目录不存在 */ }

// ── 3. 手机远程连接门控 ───────────────────────────────────────────────────
console.log('\n手机远程连接门控：');
const pf = cfg.productFeatures ?? {};
const gate = [
  ['MobileConnectAppOnly', FEATURE_DELTA.MobileConnectAppOnly],
  ['DisableWechatMiniProgramIntegration', FEATURE_DELTA.DisableWechatMiniProgramIntegration],
  ['DisableAutomationWechatMiniProgramPush', FEATURE_DELTA.DisableAutomationWechatMiniProgramPush],
  ['DisableWecomBotIntegration', FEATURE_DELTA.DisableWecomBotIntegration],
  ['ChannelWechatKf', FEATURE_DELTA.ChannelWechatKf],
];
for (const [key, pair] of gate) {
  const has = Object.prototype.hasOwnProperty.call(pf, key);
  const val = has ? JSON.stringify(pf[key]) : '(缺省)';
  const cn = pair.cn === null ? '(缺省)' : JSON.stringify(pair.cn);
  console.log(`  ${key.padEnd(38)} = ${String(val).padEnd(10)} 国内版应为 ${cn}`);
}

if (pf.MobileConnectAppOnly === true) {
  no('MobileConnectAppOnly=true：只允许官方 App 连接，微信小程序通道被挡');
} else {
  ok('未限制为仅 App 连接');
}
for (const key of ['DisableWechatMiniProgramIntegration', 'DisableAutomationWechatMiniProgramPush', 'DisableWecomBotIntegration']) {
  if (pf[key] === true) no(`${key}=true：该通道被显式关闭`);
}
if (isOversea) {
  wn('当前是国际版：手机端走 .cn 服务端发现桌面，国际版接不上');
}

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
