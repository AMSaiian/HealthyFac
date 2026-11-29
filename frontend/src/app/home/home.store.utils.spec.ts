import en from '@public/i18n/en.json';
import uk from '@public/i18n/uk.json';

import { Permission } from '@shared/security/permissions';

import type { HomeSummary } from './home-summary';
import { HomeCardId, homeCards, type HomeCardView, isHomeEmpty } from './home.store.utils';

const ALL_PERMISSIONS: readonly string[] = Object.values(Permission);

const FULL_SUMMARY: HomeSummary = {
  myDay: {
    isAvailable: true,
    employeeId: 'v1.e 1',
    blocks: [{ startLocal: '08:00:00', endLocal: '16:00:00' }],
    workOrderCount: 3,
    delayedWorkOrderCount: 1,
  },
  cases: { isAvailable: true, openCount: 4, openAlarmCount: 1 },
  drafts: {
    workOrderDrafts: { isAvailable: true, count: 2 },
    machinesWithDrafts: { isAvailable: true, count: 3 },
  },
  machines: { isAvailable: true, operationalCount: 5, inMaintenanceCount: 1, outOfServiceCount: 0 },
};

const FULL_ORDER = [
  HomeCardId.MyDay,
  HomeCardId.Cases,
  HomeCardId.Drafts,
  HomeCardId.Machines,
  HomeCardId.Assistant,
  HomeCardId.Uploads,
  HomeCardId.Invites,
  HomeCardId.ShiftPlanning,
  HomeCardId.RichText,
  HomeCardId.Notifications,
];

const EMPTY_SUMMARY: HomeSummary = { myDay: null, cases: null, drafts: null, machines: null };

function allowing(...permissions: readonly string[]): (permission: string) => boolean {
  return (permission) => permissions.includes(permission);
}

function ids(cards: readonly HomeCardView[]): string[] {
  return cards.map((card) => card.id);
}

function card(cards: readonly HomeCardView[], id: HomeCardId): HomeCardView {
  const found = cards.find((candidate) => candidate.id === id);
  if (found === undefined) {
    throw new Error(`The card ${id} is missing.`);
  }
  return found;
}

