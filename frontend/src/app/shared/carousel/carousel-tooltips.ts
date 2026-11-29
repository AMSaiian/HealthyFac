import type { CarouselPassThroughOptions } from 'primeng/types/carousel';

import { GRID_TOOLTIP_KEYS } from '@shared/grid/table/grid-tooltips';

/** The translation keys that `carouselPassThrough` reads. */
export const CAROUSEL_TOOLTIP_KEYS = [GRID_TOOLTIP_KEYS.previousPage, GRID_TOOLTIP_KEYS.nextPage] as const;

const titleOf = (labels: Readonly<Record<string, string>>, key: string): { root: { title: string } } => ({
  root: { title: labels[key] ?? key },
});

/** The titles of the 2 arrow buttons that PrimeNG draws. A missing label gives the key as the title. */
export function carouselPassThrough(labels: Readonly<Record<string, string>>): CarouselPassThroughOptions {
  return {
    pcPrevButton: titleOf(labels, GRID_TOOLTIP_KEYS.previousPage),
    pcNextButton: titleOf(labels, GRID_TOOLTIP_KEYS.nextPage),
  };
}
