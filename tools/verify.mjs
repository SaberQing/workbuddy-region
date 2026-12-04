#!/usr/bin/env node
/**
 * 仓库自检。跑这个能挡住三类最常见的回退：
 *   1. .ps1 丢了 UTF-8 BOM  → PowerShell 5.1 下中文全乱、语法直接报错
 *   2. .mjs 语法错误        → 用户 clone 下来一跑就崩
 *   3. 又写回硬编码绝对路径 → 别人机器上跑不了
 *
 * 用法: node tools/verify.mjs
 */
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PS1 = ['locale.ps1', 'menu.ps1', 'switch.ps1'];
const MJS = ['build-profiles.mjs', 'doctor.mjs', 'merge-models.mjs', 'region-delta.mjs', 'tools/verify.mjs'];

let failed = 0;
const ok = (m) => console.log(`  \u2713 ${m}`);
const bad = (m) => { failed++; console.log(`  \u2717 ${m}`); };

console.log('\nPowerShell 编码');
for (const f of PS1) {
  const p = path.join(ROOT, f);
  if (!fs.existsSync(p)) { bad(`${f} 不存在`); continue; }
  const buf = fs.readFileSync(p);
  if (buf[0] === 0xEF && buf[1] === 0xBB && buf[2] === 0xBF) ok(`${f}  带 BOM`);
  else bad(`${f}  缺 UTF-8 BOM —— PowerShell 5.1 会把中文按 GBK 读，直接语法报错`);
}

console.log('\nJavaScript 语法');
for (const f of MJS) {
  const p = path.join(ROOT, f);
  if (!fs.existsSync(p)) { bad(`${f} 不存在`); continue; }
  const r = spawnSync(process.execPath, ['--check', p], { encoding: 'utf8' });
  if (r.status === 0) ok(`${f}`);
  else bad(`${f}  ${r.stderr.split('\n').slice(0, 4).join(' ')}`);
}

console.log('\n入口脚本');
const cmd = path.join(ROOT, 'switch-menu.cmd');
if (!fs.existsSync(cmd)) bad('switch-menu.cmd 不存在');
else {
  const buf = fs.readFileSync(cmd);
  if (buf.every((b) => b < 0x80)) ok('switch-menu.cmd  纯 ASCII');
  else bad('switch-menu.cmd  含非 ASCII 字节 —— cmd 按 ANSI 代码页读，会乱码');
}

console.log('\n本机耦合');
const HARD = /[A-Za-z]:[\\/]{1,2}(Users[\\/]{1,2}[^"'\\/\s]|WorkBuddy)/;
for (const f of [...PS1, ...MJS.filter((x) => x !== 'tools/verify.mjs')]) {
  const p = path.join(ROOT, f);
  if (!fs.existsSync(p)) continue;
  const hits = fs.readFileSync(p, 'utf8').split('\n')
    .map((line, i) => [i + 1, line])
    .filter(([, line]) => HARD.test(line)
      && !line.trimStart().startsWith('#')
      && !line.trimStart().startsWith('//')
      && !line.trimStart().startsWith('*')
      // 帮助信息里的示例路径（含占位符）不算硬编码
      && !line.includes('你的名字')
      && !line.includes('yourname')
      && !line.includes('<安装目录>'));
  if (hits.length === 0) ok(`${f}  无硬编码路径`);
  else {
    bad(`${f}  出现 ${hits.length} 处硬编码路径`);
    for (const [n, line] of hits.slice(0, 3)) console.log(`      ${n}: ${line.trim().slice(0, 90)}`);
  }
}

console.log('\n版本库卫生');
const gi = path.join(ROOT, '.gitignore');
if (!fs.existsSync(gi)) bad('.gitignore 不存在');
else {
  const g = fs.readFileSync(gi, 'utf8');
  for (const [pat, why] of [['product.ai.json', '国际版完整配置'], ['product.cn.json', '国内版完整配置']]) {
    if (g.includes(pat)) ok(`.gitignore 排除 ${pat}`);
    else bad(`.gitignore 没有排除 ${pat}（${why}，属于第三方版权内容，不能提交）`);
  }
}

console.log('\n界面语言');
const loc = path.join(ROOT, 'locale.ps1');
if (!fs.existsSync(loc)) bad('locale.ps1 不存在 —— 两个 .ps1 都靠它取文案');
else {
  const lt = fs.readFileSync(loc, 'utf8');
  if (lt.includes('Get-SavedLang') && lt.includes('Save-Lang') && lt.includes('Get-UiText')) ok('locale.ps1  函数齐备');
  else bad('locale.ps1  缺少 Get-SavedLang / Save-Lang / Get-UiText');
  for (const f of ['menu.ps1', 'switch.ps1']) {
    const t = fs.readFileSync(path.join(ROOT, f), 'utf8');
    if (t.includes("'locale.ps1'")) ok(`${f}  已加载 locale.ps1`);
    else bad(`${f}  没有 dot-source locale.ps1，运行时会报 $T 未定义`);
  }
}
if (fs.readFileSync(gi, 'utf8').includes('lang.txt')) ok('.gitignore 排除 lang.txt');
else bad('.gitignore 没有排除 lang.txt（它是本机语言偏好，不该提交）');

console.log(failed === 0 ? '\n全部通过。\n' : `\n${failed} 项未通过。\n`);
process.exit(failed === 0 ? 0 : 1);