describe('homeCards', { tags: ['Platform'] }, () => {
  it('homeCards_WithAFullSummaryAndAllPermissions_ReturnsTheTenCardsInOrder', () => {
    expect(ids(homeCards(FULL_SUMMARY, false, allowing(...ALL_PERMISSIONS)))).toEqual(FULL_ORDER);
  });

  it.each([
    [HomeCardId.Assistant, [Permission.ChatsRead]],
    [HomeCardId.Uploads, [Permission.FilesWrite, Permission.IngestWrite]],
    [HomeCardId.Invites, [Permission.EmployeesInvite]],
    [HomeCardId.ShiftPlanning, [Permission.ShiftsWriteCompany, Permission.EmployeesRead]],
  ])('homeCards_InfoCard%s_NeedsEveryPermissionOfItsRule', (id, required) => {
    expect(ids(homeCards(EMPTY_SUMMARY, false, allowing(...required)))).toContain(id);

    for (const missing of required) {
      const others = required.filter((permission) => permission !== missing);

      expect(ids(homeCards(EMPTY_SUMMARY, false, allowing(...others)))).not.toContain(id);
    }
  });

  it.each([
    Permission.FilesWrite,
    Permission.MachinesWrite,
    Permission.WorkOrdersWrite,
    Permission.MetricDefinitionsWrite,
    Permission.StatusDefinitionsWrite,
    Permission.OperatingPhasesWrite,
  ])('homeCards_RichTextCard_ShowsWithThePermission%s', (permission) => {
    expect(ids(homeCards(EMPTY_SUMMARY, false, allowing(permission)))).toContain(HomeCardId.RichText);
  });

  it('homeCards_RichTextCard_HidesWithoutAnyOfItsPermissions', () => {
    expect(ids(homeCards(EMPTY_SUMMARY, false, allowing(Permission.ChatsRead)))).not.toContain(HomeCardId.RichText);
  });

  it('homeCards_WithAnEmptySummaryAndNoPermissions_ReturnsOnlyTheNotificationsCard', () => {
    expect(ids(homeCards(EMPTY_SUMMARY, false, allowing()))).toEqual([HomeCardId.Notifications]);
  });

  it('homeCards_WhileTheFirstLoadRuns_ReturnsOnlyTheInfoCards', () => {
    expect(ids(homeCards(null, false, allowing(...ALL_PERMISSIONS)))).toEqual(FULL_ORDER.slice(4));
  });

  it('homeCards_WithAnUnavailableCasesPart_ShowsNoStatsAndKeepsTheLink', () => {
    const summary: HomeSummary = { ...EMPTY_SUMMARY, cases: { isAvailable: false } };
    const cases = card(homeCards(summary, false, allowing()), HomeCardId.Cases);

    expect(cases.isAvailable).toBe(false);
    expect(cases.stats).toEqual([]);
    expect(cases.links.map((link) => link.path)).toEqual(['/maintenance/cases']);
  });

  it('homeCards_WithOnlyTheWorkOrderDraftsPart_ReturnsOneStatAndOneLink', () => {
    const summary: HomeSummary = { ...EMPTY_SUMMARY, drafts: { workOrderDrafts: { isAvailable: true, count: 2 } } };
    const drafts = card(homeCards(summary, false, allowing()), HomeCardId.Drafts);

    expect(drafts.stats).toEqual([{ labelKey: 'HOME.CARDS.DRAFTS.WORK_ORDER_COUNT', value: '2', valueKey: null }]);
    expect(drafts.links.map((link) => link.path)).toEqual(['/work-orders/drafts']);
  });

  it('homeCards_WithBothDraftParts_ReturnsTwoStatsAndTwoLinks', () => {
    const drafts = card(homeCards(FULL_SUMMARY, false, allowing()), HomeCardId.Drafts);

    expect(drafts.stats.map((stat) => stat.value)).toEqual(['2', '3']);
    expect(drafts.links.map((link) => link.path)).toEqual(['/work-orders/drafts', '/machines']);
    expect(drafts.isAvailable).toBe(true);
  });

  it('homeCards_WithAnUnavailableMachinesWithDraftsPart_ShowsTheUnavailableTextInItsStat', () => {
    const summary: HomeSummary = {
      ...EMPTY_SUMMARY,
      drafts: { workOrderDrafts: { isAvailable: true, count: 2 }, machinesWithDrafts: { isAvailable: false } },
    };
    const drafts = card(homeCards(summary, false, allowing()), HomeCardId.Drafts);

    expect(drafts.stats[1]).toEqual({
      labelKey: 'HOME.CARDS.DRAFTS.MACHINE_COUNT',
      value: null,
      valueKey: 'HOME.UNAVAILABLE',
    });
    expect(drafts.isAvailable).toBe(false);
  });

  it('homeCards_WhenTheRequestFailed_ReturnsTheFailedCardFirstThenTheInfoCards', () => {
    const cards = homeCards(null, true, allowing(...ALL_PERMISSIONS));
    const failed = cards[0];

    expect(ids(cards)).toEqual([HomeCardId.SummaryFailed, ...FULL_ORDER.slice(4)]);
    expect(failed.titleKey).toBe('HOME.CARDS.FAILED.TITLE');
    expect(failed.textKey).toBe('HOME.CARDS.FAILED.TEXT');
    expect(failed.isAvailable).toBe(false);
    expect(failed.links).toEqual([]);
  });

  it('homeCards_WithTwoShiftBlocks_JoinsTheBlocksWithAComma', () => {
    const summary: HomeSummary = {
      ...EMPTY_SUMMARY,
      myDay: {
        isAvailable: true,
        employeeId: 'e1',
        blocks: [
          { startLocal: '08:00:00', endLocal: '16:00:00' },
          { startLocal: '18:00:00', endLocal: '20:30:00' },
        ],
        workOrderCount: 0,
        delayedWorkOrderCount: 0,
      },
    };
    const myDay = card(homeCards(summary, false, allowing()), HomeCardId.MyDay);

    expect(myDay.stats[0]).toEqual({
      labelKey: 'HOME.CARDS.MY_DAY.SHIFT',
      value: '08:00 – 16:00, 18:00 – 20:30',
      valueKey: null,
    });
  });

  it('homeCards_WithNoShiftBlocks_UsesTheNoShiftKey', () => {
    const summary: HomeSummary = {
      ...EMPTY_SUMMARY,
      myDay: { isAvailable: true, employeeId: 'e1', blocks: [], workOrderCount: 0, delayedWorkOrderCount: 0 },
    };
    const myDay = card(homeCards(summary, false, allowing()), HomeCardId.MyDay);

    expect(myDay.stats[0]).toEqual({
      labelKey: 'HOME.CARDS.MY_DAY.SHIFT',
      value: null,
      valueKey: 'HOME.CARDS.MY_DAY.NO_SHIFT',
    });
  });

  it('homeCards_MyDayLink_EncodesTheEmployeeId', () => {
    const myDay = card(homeCards(FULL_SUMMARY, false, allowing()), HomeCardId.MyDay);

    expect(myDay.links.map((link) => link.path)).toEqual(['/employees/v1.e%201/schedule']);
  });

  it('homeCards_WithAnUnavailableMyDayPart_HasNoLinkWithoutAnEmployee', () => {
    const summary: HomeSummary = { ...EMPTY_SUMMARY, myDay: { isAvailable: false } };
    const myDay = card(homeCards(summary, false, allowing()), HomeCardId.MyDay);

    expect(myDay.isAvailable).toBe(false);
    expect(myDay.links).toEqual([]);
  });

  it('homeCards_WithAnAvailableCasesPartWithoutACount_ShowsTheUnavailableTextNotZero', () => {
    const summary: HomeSummary = { ...EMPTY_SUMMARY, cases: { isAvailable: true, openCount: 4 } };
    const cases = card(homeCards(summary, false, allowing()), HomeCardId.Cases);

    expect(cases.stats).toEqual([
      { labelKey: 'HOME.CARDS.CASES.OPEN_COUNT', value: '4', valueKey: null },
      { labelKey: 'HOME.CARDS.CASES.ALARM_COUNT', value: null, valueKey: 'HOME.UNAVAILABLE' },
    ]);
  });

  it('homeCards_WithAFullSummary_ShowsTheStatsOfTheMachinesCard', () => {
    const machines = card(homeCards(FULL_SUMMARY, false, allowing()), HomeCardId.Machines);

    expect(machines.stats.map((stat) => stat.value)).toEqual(['5', '1', '0']);
  });
});

