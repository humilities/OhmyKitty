import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export interface PromptTemplate {
  id: string;
  name: string;
  category: string;
  body: string;
  attachGitStatus: boolean;
  attachSelection: boolean;
  attachRecentOutput: boolean;
  builtin?: boolean;
}

const PROMPT_TPL_PREF = 'ohmykitty_prompt_templates_v1';
const PROMPT_TPL_KEY = 'custom_prompt_templates_json';

const BUILTIN_TEMPLATES: PromptTemplate[] = [
  {
    id: 'pt_review',
    name: '代码审查（Review）',
    category: '审查',
    body: '请审查 {{project=当前项目}} 的最新改动。\n\n重点关注：\n- {{focus=潜在 Bug 与边界条件}}\n- 错误处理与并发安全\n- 性能与移动端体验',
    attachGitStatus: true,
    attachSelection: false,
    attachRecentOutput: false,
    builtin: true
  },
  {
    id: 'pt_debug',
    name: '分析当前报错',
    category: '排错',
    body: '请分析以下终端报错并定位根因，给出最小可行修复方案（无需重构无关代码）：\n关注模块：{{module=当前报错文件}}',
    attachGitStatus: false,
    attachSelection: true,
    attachRecentOutput: true,
    builtin: true
  },
  {
    id: 'pt_test',
    name: '补充单元测试',
    category: '测试',
    body: '请为 {{target=刚才修改的核心逻辑}} 补充高质量的单元测试，覆盖正常路径与关键边界条件，并执行测试验证通过。',
    attachGitStatus: true,
    attachSelection: false,
    attachRecentOutput: false,
    builtin: true
  },
  {
    id: 'pt_commit',
    name: '生成规范 Commit 说明',
    category: 'Git',
    body: '请根据当前 Git 变更生成一条简洁清晰的 Conventional Commits 提交信息（中文摘要 + 英文标题），范围：{{scope=core}}。',
    attachGitStatus: true,
    attachSelection: false,
    attachRecentOutput: false,
    builtin: true
  },
  {
    id: 'pt_perf',
    name: '排查性能瓶颈',
    category: '性能',
    body: '请检查 {{area=当前渲染或网络热路径}} 是否存在不必要的分配、锁竞争或主线程阻塞，并给出可验证的优化建议。',
    attachGitStatus: false,
    attachSelection: true,
    attachRecentOutput: false,
    builtin: true
  },
  {
    id: 'pt_docs',
    name: '同步更新 README / CHANGELOG',
    category: '文档',
    body: '请根据最近的代码改动更新 {{doc=CHANGELOG.md}}，清晰说明使用了什么技术、做了什么改进与验证结果。',
    attachGitStatus: true,
    attachSelection: false,
    attachRecentOutput: false,
    builtin: true
  }
];

/**
 * UX-3: Prompt Template Library Store.
 * Supports built-in & custom reusable AI prompt templates with `{{var=default}}` variables
 * and previewable context attachment flags (Git status / terminal selection / recent output).
 */
export class PromptTemplateStore {
  private pref: preferences.Preferences;

  constructor(context: common.Context) {
    this.pref = preferences.getPreferencesSync(context, { name: PROMPT_TPL_PREF });
  }

  public listTemplates(): PromptTemplate[] {
    const custom = this.listCustom();
    return [...custom, ...BUILTIN_TEMPLATES];
  }

  private listCustom(): PromptTemplate[] {
    try {
      const raw = this.pref.getSync(PROMPT_TPL_KEY, '[]') as string;
      const arr = JSON.parse(raw) as PromptTemplate[];
      return Array.isArray(arr) ? arr : [];
    } catch (_) {
      return [];
    }
  }

  public saveCustomTemplate(tpl: PromptTemplate): PromptTemplate[] {
    const list = this.listCustom();
    const idx = list.findIndex((t: PromptTemplate) => t.id === tpl.id);
    if (idx >= 0) {
      list[idx] = tpl;
    } else {
      list.unshift(tpl);
    }
    try {
      this.pref.putSync(PROMPT_TPL_KEY, JSON.stringify(list));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
    return this.listTemplates();
  }

  public removeCustomTemplate(id: string): PromptTemplate[] {
    const list = this.listCustom().filter((t: PromptTemplate) => t.id !== id);
    try {
      this.pref.putSync(PROMPT_TPL_KEY, JSON.stringify(list));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
    return this.listTemplates();
  }
}
