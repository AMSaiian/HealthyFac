import type { ButtonDirectiveOptions } from 'primeng/types/button';

import { ASSISTANT_PATH } from '@assistant/assistant-paths';

import { EMPLOYEES_PATH, ownSchedulePath } from '@employees/employee-links';
import { MACHINES_PATH } from '@machines/machine-links';
import { CASES_PATH } from '@maintenance/case-links';
import { Permission } from '@shared/security/permissions';
import { Temporal } from '@shared/time/temporal';

import { WORK_ORDER_DRAFTS_PATH } from '@work-orders/work-order-links';

import type {
  CaseSummary,
  CountSummary,
  DraftSummary,
  HomeSummary,
  MachineSummary,
  MyDaySummary,
} from './home-summary';

/** The tool button style of the shell (secondary, text) for the arrows of the carousel. */
const CAROUSEL_NAV_BUTTON_PROPS: ButtonDirectiveOptions = { severity: 'secondary', text: true, rounded: false };

export const HOME_CAROUSEL = {
  numVisible: 3,
  numScroll: 1,
  isCircular: true,
  autoplayIntervalMs: 10000,
  navButtonProps: CAROUSEL_NAV_BUTTON_PROPS,
} as const;

export enum HomeCardId {
  MyDay = 'myDay',
  Cases = 'cases',
  Drafts = 'drafts',
  Machines = 'machines',
  Assistant = 'assistant',
  Uploads = 'uploads',
  Invites = 'invites',
  ShiftPlanning = 'shiftPlanning',
  RichText = 'richText',
  Notifications = 'notifications',
  SummaryFailed = 'summaryFailed',
}

export interface HomeCardViewStat {
  readonly labelKey: string;
  readonly value: string | null;
  readonly valueKey: string | null;
}

export interface HomeCardViewLink {
  readonly labelKey: string;
  readonly tooltipKey: string;
  readonly path: string;
}

export interface HomeCardView {
  readonly id: HomeCardId;
  readonly icon: string;
  readonly titleKey: string;
  readonly textKey: string;
  readonly isAvailable: boolean;
  readonly stats: readonly HomeCardViewStat[];
  readonly links: readonly HomeCardViewLink[];
}

const UNAVAILABLE_KEY = 'HOME.UNAVAILABLE';
const NO_SHIFT_KEY = 'HOME.CARDS.MY_DAY.NO_SHIFT';
const TIME_SEPARATOR = ' – ';
const BLOCK_SEPARATOR = ', ';
const TIME_OPTIONS = { smallestUnit: 'minute' } as const;

const FILES_PATH = '/files';

interface CardDefinition {
  readonly icon: string;
  readonly titleKey: string;
  readonly textKey: string;
}

const CARDS: Readonly<Record<HomeCardId, CardDefinition>> = {
  [HomeCardId.MyDay]: {
    icon: 'pi pi-calendar-clock',
    titleKey: 'HOME.CARDS.MY_DAY.TITLE',
    textKey: 'HOME.CARDS.MY_DAY.TEXT',
  },
  [HomeCardId.Cases]: {
    icon: 'pi pi-wrench',
    titleKey: 'HOME.CARDS.CASES.TITLE',
    textKey: 'HOME.CARDS.CASES.TEXT',
  },
  [HomeCardId.Drafts]: {
    icon: 'pi pi-file-edit',
    titleKey: 'HOME.CARDS.DRAFTS.TITLE',
    textKey: 'HOME.CARDS.DRAFTS.TEXT',
  },
  [HomeCardId.Machines]: {
    icon: 'pi pi-cog',
    titleKey: 'HOME.CARDS.MACHINES.TITLE',
    textKey: 'HOME.CARDS.MACHINES.TEXT',
  },
  [HomeCardId.Assistant]: {
    icon: 'pi pi-comments',
    titleKey: 'HOME.CARDS.ASSISTANT.TITLE',
    textKey: 'HOME.CARDS.ASSISTANT.TEXT',
  },
  [HomeCardId.Uploads]: {
    icon: 'pi pi-upload',
    titleKey: 'HOME.CARDS.UPLOADS.TITLE',
    textKey: 'HOME.CARDS.UPLOADS.TEXT',
  },
  [HomeCardId.Invites]: {
    icon: 'pi pi-user-plus',
    titleKey: 'HOME.CARDS.INVITES.TITLE',
    textKey: 'HOME.CARDS.INVITES.TEXT',
  },
  [HomeCardId.ShiftPlanning]: {
    icon: 'pi pi-calendar',
    titleKey: 'HOME.CARDS.SHIFT_PLANNING.TITLE',
    textKey: 'HOME.CARDS.SHIFT_PLANNING.TEXT',
  },
  [HomeCardId.RichText]: {
    icon: 'pi pi-pen-to-square',
    titleKey: 'HOME.CARDS.RICH_TEXT.TITLE',
    textKey: 'HOME.CARDS.RICH_TEXT.TEXT',
  },
  [HomeCardId.Notifications]: {
    icon: 'pi pi-bell',
    titleKey: 'HOME.CARDS.NOTIFICATIONS.TITLE',
    textKey: 'HOME.CARDS.NOTIFICATIONS.TEXT',
  },
  [HomeCardId.SummaryFailed]: {
    icon: 'pi pi-exclamation-triangle',
    titleKey: 'HOME.CARDS.FAILED.TITLE',
    textKey: 'HOME.CARDS.FAILED.TEXT',
  },
};