function keyExists(file: unknown, key: string): boolean {
  let node: unknown = file;
  for (const segment of key.split('.')) {
    if (typeof node !== 'object' || node === null || !(segment in node)) {
      return false;
    }
    node = (node as Record<string, unknown>)[segment];
  }
  return typeof node === 'string';
}

describe('home card keys', { tags: ['Platform'] }, () => {
  const failed = homeCards(null, true, allowing(...ALL_PERMISSIONS));
  const full = homeCards(FULL_SUMMARY, false, allowing(...ALL_PERMISSIONS));
  const unavailable = homeCards(
    {
      myDay: { isAvailable: false, employeeId: 'e1' },
      cases: null,
      drafts: { workOrderDrafts: { isAvailable: false }, machinesWithDrafts: { isAvailable: false } },
      machines: { isAvailable: false },
    },
    false,
    allowing(),
  );
  const noShift = homeCards({ myDay: { isAvailable: true, employeeId: 'e1', blocks: [] } }, false, allowing());
  const keys = [...failed, ...full, ...unavailable, ...noShift].flatMap((card) => [
    card.titleKey,
    card.textKey,
    ...card.stats.flatMap((stat) => [stat.labelKey, stat.valueKey]),
    ...card.links.flatMap((link) => [link.labelKey, link.tooltipKey]),
  ]);

  it.each([...new Set(keys.filter((key): key is string => key !== null))])('homeCardKey_%s_ExistsInEnAndUk', (key) => {
    expect(keyExists(en, key)).toBe(true);
    expect(keyExists(uk, key)).toBe(true);
  });
});

describe('isHomeEmpty', { tags: ['Platform'] }, () => {
  it('isHomeEmpty_WithNoCards_IsTrue', () => {
    expect(isHomeEmpty([])).toBe(true);
  });

  it('isHomeEmpty_WithOneCard_IsFalse', () => {
    expect(isHomeEmpty(homeCards(null, false, allowing()))).toBe(false);
  });
});
