export interface ShiftBlockSummary {
  readonly startLocal: string;
  readonly endLocal: string;
}

export interface MyDaySummary {
  readonly isAvailable: boolean;
  readonly employeeId?: string | null;
  readonly blocks?: readonly ShiftBlockSummary[] | null;
  readonly workOrderCount?: number | null;
  readonly delayedWorkOrderCount?: number | null;
}

export interface CaseSummary {
  readonly isAvailable: boolean;
  readonly openCount?: number | null;
  readonly openAlarmCount?: number | null;
}

export interface CountSummary {
  readonly isAvailable: boolean;
  readonly count?: number | null;
}

export interface DraftSummary {
  readonly workOrderDrafts?: CountSummary | null;
  readonly machinesWithDrafts?: CountSummary | null;
}

export interface MachineSummary {
  readonly isAvailable: boolean;
  readonly operationalCount?: number | null;
  readonly inMaintenanceCount?: number | null;
  readonly outOfServiceCount?: number | null;
}

/** The numbers of the home page. A part is `null` when the token lacks its permission. */
export interface HomeSummary {
  readonly myDay?: MyDaySummary | null;
  readonly cases?: CaseSummary | null;
  readonly drafts?: DraftSummary | null;
  readonly machines?: MachineSummary | null;
}
