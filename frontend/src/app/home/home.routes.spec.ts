import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { ApplicationRef } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { RouterTestingHarness } from '@angular/router/testing';
import { provideTranslateService } from '@ngx-translate/core';
import { ConfirmationService, MessageService } from 'primeng/api';

import { EmployeeStore } from '@shared/employee/employee.store';
import { SKIP_ERROR_TOAST } from '@shared/http/problem-details.interceptor';
import { provideFakeRealtimeConnection } from '@shared/realtime/testing/fake-realtime-connection';
import { provideFakeAuthStore } from '@shared/security/testing/fake-auth-store';
import { CLOCK } from '@shared/time/clock';
import { Temporal } from '@shared/time/temporal';

import { routes } from '@app/app.routes';
import { HOME_SUMMARY_URL } from './home-api';
import type { HomeSummary } from './home-summary';
import { HomeStore } from './home.store';
import { HomeCardId } from './home.store.utils';
import { WelcomePage } from './welcome/welcome-page';

const ROUTE_LOAD_TIMEOUT = 10_000;
const COMPANY_URL = '/api/core/v1/company';
const COMPANY = { name: 'Test Company', timeZoneId: 'Europe/Kyiv' };
const SERVER_ERROR = { status: 500, statusText: 'Server Error' };

const FULL_SUMMARY: HomeSummary = {
  myDay: {
    isAvailable: true,
    employeeId: 'v1.employee',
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

function setup(): HttpTestingController {
  TestBed.configureTestingModule({
    providers: [
      provideFakeRealtimeConnection(),
      provideRouter(routes),
      provideHttpClient(),
      provideHttpClientTesting(),
      provideTranslateService(),
      provideFakeAuthStore({ isAuthenticated: () => true, hasPermission: () => true }),
      { provide: EmployeeStore, useValue: { name: () => 'Nadiia Kravets' } },
      {
        provide: CLOCK,
        useValue: { now: () => Temporal.Instant.from('2026-11-29T10:00:00Z'), timeZoneId: () => 'Europe/Kyiv' },
      },
      { provide: MessageService, useValue: { add: vi.fn() } },
      { provide: ConfirmationService, useValue: { confirm: vi.fn() } },
    ],
  });
  return TestBed.inject(HttpTestingController);
}

async function openHome(http: HttpTestingController): Promise<RouterTestingHarness> {
  const harness = await RouterTestingHarness.create();
  const navigation = harness.navigateByUrl('/');
  await vi.waitFor(
    () => {
      http.expectOne(COMPANY_URL).flush(COMPANY);
    },
    { timeout: ROUTE_LOAD_TIMEOUT },
  );
  await navigation;
  TestBed.tick();
  return harness;
}

describe('home route', { tags: ['Platform'], timeout: ROUTE_LOAD_TIMEOUT * 2 }, () => {
  beforeEach(() => {
    vi.stubGlobal(
      'ResizeObserver',
      class {
        observe = vi.fn();
        unobserve = vi.fn();
        disconnect = vi.fn();
      },
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('homeRoute_AfterCompanyLoaded_RequestsTheSummaryOfTodayAndBuildsTheTenCards', async () => {
    const http = setup();
    const harness = await openHome(http);

    await vi.waitFor(
      () => {
        TestBed.tick();
        const request = http.expectOne((candidate) => candidate.url === HOME_SUMMARY_URL);
        expect(request.request.params.get('date')).toBe('2026-11-29');
        expect(request.request.context.get(SKIP_ERROR_TOAST)).toBe(true);
        request.flush(FULL_SUMMARY);
      },
      { timeout: ROUTE_LOAD_TIMEOUT },
    );
    await TestBed.inject(ApplicationRef).whenStable();

    const page = harness.routeDebugElement;
    expect(page?.componentInstance instanceof WelcomePage).toBe(true);
    expect(
      page?.injector
        .get(HomeStore)
        .cards()
        .map((card) => card.id),
    ).toEqual([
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
    ]);
    http.verify();
  });

  it('homeRoute_WhenTheSummaryFails_ShowsTheFailedCardFirst', async () => {
    const http = setup();
    const harness = await openHome(http);

    await vi.waitFor(
      () => {
        TestBed.tick();
        http.expectOne((candidate) => candidate.url === HOME_SUMMARY_URL).flush(null, SERVER_ERROR);
      },
      { timeout: ROUTE_LOAD_TIMEOUT },
    );
    await TestBed.inject(ApplicationRef).whenStable();

    expect(harness.routeDebugElement?.injector.get(HomeStore).cards()[0].id).toBe(HomeCardId.SummaryFailed);
    http.verify();
  });
});
