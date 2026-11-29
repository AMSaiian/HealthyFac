import { computed, effect, inject, untracked } from '@angular/core';
import { rxResource } from '@angular/core/rxjs-interop';
import { patchState, signalStore, withComputed, withHooks, withMethods, withProps, withState } from '@ngrx/signals';

import type { Reloadable } from '@shared/actions/with-action-result-reload';
import { EmployeeStore } from '@shared/employee/employee.store';
import { withStoreDevtools } from '@shared/devtools/with-store-devtools';
import { RealtimeTopic } from '@shared/realtime/realtime';
import { withRealtimeReload } from '@shared/realtime/with-realtime-reload';
import { AuthStore } from '@shared/security/auth-store/auth.store';
import { CLOCK } from '@shared/time/clock';
import { minuteTicker, todayOf } from '@shared/time/clock-ticks';

import { HomeApi } from './home-api';
import { homeCards, isHomeEmpty } from './home.store.utils';

const SUMMARY_TOPICS: readonly RealtimeTopic[] = [
  RealtimeTopic.Schedule,
  RealtimeTopic.WorkOrders,
  RealtimeTopic.Cases,
  RealtimeTopic.DefinitionDrafts,
  RealtimeTopic.Machines,
];

/**
 * The numbers and the cards of the home page. The home route provides it. The summary stream reads the date of today
 * itself, and an effect reloads it on a new day, so a reload keeps the shown cards until the new answer arrives.
 */
export const HomeStore = signalStore(
  withState({ hasLastLoadFailed: false }),
  withProps(() => ({
    _api: inject(HomeApi),
    _clock: inject(CLOCK),
    _auth: inject(AuthStore),
    _employee: inject(EmployeeStore),
  })),
  withProps((store) => ({
    now: minuteTicker(store._clock),
  })),
  withProps((store) => ({
    today: computed(() => {
      store.now();
      return todayOf(store._clock).toString();
    }),
  })),
  withProps((store) => ({
    summary: rxResource({
      stream: () => store._api.summary(untracked(store.today)),
    }),
  })),
  withComputed((store) => ({
    cards: computed(() =>
      homeCards(
        store.summary.hasValue() ? store.summary.value() : null,
        store.summary.status() === 'error' || (store.summary.isLoading() && store.hasLastLoadFailed()),
        (permission) => store._auth.hasPermission(permission),
      ),
    ),
    isFirstLoad: computed(() => store.summary.isLoading() && !store.summary.hasValue() && !store.hasLastLoadFailed()),
  })),
  withComputed((store) => ({
    isEmpty: computed(() => isHomeEmpty(store.cards())),
    greetingName: computed(() => store._employee.name()),
  })),
  withMethods((store) => ({
    reload(): void {
      store.summary.reload();
    },
  })),
  withHooks({
    onInit(store) {
      let lastToday = untracked(store.today);
      effect(() => {
        const today = store.today();
        untracked(() => {
          if (today !== lastToday) {
            lastToday = today;
            store.summary.reload();
          }
        });
      });
      effect(() => {
        const status = store.summary.status();
        if (status === 'error') {
          patchState(store, { hasLastLoadFailed: true });
        } else if (status === 'resolved') {
          patchState(store, { hasLastLoadFailed: false });
        }
      });
    },
  }),
  withRealtimeReload<{ summary: Reloadable }>(SUMMARY_TOPICS, (store) => {
    store.summary.reload();
  }),
  withStoreDevtools('home'),
);