const RICH_TEXT_PERMISSIONS: readonly Permission[] = [
  Permission.FilesWrite,
  Permission.MachinesWrite,
  Permission.WorkOrdersWrite,
  Permission.MetricDefinitionsWrite,
  Permission.StatusDefinitionsWrite,
  Permission.OperatingPhasesWrite,
];

type HasPermission = (permission: Permission) => boolean;

interface CardParts {
  readonly isAvailable?: boolean;
  readonly stats?: readonly HomeCardViewStat[];
  readonly links?: readonly HomeCardViewLink[];
}

function cardOf(id: HomeCardId, parts: CardParts = {}): HomeCardView {
  const { icon, titleKey, textKey } = CARDS[id];
  return {
    id,
    icon,
    titleKey,
    textKey,
    isAvailable: parts.isAvailable ?? true,
    stats: parts.stats ?? [],
    links: parts.links ?? [],
  };
}

function linkOf(labelKey: string, tooltipKey: string, path: string): HomeCardViewLink {
  return { labelKey, tooltipKey, path };
}

/** A count stat. A missing count of an available part shows the unavailable text, never an invented 0. */
function statOf(labelKey: string, count: number | null | undefined): HomeCardViewStat {
  return count === null || count === undefined
    ? { labelKey, value: null, valueKey: UNAVAILABLE_KEY }
    : { labelKey, value: String(count), valueKey: null };
}

function formatTime(time: string): string {
  return Temporal.PlainTime.from(time).toString(TIME_OPTIONS);
}

function shiftStat(blocks: MyDaySummary['blocks']): HomeCardViewStat {
  const labelKey = 'HOME.CARDS.MY_DAY.SHIFT';
  if (blocks === null || blocks === undefined || blocks.length === 0) {
    return { labelKey, value: null, valueKey: NO_SHIFT_KEY };
  }
  const value = blocks
    .map((block) => `${formatTime(block.startLocal)}${TIME_SEPARATOR}${formatTime(block.endLocal)}`)
    .join(BLOCK_SEPARATOR);
  return { labelKey, value, valueKey: null };
}

function myDayCard(part: MyDaySummary): HomeCardView {
  const employeeId = part.employeeId;
  const links =
    employeeId === null || employeeId === undefined
      ? []
      : [linkOf('HOME.CARDS.MY_DAY.OPEN', 'HOME.CARDS.MY_DAY.OPEN_TOOLTIP', ownSchedulePath(employeeId))];
  if (!part.isAvailable) {
    return cardOf(HomeCardId.MyDay, { isAvailable: false, links });
  }
  return cardOf(HomeCardId.MyDay, {
    links,
    stats: [
      shiftStat(part.blocks),
      statOf('HOME.CARDS.MY_DAY.WORK_ORDERS', part.workOrderCount),
      statOf('HOME.CARDS.MY_DAY.DELAYED', part.delayedWorkOrderCount),
    ],
  });
}

function casesCard(part: CaseSummary): HomeCardView {
  const links = [linkOf('HOME.CARDS.CASES.OPEN', 'HOME.CARDS.CASES.OPEN_TOOLTIP', CASES_PATH)];
  return part.isAvailable
    ? cardOf(HomeCardId.Cases, {
        links,
        stats: [
          statOf('HOME.CARDS.CASES.OPEN_COUNT', part.openCount),
          statOf('HOME.CARDS.CASES.ALARM_COUNT', part.openAlarmCount),
        ],
      })
    : cardOf(HomeCardId.Cases, { isAvailable: false, links });
}

function draftStat(labelKey: string, part: CountSummary): HomeCardViewStat {
  return part.isAvailable ? statOf(labelKey, part.count) : { labelKey, value: null, valueKey: UNAVAILABLE_KEY };
}

