import { HttpClient, HttpContext, HttpParams } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import type { Observable } from 'rxjs';

import { SKIP_ERROR_TOAST } from '@shared/http/problem-details.interceptor';

import type { HomeSummary } from './home-summary';

export const HOME_SUMMARY_URL = '/api/home/v1/summary';
const DATE_PARAMETER = 'date';

/** Owns the HTTP call of the home page. Provide it on the home route. */
@Injectable()
export class HomeApi {
  private readonly _http = inject(HttpClient);

  summary(date: string): Observable<HomeSummary> {
    return this._http.get<HomeSummary>(HOME_SUMMARY_URL, {
      params: new HttpParams().set(DATE_PARAMETER, date),
      context: new HttpContext().set(SKIP_ERROR_TOAST, true),
    });
  }
}
