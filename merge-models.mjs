#!/usr/bin/env node
/**
 * merge-models.mjs —— 用云端下发的模型清单覆盖配置档里的 models
 *
 * 背景：
 *   配置档（product.ai.json / product.cn.json）是从本机某一区域的 product.json
 *   派生的，所以 models 数组天然属于「派生时那个区域」。切到另一区域后，那批
 *   模型名在目标服务端可能根本不存在（例如 deepseek-v4-pro 只在国内版有），
 *   用户一选就卡在「思考中」。
 *
 *   客户端会把 <endpoint>/v3/config 的响应缓存到 <cfgDir>/cache/acc-product-config-v3-*.json，
 *   里面带着目标区域真正的模型清单。本脚本在切换时把它取出来替换掉配置档的 models。
 *
 * 用法：
 *   node merge-models.mjs --profile <in.json> --out <out.json> \
 *        --cache-dir <cfgDir/cache> --endpoint https://www.workbuddy.ai
 *
 * 输出（stdout 最后一行，供 PowerShell 解析）：
 *   CLOUD <数量>   用了云端清单
 *   LOCAL          没找到匹配的云端缓存，原样复制
 *
 * 退出码：0 成功（含 LOCAL 回退），1 参数/IO 错误
 */

import fs from 'node:fs';
import path from 'node:path';

function arg(name, fallback) {
  const i = process.argv.indexOf('--' + name);
  if (i < 0) return fallback;
  const v = process.argv[i + 1];
  return v === undefined || v.startsWith('--') ? fallback : v;
}

const profilePath = arg('profile');
const outPath = arg('out');
const cacheDir = arg('cache-dir');
const endpoint = arg('endpoint');

if (!profilePath || !outPath) {
  console.error('用法: node merge-models.mjs --profile <in> --out <out> [--cache-dir <dir>] [--endpoint <url>]');
  process.exit(1);
}

let profile;
try {
  profile = JSON.parse(fs.readFileSync(profilePath, 'utf8'));
} catch (e) {
  console.error(`读不了配置档 ${profilePath}: ${e.message}`);
  process.exit(1);
}

/** 在缓存目录里找一个 endpoint 匹配、且 models 非空的云端配置 */
function findCloudModels(dir, want) {
  if (!dir || !want) return null;
  let names;
  try {
    names = fs.readdirSync(dir);
  } catch {
    return null;
  }
  const files = names
    .filter((n) => /^acc-product-config-v3-.*\.json$/.test(n))
    .map((n) => {
      const p = path.join(dir, n);
      try {
        return { p, t: fs.statSync(p).mtimeMs };
      } catch {
        return null;
      }
    })
    .filter(Boolean)
    .sort((a, b) => b.t - a.t);

  const norm = (u) => String(u || '').trim().replace(/\/+$/, '').toLowerCase();

  for (const { p } of files) {
    let j;
    try {
      j = JSON.parse(fs.readFileSync(p, 'utf8'));
    } catch {
      continue;
    }
    if (norm(j.endpoint) !== norm(want)) continue;
    if (!Array.isArray(j.models) || j.models.length === 0) continue;
    if (!j.models.every((m) => m && typeof m.id === 'string')) continue;
    return j.models;
  }
  return null;
}

const cloud = findCloudModels(cacheDir, endpoint);

if (cloud) {
  profile.models = cloud;
  fs.writeFileSync(outPath, JSON.stringify(profile, null, 2) + '\n', 'utf8');
  console.log(`CLOUD ${cloud.length}`);
} else {
  fs.copyFileSync(profilePath, outPath);
  console.log('LOCAL');
}