function draftsCard(part: DraftSummary): HomeCardView | null {
  const workOrders = part.workOrderDrafts ?? null;
  const machines = part.machinesWithDrafts ?? null;
  if (workOrders === null && machines === null) {
    return null;
  }
  const stats: HomeCardViewStat[] = [];
  const links: HomeCardViewLink[] = [];
  if (workOrders !== null) {
    stats.push(draftStat('HOME.CARDS.DRAFTS.WORK_ORDER_COUNT', workOrders));
    links.push(
      linkOf(
        'HOME.CARDS.DRAFTS.OPEN_WORK_ORDERS',
        'HOME.CARDS.DRAFTS.OPEN_WORK_ORDERS_TOOLTIP',
        WORK_ORDER_DRAFTS_PATH,
      ),
    );
  }
  if (machines !== null) {
    stats.push(draftStat('HOME.CARDS.DRAFTS.MACHINE_COUNT', machines));
    links.push(linkOf('HOME.CARDS.DRAFTS.OPEN_MACHINES', 'HOME.CARDS.DRAFTS.OPEN_MACHINES_TOOLTIP', MACHINES_PATH));
  }
  const isAvailable = (workOrders?.isAvailable ?? true) && (machines?.isAvailable ?? true);
  return cardOf(HomeCardId.Drafts, { isAvailable, stats, links });
}

function machinesCard(part: MachineSummary): HomeCardView {
  const links = [linkOf('HOME.CARDS.MACHINES.OPEN', 'HOME.CARDS.MACHINES.OPEN_TOOLTIP', MACHINES_PATH)];
  return part.isAvailable
    ? cardOf(HomeCardId.Machines, {
        links,
        stats: [
          statOf('HOME.CARDS.MACHINES.OPERATIONAL', part.operationalCount),
          statOf('HOME.CARDS.MACHINES.IN_MAINTENANCE', part.inMaintenanceCount),
          statOf('HOME.CARDS.MACHINES.OUT_OF_SERVICE', part.outOfServiceCount),
        ],
      })
    : cardOf(HomeCardId.Machines, { isAvailable: false, links });
}

function dataCards(summary: HomeSummary): HomeCardView[] {
  const cards = [
    summary.myDay ? myDayCard(summary.myDay) : null,
    summary.cases ? casesCard(summary.cases) : null,
    summary.drafts ? draftsCard(summary.drafts) : null,
    summary.machines ? machinesCard(summary.machines) : null,
  ];
  return cards.filter((card): card is HomeCardView => card !== null);
}

function infoCards(hasPermission: HasPermission): HomeCardView[] {
  const cards: HomeCardView[] = [];
  if (hasPermission(Permission.ChatsRead)) {
    cards.push(
      cardOf(HomeCardId.Assistant, {
        links: [linkOf('HOME.CARDS.ASSISTANT.OPEN', 'HOME.CARDS.ASSISTANT.OPEN_TOOLTIP', ASSISTANT_PATH)],
      }),
    );
  }
  if (hasPermission(Permission.FilesWrite) && hasPermission(Permission.IngestWrite)) {
    cards.push(
      cardOf(HomeCardId.Uploads, {
        links: [linkOf('HOME.CARDS.UPLOADS.OPEN', 'HOME.CARDS.UPLOADS.OPEN_TOOLTIP', FILES_PATH)],
      }),
    );
  }
  if (hasPermission(Permission.EmployeesInvite)) {
    cards.push(
      cardOf(HomeCardId.Invites, {
        links: [linkOf('HOME.CARDS.INVITES.OPEN', 'HOME.CARDS.INVITES.OPEN_TOOLTIP', EMPLOYEES_PATH)],
      }),
    );
  }
  if (hasPermission(Permission.ShiftsWriteCompany) && hasPermission(Permission.EmployeesRead)) {
    cards.push(
      cardOf(HomeCardId.ShiftPlanning, {
        links: [linkOf('HOME.CARDS.SHIFT_PLANNING.OPEN', 'HOME.CARDS.SHIFT_PLANNING.OPEN_TOOLTIP', EMPLOYEES_PATH)],
      }),
    );
  }
  if (RICH_TEXT_PERMISSIONS.some(hasPermission)) {
    cards.push(cardOf(HomeCardId.RichText));
  }
  cards.push(cardOf(HomeCardId.Notifications));
  return cards;
}

/**
 * Builds the cards of the home page: the data cards of the summary parts that the Gateway returned, then the info
 * cards that the permissions of the user allow. A failed request gives the failed card in place of the data cards,
 * and the first load (no summary yet) gives only the info cards.
 */
export function homeCards(
  summary: HomeSummary | null,
  hasFailed: boolean,
  hasPermission: HasPermission,
): HomeCardView[] {
  const leading = hasFailed
    ? [cardOf(HomeCardId.SummaryFailed, { isAvailable: false })]
    : summary === null
      ? []
      : dataCards(summary);
  return [...leading, ...infoCards(hasPermission)];
}

export function isHomeEmpty(cards: readonly HomeCardView[]): boolean {
  return cards.length === 0;
}
