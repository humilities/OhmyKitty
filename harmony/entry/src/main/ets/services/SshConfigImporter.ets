import { HostProfile } from '../model/HostStore';

interface RawSshBlock {
  alias: string;
  hostName: string;
  port: number;
  user: string;
  proxyJump: string;
  hasIdentityFile: boolean;
}

/**
 * Sprint 4D: Pure ArkTS OpenSSH `~/.ssh/config` parser.
 * Parses `Host`, `HostName`, `Port`, `User`, `IdentityFile`, and `ProxyJump` directives
 * into `HostProfile[]`, automatically resolving `ProxyJump` alias references to `jumpHostId`.
 */
export function parseSshConfigText(rawText: string, existingHosts: HostProfile[]): HostProfile[] {
  const lines = rawText.replace(/\r\n/g, '\n').split('\n');
  const blocks: RawSshBlock[] = [];
  let current: RawSshBlock | null = null;

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed || trimmed.startsWith('#')) {
      continue;
    }
    // Strip inline comments
    const commentIdx = trimmed.indexOf(' #');
    const clean = (commentIdx >= 0 ? trimmed.substring(0, commentIdx) : trimmed).trim();
    if (!clean) {
      continue;
    }

    // Split directive & value (handles `Key Value` or `Key=Value`)
    const m = clean.match(/^([A-Za-z][A-Za-z0-9_-]*)(?:\s*=\s*|\s+)(.+)$/);
    if (!m) {
      continue;
    }
    const key = (m[1] ?? '').toLowerCase();
    const val = (m[2] ?? '').trim().replace(/^["']|["']$/g, '');

    if (key === 'host') {
      if (current) {
        blocks.push(current);
      }
      // Take the first concrete alias (skip wildcard blocks like `Host *`)
      const firstToken = val.split(/\s+/)[0] ?? '';
      if (!firstToken || firstToken.includes('*') || firstToken.includes('?')) {
        current = null;
      } else {
        current = {
          alias: firstToken,
          hostName: '',
          port: 22,
          user: 'root',
          proxyJump: '',
          hasIdentityFile: false,
        };
      }
      continue;
    }

    if (!current) {
      continue;
    }

    if (key === 'hostname') {
      current.hostName = val;
    } else if (key === 'port') {
      const p = parseInt(val, 10);
      if (p > 0 && p <= 65535) {
        current.port = p;
      }
    } else if (key === 'user') {
      current.user = val;
    } else if (key === 'proxyjump') {
      current.proxyJump = val;
    } else if (key === 'identityfile') {
      current.hasIdentityFile = true;
    }
  }

  if (current) {
    blocks.push(current);
  }

  const baseTs = Date.now();
  const aliasToId: Record<string, string> = {};
  for (const h of existingHosts) {
    aliasToId[h.name.toLowerCase()] = h.id;
  }

  const created: HostProfile[] = [];
  for (let i = 0; i < blocks.length; i++) {
    const b = blocks[i];
    const targetHost = b.hostName.length > 0 ? b.hostName : b.alias;
    const id = `sshcfg_${baseTs}_${i}`;
    aliasToId[b.alias.toLowerCase()] = id;

    created.push({
      id,
      name: b.alias,
      host: targetHost,
      port: b.port,
      username: b.user || 'root',
      authType: b.hasIdentityFile ? 'key' : 'password',
      protocol: 'ssh',
      env: 'default',
      group: 'SSH Config',
      pinned: false,
      tmuxMode: 'none',
      encryptedSecret: '',
    });
  }

  // Second pass: resolve ProxyJump alias -> jumpHostId
  for (let i = 0; i < blocks.length; i++) {
    const jumpSpec = blocks[i].proxyJump;
    if (!jumpSpec) {
      continue;
    }
    // Extract alias or host from `user@bastion:22` or `bastion`
    const firstHop = jumpSpec.split(',')[0].trim();
    const afterAt = firstHop.includes('@') ? firstHop.split('@')[1] : firstHop;
    const aliasOnly = afterAt.split(':')[0].trim().toLowerCase();
    const resolvedId = aliasToId[aliasOnly];
    if (resolvedId && resolvedId !== created[i].id) {
      created[i].jumpHostId = resolvedId;
    }
  }

  return created;
}
