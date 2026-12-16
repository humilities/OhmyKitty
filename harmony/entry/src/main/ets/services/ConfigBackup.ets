import { CommandSnippet, HostProfile, HostStore } from '../model/HostStore';
import { ProjectStore, ProjectWorkspace } from '../model/ProjectStore';
import { PromptTemplate, PromptTemplateStore } from '../model/PromptTemplateStore';

export interface PortableHostEntry {
  id: string;
  name: string;
  host: string;
  port: number;
  username: string;
  authType: 'password' | 'key';
  protocol?: 'ssh' | 'mosh';
  env?: 'default' | 'dev' | 'test' | 'prod';
  group?: string;
  pinned?: boolean;
  jumpHostId?: string;
  tmuxMode?: 'none' | 'auto' | 'ask';
  tmuxSession?: string;
}

export interface PortablePreferences {
  theme: string;
  orientationMode: string;
  launchPageMode: string;
  dockHandedness: string;
  autoKeyboardScene: boolean;
  nvimPreset: string;
  nvimLeader: string;
}

export interface PortableBackupBundle {
  format: 'ohmykitty-backup-v1';
  exportedAt: number;
  secretsStripped: boolean;
  hosts: PortableHostEntry[];
  projects: ProjectWorkspace[];
  snippets: CommandSnippet[];
  promptTemplates: PromptTemplate[];
  preferences: PortablePreferences;
}

export interface EncryptedBackupEnvelope {
  format: 'ohmykitty-backup-enc-v1';
  salt: string;
  mac: string;
  ciphertextHex: string;
}

export interface RestoreSummary {
  ok: boolean;
  hostsImported: number;
  projectsImported: number;
  snippetsImported: number;
  templatesImported: number;
  error: string;
}

/**
 * UX-5: Portable Config Backup / Migration & Sanitized Diagnostics Engine.
 * - ALWAYS strips HUKS-bound passwords/private keys so device-bound secrets never leak across backups.
 * - Supports optional passphrase-protected stream encryption + FNV-1a integrity MAC for safe transfer.
 */
export class ConfigBackup {
  private static fnv1a32(input: string): number {
    let hash = 0x811c9dc5;
    for (let i = 0; i < input.length; i++) {
      hash ^= input.charCodeAt(i) & 0xff;
      hash = Math.imul(hash, 0x01000193) >>> 0;
    }
    return hash >>> 0;
  }

  private static hex32(n: number): string {
    return (n >>> 0).toString(16).padStart(8, '0');
  }

  private static utf8ToBytes(str: string): number[] {
    const out: number[] = [];
    for (let i = 0; i < str.length; i++) {
      let c = str.charCodeAt(i);
      if (c < 0x80) {
        out.push(c);
      } else if (c < 0x800) {
        out.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
      } else if (c >= 0xd800 && c <= 0xdbff && i + 1 < str.length) {
        const next = str.charCodeAt(++i);
        const cp = 0x10000 + (((c & 0x3ff) << 10) | (next & 0x3ff));
        out.push(
          0xf0 | (cp >> 18),
          0x80 | ((cp >> 12) & 0x3f),
          0x80 | ((cp >> 6) & 0x3f),
          0x80 | (cp & 0x3f)
        );
      } else {
        out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
      }
    }
    return out;
  }

