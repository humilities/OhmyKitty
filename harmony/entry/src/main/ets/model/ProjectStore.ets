import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export type ProjectAiTool = '' | 'claude' | 'codex' | 'agy' | 'opencode' | 'aider';
export type ProjectEntryAction = 'terminal' | 'ai' | 'sftp' | 'git' | 'preview';

export interface ProjectWorkspace {
  id: string;
  name: string;
  hostId: string;
  workDir: string;
  tmuxSession: string;
  defaultAiTool: ProjectAiTool;
  devPort: number;
  splitMode: 'none' | 'h' | 'v';
  accentColor: string;
  notes: string;
  pinned: boolean;
  lastOpenedAt: number;
}

export interface RecentFileRecord {
  id: string;
  hostId: string;
  hostName: string;
  remotePath: string;
  openedAt: number;
}

export type TimelineEventKind =
  'connect' | 'ai_launch' | 'ai_alert' | 'prompt' | 'sftp_edit' | 'git_review' | 'upload';

export interface TimelineEvent {
  id: string;
  timestamp: number;
  kind: TimelineEventKind;
  hostName: string;
  projectName: string;
  summary: string;
  detail: string;
}

const PROJECT_PREF_NAME = 'ohmykitty_projects_v1';
const PROJECTS_KEY = 'saved_projects_json';
const RECENT_FILES_KEY = 'recent_sftp_files_json';
const TIMELINE_KEY = 'task_timeline_events_v1';

/**
 * UX-2: Project Workspace & Recent SFTP Files Store.
 * Turns "Project" into the primary workbench object connecting Host, CWD, tmux, AI CLI,
 * SFTP root, Git Diff target, and dev server preview port into a single one-tap entry.
 */
export class ProjectStore {
  private pref: preferences.Preferences;

  constructor(context: common.Context) {
    this.pref = preferences.getPreferencesSync(context, { name: PROJECT_PREF_NAME });
  }

  public listProjects(): ProjectWorkspace[] {
    try {
      const raw = this.pref.getSync(PROJECTS_KEY, '[]') as string;
      const arr = JSON.parse(raw) as ProjectWorkspace[];
      if (!Array.isArray(arr)) {
        return [];
      }
      return arr.sort((a: ProjectWorkspace, b: ProjectWorkspace): number => {
        if (a.pinned !== b.pinned) {
          return a.pinned ? -1 : 1;
        }
        return (b.lastOpenedAt || 0) - (a.lastOpenedAt || 0);
      });
    } catch (_) {
      return [];
    }
  }

  public upsertProject(project: ProjectWorkspace): ProjectWorkspace[] {
    const list = this.listProjects();
    const idx = list.findIndex((p: ProjectWorkspace) => p.id === project.id);
    if (idx >= 0) {
      list[idx] = project;
    } else {
      list.unshift(project);
    }
    this.saveProjects(list);
    return this.listProjects();
  }

  public removeProject(id: string): ProjectWorkspace[] {
    const list = this.listProjects().filter((p: ProjectWorkspace) => p.id !== id);
    this.saveProjects(list);
    return list;
  }

  public touchProjectOpened(id: string): ProjectWorkspace[] {
    const list = this.listProjects().map((p: ProjectWorkspace): ProjectWorkspace => {
      if (p.id === id) {
        return {
          id: p.id,
          name: p.name,
          hostId: p.hostId,
          workDir: p.workDir,
          tmuxSession: p.tmuxSession,
          defaultAiTool: p.defaultAiTool,
          devPort: p.devPort,
          splitMode: p.splitMode,
          accentColor: p.accentColor,
          notes: p.notes,
          pinned: p.pinned,
          lastOpenedAt: Date.now()
        };
      }
      return p;
    });
    this.saveProjects(list);
    return this.listProjects();
  }

  public togglePinProject(id: string): ProjectWorkspace[] {
    const list = this.listProjects().map((p: ProjectWorkspace): ProjectWorkspace => {
      if (p.id === id) {
        return {
          id: p.id,
          name: p.name,
          hostId: p.hostId,
          workDir: p.workDir,
          tmuxSession: p.tmuxSession,
          defaultAiTool: p.defaultAiTool,
          devPort: p.devPort,
          splitMode: p.splitMode,
          accentColor: p.accentColor,
          notes: p.notes,
          pinned: !p.pinned,
          lastOpenedAt: p.lastOpenedAt
        };
      }
      return p;
    });
    this.saveProjects(list);
    return this.listProjects();
  }

  private saveProjects(list: ProjectWorkspace[]): void {
    try {
      this.pref.putSync(PROJECTS_KEY, JSON.stringify(list));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public listRecentFiles(): RecentFileRecord[] {
    try {
      const raw = this.pref.getSync(RECENT_FILES_KEY, '[]') as string;
      const arr = JSON.parse(raw) as RecentFileRecord[];
      if (!Array.isArray(arr)) {
        return [];
      }
      return arr.sort((a: RecentFileRecord, b: RecentFileRecord) => b.openedAt - a.openedAt);
    } catch (_) {
      return [];
    }
  }

  public recordRecentFile(hostId: string, hostName: string, remotePath: string): RecentFileRecord[] {
    const cleanPath = remotePath.trim();
    if (!cleanPath || cleanPath === '.' || cleanPath === '/') {
      return this.listRecentFiles();
    }
    const now = Date.now();
    const keyId = `${hostId || 'local'}:${cleanPath}`;
    const existing = this.listRecentFiles().filter((r: RecentFileRecord) => r.id !== keyId);
    const nextRec: RecentFileRecord = {
      id: keyId,
      hostId: hostId,
      hostName: hostName || 'local',
      remotePath: cleanPath,
      openedAt: now
    };
    const updated = [nextRec, ...existing].slice(0, 12);
    try {
      this.pref.putSync(RECENT_FILES_KEY, JSON.stringify(updated));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
    return updated;
  }

  public clearRecentFiles(): void {
    try {
      this.pref.putSync(RECENT_FILES_KEY, '[]');
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public listTimeline(): TimelineEvent[] {
    try {
      const raw = this.pref.getSync(TIMELINE_KEY, '[]') as string;
      const arr = JSON.parse(raw) as TimelineEvent[];
      if (!Array.isArray(arr)) {
        return [];
      }
      return arr.sort((a: TimelineEvent, b: TimelineEvent) => b.timestamp - a.timestamp);
    } catch (_) {
      return [];
    }
  }

  public appendTimeline(
    kind: TimelineEventKind,
    hostName: string,
    projectName: string,
    summary: string,
    detail: string = ''
  ): TimelineEvent[] {
    const now = Date.now();
    const ev: TimelineEvent = {
      id: `tl_${now}_${Math.floor(Math.random() * 1000)}`,
      timestamp: now,
      kind: kind,
      hostName: hostName || 'local',
      projectName: projectName || '',
      summary: summary,
      detail: detail.slice(0, 120)
    };
    const next = [ev, ...this.listTimeline()].slice(0, 80);
    try {
      this.pref.putSync(TIMELINE_KEY, JSON.stringify(next));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
    return next;
  }

  public clearTimeline(): void {
    try {
      this.pref.putSync(TIMELINE_KEY, '[]');
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }
}
