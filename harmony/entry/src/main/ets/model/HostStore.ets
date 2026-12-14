import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

export type AuthType = 'password' | 'key';

export interface HostProfile {
  id: string;
  name: string;
  host: string;
  port: number;
  username: string;
  authType: AuthType;
  encryptedSecret: string;
}

const PREF_NAME = 'ohmykitty_hosts_v1';
const HOSTS_KEY = 'saved_hosts_json';
const THEME_KEY = 'active_theme_name';

export class HostStore {
  private pref: preferences.Preferences;

  constructor(context: common.Context) {
    this.pref = preferences.getPreferencesSync(context, { name: PREF_NAME });
  }

  public list(): HostProfile[] {
    try {
      const raw = this.pref.getSync(HOSTS_KEY, '[]') as string;
      const parsed = JSON.parse(raw) as HostProfile[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_) {
      return [];
    }
  }

  public saveAll(hosts: HostProfile[]): void {
    this.pref.putSync(HOSTS_KEY, JSON.stringify(hosts));
    this.pref.flush();
  }

  public upsert(profile: HostProfile): HostProfile[] {
    const hosts = this.list();
    const idx = hosts.findIndex((h) => h.id === profile.id);
    if (idx >= 0) {
      hosts[idx] = profile;
    } else {
      hosts.unshift(profile);
    }
    this.saveAll(hosts);
    return hosts;
  }

  public remove(id: string): HostProfile[] {
    const hosts = this.list().filter((h) => h.id !== id);
    this.saveAll(hosts);
    return hosts;
  }

  public getTheme(): string {
    try {
      return this.pref.getSync(THEME_KEY, 'catppuccin') as string;
    } catch (_) {
      return 'catppuccin';
    }
  }

  public setTheme(name: string): void {
    this.pref.putSync(THEME_KEY, name);
    this.pref.flush();
  }
}
