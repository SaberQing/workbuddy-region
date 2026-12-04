/**
 * 区域差异表 —— 本项目的全部「知识」都在这个文件里。
 *
 * 设计原则：这里只存**事实性字段值**（URL、认证标识、布尔开关），
 * 不含任何完整的 product.json。用户本机的那份文件才是数据源，
 * 我们只对其做字段级 patch。
 *
 * `null` 在本表中统一表示「该键在目标区域不存在，应删除」。
 */

/** 国内版本（CN）与国际版本（AI）之间真正不同的字段。 */
export const REGION_DELTA = {
  cn: {
    label: '国内版',
    endpoint: 'https://www.workbuddy.cn',
    stagingEndpoint: 'https://staging.workbuddy.cn',
    officialEndpoints: [
      'https://www.workbuddy.cn',
      'https://staging.workbuddy.cn',
      'https://wb.tencentbuddy.com',
      'https://copilot.tencent.com',
      'https://staging-copilot.tencent.com',
      'https://www.codebuddy.ai',
      'https://staging-codebuddy.tencent.com',
    ],
    // 唯一硬开关：存在且为 true 时，更新源强制走 stagingEndpoint，
    // 且渲染层 data-is-chinese-version 被置为 false（国际皮肤）。
    isOversea: null,
    authentication: {
      id: 'workbuddy-desktop',
      type: 'account-scoped-external-link',
      attributes: {
        platform: 'workbuddy',
        internalDomain: [
          'copilot.tencent.com',
          'staging-copilot.tencent.com',
          'www.codebuddy.cn',
          'staging.codebuddy.cn',
          'www.workbuddy.cn',
          'staging.workbuddy.cn',
        ],
        externalDomain: ['www.codebuddy.ai', 'staging-codebuddy.tencent.com'],
        iOADomain: [
          'tencent.sso.copilot.tencent.com',
          'tencent.sso.copilot-staging.tencent.com',
          'tencent.sso.codebuddy.cn',
          'tencent.staging-sso.codebuddy.cn',
        ],
        cloudHostedDomain: [
          '*.sso.copilot.tencent.com',
          '*.sso.copilot-staging.tencent.com',
          '*.copilot.qq.com',
          '*.copilot-staging.qq.com',
          '*.sso.codebuddy.cn',
          '*.staging-sso.codebuddy.cn',
        ],
      },
    },
    turingSdkChannelId: 109144,
  },

  ai: {
    label: '国际版',
    endpoint: 'https://www.workbuddy.ai',
    // 注意：国际版的 staging 并不在 .ai 域，而是 codebuddy.tencent.com。
    // isOversea=true 时更新源会强制走这里，写错会导致更新检查 404。
    stagingEndpoint: 'https://staging-codebuddy.tencent.com',
    officialEndpoints: [
      'https://copilot.tencent.com',
      'https://staging-copilot.tencent.com',
      'https://www.codebuddy.ai',
      'https://staging-codebuddy.tencent.com',
    ],
    isOversea: true,
    authentication: {
      id: 'workbuddy-desktop-ai',
      type: 'cli-external-link',
      attributes: {
        platform: 'workbuddy-ai',
        internalDomain: [
          'copilot.tencent.com',
          'staging-copilot.tencent.com',
          'www.codebuddy.cn',
        ],
        externalDomain: [
          'www.codebuddy.ai',
          'staging-codebuddy.tencent.com',
          'www.workbuddy.ai',
          'staging.workbuddy.ai',
        ],
        iOADomain: [
          'tencent.sso.copilot.tencent.com',
          'tencent.sso.copilot-staging.tencent.com',
          'tencent.sso.codebuddy.cn',
          'tencent.staging-sso.codebuddy.cn',
        ],
        cloudHostedDomain: [
          '*.sso.copilot.tencent.com',
          '*.sso.copilot-staging.tencent.com',
          '*.copilot.qq.com',
          '*.copilot-staging.qq.com',
          '*.sso.codebuddy.cn',
          '*.staging-sso.codebuddy.cn',
        ],
      },
    },
    turingSdkChannelId: 400111,
  },
};

/**
 * productFeatures 差异表：22 个键，两版取值不同。
 * 这是「手机远程连接」能不能用的真正门控所在，也是本项目存在的原因。
 *
 * 国内版缺 MobileConnectAppOnly / Disable* 三个键时走默认分支，
 * 解析结果等于「允许小程序连接」；国际版显式置 true 则只允许 App。
 */
export const FEATURE_DELTA = {
  // ── 渠道：国际版有 Slack/Telegram/Discord，国内版有微信客服 ──────────
  ChannelDiscord: { ai: true, cn: false },
  ChannelSlack: { ai: true, cn: false },
  ChannelTelegram: { ai: true, cn: false },
  ChannelWechatKf: { ai: false, cn: true },

  // ── 手机连接：四个键决定走不走微信小程序 / 企微 bot 通道 ─────────────
  MobileConnectAppOnly: { ai: true, cn: null },
  DisableWechatMiniProgramIntegration: { ai: false, cn: null },
  DisableAutomationWechatMiniProgramPush: { ai: true, cn: null },
  DisableWecomBotIntegration: { ai: true, cn: null },

  // ── 腾讯国内产品入口 ─────────────────────────────────────────────────
  DisableYuanbaoSearchEntry: { ai: true, cn: false },
  EnableArdot: { ai: false, cn: true },
  ImaKnowledge: { ai: false, cn: true },
  TencentDocsKnowledge: { ai: false, cn: true },
  TencentLexiangKnowledge: { ai: false, cn: true },
  TencentNetDriveKnowledge: { ai: false, cn: true },
  gaokaoEnabled: { ai: false, cn: true },

  // ── 展示与本地化 ─────────────────────────────────────────────────────
  InternationalChangelog: { ai: true, cn: false },
  EnableFrenchLocale: { ai: true, cn: false },
  EnableIndonesianLocale: { ai: true, cn: false },
  EnableJapaneseLocale: { ai: true, cn: false },
  EnableKoreanLocale: { ai: true, cn: false },
  EnablePortugueseLocale: { ai: true, cn: false },
  EnableTraditionalChineseLocale: { ai: true, cn: false },
};

/**
 * 各区域对应的更新检查 URL 模板。
 * 更新域名跟随 endpoint 推导（resolveUpdateBaseUrl），所以切换时
 * 必须同步改写缓存里的 update-endpoint.json，否则首轮会打到旧域。
 */
export const UPDATE_PATH = '/v2/update?platform=workbuddy-win32-x64-user';

/**
 * 从一份 product.json 判断它属于哪个区域。
 * @param {any} json
 * @returns {'cn'|'ai'|'unknown'}
 */
export function detectRegion(json) {
  if (!json || typeof json !== 'object') return 'unknown';
  const ep = typeof json.endpoint === 'string' ? json.endpoint : '';
  if (/workbuddy\.cn|codebuddy\.cn/.test(ep)) return 'cn';
  if (/workbuddy\.ai|codebuddy\.ai/.test(ep)) return 'ai';
  if (json.isOversea === true) return 'ai';
  return 'unknown';
}
