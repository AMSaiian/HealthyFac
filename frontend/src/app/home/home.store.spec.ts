import { HttpErrorResponse, HttpStatusCode } from '@angular/common/http';
import { ApplicationRef } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { of, Subject, throwError } from 'rxjs';

import { EmployeeStore } from '@shared/employee/employee.store';
import { RealtimeTopic } from '@shared/realtime/realtime';
import {
  createFakeRealtimeConnection,
  provideFakeRealtimeConnection,
} from '@shared/realtime/testing/fake-realtime-connection';
import { Permission } from '@shared/security/permissions';
import { provideFakeAuthStore } from '@shared/security/testing/fake-auth-store';
import { CLOCK } from '@shared/time/clock';
import { Temporal } from '@shared/time/temporal';

import { HomeApi } from './home-api';
import type { HomeSummary } from './home-summary';
import { HomeStore } from './home.store';
import { HomeCardId } from './home.store.utils';

const SUMMARY: HomeSummary = {
  myDay: null,
  cases: { isAvailable: true, openCount: 4, openAlarmCount: 1 },
  drafts: null,
  machines: null,
};

const FOUR_PARTS: HomeSummary = {
  myDay: { isAvailable: true, employeeId: 'e1', blocks: [], workOrderCount: 0, delayedWorkOrderCount: 0 },
  cases: { isAvailable: true, openCount: 4, openAlarmCount: 1 },
  drafts: { workOrderDrafts: { isAvailable: true, count: 2 } },
  machines: { isAvailable: true, operationalCount: 5, inMaintenanceCount: 1, outOfServiceCount: 0 },
};

const TIMER_FAKES = ['setTimeout', 'setInterval', 'clearInterval', 'clearTimeout'] as const;
const REALTIME_TOPICS = [
  RealtimeTopic.Schedule,
  RealtimeTopic.WorkOrders,
  RealtimeTopic.Cases,
  RealtimeTopic.DefinitionDrafts,
  RealtimeTopic.Machines,
];