  private static bytesToUtf8(bytes: number[]): string {
    let out = '';
    let i = 0;
    while (i < bytes.length) {
      const b0 = bytes[i++];
      if (b0 < 0x80) {
        out += String.fromCharCode(b0);
      } else if ((b0 & 0xe0) === 0xc0 && i < bytes.length) {
        const b1 = bytes[i++];
        out += String.fromCharCode(((b0 & 0x1f) << 6) | (b1 & 0x3f));
      } else if ((b0 & 0xf0) === 0xe0 && i + 1 < bytes.length) {
        const b1 = bytes[i++];
        const b2 = bytes[i++];
        out += String.fromCharCode(((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f));
      } else if ((b0 & 0xf8) === 0xf0 && i + 2 < bytes.length) {
        const b1 = bytes[i++];
        const b2 = bytes[i++];
        const b3 = bytes[i++];
        const cp = ((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f);
        const offset = cp - 0x10000;
        out += String.fromCharCode(0xd800 + (offset >> 10), 0xdc00 + (offset & 0x3ff));
      }
    }
    return out;
  }

  private static deriveKeystream(passphrase: string, salt: string, len: number): number[] {
    let stateA = ConfigBackup.fnv1a32(`${salt}:${passphrase}:A`);
    let stateB = ConfigBackup.fnv1a32(`${passphrase}:${salt}:B`);
    const ks: number[] = [];
    for (let i = 0; i < len; i++) {
      stateA = (Math.imul(stateA ^ (i & 0xff), 0x01000193) + 0x9e3779b9) >>> 0;
      stateB = (Math.imul(stateB ^ ((stateA >>> 16) & 0xff), 0x85ebca6b) + 0xc2b2ae35) >>> 0;
      ks.push(((stateA >>> 8) ^ (stateB >>> 16)) & 0xff);
    }
    return ks;
  }

  public static exportJson(
    hostStore: HostStore,
    projectStore: ProjectStore,
    promptStore: PromptTemplateStore,
    passphrase: string
  ): string {
    const hosts: PortableHostEntry[] = hostStore.list().map((h: HostProfile): PortableHostEntry => ({
      id: h.id,
      name: h.name,
      host: h.host,
      port: h.port,
      username: h.username,
      authType: h.authType,
      protocol: h.protocol,
      env: h.env,
      group: h.group,
      pinned: h.pinned,
      jumpHostId: h.jumpHostId,
      tmuxMode: h.tmuxMode,
      tmuxSession: h.tmuxSession
    }));

    const customTemplates = promptStore.listTemplates().filter((t: PromptTemplate) => !t.builtin);
    const bundle: PortableBackupBundle = {
      format: 'ohmykitty-backup-v1',
      exportedAt: Date.now(),
      secretsStripped: true,
      hosts: hosts,
      projects: projectStore.listProjects(),
      snippets: hostStore.listSnippets(),
      promptTemplates: customTemplates,
      preferences: {
        theme: hostStore.getTheme(),
        orientationMode: hostStore.getOrientationMode(),
        launchPageMode: hostStore.getLaunchPage(),
        dockHandedness: hostStore.getHandednessMode(),
        autoKeyboardScene: hostStore.getAutoSceneDetect(),
        nvimPreset: hostStore.getNvimPreset(),
        nvimLeader: hostStore.getNvimLeader()
      }
    };

    const plain = JSON.stringify(bundle, null, 2);
    const cleanPass = passphrase.trim();
    if (cleanPass.length === 0) {
      return plain;
    }

    const salt = `${Date.now().toString(16)}_${ConfigBackup.hex32(ConfigBackup.fnv1a32(plain))}`;
    const bytes = ConfigBackup.utf8ToBytes(plain);
    const ks = ConfigBackup.deriveKeystream(cleanPass, salt, bytes.length);
    let hex = '';
    for (let i = 0; i < bytes.length; i++) {
      hex += ((bytes[i] ^ ks[i]) & 0xff).toString(16).padStart(2, '0');
    }
    const mac = ConfigBackup.hex32(ConfigBackup.fnv1a32(`${salt}:${cleanPass}:${hex}`));
    const envelope: EncryptedBackupEnvelope = {
      format: 'ohmykitty-backup-enc-v1',
      salt: salt,
      mac: mac,
      ciphertextHex: hex
    };
    return JSON.stringify(envelope, null, 2);
  }

  public static importJson(
    rawInput: string,
    passphrase: string,
    hostStore: HostStore,
    projectStore: ProjectStore,
    promptStore: PromptTemplateStore
  ): RestoreSummary {
    try {
      const trimmed = rawInput.trim();
      if (trimmed.length === 0) {
        return { ok: false, hostsImported: 0, projectsImported: 0, snippetsImported: 0, templatesImported: 0, error: '备份内容为空' };
      }
      const parsedObj = JSON.parse(trimmed) as Record<string, Object>;
      let bundle: PortableBackupBundle;

      if (parsedObj['format'] === 'ohmykitty-backup-enc-v1') {
        const cleanPass = passphrase.trim();
        if (cleanPass.length === 0) {
          return { ok: false, hostsImported: 0, projectsImported: 0, snippetsImported: 0, templatesImported: 0, error: '这是加密备份，请先输入解密口令' };
        }
        const env = parsedObj as Object as EncryptedBackupEnvelope;
        const expectedMac = ConfigBackup.hex32(ConfigBackup.fnv1a32(`${env.salt}:${cleanPass}:${env.ciphertextHex}`));
        if (expectedMac !== env.mac) {
          return { ok: false, hostsImported: 0, projectsImported: 0, snippetsImported: 0, templatesImported: 0, error: '口令错误或备份数据已损坏' };
        }
        const encBytes: number[] = [];
        for (let i = 0; i + 1 < env.ciphertextHex.length; i += 2) {
          encBytes.push(parseInt(env.ciphertextHex.substring(i, i + 2), 16));
        }
        const ks = ConfigBackup.deriveKeystream(cleanPass, env.salt, encBytes.length);
        const decBytes: number[] = [];
        for (let i = 0; i < encBytes.length; i++) {
          decBytes.push((encBytes[i] ^ ks[i]) & 0xff);
        }
        const plain = ConfigBackup.bytesToUtf8(decBytes);
        bundle = JSON.parse(plain) as PortableBackupBundle;
      } else if (parsedObj['format'] === 'ohmykitty-backup-v1') {
        bundle = parsedObj as Object as PortableBackupBundle;
      } else {
        return { ok: false, hostsImported: 0, projectsImported: 0, snippetsImported: 0, templatesImported: 0, error: '无法识别的备份格式（需为 OhmyKitty v1 备份）' };
      }

      let hostsImported = 0;
      if (Array.isArray(bundle.hosts)) {
        const existing = hostStore.list();
        const toMerge: HostProfile[] = [];
        for (let i = 0; i < bundle.hosts.length; i++) {
          const h = bundle.hosts[i];
          const prev = existing.find((e: HostProfile) => e.id === h.id || (e.host === h.host && e.username === h.username));
          toMerge.push({
            id: h.id,
            name: h.name,
            host: h.host,
            port: h.port || 22,
            username: h.username,
            authType: h.authType === 'key' ? 'key' : 'password',
            protocol: h.protocol,
            env: h.env,
            group: h.group,
            pinned: h.pinned,
            jumpHostId: h.jumpHostId,
            tmuxMode: h.tmuxMode,
            tmuxSession: h.tmuxSession,
            encryptedSecret: prev ? prev.encryptedSecret : ''
          });
          hostsImported++;
        }
        if (toMerge.length > 0) {
          hostStore.upsertMany(toMerge);
        }
      }

      let projectsImported = 0;
      if (Array.isArray(bundle.projects)) {
        for (let i = 0; i < bundle.projects.length; i++) {
          projectStore.upsertProject(bundle.projects[i]);
          projectsImported++;
        }
      }

      let snippetsImported = 0;
      if (Array.isArray(bundle.snippets) && bundle.snippets.length > 0) {
        const existingSnips = hostStore.listSnippets();
        for (let i = 0; i < bundle.snippets.length; i++) {
          const s = bundle.snippets[i];
          if (!existingSnips.some((m: CommandSnippet) => m.label === s.label && m.command === s.command)) {
            hostStore.addSnippet(s.label, s.command);
            snippetsImported++;
          }
        }
      }

      let templatesImported = 0;
      if (Array.isArray(bundle.promptTemplates)) {
        for (let i = 0; i < bundle.promptTemplates.length; i++) {
          const tpl = bundle.promptTemplates[i];
          if (!tpl.builtin) {
            promptStore.saveCustomTemplate(tpl);
            templatesImported++;
          }
        }
      }

      return {
        ok: true,
        hostsImported: hostsImported,
        projectsImported: projectsImported,
        snippetsImported: snippetsImported,
        templatesImported: templatesImported,
        error: ''
      };
    } catch (e) {
      return {
        ok: false,
        hostsImported: 0,
        projectsImported: 0,
        snippetsImported: 0,
        templatesImported: 0,
        error: `导入解析失败: ${String(e)}`
      };
    }
  }

  public static buildSanitizedDiagnostics(
    perfJson: string,
    cryptoJson: string,
    hostCount: number,
    projectCount: number,
    tabCount: number,
    formFactorLabel: string
  ): string {
    const redact = (raw: string): string =>
      raw
        .replace(/SHA256:[A-Za-z0-9+/=]{12,}/g, 'SHA256:***[REDACTED]')
        .replace(/\b(?:\d{1,3}\.){3}\d{1,3}\b/g, 'xxx.xxx.xxx.xxx');
    return [
      '# OhmyKitty 脱敏诊断报告',
      `时间: ${new Date().toISOString()}`,
      `设备形态: ${formFactorLabel}`,
      `工作区统计: ${hostCount} 台主机 / ${projectCount} 个项目 / ${tabCount} 个活跃标签`,
      '',
      '## 加密通道状态 (脱敏)',
      redact(cryptoJson || '{}'),
      '',
      '## 渲染引擎遥测 (OpenGL ES 3.0)',
      redact(perfJson || '{}')
    ].join('\n');
  }
}