describe('HomeStore', { tags: ['Platform'] }, () => {
  const realtime = createFakeRealtimeConnection();
  const summary = vi.fn();
  let currentNow = Temporal.Instant.from('2026-11-29T10:00:00Z');
  let employeeName: string | null = null;

  async function settle(): Promise<void> {
    TestBed.tick();
    await TestBed.inject(ApplicationRef).whenStable();
  }

  async function setup(): Promise<InstanceType<typeof HomeStore>> {
    TestBed.configureTestingModule({
      providers: [
        provideFakeRealtimeConnection(realtime),
        provideFakeAuthStore({ permissions: [Permission.CasesRead, Permission.ChatsRead] }),
        HomeStore,
        { provide: EmployeeStore, useValue: { name: () => employeeName } },
        { provide: HomeApi, useValue: { summary } },
        { provide: CLOCK, useValue: { now: () => currentNow, timeZoneId: () => 'Europe/Kyiv' } },
      ],
    });
    const store = TestBed.inject(HomeStore);
    await settle();
    return store;
  }

  async function advance(milliseconds: number): Promise<void> {
    await vi.advanceTimersByTimeAsync(milliseconds);
    await settle();
  }

  afterEach(() => vi.useRealTimers());

  beforeEach(() => {
    currentNow = Temporal.Instant.from('2026-11-29T10:00:00Z');
    employeeName = null;
    summary.mockReset().mockReturnValue(of(SUMMARY));
  });

  it('open_OnTheFirstLoad_SendsOneSummaryRequestWithTheDateOfTheCompanyZone', async () => {
    await setup();

    expect(summary).toHaveBeenCalledExactlyOnceWith('2026-11-29');
  });

  it.each([
    ['Nadiia Kravets', 'Nadiia Kravets'],
    [null, null],
  ])('greetingName_WhenTheEmployeeNameIs%s_Is%s', async (name, expected) => {
    employeeName = name;
    const store = await setup();

    expect(store.greetingName()).toBe(expected);
  });

  it('open_AfterTheLoad_BuildsTheDataCardAndTheInfoCards', async () => {
    const store = await setup();

    expect(store.cards().map((card) => card.id)).toEqual([
      HomeCardId.Cases,
      HomeCardId.Assistant,
      HomeCardId.Notifications,
    ]);
  });

  it.each(REALTIME_TOPICS)('hint_OfTheTopic%s_ReloadsTheSummaryOnceAfterOneSecond', async (topic) => {
    await setup();
    vi.useFakeTimers();

    realtime.hints$.next({ topic });
    await advance(999);
    expect(summary).toHaveBeenCalledTimes(1);
    await advance(1);

    expect(summary).toHaveBeenCalledTimes(2);
  });

  it('hint_Burst_ReloadsTheSummaryOnce', async () => {
    await setup();
    vi.useFakeTimers();

    realtime.hints$.next({ topic: RealtimeTopic.Machines });
    realtime.hints$.next({ topic: RealtimeTopic.Cases });
    realtime.hints$.next({ topic: RealtimeTopic.Machines });
    await advance(1000);

    expect(summary).toHaveBeenCalledTimes(2);
  });

  it('hint_OfAnotherTopic_ReloadsNothing', async () => {
    await setup();
    vi.useFakeTimers();

    realtime.hints$.next({ topic: 'otherTopic' as RealtimeTopic });
    await advance(2000);

    expect(summary).toHaveBeenCalledTimes(1);
  });

  it('reconnect_AfterTheConnectionReturns_ReloadsTheSummaryOnce', async () => {
    await setup();

    realtime.reconnected$.next();
    await settle();

    expect(summary).toHaveBeenCalledTimes(2);
  });

  it('now_WhenANewMinuteStarts_SendsNoRequest', async () => {
    vi.useFakeTimers({ toFake: [...TIMER_FAKES] });
    await setup();
    currentNow = Temporal.Instant.from('2026-11-29T10:01:00Z');

    await advance(60_000);

    expect(summary).toHaveBeenCalledTimes(1);
  });

  it('today_WhenTheDayChanges_SendsOneRequestWithTheNewDate', async () => {
    vi.useFakeTimers({ toFake: [...TIMER_FAKES] });
    await setup();
    currentNow = Temporal.Instant.from('2026-11-30T10:00:00Z');

    await advance(60_000);

    expect(summary.mock.calls.filter((call) => call[0] === '2026-11-30')).toHaveLength(1);
    expect(summary).toHaveBeenCalledTimes(2);
  });

  it('cards_WhenTheRequestFails_StartWithTheFailedCard', async () => {
    summary.mockReturnValue(throwError(() => new HttpErrorResponse({ status: HttpStatusCode.InternalServerError })));

    const store = await setup();

    expect(store.cards()[0].id).toBe(HomeCardId.SummaryFailed);
  });

  it('reload_AfterAFailure_SendsOneRequest', async () => {
    summary
      .mockReturnValueOnce(throwError(() => new HttpErrorResponse({ status: HttpStatusCode.InternalServerError })))
      .mockReturnValue(of(SUMMARY));
    const store = await setup();

    store.reload();
    await settle();

    expect(summary).toHaveBeenCalledTimes(2);
    expect(store.cards()[0].id).toBe(HomeCardId.Cases);
  });

  it('cards_DuringAReload_KeepThePreviousCards', async () => {
    const pending = new Subject<HomeSummary>();
    summary.mockReturnValueOnce(of(SUMMARY)).mockReturnValueOnce(pending);
    const store = await setup();

    store.reload();
    TestBed.tick();
    await Promise.resolve();

    expect(store.cards()[0].id).toBe(HomeCardId.Cases);
    expect(store.isFirstLoad()).toBe(false);
  });

  it('cards_WhenTheDayChanges_KeepTheDataCardsUntilTheNewAnswerArrives', async () => {
    const pending = new Subject<HomeSummary>();
    summary.mockReturnValueOnce(of(FOUR_PARTS)).mockReturnValueOnce(pending);
    vi.useFakeTimers({ toFake: [...TIMER_FAKES] });
    const store = await setup();
    currentNow = Temporal.Instant.from('2026-11-30T10:00:00Z');

    await vi.advanceTimersByTimeAsync(60_000);
    TestBed.tick();

    expect(summary.mock.calls.filter((call) => call[0] === '2026-11-30')).toHaveLength(1);
    expect(
      store.cards().filter((card) => card.id !== HomeCardId.Assistant && card.id !== HomeCardId.Notifications),
    ).toHaveLength(4);
    expect(store.isFirstLoad()).toBe(false);
  });

  it('cards_WhenARetryFollowsAFailure_KeepTheFailedCardUntilTheAnswerReplacesIt', async () => {
    const pending = new Subject<HomeSummary>();
    summary
      .mockReturnValueOnce(throwError(() => new HttpErrorResponse({ status: HttpStatusCode.InternalServerError })))
      .mockReturnValueOnce(pending);
    const store = await setup();

    store.reload();
    TestBed.tick();
    await Promise.resolve();

    expect(store.cards()[0].id).toBe(HomeCardId.SummaryFailed);
    expect(store.isFirstLoad()).toBe(false);

    pending.next(FOUR_PARTS);
    pending.complete();
    await settle();

    expect(store.cards()[0].id).toBe(HomeCardId.MyDay);
  });
});
